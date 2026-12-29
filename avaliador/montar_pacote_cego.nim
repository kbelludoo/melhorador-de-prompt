import std/[os, strutils, sha1, json, strformat, parseopt, math]
import ambiente  # trava entre processos + escrita atomica

const
  Delimiter = "--- INICIO DO BLOCO VARIAVEL (NAO CACHEADO) ---"
  Bloco1Fixo = """# Auditoria Cega Independente (Bloco 1 - Fixo e Cacheavel)

Voce e um critico tecnico independente e cego. Avalie a entrega abaixo comparando exclusivamente os resultados observados no bloco variavel contra a especificacao fixa do projeto no Bloco 2.

## Regras Estritas de Isolamento e Contrato
1. Avalie APENAS as evidencias apresentadas apos o delimitador de bloco variavel. Nunca presuma detalhes de implementacao interna nao observados.
2. Classifique cada defeito encontrado em ordem de prioridade usando exatamente esta escala:
   - **grave**: qualquer pessoa nota em 1 segundo que viola um contrato P0, corrompe calculos, falha em casos de borda/erro, trava ou nao cumpre a visao principal.
   - **medio**: falha de robustez, falta de testes automatizados, latencia/tamanho fora do orcamento P1 ou inconsistencia perceptivel com atencao.
   - **menor**: detalhe cosmetico, grafia, formatacao ou polimento lateral.
3. Checklist obrigatorio de auditoria:
   - Aderencia a todas as restricoes P0 (linguagem, zero dependencias externas, seguranca contra stack trace/panic).
   - Cumprimento dos contratos de interface (CLI, flags, ajuda, formato de saida, codigos de saida 0 e 1).
   - Comportamento em casos normais, casos de borda e entradas invalidas/vazias.
   - Metricas reais dentro do orcamento P1 (media, P99, maximo e tamanho final).
4. Formato obrigatorio da resposta:
   - Contagem objetiva: `graves=X | medios=Y | menores=Z`
   - Lista priorizada de defeitos concretos com evidencia associada (ou `nenhum` se zerado).
   - Veredito binario: `APROVADA (0 graves, nada acima de menor)` ou `REPROVADA`."""

proc stripBom(s: string): string =
  if s.startsWith("\xEF\xBB\xBF"):
    return s[3 .. ^1]
  return s

proc normEol(s: string): string =
  s.replace("\r\n", "\n").replace("\r", "\n")

proc truncateEvidence(s: string, maxBytes: int): tuple[texto: string,
                                                        cortados: int] =
  ## Corta a evidencia em maxBytes (marcador incluido) e AVISA no
  ## proprio pacote quantos bytes ficaram de fora (ciclo 23: antes o
  ## marcador nao dizia o tamanho do corte e limites no fim da
  ## evidencia sumiam sem o critico saber). Sem corte: texto intacto
  ## e cortados=0 -- pacote e audit_key identicos aos de antes.
  if maxBytes <= 0 or s.len <= maxBytes:
    return (s, 0)
  # O marcador carrega os numeros do corte; o tamanho dele depende
  # dos digitos, entao repete ate estabilizar (no maximo 2 voltas).
  var cortados = s.len - maxBytes
  var marker = ""
  var keep = 0
  for _ in 0 ..< 4:
    marker = &"\n... [evidencia truncada: cortados {cortados} de " &
             &"{s.len} bytes (limite {maxBytes}); o fim da evidencia " &
             "NAO foi mostrado -- aumente --max-evidencia/" &
             "--evidencia-max para incluir]"
    keep = max(0, maxBytes - marker.len)
    # Recua se cair no meio de um byte de continuacao UTF-8 (10xxxxxx)
    while keep > 0 and (ord(s[keep]) and 0xC0) == 0x80:
      dec keep
    if s.len - keep == cortados:
      break
    cortados = s.len - keep
  (s[0 ..< keep] & marker, cortados)

proc commonPrefixLen(a, b: string): int =
  let lim = min(a.len, b.len)
  while result < lim and a[result] == b[result]:
    inc result

proc estimateTokens(bytesLen: int): int =
  int(ceil(float(bytesLen) / 4.0))

type
  PacoteResult* = object
    prefix*: string
    fullDoc*: string
    prefixBytes*: int
    prefixSha1*: string
    auditKey*: string
    prefixTokensEst*: int
    cacheEligible*: bool
    totalBytes*: int
    totalTokensEst*: int
    evidenciaBytes*: int      ## tamanho original da evidencia
    evidenciaCortados*: int   ## bytes cortados pelo limite (0 = inteira)
    evidenciaMax*: int        ## limite aplicado (--max-evidencia)

proc montarPacote*(pedidoPath, evidenciaPath: string, rodada, maxEvid: int): PacoteResult =
  ## Nucleo reutilizavel (CLI corretor-cego e montar_pacote_cego): monta o
  ## pacote FIXO -> VARIAVEL e devolve hashes/metricas, sem imprimir nem sair.
  if pedidoPath.len == 0 or not fileExists(pedidoPath):
    raise newException(ValueError, "Arquivo --pedido nao encontrado: " & pedidoPath)
  if evidenciaPath.len == 0 or not fileExists(evidenciaPath):
    raise newException(ValueError, "Arquivo --evidencia nao encontrado: " & evidenciaPath)
  if rodada < 1:
    raise newException(ValueError, "--rodada deve ser um inteiro >= 1")
  if maxEvid < 128:
    raise newException(ValueError,
      "--max-evidencia/--evidencia-max deve ser >= 128")

  let pedidoNorm = normEol(stripBom(readFile(pedidoPath))).strip(leading = false, trailing = true)
  let evidRaw = normEol(stripBom(readFile(evidenciaPath))).strip(leading = false, trailing = true)
  let (evidComp, evidCortados) = truncateEvidence(evidRaw, maxEvid)
  # Efeito na audit_key: a chave e hash(prefixo + evidencia COMO
  # MOSTRADA, marcador incluido). Evidencia que cabe no limite:
  # chave identica a de sempre. Evidencia cortada: o marcador novo
  # (com os bytes cortados) muda a chave uma vez em relacao ao
  # formato antigo -- cache miss unico, correto, porque o critico
  # ve texto diferente; mudar o limite tambem muda a chave, pois
  # muda o que o critico ve. Padrao segue 4096.

  let bloco2 = "## Especificacao Fixa do Projeto (Bloco 2 - Cacheavel)\n\n" & pedidoNorm
  let prefix = normEol(Bloco1Fixo) & "\n\n" & bloco2 & "\n\n" & Delimiter & "\n"
  let fullDoc = prefix & &"Rodada: {rodada}\n\n" & evidComp & "\n"

  let prefixSha1 = toLowerAscii($secureHash(prefix))
  let evidSha1 = toLowerAscii($secureHash(evidComp))
  result = PacoteResult(
    prefix: prefix,
    fullDoc: fullDoc,
    prefixBytes: prefix.len,
    prefixSha1: prefixSha1,
    auditKey: toLowerAscii($secureHash(prefixSha1 & ":" & evidSha1)),
    prefixTokensEst: estimateTokens(prefix.len),
    cacheEligible: estimateTokens(prefix.len) >= 1024,
    totalBytes: fullDoc.len,
    totalTokensEst: estimateTokens(fullDoc.len),
    evidenciaBytes: evidRaw.len,
    evidenciaCortados: evidCortados,
    evidenciaMax: maxEvid
  )

proc buscarVeredito*(cacheDbPath, auditKey: string): string =
  ## Devolve o veredito salvo para a chave, ou "" se nao houver
  ## (Nivel 0). Le em fluxo (cache-db grande nao vai inteiro p/ a
  ## memoria) e so parseia a linha candidata (a que cita a chave):
  ## com 200 mil linhas, parsear tudo custava ~250 ms por chamada
  ## e alargava a janela da corrida do record. Linha truncada/
  ## corrompida (outro processo no meio do append) e pulada, e
  ## arquivo que some entre o fileExists e a abertura e miss,
  ## nao erro.
  if cacheDbPath.len == 0 or not fileExists(cacheDbPath):
    return ""
  try:
    for line in lines(cacheDbPath):
      if auditKey notin line: continue
      let t = line.strip()
      if t.len == 0: continue
      try:
        let j = parseJson(t)
        if j.kind == JObject and j{"key"}.getStr() == auditKey:
          return j{"veredito"}.getStr()
      except CatchableError:
        discard
  except CatchableError:
    return ""
  return ""

proc chaveComFontes*(auditKey, fontesMd: string): string =
  ## Chave de cache que inclui as fontes de pesquisa anexadas ao pacote:
  ## mesmo pedido/evidencia com fontes diferentes NAO pode dar cache hit.
  if fontesMd.len == 0: return auditKey
  toLowerAscii($secureHash(auditKey & ":fontes:" & fontesMd))

proc registrarVereditoChave*(cacheDbPath, chave, prefixSha1,
                             veredito: string): bool =
  ## Grava o veredito no cache JSONL se a chave ainda nao existir.
  ## Devolve true se gravou, false se ja existia. Conferir+anexar
  ## roda sob trava exclusiva entre processos: 20 `record` ao
  ## mesmo tempo na mesma chave gravavam 20 linhas duplicadas
  ## (todos conferiam antes de qualquer um anexar; ciclo 27).
  ## A conferencia rapida fora da trava evita travar no hit comum.
  if buscarVeredito(cacheDbPath, chave).len > 0:
    return false
  let trava = adquirirTravaArquivo(cacheDbPath)
  defer: liberarTravaArquivo(trava)
  if buscarVeredito(cacheDbPath, chave).len > 0:
    return false
  let f = open(cacheDbPath, fmAppend)
  defer: f.close()
  f.writeLine($(%*{"key": chave, "prefix_sha1": prefixSha1,
                   "veredito": veredito}))
  f.flushFile()
  return true

proc registrarVeredito*(cacheDbPath: string, pacote: PacoteResult,
                        veredito: string): bool =
  registrarVereditoChave(cacheDbPath, pacote.auditKey,
                         pacote.prefixSha1, veredito)

proc printHelp() =
  echo """Uso:
  montar_pacote_cego --pedido <arquivo> --evidencia <arquivo> --rodada <N> [opcoes]

Opcoes:
  --pedido <arquivo>       Especificacao fixa do pedido (Bloco 2 cacheavel)
  --evidencia <arquivo>    Evidencias variaveis da rodada (Bloco 3 nao cacheavel)
  --rodada <N>             Numero inteiro da rodada (>= 1)
  --gate <pass|fail>       Resultado do Gate 0 deterministico (padrao: pass)
  --out <arquivo>          Caminho para gravar o pacote montado
  --prev <arquivo>         Pacote da rodada anterior para medir prefixo comum byte a byte
  --max-evidencia <bytes>  Limite de bytes da evidencia (padrao: 4096;
                           alias: --evidencia-max). Se cortar, o pacote
                           avisa quantos bytes ficaram de fora
  --cache-db <arquivo>     Banco JSONL local de vereditos auditados (Nivel 0, 0 tokens)
  --record-veredito <txt>  Registra veredito no --cache-db para a chave atual e sai (exit 0)
  --json-stats             Imprime metricas de cache e tokens em JSON no stdout
  -h, --help               Exibe esta ajuda e sai com codigo 0"""

when isMainModule:
  var pedidoPath = ""
  var evidenciaPath = ""
  var outPath = ""
  var prevPath = ""
  var rodada = 0
  var gate = "pass"
  var maxEvid = 4096
  var jsonStats = false
  var cacheDbPath = ""
  var recordVeredito = ""
  var hasRecordVeredito = false

  try:
    var p = initOptParser()
    while true:
      p.next()
      case p.kind
      of cmdEnd: break
      of cmdShortOption, cmdLongOption:
        case p.key
        of "h", "help":
          printHelp()
          sairCli(0)
        of "pedido":
          if p.val.len > 0: pedidoPath = p.val
          else:
            p.next()
            if p.kind == cmdArgument: pedidoPath = p.key
            else: raise newException(ValueError, "Faltou valor para --pedido")
        of "evidencia":
          if p.val.len > 0: evidenciaPath = p.val
          else:
            p.next()
            if p.kind == cmdArgument: evidenciaPath = p.key
            else: raise newException(ValueError, "Faltou valor para --evidencia")
        of "rodada":
          var v = p.val
          if v.len == 0:
            p.next()
            if p.kind == cmdArgument: v = p.key
            else: raise newException(ValueError, "Faltou valor para --rodada")
          rodada = parseInt(v)
        of "gate":
          if p.val.len > 0: gate = p.val.toLowerAscii()
          else:
            p.next()
            if p.kind == cmdArgument: gate = p.key.toLowerAscii()
            else: raise newException(ValueError, "Faltou valor para --gate")
        of "out":
          if p.val.len > 0: outPath = p.val
          else:
            p.next()
            if p.kind == cmdArgument: outPath = p.key
            else: raise newException(ValueError, "Faltou valor para --out")
        of "prev":
          if p.val.len > 0: prevPath = p.val
          else:
            p.next()
            if p.kind == cmdArgument: prevPath = p.key
            else: raise newException(ValueError, "Faltou valor para --prev")
        of "max-evidencia", "evidencia-max":
          var v = p.val
          if v.len == 0:
            p.next()
            if p.kind == cmdArgument: v = p.key
            else: raise newException(ValueError, "Faltou valor para --" & p.key)
          maxEvid = parseInt(v)
        of "cache-db":
          if p.val.len > 0: cacheDbPath = p.val
          else:
            p.next()
            if p.kind == cmdArgument: cacheDbPath = p.key
            else: raise newException(ValueError, "Faltou valor para --cache-db")
        of "record-veredito":
          hasRecordVeredito = true
          if p.val.len > 0: recordVeredito = p.val
          else:
            p.next()
            if p.kind == cmdArgument: recordVeredito = p.key
            else: raise newException(ValueError, "Faltou valor para --record-veredito")
        of "json-stats":
          jsonStats = true
        else:
          raise newException(ValueError, "Opcao desconhecida: " & p.key)
      of cmdArgument:
        raise newException(ValueError, "Argumento posicional inesperado: " & p.key)

    if gate notin ["pass", "fail"]:
      raise newException(ValueError, "--gate deve ser 'pass' ou 'fail'")

    if gate == "fail":
      escreverErro("GATE_FAIL: corrija falhas deterministicas antes de acionar o critico cego.")
      sairCli(2)

    let pacote = montarPacote(pedidoPath, evidenciaPath, rodada, maxEvid)
    let fullDoc = pacote.fullDoc
    let prefixBytes = pacote.prefixBytes
    let prefixSha1 = pacote.prefixSha1
    let auditKey = pacote.auditKey
    let prefixTokensEst = pacote.prefixTokensEst
    let cacheEligible = pacote.cacheEligible
    let totalBytes = pacote.totalBytes
    let totalTokensEst = pacote.totalTokensEst

    if hasRecordVeredito:
      if cacheDbPath.len == 0:
        raise newException(ValueError, "--record-veredito exige --cache-db <arquivo.jsonl>")
      let recorded = registrarVeredito(cacheDbPath, pacote, recordVeredito)
      if jsonStats:
        echo $(%*{"recorded": recorded, "audit_key": auditKey, "prefix_sha1": prefixSha1})
      else:
        echo &"CACHE_LOCAL_RECORDED: key={auditKey}"
      sairCli(0)

    let savedVeredito = buscarVeredito(cacheDbPath, auditKey)
    if savedVeredito.len > 0:
      if jsonStats:
        echo $(%*{
          "prefix_bytes": prefixBytes,
          "prefix_sha1": prefixSha1,
          "prefix_tokens_est": prefixTokensEst,
          "cache_eligible": cacheEligible,
          "total_bytes": totalBytes,
          "total_tokens_est": totalTokensEst,
          "common_prefix_bytes": prefixBytes,
          "cache_hit_pct": 100.0,
          "audit_key": auditKey,
          "evidencia_bytes": pacote.evidenciaBytes,
          "evidencia_cortados": pacote.evidenciaCortados,
          "evidencia_max": pacote.evidenciaMax,
          "local_cache_hit": true,
          "veredito_cache": savedVeredito
        })
      else:
        echo "CACHE_LOCAL_HIT: " & savedVeredito
      sairCli(3)

    if outPath.len > 0:
      gravarArquivoAtomico(outPath, fullDoc, "--out")

    var commonPrefixBytes = 0
    var cacheHitPct = 0.0
    if prevPath.len > 0:
      if not fileExists(prevPath):
        raise newException(ValueError, "Arquivo --prev nao encontrado: " & prevPath)
      let prevDoc = readFile(prevPath)
      commonPrefixBytes = commonPrefixLen(prevDoc, fullDoc)
      if totalBytes > 0:
        cacheHitPct = 100.0 * float(commonPrefixBytes) / float(totalBytes)

    if jsonStats:
      let j = %*{
        "prefix_bytes": prefixBytes,
        "prefix_sha1": prefixSha1,
        "prefix_tokens_est": prefixTokensEst,
        "cache_eligible": cacheEligible,
        "total_bytes": totalBytes,
        "total_tokens_est": totalTokensEst,
        "common_prefix_bytes": commonPrefixBytes,
        "cache_hit_pct": round(cacheHitPct * 100.0) / 100.0,
        "audit_key": auditKey,
        "evidencia_bytes": pacote.evidenciaBytes,
        "evidencia_cortados": pacote.evidenciaCortados,
        "evidencia_max": pacote.evidenciaMax,
        "local_cache_hit": false
      }
      echo $j
    elif outPath.len == 0:
      echo fullDoc
    else:
      echo &"Pacote cego gerado: {outPath} | prefix_bytes={prefixBytes} (~{prefixTokensEst} tokens, cache_eligible={cacheEligible}) | total_bytes={totalBytes}"
      if pacote.evidenciaCortados > 0:
        escreverErro(&"Aviso: evidencia truncada: cortados {pacote.evidenciaCortados} de {pacote.evidenciaBytes} bytes (limite {pacote.evidenciaMax}); aumente --max-evidencia/--evidencia-max para incluir o fim.")
    sairCli(0)  # 141 se o consumidor fechou o pipe no meio
  except CatchableError as e:
    escreverErro("Erro: " & e.msg)
    sairCli(1)

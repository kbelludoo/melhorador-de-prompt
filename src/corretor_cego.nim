## corretor-cego — CLI unica do Protocolo Corretor Cego.
##
## Comandos (contrato em protocolo/PROTOCOLO-CEGO.md, secao 6):
##   prompt "<pedido>" [--out arquivo] [--pesquisa ["<consulta>"]]
##          [--nivel rapida|profunda]  gera o template; com --pesquisa,
##          anexa fontes do assunto como referencia (nao requisito)
##   melhorar "<pedido curto>" [--nivel rapida|profunda] [--out arquivo]
##          [--mercado en-US] [--max 5] [--sem-cache-fontes]
##          [--timeout-pesquisa N]
##          um passo so: molde + pesquisa do assunto (fatos citados
##          no ESCOPO) + dicas de metrica + nota e o que falta preencher
##   check <arquivo> [--json] [--min N] [--pesquisa ["<consulta>"]]
##          [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
##          pontua um prompt (0-100), exit 1 se reprovar; com
##          --pesquisa, mostra fontes do assunto sem mudar a nota
##   refine <arquivo|-> [--out arquivo] [--json]
##          [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
##          [--sem-cache-fontes]  refina pedido existente; com
##          --pesquisa, anexa fontes como referencia (nao requisito)
##   bundle --pedido X --evidencia Y --rodada N [--out Z] [--gate pass|fail]
##          [--cache-db arquivo] [--json-stats]
##   record --pedido X --evidencia Y --rodada N --veredito "..."
##          [--cache-db arquivo] [--rodadas arquivo]
##   next [--rodadas arquivo]            imprime o numero da proxima rodada
##   status [--rodadas arquivo]          exit 0 se a ultima rodada aprovou
##
## A CLI e deterministica e offline (zero dependencias, sem LLM): quem
## preenche o refinamento e o agente/humano seguindo o protocolo; a CLI
## gera o molde, pontua, monta o pacote cego e registra os vereditos.

import std/[os, strutils, json, strformat]
import ../avaliador/avaliar_prompt
import ../avaliador/montar_pacote_cego
import ../avaliador/pesquisa
import ../avaliador/melhorar  # molde/dicas/melhorar: fonte unica CLI+web
import ../avaliador/ambiente  # console/argumentos UTF-8 no Windows

const Versao = "0.3.0"

proc ajuda() =
  echo """corretor-cego """ & Versao & """ — Protocolo Corretor Cego

Uso:
  corretor-cego prompt "<pedido curto>" [--out pedido-refinado.md]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego melhorar "<pedido curto>" [--nivel rapida|profunda]
                       [--out pedido-refinado.md] [--mercado en-US] [--max 5]
                       [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego check <arquivo|-> [--json] [--min 80] [--explain]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego refine <arquivo|-> [--out pedido-refinado.md] [--json]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego bundle --pedido X --evidencia Y --rodada N [--out pacote.md]
                       [--gate pass|fail] [--cache-db vereditos.jsonl] [--json-stats]
                       [--max-evidencia 4096 | --evidencia-max 4096]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego record --pedido X --evidencia Y --rodada N --veredito "..."
                       [--cache-db vereditos.jsonl] [--rodadas trabalho/rodadas.md] [--audit-key CHAVE]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego pesquisa "<consulta>" [--max 5] [--json] [--nivel rapida|profunda] [--mercado en-US] [--out fontes.md] [--timeout-pesquisa 45]
  corretor-cego next [--rodadas trabalho/rodadas.md]
  corretor-cego status [--rodadas trabalho/rodadas.md]
  corretor-cego --help | --version

Melhorar: um passo so para pedido curto -- gera o molde, pesquisa
o assunto (fato citado no ESCOPO como referencia a confirmar, nao
requisito), sugere metrica para cada termo vago (sugestao, nao
requisito) e imprime no fim a nota do molde ainda sem preencher e
o que falta preencher (placeholders e secoes sem conteudo). Nada e
inventado: o que nenhuma fonte disser continua placeholder. Sem
rede ou sem fonte do assunto, entrega o molde com aviso, exit 0.
Com --out, o arquivo guarda so o molde; nota e pendencias vao para
o terminal. --mercado/--max do melhorar sao os mesmos da pesquisa
(mercado da busca e teto de fontes, padrao en-US e 5). A nota
mostra as penalidades fora dos componentes (placeholders,
conflitos, tamanho): componentes - penalidades = nota.

Pesquisa: --timeout-pesquisa e o teto TOTAL de espera de rede em
segundos (1 a 120, padrao 45; todas as tentativas dividem o teto;
parede do processo <= teto + 1 s de partida/parse/cache). Consulta
vazia ou so stopwords nao busca: prompt/check/refine seguem com
aviso, pesquisa/bundle/record dao erro. Sem rede: prompt entrega
o molde e check/refine mantem nota/exit, com aviso. Pedido com
termo especifico (Uno 94, bicicleta aro 29): o fato do ESCOPO
prefere a frase que cita o termo (1994, 29 polegadas); se
nenhuma fonte trouxer a frase, 1 busca complementar especifica
(ex.: "Fiat Uno 1994 ficha tecnica") divide o mesmo teto e usa
cache proprio; sem achar, o fato generico fica marcado como
referencia com o limite registrado, sem inventar.

Codigos de saida: 0 ok/aprovado, 1 erro ou reprovado, 2 Gate 0 falhou,
3 veredito ja existia no cache local (bundle nao precisa re-auditar)."""

type Opcoes = object
  pos: seq[string]
  pares: seq[(string, string)]
  flags: seq[string]

proc parseOpcoes(args: seq[string]): Opcoes =
  var i = 0
  while i < args.len:
    let a = args[i]
    if a.startsWith("--"):
      let corpo = a[2 .. ^1]
      let eq = corpo.find('=')
      if eq >= 0:
        result.pares.add((corpo[0 ..< eq], corpo[eq + 1 .. ^1]))
      elif corpo in ["json", "json-stats", "help", "explain", "profundo", "sem-cache-fontes"]:
        result.flags.add(corpo)
      elif corpo == "pesquisa" and
           (i + 1 >= args.len or args[i + 1].startsWith("--")):
        # --pesquisa sem valor (prompt): a consulta e o proprio pedido.
        # Com valor (bundle/record/prompt): consulta explicita.
        result.flags.add(corpo)
      else:
        if i + 1 >= args.len:
          raise newException(ValueError, "Faltou valor para --" & corpo)
        result.pares.add((corpo, args[i + 1]))
        inc i
    else:
      result.pos.add(a)
    inc i

proc opt(o: Opcoes; nome: string; padrao = ""): string =
  for (k, v) in o.pares:
    if k == nome: return v
  return padrao

proc imprimirAvaliacao(res: AvaliacaoResult) =
  echo "Arquivo: ", res.arquivo
  echo "Nota: ", resumoNota(res)
  echo "Metricas ancoradas: ", res.ancoradas,
       " | Termos vagos: ",
       (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
  echo "Cache higiene: ", res.cacheAviso
  for g in res.graves: echo "  [GRAVE] ", g
  for m in res.medios: echo "  [MEDIO] ", m
  for mn in res.menores: echo "  [MENOR] ", mn


proc fontesDasOpcoes(o: Opcoes, consulta: string): seq[Fonte]
proc validarOpcoesPesquisa(o: Opcoes):
  tuple[profundo: bool, timeoutSeg: float]

proc cmdPrompt(o: Opcoes): int =
  if o.pos.len == 0:
    stderr.writeLine("Erro: informe o pedido. Uso: corretor-cego prompt \"<pedido>\" [--out arquivo] [--pesquisa]")
    return 1
  let pedido = o.pos.join(" ")
  var texto = templateRefinado(pedido)
  # Pedido curto ("faca um Uno 94"): --pesquisa procura o assunto e
  # anexa as fontes como referencia p/ parametrizar metricas, sem o
  # usuario explicar o que ja existe informacao. Sem valor, a
  # consulta e o proprio pedido; com valor, e a consulta dada.
  let querPesquisa = "pesquisa" in o.flags or o.opt("pesquisa").len > 0
  if querPesquisa:
    let consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
                   else: limparConsulta(pedido)
    stderr.writeLine("Consulta de pesquisa: " & consulta)
    try:
      discard validarOpcoesPesquisa(o)
    except ValueError as e:
      stderr.writeLine("Erro: " & e.msg)
      return 1
    if not temAssuntoConsulta(consulta):
      # Consulta vazia/so stopwords: nao busca lixo, molde segue.
      stderr.writeLine("Aviso: consulta de pesquisa sem assunto " &
        "(vazia ou so stopwords): '" & consulta.strip() &
        "'; molde gerado sem referencias (use " &
        "--pesquisa \"<assunto>\")")
    else:
      try:
        let fontes = filtrarFontesCobertura(fontesDasOpcoes(o, consulta),
                                            consulta)
        if fontes.len == 0:
          # Sem fonte do assunto, o molde sai sem referencia e com
          # aviso: melhor que fato errado ou perder o pedido.
          stderr.writeLine("Aviso: nenhuma fonte do assunto para: " &
            consulta & " (molde gerado sem referencias; tente " &
            "--pesquisa \"<consulta>\" ou --mercado pt-BR)")
        else:
          texto = comFontesReferencia(texto, consulta, fontes)
      except ValueError as e:
        # --nivel/--max/--timeout-pesquisa invalido continua erro.
        stderr.writeLine("Erro: " & e.msg)
        return 1
      except CatchableError as e:
        # Sem rede/fonte inacessivel: aviso e molde entregue,
        # igual check/refine (antes o prompt perdia o molde).
        stderr.writeLine("Aviso: pesquisa nao respondeu (" & e.msg &
          "); molde gerado sem referencias")
  let dicas = formatarDicas(dicasTermosVagos(pedido))
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, texto)
    let res = evaluatePrompt(outPath)
    echo "Template gerado: ", outPath
    echo "Preencha os trechos <...> e rode: corretor-cego check ", outPath
    stderr.writeLine("Nota do molde ainda sem preencher: " & $res.nota &
                     "/100 (sobe conforme as secoes ganham conteudo e metricas)")
    if dicas.len > 0: echo dicas
  else:
    echo texto
    if dicas.len > 0: echo dicas
  return 0

proc querPesquisa(o: Opcoes): bool =
  "pesquisa" in o.flags or o.opt("pesquisa").len > 0

proc buscarFontesAssunto(o: Opcoes, consulta: string):
    tuple[fontes: seq[Fonte], aviso: string] =
  ## Opcoes da CLI -> nucleo compartilhado (melhorar.nim, mesmo da
  ## web). --nivel/--timeout-pesquisa invalido: erro antes de
  ## olhar o assunto, como sempre; --max nao numerico: erro do
  ## nucleo quando ha assunto p/ buscar.
  let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
  melhorar.buscarFontesAssunto(consulta, profundo,
    o.opt("mercado", "en-US"), o.opt("max", "5"),
    usarCache = "sem-cache-fontes" notin o.flags,
    timeoutSeg = timeoutSeg)

proc cmdMelhorar(o: Opcoes): int =
  ## Um passo so p/ pedido curto: molde + pesquisa do assunto
  ## (fatos citados no ESCOPO como referencia) + dicas de metrica
  ## dos termos vagos + nota do molde e o que falta preencher.
  ## Nao inventa requisito: fato e referencia ignorada pelo
  ## avaliador, metrica e sugestao, placeholder e pergunta.
  ## Sem rede/sem fonte: molde com aviso, exit 0. --nivel/
  ## --timeout-pesquisa invalido: erro exit 1, sem molde.
  if o.pos.len == 0:
    stderr.writeLine("Erro: informe o pedido. Uso: corretor-cego melhorar \"<pedido curto>\" [--nivel rapida|profunda] [--out arquivo] [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa N]")
    return 1
  let pedido = o.pos.join(" ")
  # Assunto sem verbo nem adjetivo vago ("faca um Uno 94 rapido"
  # pesquisa "Uno 94"; "rapido" vira dica de metrica, nao busca).
  # Nucleo compartilhado com a web (melhorar.nim).
  stderr.writeLine("Consulta de pesquisa: " &
                   consultaDoPedidoCurto(pedido))
  var r: ResultadoMelhorar
  try:
    let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
    r = melhorarPedido(pedido, profundo, o.opt("mercado", "en-US"),
                       o.opt("max", "5"),
                       usarCache = "sem-cache-fontes" notin o.flags,
                       timeoutSeg = timeoutSeg)
  except ValueError as e:
    stderr.writeLine("Erro: " & e.msg)
    return 1
  let texto = r.molde
  let fontes = r.fontes
  let aviso = r.aviso
  let dicas = formatarDicas(r.dicas)
  let res = r.avaliacao
  # Fonte unica: a lista e a contagem sao as do avaliador
  # (listarPlaceholders), iguais as do check --json do molde.
  let faltam = res.placeholdersLista
  var resumo = "\n# Resumo do melhorar (nao faz parte do molde)\n"
  if fontes.len > 0:
    resumo.add("# Pesquisa: " & $fontes.len &
      " fonte(s) do assunto citadas no ESCOPO como referencia a " &
      "confirmar (nao sao requisitos; confirme e reescreva sem o " &
      "prefixo para virar requisito)\n")
  elif aviso.len > 0:
    resumo.add("# " & aviso & "\n")
  resumo.add("# Nota do molde ainda sem preencher: " &
    resumoNota(res) &
    " (sobe conforme voce preenche e poe metricas)\n")
  resumo.add("# Falta preencher: " & $faltam.len &
    " placeholder(s) <...>")
  if res.secoesSemConteudo.len > 0:
    resumo.add(" nas secoes: " & res.secoesSemConteudo.join(", "))
  resumo.add("\n")
  for trecho in faltam:
    resumo.add("#   - " & trecho & "\n")
  resumo.add("# Proximo passo: preencha os <...> e rode: " &
    "corretor-cego check <arquivo> (meta: nota >= 80, 0 graves)\n")
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, texto)
    echo "Template gerado: ", outPath
    if dicas.len > 0: echo dicas
    echo resumo
  else:
    echo texto
    if dicas.len > 0: echo dicas
    echo resumo
  return 0

proc cmdCheck(o: Opcoes): int =
  if o.pos.len == 0 or (o.pos[0] != "-" and not fileExists(o.pos[0])):
    stderr.writeLine("Erro: informe um arquivo existente ou - para stdin. Uso: corretor-cego check <arquivo|-> [--json] [--min N] [--explain] [--pesquisa]")
    return 1
  let minNota = parseInt(o.opt("min", "80"))
  let texto = if o.pos[0] == "-": stdin.readAll()
              else: readFile(o.pos[0])
  let res = evaluateText(texto,
                         if o.pos[0] == "-": "<stdin>" else: o.pos[0])
  # --pesquisa: fontes do assunto ao lado da nota, sem mudar nota
  # nem exit. Sem valor, a consulta sai da VISAO do pedido.
  var consulta = ""
  var fontes: seq[Fonte] = @[]
  var aviso = ""
  if querPesquisa(o):
    consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
               else: consultaDoPedido(texto)
    try:
      (fontes, aviso) = buscarFontesAssunto(o, consulta)
    except ValueError as e:
      stderr.writeLine("Erro: " & e.msg)
      return 1
  if "json" in o.flags:
    var j = report(res)
    if querPesquisa(o):
      # Campos novos, antigos intactos: fontes so com --pesquisa.
      j["consulta_pesquisa"] = %consulta
      j["fontes"] = fontesJson(consulta, fontes)["fontes"]
      if aviso.len > 0: j["aviso_pesquisa"] = %aviso
    echo $j
  else:
    imprimirAvaliacao(res)
  if "explain" in o.flags and "json" notin o.flags:
    const todas = ["VISAO", "PRIORIDADES", "RESTRICOES (P0)", "ALVO (P1)",
                   "ESCOPO/CENA", "INTERFACES/CONTROLES", "VERIFICACAO",
                   "PRONTO QUANDO", "FIXO x VARIAVEL"]
    echo "Secoes:"
    for nome in todas:
      echo "  ", (if nome in res.secoesSemConteudo: "[ ] " else: "[x] "), nome
    echo "Metricas: ", res.metricasCount, " numericas, ", res.ancoradas,
         " ancoradas | Placeholders: ", res.placeholdersNaoPreenchidos
    if res.metricasReconhecidas.len > 0:
      echo "Reconhecidas: ", res.metricasReconhecidas.join(", ")
    if res.termosVagos.len > 0:
      echo "Sugestoes de metrica por termo vago:"
      for t in res.termosVagos:
        echo "  - '", t, "' -> ", sugestaoMetrica(t)
  if querPesquisa(o) and "json" notin o.flags:
    if fontes.len > 0:
      echo "Fontes do assunto (referencia, nao mudam a nota):"
      echo formatarMarkdown(consulta, fontes)
    else:
      echo aviso
  if res.nota < minNota or res.graves.len > 0:
    return 1
  return 0

proc cmdRefine(o: Opcoes): int =
  ## Refina pedido existente (mesmo refine() do avaliar_prompt).
  ## --pesquisa anexa fontes/fatos citados como referencia com o
  ## prefixo ignorado pelo avaliador: depois pontua igual ao
  ## refinado sem pesquisa. Sem fonte/sem rede: aviso no stderr
  ## (stdout e o documento) e exit normal (0, ou 2 com conflito).
  if o.pos.len == 0 or (o.pos[0] != "-" and not fileExists(o.pos[0])):
    stderr.writeLine("Erro: informe um arquivo existente ou - para stdin. Uso: corretor-cego refine <arquivo|-> [--out arquivo] [--json] [--pesquisa]")
    return 1
  let texto = if o.pos[0] == "-": stdin.readAll()
              else: readFile(o.pos[0])
  var data: JsonNode
  try:
    data = refine(texto)
  except ValueError as e:
    stderr.writeLine("Erro: " & e.msg)
    return 1
  var refinado = data["refinado"].getStr()
  if querPesquisa(o):
    let consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
                   else: consultaDoPedido(texto)
    var fontes: seq[Fonte] = @[]
    var aviso = ""
    if data["conflitos"].len > 0:
      aviso = "Aviso: pedido com conflito preservado intacto; " &
        "fontes nao anexadas (resolva o conflito e rode de novo)"
    elif "REFERENCIAS PESQUISADAS" in refinado:
      aviso = "Aviso: pedido ja tem referencias pesquisadas; " &
        "nao dupliquei"
    else:
      try:
        (fontes, aviso) = buscarFontesAssunto(o, consulta)
      except ValueError as e:
        stderr.writeLine("Erro: " & e.msg)
        return 1
      if fontes.len > 0:
        refinado = comFontesReferencia(refinado, consulta, fontes)
        data["refinado"] = %refinado
        let depois = evaluateText(refinado)
        data["depois"] = report(depois)
        data["delta"] = %(depois.nota -
                           data["antes"]["nota"].getInt())
    data["consulta_pesquisa"] = %consulta
    data["fontes"] = fontesJson(consulta, fontes)["fontes"]
    if aviso.len > 0:
      data["aviso_pesquisa"] = %aviso
      if "json" notin o.flags: stderr.writeLine(aviso)
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, refinado)
  if "json" in o.flags:
    echo $data
  elif outPath.len > 0:
    echo "Pedido refinado: ", outPath, " | nota ",
         data["antes"]["nota"].getInt(), " -> ",
         data["depois"]["nota"].getInt(), " (delta ",
         data["delta"].getInt(), ")"
    if querPesquisa(o):
      echo "Fontes do assunto anexadas como referencia: ",
           data["fontes"].len
  else:
    echo refinado
  if "json" notin o.flags:  # no JSON, conflitos/pendencias ja vao dentro
    for item in data["conflitos"]:
      stderr.writeLine("Conflito: " & item.getStr())
    for item in data["pendencias"]:
      stderr.writeLine("Pendencia: " & item.getStr())
  return if data["conflitos"].len > 0: 2 else: 0

proc pacoteDasOpcoes(o: Opcoes): PacoteResult =
  # --evidencia-max e alias de --max-evidencia (padrao 4096); se os
  # dois vierem, --evidencia-max vence. Cortou: o pacote avisa os
  # bytes cortados e a audit_key muda (hash do que o critico ve).
  montarPacote(o.opt("pedido"), o.opt("evidencia"),
               parseInt(o.opt("rodada", "0")),
               parseInt(o.opt("evidencia-max",
                              o.opt("max-evidencia", "4096"))))

proc nivelProfundo(o: Opcoes): tuple[ok, profundo: bool] =
  ## --nivel rapida|profunda (padrao rapida); --profundo e alias antigo.
  let nivel = o.opt("nivel", if "profundo" in o.flags: "profunda" else: "rapida")
  case nivel.toLowerAscii()
  of "rapida", "rápida": (true, false)
  of "profunda": (true, true)
  else: (false, false)

proc validarOpcoesPesquisa(o: Opcoes):
    tuple[profundo: bool, timeoutSeg: float] =
  ## --nivel e --timeout-pesquisa validos ou ValueError (erro
  ## claro exit 1 em todos os comandos, mesmo com consulta vazia).
  let (nivelOk, profundo) = nivelProfundo(o)
  if not nivelOk:
    raise newException(ValueError, "--nivel deve ser rapida ou profunda")
  let bruto = o.opt("timeout-pesquisa", $TetoPesquisaSegundos)
  var timeoutSeg: int
  try:
    timeoutSeg = parseInt(bruto)
  except ValueError:
    raise newException(ValueError,
      "--timeout-pesquisa deve ser um numero de segundos entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " (padrao " &
      $TetoPesquisaSegundos & "); recebido: '" & bruto & "'")
  if timeoutSeg < 1 or timeoutSeg > MaxTimeoutPesquisaSegundos:
    raise newException(ValueError,
      "--timeout-pesquisa deve ficar entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " segundos (padrao " &
      $TetoPesquisaSegundos & "); recebido: " & $timeoutSeg)
  (profundo, timeoutSeg.float)

proc fontesDasOpcoes(o: Opcoes, consulta: string): seq[Fonte] =
  ## Fontes com cache TTL e teto total de espera; levanta
  ## ValueError se --nivel/--timeout-pesquisa/consulta invalidos.
  let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
  obterFontes(consulta, parseInt(o.opt("max", "5")), o.opt("mercado", "en-US"),
              profundo, usarCache = "sem-cache-fontes" notin o.flags,
              timeoutSeg = timeoutSeg)

proc cmdBundle(o: Opcoes): int =
  let gate = o.opt("gate", "pass").toLowerAscii()
  if gate notin ["pass", "fail"]:
    stderr.writeLine("Erro: --gate deve ser 'pass' ou 'fail'")
    return 1
  if gate == "fail":
    stderr.writeLine("GATE_FAIL: corrija falhas deterministicas antes de acionar o critico cego.")
    return 2
  let pacote = pacoteDasOpcoes(o)
  var documento = pacote.fullDoc
  var fontesMd = ""
  let consulta = o.opt("pesquisa")
  if consulta.len > 0:
    try:
      let fontes = fontesDasOpcoes(o, consulta)
      if fontes.len == 0:
        stderr.writeLine("Erro: nenhum resultado para: " & consulta)
        return 1
      (documento, fontesMd) = anexarFontes(documento, consulta, fontes)
    except CatchableError as e:
      stderr.writeLine("Erro: " & e.msg)
      return 1
  # Chave de cache inclui as fontes: fontes diferentes, auditoria nova.
  let chave = chaveComFontes(pacote.auditKey, fontesMd)
  let cacheDb = o.opt("cache-db", "trabalho" / "cache-vereditos.jsonl")
  let salvo = buscarVeredito(cacheDb, chave)
  if salvo.len > 0:
    if "json-stats" in o.flags:
      echo $(%*{"local_cache_hit": true, "veredito_cache": salvo,
                "audit_key": chave, "prefix_sha1": pacote.prefixSha1,
                "prefix_bytes": pacote.prefixBytes, "total_bytes": pacote.totalBytes,
                "evidencia_bytes": pacote.evidenciaBytes,
                "evidencia_cortados": pacote.evidenciaCortados,
                "evidencia_max": pacote.evidenciaMax})
    else:
      echo "CACHE_LOCAL_HIT: ", salvo
    return 3
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, documento)
  if "json-stats" in o.flags:
    echo $(%*{"local_cache_hit": false, "audit_key": chave,
              "prefix_sha1": pacote.prefixSha1,
              "prefix_bytes": pacote.prefixBytes,
              "prefix_tokens_est": pacote.prefixTokensEst,
              "cache_eligible": pacote.cacheEligible,
              "total_bytes": pacote.totalBytes,
              "total_tokens_est": pacote.totalTokensEst,
              "evidencia_bytes": pacote.evidenciaBytes,
              "evidencia_cortados": pacote.evidenciaCortados,
              "evidencia_max": pacote.evidenciaMax})
  elif outPath.len > 0:
    echo &"Pacote cego gerado: {outPath} | audit_key={chave} | prefix_bytes={pacote.prefixBytes} (~{pacote.prefixTokensEst} tokens, cache_eligible={pacote.cacheEligible}) | total_bytes={pacote.totalBytes}"
    if pacote.evidenciaCortados > 0:
      stderr.writeLine(&"Aviso: evidencia truncada: cortados {pacote.evidenciaCortados} de {pacote.evidenciaBytes} bytes (limite {pacote.evidenciaMax}); aumente --max-evidencia/--evidencia-max para incluir o fim.")
  else:
    echo documento
  return 0

proc cmdPesquisa(o: Opcoes): int =
  if o.pos.len == 0:
    stderr.writeLine("Erro: informe a consulta. Uso: corretor-cego pesquisa \"<consulta>\" [--max N] [--json] [--out arquivo]")
    return 1
  let consulta = o.pos.join(" ")
  if not temAssuntoConsulta(consulta):
    stderr.writeLine("Erro: consulta de pesquisa sem assunto (vazia " &
      "ou so stopwords): '" & consulta.strip() &
      "'. Informe o assunto, ex.: corretor-cego pesquisa " &
      "\"bicicleta aro 29\"")
    return 1
  var fontes: seq[Fonte]
  try:
    fontes = fontesDasOpcoes(o, consulta)
  except CatchableError as e:
    stderr.writeLine("Erro: " & e.msg)
    return 1
  if fontes.len == 0:
    stderr.writeLine("Erro: nenhum resultado para: " & consulta)
    return 1
  let texto = if "json" in o.flags: $fontesJson(consulta, fontes)
              else: formatarMarkdown(consulta, fontes)
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, texto)
    echo "Fontes salvas: ", outPath, " (", fontes.len, " resultados)"
  else:
    echo texto
  return 0

proc cmdRecord(o: Opcoes): int =
  let veredito = o.opt("veredito")
  if veredito.strip().len == 0:
    stderr.writeLine("Erro: --veredito nao pode ser vazio")
    return 1
  let pacote = pacoteDasOpcoes(o)
  let cacheDb = o.opt("cache-db", "trabalho" / "cache-vereditos.jsonl")
  # --audit-key: chave efetiva impressa pelo bundle (inclui fontes de
  # pesquisa quando houve --pesquisa); sem ela, chave do pacote puro.
  var chave = o.opt("audit-key", pacote.auditKey)
  if o.opt("audit-key").len == 0 and o.opt("pesquisa").len > 0:
    # Deriva a mesma chave do bundle: fontes (cache TTL) entram no hash.
    try:
      let fontes = fontesDasOpcoes(o, o.opt("pesquisa"))
      if fontes.len == 0:
        stderr.writeLine("Erro: nenhum resultado para: " & o.opt("pesquisa"))
        return 1
      let (_, fontesMd) = anexarFontes(pacote.fullDoc, o.opt("pesquisa"), fontes)
      chave = chaveComFontes(pacote.auditKey, fontesMd)
    except CatchableError as e:
      stderr.writeLine("Erro: " & e.msg)
      return 1
  elif o.opt("audit-key").len == 0:
    stderr.writeLine("Aviso: sem --audit-key nem --pesquisa, gravando na chave do pacote puro. " &
      "Se o bundle usou --pesquisa, repita --pesquisa/--nivel aqui ou passe --audit-key.")
  let gravou = registrarVereditoChave(cacheDb, chave, pacote.prefixSha1,
                                      veredito)
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  if parentDir(rodadas).len > 0: createDir(parentDir(rodadas))
  if not fileExists(rodadas):
    writeFile(rodadas, "# Rodadas do critico cego\n\n| Rodada | Veredito | Chave |\n|---|---|---|\n")
  let f = open(rodadas, fmAppend)
  f.writeLine(&"| Rodada {o.opt(\"rodada\")} | {veredito} | {chave} |")
  f.close()
  echo if gravou: "Veredito registrado: " & veredito
       else: "Veredito ja existia no cache; rodada anotada em " & rodadas
  return 0

proc linhasRodadas(rodadas: string): seq[string] =
  if fileExists(rodadas):
    for line in readFile(rodadas).splitLines():
      let idx = line.find("| Rodada ")
      if idx >= 0 and idx + 9 < line.len and line[idx + 9] in Digits:
        result.add(line)

proc cmdNext(o: Opcoes): int =
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  let proxima = linhasRodadas(rodadas).len + 1
  echo proxima
  stderr.writeLine("Proxima rodada: " & $proxima &
    " — monte o pacote com: corretor-cego bundle --pedido <pedido> --evidencia <evidencia> --rodada " & $proxima)
  return 0

proc cmdStatus(o: Opcoes): int =
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  let linhas = linhasRodadas(rodadas)
  if linhas.len == 0:
    echo "SEM RODADAS: nenhum veredito registrado em ", rodadas
    return 1
  let ultima = linhas[^1]
  let upper = ultima.toUpperAscii()
  let reprovada = "REPROVADA" in upper or "REPROVADO" in upper
  let aprovada = (("APROVADA" in upper or "APROVADO" in upper) and not reprovada) or
                 ("GRAVES=0" in upper.replace(" ", "") and not reprovada)
  echo ultima
  echo if aprovada: "STATUS: APROVADA (0 graves, nada acima de menor)"
       else: "STATUS: NAO APROVADA — corrija e rode a proxima rodada"
  return if aprovada: 0 else: 1

when isMainModule:
  prepararConsoleUtf8()
  let args = argumentosUtf8()
  if args.len == 0 or args[0] in ["--help", "-h", "help"]:
    ajuda()
    quit(0)
  if args[0] in ["--version", "-v", "version"]:
    echo "corretor-cego ", Versao
    quit(0)
  try:
    let o = parseOpcoes(args[1 .. ^1])
    let codigo = case args[0]
      of "prompt": cmdPrompt(o)
      of "melhorar": cmdMelhorar(o)
      of "check": cmdCheck(o)
      of "refine", "refinar": cmdRefine(o)
      of "bundle": cmdBundle(o)
      of "pesquisa": cmdPesquisa(o)
      of "record": cmdRecord(o)
      of "next": cmdNext(o)
      of "status": cmdStatus(o)
      else:
        stderr.writeLine("Erro: comando desconhecido: " & args[0])
        ajuda()
        1
    quit(codigo)
  except CatchableError as e:
    stderr.writeLine("Erro: " & e.msg)
    quit(1)

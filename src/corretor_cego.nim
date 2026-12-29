## corretor-cego — CLI unica do Protocolo Corretor Cego.
##
## Comandos (contrato em protocolo/PROTOCOLO-CEGO.md, secao 6):
##   prompt "<pedido>" [--out arquivo]   gera o template refinado p/ preencher
##   check <arquivo> [--json] [--min N]  pontua um prompt (0-100), exit 1 se reprovar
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

const Versao = "0.3.0"

proc ajuda() =
  echo """corretor-cego """ & Versao & """ — Protocolo Corretor Cego

Uso:
  corretor-cego prompt "<pedido>" [--out pedido-refinado.md]
  corretor-cego check <arquivo|-> [--json] [--min 80] [--explain]
  corretor-cego bundle --pedido X --evidencia Y --rodada N [--out pacote.md]
                       [--gate pass|fail] [--cache-db vereditos.jsonl] [--json-stats]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes]
  corretor-cego record --pedido X --evidencia Y --rodada N --veredito "..."
                       [--cache-db vereditos.jsonl] [--rodadas trabalho/rodadas.md] [--audit-key CHAVE]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes]
  corretor-cego pesquisa "<consulta>" [--max 5] [--json] [--nivel rapida|profunda] [--mercado en-US] [--out fontes.md]
  corretor-cego next [--rodadas trabalho/rodadas.md]
  corretor-cego status [--rodadas trabalho/rodadas.md]
  corretor-cego --help | --version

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

proc templateRefinado(pedido: string): string =
  result = &"""[VISAO] {pedido}

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. <requisito mais importante>
2. <segundo requisito>
3. <desempenho / robustez>
4. <tamanho / ergonomia>

RESTRICOES (P0 - contratos inegociaveis)
- <o que nunca pode quebrar; sem excecao nao tratada, sem dependencia externa>
- <formato exato da entrega; nao alterar codigo fora do escopo>

ALVO (P1 - maquina e metricas numericas)
- Ambiente/maquina-alvo: <SO, hardware/runtime>
- Orcamento: media <= X ms | P99 <= Y ms | max <= Z ms | memoria <= M | tamanho <= S

ESCOPO / CENA
- <itens concretos, observaveis e testaveis do produto>

INTERFACES / CONTROLES
- <entradas, comandos, endpoints, teclas ou argumentos e seus efeitos>

VERIFICACAO
- Caixa-preta: <testes automatizados que exercitam cada entrada e conferem saida/efeito, com codigo de saida esperado>
- Critico cego: subagente/revisor NOVO a cada rodada vendo SO evidencias e referencias.
- Desempenho: medicao informando media, P99, maximo e tamanho final.

PRONTO QUANDO
- Todas as verificacoes passarem, 0 defeitos graves e nada acima de menor.
- Limite maximo de rodadas: <N> (se atingir o limite, parar e avisar que nao esta pronta).

ENTREGAS
- <artefatos finais, tamanho e relatorio com media, P99, maximo, custo, tempo, rodadas, limites conhecidos e o que foi descartado>

AMBIENTE
- <ferramentas locais disponiveis>; guardar scripts, logs e pacotes em trabalho/.

FIXO x VARIAVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura, prioridades, metodo de verificacao cega e criterio de parada.
- Variavel: objeto/produto, referencias, maquina-alvo e metas numericas.
"""

proc imprimirAvaliacao(res: AvaliacaoResult, asJson: bool) =
  if asJson:
    echo report(res)
  else:
    echo "Arquivo: ", res.arquivo
    echo "Nota: ", res.nota, "/100 (Estrutura=", res.estrutura,
         "/40, Verificabilidade=", res.verificabilidade,
         "/35, Anti-vagueza=", res.antiVagueza, "/25)"
    echo "Metricas ancoradas: ", res.ancoradas,
         " | Termos vagos: ",
         (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
    echo "Cache higiene: ", res.cacheAviso
    for g in res.graves: echo "  [GRAVE] ", g
    for m in res.medios: echo "  [MEDIO] ", m
    for mn in res.menores: echo "  [MENOR] ", mn


proc semAcento(s: string): string =
  result = s.toLowerAscii()
  for (a, b) in [("á","a"),("à","a"),("â","a"),("ã","a"),("é","e"),("ê","e"),
                 ("í","i"),("ó","o"),("ô","o"),("õ","o"),("ú","u"),("ç","c")]:
    result = result.replace(a, b)

proc sugestaoMetrica(termo: string): string =
  ## Termo vago -> metrica concreta sugerida para o ALVO (P1).
  case semAcento(termo)
  of "rapido", "rapida", "performatico", "performatica", "responsivo",
     "responsiva", "liso", "otimizado", "otimizada":
    "tempo de resposta em ms/s com media, P99 e maximo (ex.: P99 <= 200 ms)"
  of "robusto", "robusta", "confiavel", "eficaz":
    "defeitos graves <= 0 e taxa de erro em N casos (ex.: 0 falhas em 100 casos)"
  of "simples", "facil", "intuitivo", "intuitiva", "user-friendly",
     "user friendly":
    "numero de passos/cliques ate concluir a tarefa (ex.: <= 3 cliques)"
  of "seguro", "segura":
    "casos de ataque/abuso testados e bloqueados (ex.: 10 de 10 casos)"
  of "barato", "barata":
    "custo maximo em R$ por mes/uso (ex.: <= R$ 0, sem servico pago)"
  of "bonito", "bonita", "bonitinho", "elegante":
    "criterio visual verificavel (ex.: mockup aprovado, contraste >= 4,5:1)"
  of "eficiente", "leve":
    "consumo medido: memoria em MB, CPU ou tokens por execucao com teto"
  of "escalavel", "escalaveis":
    "carga suportada com numero (ex.: 1000 itens/usuarios sem passar do teto de tempo)"
  of "moderno", "moderna", "sofisticado", "sofisticada", "avancado",
     "avancada", "inteligente", "poderoso", "poderosa", "flexivel",
     "flexiveis", "generico", "generica", "bacana", "apropriado",
     "apropriada", "apropriadamente":
    "comportamento observavel que prova isso, com numero ou caso de teste"
  else:
    "numero com unidade e limite (ex.: <= N em M casos)"
  # termos como seguro/barato/facil nao estao na lista do avaliador ainda;
  # sao detectados aqui para a dica nao faltar.

proc dicasTermosVagos(pedido: string): string =
  ## Secao de dicas separada do molde: nao altera o template gerado.
  var termos = evaluateText(pedido).termosVagos
  let baixo = " " & semAcento(pedido) & " "
  for extra in ["seguro", "segura", "barato", "barata", "facil",
                "confiavel", "rapida"]:
    if (" " & extra & " " in baixo or " " & extra & "," in baixo or
        " " & extra & "." in baixo) and extra notin termos:
      termos.add(extra)
  if termos.len == 0: return ""
  result = "\n# Dicas: termos vagos detectados no pedido\n"
  result.add("# Troque cada termo por uma metrica no ALVO (P1):\n")
  for t in termos:
    result.add("# - '" & t & "' -> " & sugestaoMetrica(t) & "\n")

proc cmdPrompt(o: Opcoes): int =
  if o.pos.len == 0:
    stderr.writeLine("Erro: informe o pedido. Uso: corretor-cego prompt \"<pedido>\" [--out arquivo]")
    return 1
  let pedido = o.pos.join(" ")
  let texto = templateRefinado(pedido)
  let outPath = o.opt("out")
  if outPath.len > 0:
    if parentDir(outPath).len > 0: createDir(parentDir(outPath))
    writeFile(outPath, texto)
    let res = evaluatePrompt(outPath)
    echo "Template gerado: ", outPath
    echo "Preencha os trechos <...> e rode: corretor-cego check ", outPath
    stderr.writeLine("Nota do molde ainda sem preencher: " & $res.nota &
                     "/100 (sobe conforme as secoes ganham conteudo e metricas)")
    let dicas = dicasTermosVagos(pedido)
    if dicas.len > 0: echo dicas
  else:
    echo texto
    let dicas = dicasTermosVagos(pedido)
    if dicas.len > 0: echo dicas
  return 0

proc cmdCheck(o: Opcoes): int =
  if o.pos.len == 0 or (o.pos[0] != "-" and not fileExists(o.pos[0])):
    stderr.writeLine("Erro: informe um arquivo existente ou - para stdin. Uso: corretor-cego check <arquivo|-> [--json] [--min N] [--explain]")
    return 1
  let minNota = parseInt(o.opt("min", "80"))
  let res = if o.pos[0] == "-": evaluateText(stdin.readAll())
            else: evaluatePrompt(o.pos[0])
  imprimirAvaliacao(res, "json" in o.flags)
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
  if res.nota < minNota or res.graves.len > 0:
    return 1
  return 0

proc pacoteDasOpcoes(o: Opcoes): PacoteResult =
  montarPacote(o.opt("pedido"), o.opt("evidencia"),
               parseInt(o.opt("rodada", "0")),
               parseInt(o.opt("max-evidencia", "4096")))

proc nivelProfundo(o: Opcoes): tuple[ok, profundo: bool] =
  ## --nivel rapida|profunda (padrao rapida); --profundo e alias antigo.
  let nivel = o.opt("nivel", if "profundo" in o.flags: "profunda" else: "rapida")
  case nivel.toLowerAscii()
  of "rapida", "rápida": (true, false)
  of "profunda": (true, true)
  else: (false, false)

proc fontesDasOpcoes(o: Opcoes, consulta: string): seq[Fonte] =
  ## Fontes com cache TTL; levanta ValueError se --nivel invalido.
  let (nivelOk, profundo) = nivelProfundo(o)
  if not nivelOk:
    raise newException(ValueError, "--nivel deve ser rapida ou profunda")
  obterFontes(consulta, parseInt(o.opt("max", "5")), o.opt("mercado", "en-US"),
              profundo, usarCache = "sem-cache-fontes" notin o.flags)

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
                "prefix_bytes": pacote.prefixBytes, "total_bytes": pacote.totalBytes})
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
              "total_tokens_est": pacote.totalTokensEst})
  elif outPath.len > 0:
    echo &"Pacote cego gerado: {outPath} | audit_key={chave} | prefix_bytes={pacote.prefixBytes} (~{pacote.prefixTokensEst} tokens, cache_eligible={pacote.cacheEligible}) | total_bytes={pacote.totalBytes}"
  else:
    echo documento
  return 0

proc cmdPesquisa(o: Opcoes): int =
  if o.pos.len == 0:
    stderr.writeLine("Erro: informe a consulta. Uso: corretor-cego pesquisa \"<consulta>\" [--max N] [--json] [--out arquivo]")
    return 1
  let consulta = o.pos.join(" ")
  let maximo = parseInt(o.opt("max", "5"))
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
  let args = commandLineParams()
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
      of "check": cmdCheck(o)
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

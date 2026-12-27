import std/[strutils, unicode, json, sets, sequtils, tables]
when isMainModule: import std/os

type
  AvaliacaoResult = object
    arquivo: string
    nota: int
    estrutura: int
    verificabilidade: int
    antiVagueza: int
    metricasCount: int
    termosVagos: seq[string]
    graves: seq[string]
    medios: seq[string]
    menores: seq[string]
    cacheHigieneOk: bool
    cacheAviso: string

proc stripBom(s: string): string =
  if s.startsWith("\xEF\xBB\xBF"):
    return s[3 .. ^1]
  return s

proc containsAny(haystack: string, needles: openArray[string]): bool =
  for n in needles:
    if n in haystack:
      return true
  return false

proc isAsciiDigit(c: char): bool {.inline.} =
  c >= '0' and c <= '9'

proc isWordBoundaryChar(c: char): bool {.inline.} =
  not ((c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_')

proc stripQuotedAndCode(text: string): string =
  ## Remove trechos entre crases ou aspas duplas para evitar falso positivo em exemplos.
  result = newStringOfCap(text.len)
  var inBacktick = false
  var inQuote = false
  for i, ch in text:
    if ch == '`' and not inQuote:
      inBacktick = not inBacktick
      result.add(' ')
    elif ch == '"' and not inBacktick:
      inQuote = not inQuote
      result.add(' ')
    elif ch == '\n' or (not inBacktick and not inQuote):
      result.add(ch)
    else:
      result.add(' ')

proc countMetrics(lowerText: string, seen: var HashSet[string]): int =
  ## Conta ocorrencias de numeros seguidos de unidade tecnica ou dimensao (ex: 10 ms, 500 KB, 2560x1440).
  const units = ["rodadas", "linhas", "bytes", "ms", "kb", "mb", "gb", "hz", "%", "s"]
  var i = 0
  let n = lowerText.len
  while i < n:
    if isAsciiDigit(lowerText[i]) and (i == 0 or isWordBoundaryChar(lowerText[i - 1])):
      var j = i
      while j < n and isAsciiDigit(lowerText[j]):
        inc j
      if j < n and (lowerText[j] == '.' or lowerText[j] == ','):
        var k = j + 1
        if k < n and isAsciiDigit(lowerText[k]):
          while k < n and isAsciiDigit(lowerText[k]):
            inc k
          j = k

      # Caso dimensao 2560x1440 ou 2560×1440 (UTF-8 × = \xC3\x97)
      if j < n and (lowerText[j] == 'x' or (j + 1 < n and lowerText[j] == '\xC3' and lowerText[j + 1] == '\x97')):
        let sepLen = if lowerText[j] == 'x': 1 else: 2
        var k = j + sepLen
        if k < n and isAsciiDigit(lowerText[k]):
          while k < n and isAsciiDigit(lowerText[k]):
            inc k
          let key = lowerText[i..<j] & "x" & lowerText[j+sepLen..<k]
          if not seen.containsOrIncl(key): inc result
          i = k
          continue

      # Pula espacos opcionais ate a unidade
      var uStart = j
      while uStart < n and (lowerText[uStart] == ' ' or lowerText[uStart] == '\t'):
        inc uStart

      var matched = false
      for u in units:
        if uStart + u.len <= n and lowerText[uStart ..< uStart + u.len] == u:
          let after = uStart + u.len
          if u == "%" or after == n or isWordBoundaryChar(lowerText[after]):
            let key = lowerText[i..<j].replace(',', '.') & u
            if not seen.containsOrIncl(key): inc result
            i = after
            matched = true
            break
      if matched:
        continue
      i = j
    else:
      inc i

proc hasExactWord(text, word: string): bool =
  var start = 0
  while true:
    let idx = text.find(word, start)
    if idx < 0:
      return false
    let leftOk = (idx == 0) or isWordBoundaryChar(text[idx - 1])
    let rightIdx = idx + word.len
    let rightOk = (rightIdx == text.len) or isWordBoundaryChar(text[rightIdx])
    if leftOk and rightOk:
      return true
    start = idx + 1

proc relevant(text: string): string =
  for line in text.splitLines:
    let clean = strutils.strip(line, chars = {' ', '\t', '-', '*', '#'})
    if clean.startsWith("exemplo") or clean.startsWith("ignorar:") or
        clean.startsWith("descartado:") or clean.startsWith(">"): continue
    let cut = line.find("exemplo descartado:")
    result.add(if cut < 0: line else: line[0..<cut])
    result.add '\n'

proc conflicts(text: string): seq[string] =
  # Uma diretiva por linha. Intervalos fechados com a mesma grandeza e unidade.
  var rules = initTable[string, bool]()
  var bounds = initTable[string, tuple[lo, hi: float]]()
  for part in text.replace(';', '\n').splitLines:
    let line = strutils.strip(part, chars = {' ', '\t', '-', '*', '.'})
    for prefix in ["usar ", "use ", "não usar ", "nao usar ", "não use ", "nao use ", "proibido usar "]:
      if line.startsWith(prefix):
        let obj = line[prefix.len..^1]
        let yes = prefix.startsWith("u")
        if obj.len > 0 and obj in rules and rules[obj] != yes:
          result.add("Uso obrigatório e proibido: " & obj)
        rules[obj] = yes
    for op in ["<=", ">="]:
      let pair = line.split(op, 1)
      if pair.len != 2: continue
      let name = strutils.strip(pair[0])
      let rhs = strutils.strip(pair[1]).replace(',', '.')
      var i = 0
      while i < rhs.len and rhs[i] in {'0'..'9', '.'}: inc i
      let unit = strutils.strip(rhs[i..^1])
      if name.len == 0 or i == 0 or unit notin ["ms","s","kb","mb","gb","%","hz","bytes","linhas","rodadas"]: continue
      try:
        let value = parseFloat(rhs[0..<i])
        let key = name & " (" & unit & ")"
        var b = bounds.getOrDefault(key, (-Inf, Inf))
        if op == "<=": b.hi = min(b.hi, value)
        else: b.lo = max(b.lo, value)
        bounds[key] = b
        if b.lo > b.hi: result.add("Limites incompatíveis: " & key)
      except ValueError: discard

proc analyze(raw: string, path = ""): AvaliacaoResult =
  let lower = unicode.toLower(raw)
  let lowerNoQuotes = unicode.toLower(stripQuotedAndCode(raw))

  let active = relevant(lowerNoQuotes)
  let words = strutils.splitWhitespace(active).len
  var seen = initHashSet[string]()
  let metrics = countMetrics(active, seen)
  let problems = conflicts(active)

  # 1. Estrutura (40 pts)
  var estrutura = 0
  let hasVisao = (words >= 25) or containsAny(lower, ["visão", "visao"])
  if hasVisao: estrutura += 5

  let hasPrioridades = containsAny(lower, ["prioridades"])
  if hasPrioridades: estrutura += 6

  let hasRestricoes = containsAny(lower, ["restrições", "restricoes", "p0"])
  let hasNegativo = containsAny(lower, ["sem ", "nenhum", "nenhuma", "zero ", "não ", "nao ", "proibid", "nunca"])
  let hasP0Neg = hasRestricoes and hasNegativo
  if hasP0Neg: estrutura += 8

  let hasAlvo = containsAny(lower, ["alvo", "p1"])
  if hasAlvo and metrics >= 1: estrutura += 6

  let hasEscopo = containsAny(lower, ["escopo", "cena"])
  let hasInterfaces = containsAny(lower, ["interfaces", "controles"])
  if hasEscopo and hasInterfaces: estrutura += 5

  let hasVerificacao = containsAny(lower, ["verificação", "verificacao"])
  let hasPronto = containsAny(lower, ["pronto quando"])
  if hasVerificacao and hasPronto: estrutura += 6

  let hasFixoVar = containsAny(lower, ["fixo"]) and containsAny(lower, ["variável", "variavel"])
  if hasFixoVar: estrutura += 4

  # 2. Verificabilidade (35 pts)
  var verif = 0
  if metrics >= 5:
    verif += 15
  elif metrics >= 3:
    verif += 10
  elif metrics >= 1:
    verif += 5

  let hasCriterioParada = containsAny(lower, ["grave", "crític", "critic", "menor", "rodadas", "passarem"])
  if hasCriterioParada: verif += 10

  let hasCaixaPreta = containsAny(lower, [
    "caixa-preta", "teste automatizado", "unittest", "exit code",
    "código de saída", "codigo de saida", "--input", "volta roteirizada",
    "teste unitário", "teste unitario"
  ])
  if hasCaixaPreta: verif += 10

  # 3. Anti-vagueza (25 pts)
  const vagueList = [
    "rápido", "rapido", "bonito", "bonita", "simples", "leve",
    "moderno", "moderna", "liso", "eficiente", "otimizado",
    # cobertura ampliada: adjetivos de qualidade sem métrica objetiva
    # (nenhum destes termos ocorre nos casos refinados da suíte)
    "robusto", "robusta", "escalável", "escalavel", "escaláveis", "escalaveis",
    "flexível", "flexivel", "flexíveis", "flexiveis",
    "performático", "performatico", "performática", "performatica",
    "responsivo", "responsiva", "genérico", "generico", "genérica", "generica",
    "intuitivo", "intuitiva", "elegante", "inteligente",
    "sofisticado", "sofisticada", "avançado", "avancado", "avançada", "avancada",
    "poderoso", "poderosa", "eficaz", "bacana", "bonitinho",
    "apropriado", "apropriada", "apropriadamente"
  ]
  # Hedges em frase (contêm espaço ou hífen, não são palavra única): checagem por substring.
  const vaguePhrases = [
    "melhor possível", "melhor possivel", "se possível", "se possivel",
    "quando possível", "quando possivel", "máximo possível", "maximo possível",
    "user-friendly", "user friendly", "da melhor forma", "da melhor maneira"
  ]
  var foundVague = initOrderedSet[string]()
  for v in vagueList:
    if hasExactWord(lowerNoQuotes, v):
      foundVague.incl(v)
  for p in vaguePhrases:
    if p in lowerNoQuotes:
      foundVague.incl(p)

  let penaltyPerTerm = if metrics < 2: 5 else: 2
  var antiVag = 25 - (foundVague.len * penaltyPerTerm)
  if antiVag < 0: antiVag = 0

  var total = estrutura + verif + antiVag - min(20, problems.len * 10)
  if raw.len > 12288:
    total -= 5
  if total > 100: total = 100
  if total < 0: total = 0

  # Classificacao de defeitos
  var graves = problems
  var medios: seq[string] = @[]
  var menores: seq[string] = @[]

  if raw.len > 12288:
    medios.add("Prompt excede 12 KB (risco de inchaço e perda de foco)")

  if not hasP0Neg:
    graves.add("Faltou RESTRIÇÕES (P0) com cláusula negativa")
  if not (hasVerificacao and hasPronto):
    graves.add("Faltou VERIFICAÇÃO ou PRONTO QUANDO")
  if metrics == 0:
    graves.add("Zero métricas numéricas objetivas")

  if not hasPrioridades:
    medios.add("Faltou seção PRIORIDADES")
  if not hasFixoVar:
    medios.add("Faltou seção FIXO × VARIÁVEL")
  if foundVague.len > 0 and metrics < 2:
    medios.add("Termos vagos sem métricas numéricas de apoio")

  if not containsAny(lower, ["ambiente"]):
    menores.add("Faltou seção AMBIENTE")
  if metrics > 0 and metrics < 3:
    menores.add("Menos de 3 métricas numéricas")

  # Diagnostico de higiene de cache (verifica se os primeiros 200 chars contem timestamp/rodada variavel)
  let headLim = min(lower.len, 200)
  let headStr = lower[0 ..< headLim]
  var hasVarHead = false
  if "rodada " in headStr:
    let idxR = headStr.find("rodada ")
    if idxR + 7 < headStr.len and isAsciiDigit(headStr[idxR + 7]):
      hasVarHead = true
  if not hasVarHead:
    for i in 0 ..< max(0, headStr.len - 4):
      if isAsciiDigit(headStr[i]) and isAsciiDigit(headStr[i+1]) and headStr[i+2] == ':' and isAsciiDigit(headStr[i+3]):
        hasVarHead = true
        break
  let cacheOk = not hasVarHead
  let cacheMsg = if cacheOk: "OK (sem timestamp ou numero de rodada nos primeiros 200 bytes)" else: "ALERTA: numero de rodada ou timestamp no topo invalida prefix cache"
  if not cacheOk:
    medios.add(cacheMsg)

  result = AvaliacaoResult(
    arquivo: path,
    nota: total,
    estrutura: estrutura,
    verificabilidade: verif,
    antiVagueza: antiVag,
    metricasCount: metrics,
    termosVagos: foundVague.toSeq(),
    graves: graves,
    medios: medios,
    menores: menores,
    cacheHigieneOk: cacheOk,
    cacheAviso: cacheMsg
  )

proc evaluatePrompt*(path: string): AvaliacaoResult =
  analyze(stripBom(readFile(path)), path)

proc report(res: AvaliacaoResult): JsonNode =
  %*{"arquivo":res.arquivo, "nota":res.nota, "estrutura":res.estrutura,
     "verificabilidade":res.verificabilidade, "anti_vagueza":res.antiVagueza,
     "metricas_count":res.metricasCount, "termos_vagos":res.termosVagos,
     "graves":res.graves, "medios":res.medios, "menores":res.menores,
     "cache_higiene_ok":res.cacheHigieneOk, "cache_aviso":res.cacheAviso}

proc refine*(raw: string): JsonNode =
  if strutils.strip(raw).len == 0 or validateUtf8(raw) != -1:
    raise newException(ValueError, "Informe um pedido em UTF-8.")
  let before = analyze(raw)
  let issues = conflicts(relevant(unicode.toLower(stripQuotedAndCode(raw))))
  let header = "[VISÃO] Pedido original\n"
  var draft = raw
  if not raw.startsWith(header) and issues.len == 0 and before.nota < 100:
    draft = header & raw & "\n\nPRIORIDADES\nAtenda ao pedido preservando as restrições explícitas.\n" &
      "RESTRIÇÕES (P0)\nNão invente requisitos nem altere o objetivo.\n" &
      "VERIFICAÇÃO\nPara cada requisito, apresente um teste de caixa-preta ou uma evidência observável.\n" &
      "PRONTO QUANDO\nCada requisito tiver evidência. Registre pendências sem afirmar conclusão."
    if before.termosVagos.len > 0:
      draft.add("\nAntes de executar, confirme o significado de: " & before.termosVagos.join(", ") & ".")
    if before.metricasCount > 0:
      draft.add("\nCompare os valores observados com os limites indicados no pedido.")
  let after = analyze(draft)
  var questions: seq[string]
  if issues.len > 0: questions.add("Resolva os conflitos antes de executar.")
  if before.metricasCount == 0: questions.add("Se houver limite mensurável, indique valor e unidade.")
  if before.termosVagos.len > 0: questions.add("Defina critérios para: " & before.termosVagos.join(", "))
  %*{"antes":report(before), "depois":report(after), "refinado":draft,
     "conflitos":issues, "pendencias":questions, "delta":after.nota-before.nota}

when isMainModule:
  const usage = "Uso: avaliar_prompt <arquivo UTF-8> [--refinar] [--json]\n" &
    "0 sucesso | 1 erro de entrada | 2 conflito em --refinar (original preservado)"
  var path = ""
  var asJson = false
  var refining = false
  for i in 1 .. paramCount():
    let arg = paramStr(i)
    if arg in ["-h", "--help"]:
      echo usage
      quit(0)
    elif arg == "--refinar":
      refining = true
    elif arg == "--json":
      asJson = true
    elif path.len == 0:
      path = arg
    else:
      stderr.writeLine(usage)
      quit(1)

  if path.len == 0 or not fileExists(path):
    stderr.writeLine("Erro: informe um arquivo existente. ", usage)
    quit(1)

  var source: string
  try:
    source = stripBom(readFile(path))
  except IOError:
    stderr.writeLine("Erro ao ler o arquivo.")
    quit(1)
  if validateUtf8(source) != -1:
    stderr.writeLine("Erro: arquivo fora de UTF-8.")
    quit(1)
  if refining:
    try:
      let data = refine(source)
      if asJson: echo data
      else:
        echo data["refinado"].getStr
        for item in data["conflitos"]: stderr.writeLine(item.getStr)
        for item in data["pendencias"]: stderr.writeLine(item.getStr)
      quit(if data["conflitos"].len > 0: 2 else: 0)
    except ValueError as e:
      stderr.writeLine(e.msg)
      quit(1)
  let res = analyze(source, path)
  if asJson:
    echo report(res)
  else:
    echo "Arquivo: ", res.arquivo
    echo "Nota: ", res.nota, "/100 (Estrutura=", res.estrutura,
         "/40, Verificabilidade=", res.verificabilidade,
         "/35, Anti-vagueza=", res.antiVagueza, "/25)"
    echo "Metricas numericas: ", res.metricasCount,
         " | Termos vagos: ", (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
    echo "Cache higiene: ", res.cacheAviso
    echo "Defeitos -> Graves: ", res.graves.len, ", Medios: ", res.medios.len, ", Menores: ", res.menores.len
    for g in res.graves: echo "  [GRAVE] ", g
    for m in res.medios: echo "  [MEDIO] ", m
    for mn in res.menores: echo "  [MENOR] ", mn

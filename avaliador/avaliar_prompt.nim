import std/[os, strutils, unicode, json, sets, sequtils]

type
  AvaliacaoResult* = object
    arquivo*: string
    nota*: int
    estrutura*: int
    verificabilidade*: int
    antiVagueza*: int
    metricasCount*: int
    termosVagos*: seq[string]
    graves*: seq[string]
    medios*: seq[string]
    menores*: seq[string]
    cacheHigieneOk*: bool
    cacheAviso*: string
    secoesSemConteudo*: seq[string]
    placeholdersNaoPreenchidos*: int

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
    elif not inBacktick and not inQuote:
      result.add(ch)
    else:
      result.add(' ')

proc countMetrics(lowerText: string): int =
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
          inc result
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
            inc result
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


# --- Anti-gaming: secao so pontua com conteudo, metrica so conta ancorada ---

type Secao = tuple[nome, conteudo: string]

proc palavrasSignificativas(texto: string): seq[string] =
  ## Palavras com 3+ letras (sem pontuacao nas bordas), em minusculas.
  for bruto in strutils.splitWhitespace(unicode.toLower(texto)):
    var w = bruto.strip(chars = {'#', '*', '`', '-', ':', ';', ',', '.', '(', ')',
                                 '[', ']', '"', '\'', '<', '>', '=', '/', '\\'})
    if w.len >= 3 and not w.allCharsInSet(Digits):
      result.add(w)

proc unicasSignificativas(texto: string): int =
  var vistas = initHashSet[string]()
  for w in palavrasSignificativas(texto):
    vistas.incl(w)
  result = vistas.len

proc placeholdersNaoPreenchidos(texto: string): int =
  ## Conta <...> de molde nao preenchido (com espaco, so letras), sem
  ## confundir com comparador (<= 30 ms) nem argumento (<caminho>).
  var i = 0
  while i < texto.len:
    if texto[i] == '<' and i + 1 < texto.len and texto[i + 1] != '=':
      let fim = texto.find('>', i)
      if fim > i:
        let dentro = texto[i + 1 ..< fim]
        if dentro.len >= 3 and ' ' in dentro and
           dentro.allCharsInSet(Letters + {' ', ',', '/', '-'}):
          inc result
        i = fim
    inc i

proc parseSecoes(raw: string): seq[Secao] =
  ## Divide o prompt nas secoes do template pelo inicio da linha.
  ## O texto antes da primeira secao vira a VISAO (ex.: pedidos/01-circuito).
  const cabecalhos = [
    ("visao", @["visão", "visao"]),
    ("prioridades", @["prioridades"]),
    ("restricoes", @["restrições", "restricoes"]),
    ("alvo", @["alvo"]),
    ("escopo", @["escopo", "cena"]),
    ("interfaces", @["interfaces", "controles"]),
    ("verificacao", @["verificação", "verificacao"]),
    ("pronto", @["pronto quando"]),
    ("entregas", @["entregas"]),
    ("ambiente", @["ambiente"]),
    ("fixo", @["fixo"]),
  ]
  var atual = "visao"
  var conteudo = ""
  for linha in raw.splitLines():
    let limpa = unicode.toLower(linha.strip().strip(
      leading = true, trailing = false, chars = {'#', '[', '*', ' '}))
    var achou = ""
    var resto = ""
    for (nome, chaves) in cabecalhos:
      for chave in chaves:
        if limpa.startsWith(chave):
          let depois = if limpa.len > chave.len: limpa[chave.len] else: ' '
          if depois in {' ', ']', ':', '(', '-', 'x'} or
             ord(depois) >= 128 or limpa.len == chave.len:
            achou = nome
            resto = limpa[chave.len .. ^1].strip(
              chars = {' ', ']', ':', '-'})
            break
      if achou.len > 0: break
    if achou.len > 0:
      result.add((atual, conteudo))
      atual = achou
      # Conteudo na mesma linha do cabecalho so conta onde o template o usa
      # (VISAO e PRONTO QUANDO); nos demais e subtitulo/parentese.
      conteudo = if achou in ["visao", "pronto"]: resto else: ""
    else:
      conteudo.add(linha & "\n")
  result.add((atual, conteudo))

proc conteudoSecao(secoes: seq[Secao], nome: string): string =
  for (n, c) in secoes:
    if n == nome:
      result.add(c & "\n")

proc secaoOk(secoes: seq[Secao], nome: string, minUnicas: int): bool =
  ## Secao presente, com conteudo proprio minimo e sem molde nao preenchido.
  let c = conteudoSecao(secoes, nome)
  c.len > 0 and unicasSignificativas(c) >= minUnicas and
    placeholdersNaoPreenchidos(c) == 0

proc metricasAncoradas(secoes: seq[Secao]): int =
  ## Metrica so conta em linha com contexto (>= 3 palavras significativas)
  ## dentro de ALVO/VERIFICACAO/PRONTO ou com comparador/rotulo de orcamento.
  ## Numero solto ("10 ms 20 ms 30 ms") nao pontua.
  const rotulos = ["<=", ">=", "≤", "≥", "máx", "max", "média", "media",
                   "p99", "limite", "orçamento", "orcamento", "até", "ate ",
                   "acima de", "abaixo de", "no máximo", "no maximo", "menos de",
                   "pelo menos", "dentro de", "em até", "em ate"]
  for (nome, conteudo) in secoes:
    for linha in conteudo.splitLines():
      let lower = unicode.toLower(linha)
      let n = countMetrics(lower)
      if n == 0: continue
      if unicasSignificativas(linha) < 3: continue
      if nome in ["alvo", "verificacao", "pronto"] or containsAny(lower, rotulos):
        result += n

proc evaluatePrompt*(path: string): AvaliacaoResult =
  let raw = stripBom(readFile(path))
  let lower = unicode.toLower(raw)
  let lowerNoQuotes = unicode.toLower(stripQuotedAndCode(raw))

  let secoes = parseSecoes(raw)
  let metrics = metricasAncoradas(secoes)
  let placeholders = placeholdersNaoPreenchidos(raw)

  # 1. Estrutura (40 pts) — presenca da secao nao basta: exige conteudo
  # proprio minimo e nenhum placeholder de molde nao preenchido nela.
  var estrutura = 0
  var secoesSemConteudo: seq[string] = @[]

  let hasVisao = secaoOk(secoes, "visao", 10)
  if hasVisao: estrutura += 5
  else: secoesSemConteudo.add("VISAO")

  let hasPrioridades = secaoOk(secoes, "prioridades", 6)
  if hasPrioridades: estrutura += 6
  else: secoesSemConteudo.add("PRIORIDADES")

  let restricoesTxt = unicode.toLower(conteudoSecao(secoes, "restricoes"))
  let hasNegativo = containsAny(restricoesTxt, ["sem ", "nenhum", "nenhuma",
    "zero ", "não ", "nao ", "proibid", "nunca"])
  let hasP0Neg = secaoOk(secoes, "restricoes", 8) and hasNegativo
  if hasP0Neg: estrutura += 8
  else: secoesSemConteudo.add("RESTRICOES (P0)")

  let alvoTxt = conteudoSecao(secoes, "alvo")
  let hasAlvo = secaoOk(secoes, "alvo", 5) and
                metricasAncoradas(@[("alvo", alvoTxt)]) >= 1
  if hasAlvo: estrutura += 6
  else: secoesSemConteudo.add("ALVO (P1)")

  let hasEscopo = secaoOk(secoes, "escopo", 6)
  let hasInterfaces = secaoOk(secoes, "interfaces", 6)
  if hasEscopo and hasInterfaces: estrutura += 5
  if not hasEscopo: secoesSemConteudo.add("ESCOPO/CENA")
  if not hasInterfaces: secoesSemConteudo.add("INTERFACES/CONTROLES")

  let hasVerificacao = secaoOk(secoes, "verificacao", 10)
  let hasPronto = secaoOk(secoes, "pronto", 5)
  if hasVerificacao and hasPronto: estrutura += 6
  if not hasVerificacao: secoesSemConteudo.add("VERIFICACAO")
  if not hasPronto: secoesSemConteudo.add("PRONTO QUANDO")

  let fixoTxt = unicode.toLower(conteudoSecao(secoes, "fixo"))
  let hasFixoVar = secaoOk(secoes, "fixo", 5) and
                   containsAny(fixoTxt, ["variável", "variavel"])
  if hasFixoVar: estrutura += 4
  else: secoesSemConteudo.add("FIXO x VARIAVEL")

  # 2. Verificabilidade (35 pts) — metricas ancoradas e criterios dentro
  # das secoes certas, nao palavras soltas em qualquer lugar do texto.
  var verif = 0
  if metrics >= 5:
    verif += 15
  elif metrics >= 3:
    verif += 10
  elif metrics >= 1:
    verif += 5

  let prontoVerifTxt = unicode.toLower(
    conteudoSecao(secoes, "pronto") & conteudoSecao(secoes, "verificacao"))
  let hasCriterioParada = (hasPronto or hasVerificacao) and
    containsAny(prontoVerifTxt, ["grave", "crític", "critic", "menor",
                                 "rodadas", "passarem"])
  if hasCriterioParada: verif += 10

  let verificacaoTxt = unicode.toLower(conteudoSecao(secoes, "verificacao"))
  let hasCaixaPreta = hasVerificacao and containsAny(verificacaoTxt, [
    "caixa-preta", "teste automatizado", "testes automatizados", "unittest",
    "exit code", "código de saída", "codigo de saida", "--input",
    "volta roteirizada", "teste unitário", "teste unitario"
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

  # Anti-gaming: molde nao preenchido e texto repetitivo nao pontuam.
  let palavras = palavrasSignificativas(raw)
  let repetitivo = palavras.len >= 30 and
    float(unicasSignificativas(raw)) / float(palavras.len) < 0.35
  if repetitivo:
    antiVag = max(0, antiVag - 10)

  var total = estrutura + verif + antiVag
  if placeholders >= 3:
    total -= 15
  elif placeholders >= 1:
    total -= 5
  if raw.len > 12288:
    total -= 5
  if total > 100: total = 100
  if total < 0: total = 0

  # Classificacao de defeitos
  var graves: seq[string] = @[]
  var medios: seq[string] = @[]
  var menores: seq[string] = @[]

  if raw.len > 12288:
    medios.add("Prompt excede 12 KB (risco de inchaço e perda de foco)")

  if not hasP0Neg:
    graves.add("Faltou RESTRIÇÕES (P0) com conteudo e cláusula negativa")
  if not (hasVerificacao and hasPronto):
    graves.add("Faltou VERIFICAÇÃO ou PRONTO QUANDO com conteudo proprio")
  if metrics == 0:
    graves.add("Zero métricas ancoradas (numero com contexto em ALVO/VERIFICACAO/PRONTO ou com comparador)")

  if placeholders >= 3:
    graves.add("Molde nao preenchido: " & $placeholders &
               " placeholders <...> aguardando conteudo")
  elif placeholders >= 1:
    medios.add("Placeholder <...> nao preenchido (" & $placeholders & ")")
  if repetitivo:
    medios.add("Texto repetitivo: poucas palavras unicas para o tamanho (enchimento)")
  if secoesSemConteudo.len >= 4:
    medios.add("Secoes sem conteudo proprio: " & secoesSemConteudo.join(", "))

  if not hasPrioridades:
    medios.add("Faltou seção PRIORIDADES (ou sem conteudo proprio)")
  if not hasFixoVar:
    medios.add("Faltou seção FIXO × VARIÁVEL (ou sem conteudo proprio)")
  if foundVague.len > 0 and metrics < 2:
    medios.add("Termos vagos sem métricas numéricas de apoio")

  if not secaoOk(secoes, "ambiente", 4):
    menores.add("Faltou seção AMBIENTE com conteudo")
  if metrics > 0 and metrics < 3:
    menores.add("Menos de 3 métricas ancoradas")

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
    cacheAviso: cacheMsg,
    secoesSemConteudo: secoesSemConteudo,
    placeholdersNaoPreenchidos: placeholders
  )

when isMainModule:
  var path = ""
  var asJson = false
  for i in 1 .. paramCount():
    let arg = paramStr(i)
    if arg == "--json":
      asJson = true
    elif path.len == 0:
      path = arg
    else:
      stderr.writeLine("Uso: avaliar_prompt <arquivo> [--json]")
      quit(1)

  if path.len == 0 or not fileExists(path):
    stderr.writeLine("Erro: informe um arquivo existente. Uso: avaliar_prompt <arquivo> [--json]")
    quit(1)

  let res = evaluatePrompt(path)
  if asJson:
    let j = %*{
      "arquivo": res.arquivo,
      "nota": res.nota,
      "estrutura": res.estrutura,
      "verificabilidade": res.verificabilidade,
      "anti_vagueza": res.antiVagueza,
      "metricas_count": res.metricasCount,
      "termos_vagos": res.termosVagos,
      "graves": res.graves,
      "medios": res.medios,
      "menores": res.menores,
      "cache_higiene_ok": res.cacheHigieneOk,
      "cache_aviso": res.cacheAviso,
      "secoes_sem_conteudo": res.secoesSemConteudo,
      "placeholders_nao_preenchidos": res.placeholdersNaoPreenchidos
    }
    echo $j
  else:
    echo "Arquivo: ", res.arquivo
    echo "Nota: ", res.nota, "/100 (Estrutura=", res.estrutura,
         "/40, Verificabilidade=", res.verificabilidade,
         "/35, Anti-vagueza=", res.antiVagueza, "/25)"
    echo "Metricas ancoradas: ", res.metricasCount,
         " | Termos vagos: ", (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
    echo "Cache higiene: ", res.cacheAviso
    echo "Defeitos -> Graves: ", res.graves.len, ", Medios: ", res.medios.len, ", Menores: ", res.menores.len
    for g in res.graves: echo "  [GRAVE] ", g
    for m in res.medios: echo "  [MEDIO] ", m
    for mn in res.menores: echo "  [MENOR] ", mn

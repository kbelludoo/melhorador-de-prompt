import std/[strutils, unicode, json, sets, sequtils, tables, algorithm]
when isMainModule: import std/os, ambiente

type
  AvaliacaoResult* = object
    arquivo*: string
    nota*: int
    estrutura*: int
    verificabilidade*: int
    antiVagueza*: int
    metricasCount*: int
    ancoradas*: int
    termosVagos*: seq[string]
    graves*: seq[string]
    medios*: seq[string]
    menores*: seq[string]
    cacheHigieneOk*: bool
    cacheAviso*: string
    secoesSemConteudo*: seq[string]
    # Secoes que de fato contem placeholder <...> (ciclo 58): o
    # resumo "Falta preencher: N placeholders nas secoes: ..."
    # usava secoesSemConteudo, que e outra lista (secao reprovada
    # no conteudo minimo) -- citava VISAO preenchida e omitia
    # ENTREGAS/AMBIENTE/ORCAMENTO, onde o placeholder estava.
    secoesComPlaceholder*: seq[string]
    placeholdersNaoPreenchidos*: int
    placeholdersLista*: seq[string]
    # Penalidades fora dos 3 componentes (ciclo 20 rodada 2): a nota
    # fecha a conta nota = estrutura + verificabilidade + antiVagueza
    # - penalidadePlaceholders - penalidadeConflitos
    # - penalidadeTamanho + ajusteLimite (clamp 0..100).
    penalidadePlaceholders*: int
    penalidadeConflitos*: int
    penalidadeTamanho*: int
    ajusteLimite*: int
    sinaisQualidade*: seq[string]
    metricasReconhecidas*: seq[string]
    # Pior item e criterio central (ciclo 52): a nota nao e so a
    # media dos componentes -- registra o pior item (secao +
    # detalhe) e se o criterio central esta medido: ALVO (P1) com
    # metrica ancorada E VERIFICACAO com como medir (comando ou
    # criterio executavel). Sem isso, o pedido nao esta pronto
    # mesmo com nota alta e 0 graves (gate do check reprova).
    piorItemNome*: string
    piorItemDetalhe*: string
    criterioCentralMedido*: bool
    criterioCentralFalta*: seq[string]
    # Rigor declarado (ciclo 53): "padrao" sem marcador (molde
    # completo, como sempre), "leve" com marcador RIGOR: leve nas
    # primeiras linhas (avaliado so pelas 5 partes do molde
    # curto) ou "autonomo" (molde completo + ORCAMENTO cobrado).
    rigor*: string


# Fonte unica dos termos vagos: avaliador, dicas do prompt e check --explain
# usam exatamente esta lista (ciclo 4). Nao duplicar em outro arquivo.
const TermosVagosLista* = [
  "rápido", "rapido", "rápida", "rapida", "bonito", "bonita", "simples",
  "leve", "moderno", "moderna", "liso", "eficiente", "otimizado", "otimizada",
  "robusto", "robusta", "escalável", "escalavel", "escaláveis", "escalaveis",
  "flexível", "flexivel", "flexíveis", "flexiveis",
  "performático", "performatico", "performática", "performatica",
  "responsivo", "responsiva", "genérico", "generico", "genérica", "generica",
  "intuitivo", "intuitiva", "elegante", "inteligente",
  "sofisticado", "sofisticada", "avançado", "avancado", "avançada", "avancada",
  "poderoso", "poderosa", "eficaz", "bacana", "bonitinho",
  "apropriado", "apropriada", "apropriadamente",
  # antes so as dicas do prompt detectavam; agora o avaliador tambem pontua
  "seguro", "segura", "seguros", "seguras", "barato", "barata", "baratos",
  "baratas", "fácil", "facil", "fáceis", "faceis", "confiável", "confiavel",
  "confiáveis", "confiaveis", "rápidos", "rapidos", "rápidas", "rapidas",
  "otimizados", "otimizadas"
]
const TermosVagosFrases* = [
  "melhor possível", "melhor possivel", "se possível", "se possivel",
  "quando possível", "quando possivel", "máximo possível", "maximo possível",
  "user-friendly", "user friendly", "da melhor forma", "da melhor maneira"
]

proc minusculas*(s: string): string =
  ## Mesmo resultado de unicode.toLower, sem pagar busca binaria por
  ## caractere: ASCII direto, U+00C0..U+00DE (acentos do pt-BR, exceto
  ## U+00D7) por aritmetica, resto delega rune a rune p/ unicode e
  ## UTF-8 invalido cai no unicode.toLower inteiro. Equivalencia
  ## provada em testar_avaliador (BMP inteiro + invalidos). Perfil
  ## ciclo 18: unicode.toLower era 56% do evaluateText (181 chamadas,
  ## ~27 mil runes p/ pedido de 2,9 KB).
  var temNaoAscii = false
  for c in s:
    if ord(c) >= 128:
      temNaoAscii = true
      break
  if not temNaoAscii:
    return s.toLowerAscii()
  if validateUtf8(s) != -1:
    return unicode.toLower(s)
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    let b = ord(s[i])
    if b < 128:
      result.add(if b >= 65 and b <= 90: chr(b + 32) else: s[i])
      inc i
    elif b == 0xC3 and i + 1 < s.len and ord(s[i + 1]) >= 0x80 and
         ord(s[i + 1]) <= 0x9E and ord(s[i + 1]) != 0x97:
      result.add(s[i])
      result.add(chr(ord(s[i + 1]) + 0x20))
      i += 2
    else:
      let r = runeAt(s, i)
      result.add(unicode.toLower(r))
      i += runeLenAt(s, i)

proc semAcento*(s: string): string =
  result = s.toLowerAscii()
  for (a, b) in [("á","a"),("à","a"),("â","a"),("ã","a"),("é","e"),("ê","e"),
                 ("í","i"),("ó","o"),("ô","o"),("õ","o"),("ú","u"),("ç","c")]:
    result = result.replace(a, b)

proc sugestaoMetrica*(termo: string): string =
  ## Termo vago -> metrica concreta sugerida para o ALVO (P1).
  case semAcento(termo)
  of "rapido", "rapida", "rapidos", "rapidas", "performatico", "performatica", "responsivo",
     "responsiva", "liso", "otimizado", "otimizada", "otimizados", "otimizadas":
    "tempo de resposta em ms/s com media, P99 e maximo (ex.: P99 <= 200 ms)"
  of "robusto", "robusta", "confiavel", "confiaveis", "eficaz":
    "defeitos graves <= 0 e taxa de erro em N casos (ex.: 0 falhas em 100 casos)"
  of "simples", "facil", "faceis", "intuitivo", "intuitiva", "user-friendly",
     "user friendly":
    "numero de passos/cliques ate concluir a tarefa (ex.: <= 3 cliques)"
  of "seguro", "segura", "seguros", "seguras":
    "casos de ataque/abuso testados e bloqueados (ex.: 10 de 10 casos)"
  of "barato", "barata", "baratos", "baratas":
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
  const units = ["rodadas", "linhas", "bytes", "ms", "kb", "mb", "gb", "hz", "%", "s",
                   "tokens", "arquivos", "testes", "casos", "chamadas", "itens",
                   "requisicoes", "minutos", "horas", "defeitos", "pontos", "usuarios"]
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
      # Fracao "3 de 3" (todos compilam) conta como metrica.
      block fracao:
        var k = uStart
        if lowerText[k ..< min(n, k + 3)] == "de ":
          var m = k + 3
          let iniM = m
          while m < n and isAsciiDigit(lowerText[m]): inc m
          if m > iniM:
            let key = lowerText[i..<j] & "de" & lowerText[iniM..<m]
            if not seen.containsOrIncl(key): inc result
            i = m
            continue
      i = j
    elif (lowerText[i] == '<' or lowerText[i] == '>'):
      # Comparador com numero sem unidade ("<= 0", ">= 3") conta:
      # e a metrica tipica de correcao (zero restantes).
      var j = i + 1
      if j < n and lowerText[j] == '=': inc j
      while j < n and lowerText[j] == ' ': inc j
      let ini = j
      while j < n and isAsciiDigit(lowerText[j]): inc j
      if j + 1 < n and lowerText[j] in {'.', ','} and isAsciiDigit(lowerText[j + 1]):
        inc j
        while j < n and isAsciiDigit(lowerText[j]): inc j
      # Com unidade depois (">= 99,9%") a metrica ja conta pela unidade.
      var u = j
      while u < n and lowerText[u] == ' ': inc u
      # So unidade conhecida suprime; palavra comum ("<= 0 em clone") nao.
      var temUnidade = u < n and lowerText[u] == '%'
      if not temUnidade and u < n:
        for unidade in units:
          if unidade != "%" and u + unidade.len <= n and
             lowerText[u ..< u + unidade.len] == unidade and
             (u + unidade.len == n or
              isWordBoundaryChar(lowerText[u + unidade.len])):
            temUnidade = true
            break
      if j > ini and not temUnidade:
        let key = lowerText[i] & "=" & lowerText[ini..<j]
        if not seen.containsOrIncl(key): inc result
        i = j
      else:
        inc i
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
  # Reconhece os prefixos ignorados sem caixa, mas devolve a linha
  # original: a lista de placeholders sai com a grafia do molde
  # (<SO, hardware/runtime>, <N>), nao em minusculas.
  for line in text.splitLines:
    let lower = minusculas(line)
    let clean = strutils.strip(lower, chars = {' ', '\t', '-', '*', '#'})
    if clean.startsWith("exemplo") or clean.startsWith("ignorar:") or
        clean.startsWith("descartado:") or clean.startsWith(">") or
        clean.startsWith("sugestao (nao e requisito)") or
        clean.startsWith("referencia a confirmar (nao e requisito)"): continue
    let cut = lower.find("exemplo descartado:")
    result.add(if cut < 0 or cut > line.len: line else: line[0..<cut])
    result.add '\n'

proc conflicts(text: string): seq[string] =
  # Uma diretiva por linha. Intervalos fechados com a mesma grandeza e unidade.
  var rules = initTable[string, bool]()
  var bounds = initTable[string, tuple[lo, hi: float]]()
  for part in text.replace(';', '\n').splitLines:
    let line = strutils.strip(part, chars = {' ', '\t', '-', '*', '.'})
      .replace(" deve ser de no máximo ", " <= ")
      .replace(" deve ser de no mínimo ", " >= ")
      .replace(" deve ser no máximo ", " <= ")
      .replace(" deve ser no mínimo ", " >= ")
      .replace(" deve ser menor ou igual a ", " <= ")
      .replace(" deve ser maior ou igual a ", " >= ")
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
      if name.len == 0 or i == 0 or unit notin ["ms","s","kb","mb","gb","%","hz","bytes","linhas","rodadas","tokens","arquivos","testes","casos","chamadas","itens","requisicoes","minutos","horas","defeitos","pontos","usuarios"]: continue
      try:
        let value = parseFloat(rhs[0..<i])
        let key = name & " (" & unit & ")"
        var b = bounds.getOrDefault(key, (-Inf, Inf))
        if op == "<=": b.hi = min(b.hi, value)
        else: b.lo = max(b.lo, value)
        bounds[key] = b
        if b.lo > b.hi: result.add("Limites incompatíveis: " & key)
      except ValueError: discard

# --- Anti-gaming: secao so pontua com conteudo, metrica so conta ancorada ---

type Secao = tuple[nome, conteudo: string]

proc palavrasSignificativas(texto: string): seq[string] =
  ## Palavras com 3+ letras (sem pontuacao nas bordas), em minusculas.
  for bruto in strutils.splitWhitespace(minusculas(texto)):
    var w = bruto.strip(chars = {'#', '*', '`', '-', ':', ';', ',', '.', '(', ')',
                                 '[', ']', '"', '\'', '<', '>', '=', '/', '\\'})
    if w.len >= 3 and not w.allCharsInSet(Digits):
      result.add(w)

proc unicasSignificativas(texto: string): int =
  var vistas = initHashSet[string]()
  for w in palavrasSignificativas(texto):
    vistas.incl(w)
  result = vistas.len

proc listarPlaceholders*(texto: string): seq[string] =
  ## FONTE UNICA dos placeholders <...> de molde nao preenchido:
  ## avaliador (contagem, penalidade, secao sem conteudo), resumo do
  ## melhorar (quantidade e lista) e check usam esta funcao -- antes
  ## o melhorar listava 13 e o avaliador contava 9 no mesmo molde
  ## (ciclo 20 rodada 2). Regra: <...> na mesma linha, comecando por
  ## letra, so letras/digitos/acento e " , ; / - . ( ) :", e com
  ## espaco (<requisito mais importante>, <o que nunca pode quebrar;
  ## sem excecao...>), token curto em maiusculas (<N>) ou UMA palavra
  ## minuscula (<valor>, <arquivo> solto: pendencia de molde, ciclo
  ## 23). Nao contam: comparador (<= 30 ms), <...> literal, tag HTML
  ## comum (<br>, <p>, <div>, <h1>... lista abaixo, caixa ignorada,
  ## com ou sem "/" final) e <...> entre crases (`<arquivo>` e
  ## exemplo de uso, nao pendencia -- a propria funcao pula crases,
  ## alem de quem chama ja tirar aspas/codigo e linhas de referencia).
  const tagsHtml = ["a", "abbr", "article", "aside", "audio", "b",
    "blockquote", "body", "br", "button", "canvas", "code", "div",
    "em", "figcaption", "figure", "footer", "form", "h1", "h2", "h3",
    "h4", "h5", "h6", "head", "header", "hr", "html", "i", "img",
    "input", "label", "li", "link", "main", "meta", "nav", "ol",
    "option", "p", "path", "pre", "script", "section", "select",
    "small", "source", "span", "strong", "style", "svg", "table",
    "tbody", "td", "textarea", "th", "thead", "title", "tr", "ul",
    "video"]
  var i = 0
  var emCrases = false
  while i < texto.len:
    if texto[i] == '`':
      emCrases = not emCrases
    elif not emCrases and texto[i] == '<' and i + 1 < texto.len and
         texto[i + 1] != '=':
      let fim = texto.find('>', i)
      let quebra = texto.find('\n', i)
      if fim > i and (quebra < 0 or fim < quebra):
        let dentro = texto[i + 1 ..< fim].strip()
        var valido = dentro.len >= 1 and dentro != "..." and
          (dentro[0] in Letters or ord(dentro[0]) >= 128)
        var temLetra = false
        if valido:
          for c in dentro:
            if c in Letters or ord(c) >= 128:
              temLetra = true
            elif c notin Digits and
                 c notin {' ', ',', ';', '/', '-', '.', '(', ')', ':',
                          '_'}:
              valido = false
              break
        # Uma palavra so (minuscula ou nao): letras/digitos/-/_/acento,
        # sem espaco -- <valor> conta; tag HTML nao.
        var palavraUnica = valido and ' ' notin dentro
        if palavraUnica:
          for c in dentro:
            if c notin Letters and c notin Digits and
               c notin {'-', '_'} and ord(c) < 128:
              palavraUnica = false
              break
        let tagHtml = dentro.strip(leading = false, trailing = true,
                                   chars = {'/'}).toLowerAscii() in tagsHtml
        if valido and temLetra and not tagHtml and
           (' ' in dentro or dentro.len == 1 or palavraUnica or
            dentro.allCharsInSet({'A'..'Z', '0'..'9'})):
          result.add(texto[i .. fim])
        i = fim
    inc i

proc placeholdersNaoPreenchidos(texto: string): int =
  listarPlaceholders(texto).len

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
    let limpa = minusculas(linha.strip().strip(
      leading = true, trailing = false, chars = {'#', '[', '*', ' '}))
    var achou = ""
    var resto = ""
    # CORTE/ORCAMENTO (ciclo 53) so sao secao como cabecalho em
    # maiusculas no inicio da linha: o bullet "- Orcamento:
    # media <= X ms" do ALVO (P1) continua sendo conteudo do
    # ALVO, nao uma secao nova roubando a metrica dele.
    let crua = linha.strip()
    for (nome, cab) in [("orcamento", "ORCAMENTO"),
                        ("orcamento", "ORÇAMENTO"),
                        ("corte", "CORTE")]:
      if crua.startsWith(cab) and
         (crua.len == cab.len or
          crua[cab.len] in {' ', '(', '-', ':', '/'}):
        achou = nome
        resto = limpa[minusculas(cab).len .. ^1].strip(
          chars = {' ', ']', ':', '-', '/'})
        # "CORTE / NAO-OBJETIVOS" e so cabecalho; conteudo na
        # mesma linha ("CORTE: nao mexer em...") conta.
        for rotulo in ["nao-objetivos", "não-objetivos",
                       "nao objetivos", "não objetivos"]:
          if resto.startsWith(rotulo):
            resto = resto[rotulo.len .. ^1].strip(
              chars = {' ', ':', '-'})
        if unicasSignificativas(resto) < 2: resto = ""
        break
    for (nome, chaves) in cabecalhos:
      if achou.len > 0: break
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
      # Resto da linha do cabecalho: subtitulo/parentese curto nao conta,
      # mas conteudo de verdade na mesma linha (ex.: "Fixo: protocolo...")
      # conta, senao a secao some quando escrita assim.
      conteudo = if achou in ["visao", "pronto", "corte",
                              "orcamento"] or
                    unicasSignificativas(resto) >= 3: resto else: ""
    else:
      conteudo.add(linha & "\n")
  result.add((atual, conteudo))

proc conteudoSecao(secoes: seq[Secao], nome: string): string =
  for (n, c) in secoes:
    if n == nome:
      result.add(c & "\n")

proc secoesComPlaceholderDe(secoes: seq[Secao]): seq[string] =
  ## Nome de exibicao das secoes com placeholder de molde, na
  ## ordem em que aparecem, sem repetir. Mesma fonte unica de
  ## contagem (listarPlaceholders via placeholdersNaoPreenchidos)
  ## e mesmas secoes ja parseadas p/ a nota: nao muda nota nem
  ## secoesSemConteudo, so diz onde o <...> esta de verdade
  ## (inclui ENTREGAS/AMBIENTE/ORCAMENTO/CORTE, que nao entram
  ## na lista de secoes sem conteudo do molde padrao).
  const nomes = [("visao", "VISAO"), ("prioridades", "PRIORIDADES"),
    ("restricoes", "RESTRICOES (P0)"), ("alvo", "ALVO (P1)"),
    ("escopo", "ESCOPO/CENA"),
    ("interfaces", "INTERFACES/CONTROLES"),
    ("verificacao", "VERIFICACAO"), ("pronto", "PRONTO QUANDO"),
    ("entregas", "ENTREGAS"), ("ambiente", "AMBIENTE"),
    ("orcamento", "ORCAMENTO"), ("corte", "CORTE/NAO-OBJETIVOS"),
    ("fixo", "FIXO x VARIAVEL")]
  for (nome, conteudo) in secoes:
    if placeholdersNaoPreenchidos(conteudo) == 0: continue
    var exibicao = nome.toUpperAscii()
    for (chave, rotulo) in nomes:
      if chave == nome: exibicao = rotulo
    if exibicao notin result: result.add(exibicao)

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
                   "no mínimo", "no minimo", "menor ou igual a", "maior ou igual a",
                   "pelo menos", "dentro de", "em até", "em ate"]
  var seen = initHashSet[string]()
  for (nome, conteudo) in secoes:
    for linha in conteudo.splitLines():
      let lower = minusculas(linha)
      if unicasSignificativas(linha) < 3 and not (containsAny(lower, ["<=", ">="]) and unicasSignificativas(linha) >= 1): continue
      if nome in ["alvo", "verificacao", "pronto"] or containsAny(lower, rotulos):
        result += countMetrics(lower, seen)

proc secaoDoDefeito(defeito: string): string =
  ## Secao/componente dono de um defeito, p/ a linha "pior item":
  ## a media nao pode esconder onde esta o pior problema.
  let d = minusculas(defeito)
  if "secoes sem conteudo" in d or "seções sem conteudo" in d:
    "ESTRUTURA"
  elif "orcamento" in d or "orçamento" in d: "ORCAMENTO"
  elif "corte" in d: "CORTE/NAO-OBJETIVOS"
  elif "rigor" in d: "RIGOR"
  elif "restri" in d: "RESTRICOES (P0)"
  elif "verifica" in d or "pronto" in d: "VERIFICACAO/PRONTO QUANDO"
  elif "termos vagos" in d or "repetitivo" in d: "ANTI-VAGUEZA"
  elif "metrica" in d or "métrica" in d: "ALVO (P1)"
  elif "placeholder" in d or "molde" in d: "MOLDE"
  elif "prioridades" in d: "PRIORIDADES"
  elif "fixo" in d: "FIXO x VARIAVEL"
  elif "ambiente" in d: "AMBIENTE"
  elif "12 kb" in d: "TAMANHO"
  elif "cache" in d or "prefix" in d: "CACHE"
  elif "incompat" in d or "obrigat" in d or "proibido" in d: "CONFLITOS"
  else: "GERAL"

proc extrairRigor(texto: string):
    tuple[rigor, semMarcador: string, conflito: bool] =
  ## Marcador "RIGOR: leve|padrao|autonomo" numa das 3 primeiras
  ## linhas nao vazias (o molde gerado poe na 1a). Sem marcador,
  ## rigor e padrao e nada muda. A linha do marcador sai do
  ## texto avaliado: "leve" e termo vago da lista e o marcador
  ## nao pode penalizar nem inflar a VISAO. Marcador enterrado
  ## no meio/fim nao vale (declaracao e no topo, nao truque p/
  ## escapar das secoes); dois marcadores diferentes = conflito.
  result.rigor = "padrao"
  var declarado = ""
  var naoVazias = 0
  for linha in texto.splitLines():
    let limpa = semAcento(minusculas(linha.strip().strip(
      leading = true, trailing = false, chars = {'#', '*', ' '})))
    var valor = ""
    if limpa.startsWith("rigor:"):
      let resto = limpa[6 .. ^1].strip()
      for c in resto:
        if c in Letters: valor.add(c) else: break
    if valor in ["leve", "padrao", "autonomo"] and naoVazias < 3:
      if declarado.len > 0 and declarado != valor:
        result.conflito = true
      declarado = valor
      result.rigor = valor
      # linha do marcador nao entra na avaliacao
    else:
      result.semMarcador.add(linha & "\n")
    if linha.strip().len > 0: inc naoVazias

proc faltasOrcamento(secoes: seq[Secao]): seq[string] =
  ## O que falta p/ o ORCAMENTO do rigor autonomo estar
  ## completo (ciclo 53): teto de rodadas com numero, teto de
  ## custo/tempo com numero, regra de parada (teto ou 2 rodadas
  ## sem melhorar o pior item, reportando nao-pronto),
  ## prioridade em conflito e corte/nao-objetivos -- tudo na
  ## secao, sem placeholder. Quem se declara autonomo sem isso
  ## nao declarou orcamento nenhum.
  let txt = semAcento(minusculas(conteudoSecao(secoes, "orcamento")))
  proc linhaCom(palavras: openArray[string], digito = false): bool =
    for linha in txt.splitLines():
      var ok = true
      for p in palavras:
        if p notin linha: ok = false
      if ok and digito:
        ok = false
        for c in linha:
          if c in Digits: ok = true
      if ok: return true
  if not secaoOk(secoes, "orcamento", 10):
    result.add("secao ORCAMENTO com conteudo proprio e sem placeholder")
  if not linhaCom(["teto", "rodada"], digito = true):
    result.add("teto de rodadas com numero")
  if not ("custo" in txt and "tempo" in txt and
          (linhaCom(["custo"], digito = true) or
           linhaCom(["tempo"], digito = true))):
    result.add("teto de custo/tempo com numero")
  if not (("parar" in txt or "parada" in txt) and
          "pior item" in txt and
          ("2 rodadas" in txt or "duas rodadas" in txt) and
          ("nao-pronto" in txt or "nao pronto" in txt)):
    result.add("regra de parada (teto ou 2 rodadas sem melhorar " &
               "o pior item, reportando nao-pronto)")
  if not ("prioridade" in txt and "conflito" in txt):
    result.add("prioridade em conflito")
  if not ("corte" in txt and ("nao-objetivos" in txt or
                              "nao objetivos" in txt)):
    result.add("corte/nao-objetivos")

proc analyze(raw: string, path = ""): AvaliacaoResult =
  let lower = minusculas(raw)
  # Referencias fora ANTES das aspas: aspa impar no trecho da fonte
  # ("Segunda Guerra... sem fechar) engolia o resto do molde e a
  # nota caia 19 -> 10 com placeholders sumindo (ciclo 45).
  # Marcador RIGOR (ciclo 53) sai antes de tudo: nao penaliza
  # ("leve" e termo vago), nao infla a VISAO e decide por quais
  # secoes o pedido e avaliado. Sem marcador, texto identico.
  let (rigor, relevanteOriginal, rigorConflito) =
    extrairRigor(stripQuotedAndCode(relevant(raw)))
  let leve = rigor == "leve"
  let lowerNoQuotes = minusculas(relevanteOriginal)

  let active = relevant(lowerNoQuotes)
  # Secoes e placeholders da grafia original (mesmo pre-processa-
  # mento: sem aspas/codigo e sem linhas de referencia), p/ <N>
  # contar igual na secao e no total; quem le secao baixa a caixa
  # onde precisa (restricoes/alvo/fixo/verificacao).
  let secoes = parseSecoes(relevanteOriginal)
  let placeholdersLista = listarPlaceholders(relevanteOriginal)
  let placeholders = placeholdersLista.len
  var seen = initHashSet[string]()
  let distinctMetrics = countMetrics(active, seen)
  let metrics = metricasAncoradas(secoes)
  let problems = conflicts(active)

  # 1. Estrutura (40 pts) — presenca da secao nao basta: exige conteudo
  # proprio minimo e nenhum placeholder de molde nao preenchido nela.
  # Rigor leve (ciclo 53): os mesmos 40 pts redistribuidos nas 5
  # partes do molde curto (VISAO 8, ALVO 10, VERIFICACAO 8,
  # PRONTO 6, CORTE 8) e limiares do tamanho dele; secao do
  # molde completo ausente nao entra na lista nem pune. Sem
  # marcador, pontos e limiares sao os de sempre, byte a byte.
  var estrutura = 0
  var secoesSemConteudo: seq[string] = @[]

  # Ciclo 77 (uso real): pedido curto de 2-3 palavras
  # ("fotografo casamento ensaio", "bolo cenoura") e a
  # VISAO inteira do leve; exigir 4 palavras unicas
  # gerava grave falso "leve sem VISAO" no molde que a
  # propria CLI acabou de gerar e derrubava a nota de
  # 39 p/ 31 so pelo tamanho do pedido. Leve aceita 2;
  # 1 palavra ou vazio continua sem conteudo.
  let hasVisao = secaoOk(secoes, "visao", if leve: 2 else: 10)
  if hasVisao: estrutura += (if leve: 8 else: 5)
  else: secoesSemConteudo.add("VISAO")

  let hasPrioridades = secaoOk(secoes, "prioridades", 6)
  if not leve:
    if hasPrioridades: estrutura += 6
    else: secoesSemConteudo.add("PRIORIDADES")

  let restricoesTxt = minusculas(conteudoSecao(secoes, "restricoes"))
  let hasNegativo = containsAny(restricoesTxt, ["sem ", "nenhum", "nenhuma",
    "zero ", "não ", "nao ", "proibid", "nunca"])
  let hasP0Neg = secaoOk(secoes, "restricoes", 8) and hasNegativo
  if not leve:
    if hasP0Neg: estrutura += 8
    else: secoesSemConteudo.add("RESTRICOES (P0)")

  let alvoTxt = conteudoSecao(secoes, "alvo")
  let ancoradasAlvo = metricasAncoradas(@[("alvo", alvoTxt)])
  let hasAlvo = secaoOk(secoes, "alvo", 5) and ancoradasAlvo >= 1
  if hasAlvo: estrutura += (if leve: 10 else: 6)
  else: secoesSemConteudo.add("ALVO (P1)")

  let hasEscopo = secaoOk(secoes, "escopo", 6)
  let hasInterfaces = secaoOk(secoes, "interfaces", 6)
  if not leve:
    if hasEscopo and hasInterfaces: estrutura += 5
    if not hasEscopo: secoesSemConteudo.add("ESCOPO/CENA")
    if not hasInterfaces: secoesSemConteudo.add("INTERFACES/CONTROLES")

  let hasVerificacao = secaoOk(secoes, "verificacao",
                               if leve: 6 else: 10)
  let hasPronto = secaoOk(secoes, "pronto", 5)
  if leve:
    if hasVerificacao: estrutura += 8
    if hasPronto: estrutura += 6
  elif hasVerificacao and hasPronto: estrutura += 6
  if not hasVerificacao: secoesSemConteudo.add("VERIFICACAO")
  if not hasPronto: secoesSemConteudo.add("PRONTO QUANDO")

  let hasCorte = secaoOk(secoes, "corte", 4)
  if leve:
    if hasCorte: estrutura += 8
    else: secoesSemConteudo.add("CORTE/NAO-OBJETIVOS")

  let fixoTxt = minusculas(conteudoSecao(secoes, "fixo"))
  let hasFixoVar = secaoOk(secoes, "fixo", 5) and
                   containsAny(fixoTxt, ["variável", "variavel"])
  if not leve:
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

  let prontoVerifTxt = minusculas(
    conteudoSecao(secoes, "pronto") & conteudoSecao(secoes, "verificacao"))
  let hasCriterioParada = (hasPronto or hasVerificacao) and
    containsAny(prontoVerifTxt, ["grave", "crític", "critic", "menor",
                                 "rodadas", "passarem"])
  if hasCriterioParada: verif += 10

  let verificacaoTxt = minusculas(conteudoSecao(secoes, "verificacao"))
  let hasCaixaPreta = hasVerificacao and containsAny(verificacaoTxt, [
    "caixa-preta", "teste automatizado", "testes automatizados", "unittest",
    "exit code", "código de saída", "codigo de saida", "--input",
    "volta roteirizada", "teste unitário", "teste unitario"
  ])
  if hasCaixaPreta: verif += 10

  # Criterio central medido (ciclo 52): ALVO (P1) com metrica
  # ancorada E VERIFICACAO com como medir -- comando ou criterio
  # executavel (teste automatizado/caixa-preta, comando, suite,
  # exit code, medir/cronometrar, conferir com...). Numero solto
  # na VERIFICACAO nao diz como medir; metrica em outra secao nao
  # substitui a do ALVO. Faltando qualquer lado, nao esta pronto:
  # o gate do check reprova mesmo com nota >= min e 0 graves
  # (antes: nota 94 sem metrica no ALVO saia exit 0).
  const sinaisComoMedir = ["caixa-preta", "caixa preta",
    "teste automatizado", "testes automatizados", "teste unitário",
    "teste unitario", "unittest", "exit code", "código de saída",
    "codigo de saida", "comando", "rode ", "rodar", "executar",
    "executa", "script", "suite", "suíte", "nimble test",
    "passa se", "falha se", "medir com", "medição", "medicao",
    "cronometr", "conferir com", "verificar com",
    "critério executável", "criterio executavel", "--input"]
  let verificacaoMede = hasVerificacao and
    containsAny(verificacaoTxt, sinaisComoMedir)
  var criterioCentralFalta: seq[string] = @[]
  if ancoradasAlvo == 0:
    criterioCentralFalta.add("ALVO (P1) sem metrica ancorada " &
      "(numero com unidade ou comparador, com contexto na secao)")
  elif not secaoOk(secoes, "alvo", 5):
    criterioCentralFalta.add("ALVO (P1) com metrica mas sem " &
      "conteudo proprio ou com placeholder nao preenchido")
  if not hasVerificacao:
    criterioCentralFalta.add("VERIFICACAO sem conteudo proprio " &
      "ou com placeholder nao preenchido (sem como medir)")
  elif not verificacaoMede:
    criterioCentralFalta.add("VERIFICACAO sem como medir " &
      "(comando ou criterio executavel: teste automatizado, " &
      "comando, exit code, suite)")
  let criterioCentralMedido = criterioCentralFalta.len == 0

  # 3. Anti-vagueza (25 pts): lista unica no topo do arquivo.
  # Escaneia `active`, nao o texto cru: referencia citada
  # ("# Referencia a confirmar...") nao penaliza nem infla a nota
  # (uso real ciclo 15: trecho da Wikipedia com "rapido" derrubou
  # o molde da bicicleta de 37 p/ 32).
  var foundVague = initOrderedSet[string]()
  for v in TermosVagosLista:
    if hasExactWord(active, v):
      foundVague.incl(v)
  for p in TermosVagosFrases:
    if p in active:
      foundVague.incl(p)

  let penaltyPerTerm = if metrics < 2: 5 else: 2
  var antiVag = 25 - (foundVague.len * penaltyPerTerm)
  if antiVag < 0: antiVag = 0

  # Anti-gaming: molde nao preenchido e texto repetitivo nao pontuam.
  let palavras = palavrasSignificativas(active)
  let repetitivo = palavras.len >= 30 and
    float(unicasSignificativas(active)) / float(palavras.len) < 0.35
  if repetitivo:
    antiVag = max(0, antiVag - 10)

  # Penalidades nomeadas: sem elas a conta nao fechava na tela
  # (molde do melhorar: 12+15+20=47, nota 32 = 47-15 de placeholder).
  let penalidadeConflitos = min(20, problems.len * 10)
  let penalidadePlaceholders =
    if placeholders >= 3: 15 elif placeholders >= 1: 5 else: 0
  let penalidadeTamanho = if raw.len > 12288: 5 else: 0
  var total = estrutura + verif + antiVag - penalidadeConflitos -
              penalidadePlaceholders - penalidadeTamanho
  var ajusteLimite = 0
  if total > 100:
    ajusteLimite = 100 - total
    total = 100
  if total < 0:
    ajusteLimite = -total
    total = 0

  # Classificacao de defeitos
  var graves = problems
  var medios: seq[string] = @[]
  var menores: seq[string] = @[]

  if raw.len > 12288:
    medios.add("Prompt excede 12 KB (risco de inchaço e perda de foco)")

  if rigorConflito:
    graves.add("Marcadores RIGOR conflitantes nas primeiras linhas " &
               "(declare um so: leve, padrao ou autonomo)")
  if leve and not hasVisao:
    graves.add("RIGOR leve sem VISAO com conteudo proprio")
  if leve and not hasCorte:
    graves.add("RIGOR leve sem CORTE/NAO-OBJETIVOS com conteudo proprio")
  if rigor == "autonomo":
    let faltas = faltasOrcamento(secoes)
    if faltas.len > 0:
      graves.add("RIGOR autonomo sem ORCAMENTO completo: falta " &
                 faltas.join("; "))
  if not leve and not hasP0Neg:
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

  if not leve and not hasPrioridades:
    medios.add("Faltou seção PRIORIDADES (ou sem conteudo proprio)")
  if not leve and not hasFixoVar:
    medios.add("Faltou seção FIXO × VARIÁVEL (ou sem conteudo proprio)")
  if foundVague.len > 0 and metrics < 2:
    medios.add("Termos vagos sem métricas numéricas de apoio")

  if not leve and not secaoOk(secoes, "ambiente", 4):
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

  # Sinais de qualidade fora do template: prompt concreto sem secoes tira
  # nota baixa de aderencia, mas nao e pedido vago. Sinal aditivo, sem
  # mudar a nota, para o usuario nao confundir as duas coisas.
  var sinais: seq[string] = @[]
  if containsAny(active, ["nunca", "nenhum", "nenhuma", "proibid", "não ", "nao "]):
    sinais.add("restricao negativa")
  if metrics >= 1: sinais.add("metrica ancorada")
  if containsAny(active, ["pronto quando", "pronto se", "critério", "criterio"]):
    sinais.add("criterio de pronto")
  if containsAny(active, ["teste", "caixa-preta", "caixa preta", "verific"]):
    sinais.add("verificacao citada")
  if palavrasSignificativas(active).len >= 40: sinais.add("descricao detalhada")

  # Pior item (ciclo 52): sempre nomeado, p/ a nota nao ser so a
  # media. Ordem: grave > criterio central nao medido (bloqueia o
  # gate) > medio > menor > componente mais fraco (pedido limpo
  # ainda mostra onde esta o ponto mais baixo).
  var piorItemNome, piorItemDetalhe: string
  if graves.len > 0:
    piorItemNome = secaoDoDefeito(graves[0])
    piorItemDetalhe = graves[0] &
      (if graves.len > 1: " (+" & $(graves.len - 1) &
         " grave(s) alem deste)" else: "")
  elif not criterioCentralMedido:
    piorItemNome = if criterioCentralFalta[0].startsWith("ALVO"):
                     "ALVO (P1)" else: "VERIFICACAO"
    piorItemDetalhe = "criterio central nao medido: " &
      criterioCentralFalta.join("; ")
  elif medios.len > 0:
    piorItemNome = secaoDoDefeito(medios[0])
    piorItemDetalhe = medios[0]
  elif menores.len > 0:
    piorItemNome = secaoDoDefeito(menores[0])
    piorItemDetalhe = menores[0]
  else:
    let componentes = [
      ("ESTRUTURA", estrutura, 40,
       if secoesSemConteudo.len > 0:
         "secoes sem conteudo: " & secoesSemConteudo.join(", ")
       else: "todas as secoes com conteudo"),
      ("VERIFICABILIDADE", verif, 35,
       $metrics & " metrica(s) ancorada(s)"),
      ("ANTI-VAGUEZA", antiVag, 25,
       if foundVague.len > 0:
         "termos vagos: " & foundVague.toSeq().join(", ")
       else: "nenhum termo vago")]
    var pior = componentes[0]
    for c in componentes:
      if c[1] * pior[2] < pior[1] * c[2]: pior = c
    piorItemNome = pior[0]
    piorItemDetalhe = $pior[1] & "/" & $pior[2] & " pts; " & pior[3]

  result = AvaliacaoResult(
    arquivo: path,
    nota: total,
    estrutura: estrutura,
    verificabilidade: verif,
    antiVagueza: antiVag,
    metricasCount: distinctMetrics,
    ancoradas: metrics,
    secoesSemConteudo: secoesSemConteudo,
    secoesComPlaceholder: secoesComPlaceholderDe(secoes),
    placeholdersNaoPreenchidos: placeholders,
    placeholdersLista: placeholdersLista,
    penalidadePlaceholders: penalidadePlaceholders,
    penalidadeConflitos: penalidadeConflitos,
    penalidadeTamanho: penalidadeTamanho,
    ajusteLimite: ajusteLimite,
    termosVagos: foundVague.toSeq(),
    graves: graves,
    medios: medios,
    menores: menores,
    cacheHigieneOk: cacheOk,
    cacheAviso: cacheMsg,
    sinaisQualidade: sinais,
    metricasReconhecidas: seen.toSeq.sorted(),
    piorItemNome: piorItemNome,
    piorItemDetalhe: piorItemDetalhe,
    criterioCentralMedido: criterioCentralMedido,
    criterioCentralFalta: criterioCentralFalta,
    rigor: rigor
  )

proc evaluatePrompt*(path: string): AvaliacaoResult =
  analyze(stripBom(readFile(path)), path)

proc evaluateText*(texto: string, origem = "<stdin>"): AvaliacaoResult =
  analyze(stripBom(texto), origem)

proc resumoNota*(res: AvaliacaoResult): string =
  ## Nota com a conta fechando na tela, fonte unica p/ check,
  ## melhorar e avaliador: componentes - penalidades + ajuste =
  ## nota. Penalidade zerada nao aparece (a soma ja fecha).
  result = $res.nota & "/100 (Estrutura=" & $res.estrutura &
    "/40, Verificabilidade=" & $res.verificabilidade &
    "/35, Anti-vagueza=" & $res.antiVagueza & "/25"
  var partes: seq[string] = @[]
  if res.penalidadePlaceholders > 0:
    partes.add("placeholders -" & $res.penalidadePlaceholders &
               " (" & $res.placeholdersNaoPreenchidos & " nao preenchidos)")
  if res.penalidadeConflitos > 0:
    partes.add("conflitos -" & $res.penalidadeConflitos)
  if res.penalidadeTamanho > 0:
    partes.add("tamanho >12 KB -" & $res.penalidadeTamanho)
  if partes.len > 0:
    result.add(", penalidades: " & partes.join(", "))
  if res.ajusteLimite != 0:
    result.add(", ajuste limite 0-100 " &
               (if res.ajusteLimite > 0: "+" else: "") &
               $res.ajusteLimite)
  result.add(")")

proc report*(res: AvaliacaoResult): JsonNode =
  var sugestoes = newJArray()
  for t in res.termosVagos:
    sugestoes.add(%*{"termo": t, "metrica_sugerida": sugestaoMetrica(t)})
  %*{"arquivo":res.arquivo, "nota":res.nota, "estrutura":res.estrutura,
     "verificabilidade":res.verificabilidade, "anti_vagueza":res.antiVagueza,
     "metricas_count":res.metricasCount, "metricas_ancoradas":res.ancoradas,
     "secoes_sem_conteudo":res.secoesSemConteudo, "secoes_com_placeholder":res.secoesComPlaceholder, "placeholders_nao_preenchidos":res.placeholdersNaoPreenchidos, "placeholders_lista":res.placeholdersLista,
     "penalidade_placeholders":res.penalidadePlaceholders, "penalidade_conflitos":res.penalidadeConflitos,
     "penalidade_tamanho":res.penalidadeTamanho, "ajuste_limite":res.ajusteLimite, "termos_vagos":res.termosVagos,
     "graves":res.graves, "medios":res.medios, "menores":res.menores,
     "cache_higiene_ok":res.cacheHigieneOk, "cache_aviso":res.cacheAviso,
     "sinais_qualidade":res.sinaisQualidade, "metricas_reconhecidas":res.metricasReconhecidas,
     "pior_item":{"nome":res.piorItemNome, "detalhe":res.piorItemDetalhe},
     "criterio_central_medido":res.criterioCentralMedido,
     "criterio_central_falta":res.criterioCentralFalta,
     "rigor":res.rigor,
     "sugestoes_termos_vagos":sugestoes}

proc refine*(raw: string): JsonNode =
  if strutils.strip(raw).len == 0 or validateUtf8(raw) != -1:
    raise newException(ValueError, "Informe um pedido em UTF-8.")
  let before = analyze(raw)
  let issues = conflicts(minusculas(stripQuotedAndCode(relevant(raw))))
  let header = "[VISÃO] Pedido original\n"
  var draft = raw
  if not raw.startsWith(header) and issues.len == 0 and before.nota < 100:
    let existentes = parseSecoes(minusculas(stripQuotedAndCode(relevant(raw))))
    proc temSecao(nome: string): bool =
      for (n, c) in existentes:
        if n == nome and unicasSignificativas(c) >= 3: return true
    draft = header & raw
    if not temSecao("prioridades"):
      draft.add("\n\nPRIORIDADES (nesta ordem, quando entrarem em conflito)\n1. Atenda ao pedido original preservando todas as restrições explícitas e o objetivo declarado.\n2. Corretude e previsibilidade antes de desempenho e tamanho.")
    if not temSecao("restricoes"):
      draft.add("\nRESTRIÇÕES (P0 — contratos inegociáveis)\nNão invente requisitos, não altere o objetivo e nunca omita pendências ou limites conhecidos da entrega.")
    if not temSecao("alvo"):
      draft.add("\nALVO (P1 — máquina e métricas numéricas)\nLimites mensuráveis do pedido original, quando existirem, conferidos com valores observados na verificação.")
    if not temSecao("escopo"):
      draft.add("\nESCOPO / CENA\nSomente o que o pedido original descreve, sem funcionalidades adicionais não solicitadas pelo usuário.")
    if not temSecao("interfaces"):
      draft.add("\nINTERFACES / CONTROLES\nEntradas, comandos e saídas como descritos no pedido original, mantendo os formatos combinados.")
    if not temSecao("verificacao"):
      draft.add("\nVERIFICAÇÃO\nPara cada requisito, apresente um teste de caixa-preta automatizado ou uma evidência observável e reproduzível do comportamento.")
    if not temSecao("fixo"):
      draft.add("\nFIXO × VARIÁVEL (para reaproveitar o pedido como molde)\nFixo: protocolo, restrições e critérios de verificação. Variável: dados e valores de cada execução do pedido.")
    if not temSecao("pronto"):
      draft.add("\nPRONTO QUANDO\nCada requisito tiver evidência de caixa-preta aprovada e nenhum defeito grave ou médio restar; registre pendências sem afirmar conclusão.")
    if before.termosVagos.len > 0:
      draft.add("\nAntes de executar, confirme o significado de: " & before.termosVagos.join(", ") & ".")
      for t in before.termosVagos:
        draft.add("\n# Sugestao (nao e requisito): '" & t & "' -> " &
                  sugestaoMetrica(t) & ". Confirme o numero antes de virar ALVO.")
    if before.ancoradas > 0:
      draft.add("\nCompare os valores observados com os limites indicados no pedido.")
  let after = analyze(draft)
  var questions: seq[string]
  if issues.len > 0: questions.add("Resolva os conflitos antes de executar.")
  if before.ancoradas == 0: questions.add("Se houver limite mensurável, indique valor e unidade.")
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
      sairCli(0)
    elif arg == "--refinar":
      refining = true
    elif arg == "--json":
      asJson = true
    elif path.len == 0:
      path = arg
    else:
      escreverErro(usage)
      sairCli(1)

  if path.len == 0 or (path != "-" and not fileExists(path)):
    escreverErro("Erro: informe um arquivo existente. " & usage)
    sairCli(1)

  var source: string
  try:
    source = stripBom(if path == "-": stdin.readAll() else: readFile(path))
  except IOError:
    escreverErro("Erro ao ler o arquivo.")
    sairCli(1)
  if validateUtf8(source) != -1:
    escreverErro("Erro: arquivo fora de UTF-8.")
    sairCli(1)
  if refining:
    try:
      let data = refine(source)
      if asJson: echo data
      else:
        echo data["refinado"].getStr
        for item in data["conflitos"]: escreverErro(item.getStr)
        for item in data["pendencias"]: escreverErro(item.getStr)
      sairCli(if data["conflitos"].len > 0: 2 else: 0)
    except ValueError as e:
      escreverErro(e.msg)
      sairCli(1)
  let res = analyze(source, path)
  if asJson:
    echo report(res)
  else:
    echo "Arquivo: ", res.arquivo
    if res.graves.len > 0:
      echo "GRAVES (", res.graves.len, ") — reprova mesmo com nota alta:"
      for g in res.graves: echo "  [GRAVE] ", g
    echo "Nota: ", resumoNota(res)
    echo "pior item: ", res.piorItemNome, " (", res.piorItemDetalhe, ")"
    if not res.criterioCentralMedido:
      echo "criterio central nao medido: ",
           res.criterioCentralFalta.join("; ")
    echo "Metricas numericas: ", res.metricasCount,
         " | Termos vagos: ", (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
    if res.nota < 80 and res.sinaisQualidade.len >= 3:
      echo "Sinais de qualidade: ", res.sinaisQualidade.join(", "),
           " (a nota mede aderencia ao protocolo; o pedido ja e concreto)"
    echo "Cache higiene: ", res.cacheAviso
    echo "Defeitos -> Graves: ", res.graves.len, ", Medios: ", res.medios.len, ", Menores: ", res.menores.len
    for m in res.medios: echo "  [MEDIO] ", m
    for mn in res.menores: echo "  [MENOR] ", mn
  sairCli(0)

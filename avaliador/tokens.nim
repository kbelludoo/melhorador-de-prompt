## Otimizador de tokens em Nim puro: porte de tokens.py.
##
## Mesmo comportamento e mesma CLI/JSON:
##   tokens <pedido> [alternativa] [--encoding o200k_base] [--otimizar]
## Pedido "-" le de stdin. Sem alternativa e sem --otimizar, compara o
## pedido com a saida de `avaliar_prompt --refinar` (binario ao lado
## deste executavel, como no Python). Contagem BPE em bpe.nim.
## So o200k_base e suportado (o unico usado pelo projeto).

import std/[os, osproc, strutils, json, unicode, math, streams]
import bpe, ambiente  # pipe quebrado: stderr seguro + exit 141

const Headings* = [
  ("PRIORIDADES (nesta ordem, quando entrarem em conflito)",
   "PRIORIDADES (ordem em conflitos)"),
  ("RESTRIÇÕES (P0 — contratos inegociáveis)",
   "RESTRIÇÕES (P0 inegociáveis)"),
  ("ALVO (P1 — máquina e métricas numéricas)",
   "ALVO (P1 máquina e métricas numéricas)"),
  ("FIXO × VARIÁVEL (para reaproveitar o pedido como molde)",
   "FIXO × VARIÁVEL (molde reutilizável)"),
]

proc cliPath(): string =
  let nome = when defined(windows): "avaliar_prompt.exe"
             else: "avaliar_prompt"
  getAppDir() / nome

# --- Texto em runas com posicao em bytes (casamento sem regex) ---

type Texto = object
  original: string
  runas: seq[Rune]      # minusculas
  pos: seq[int]         # byte inicial de cada runa (+ fim)

proc preparar(s: string): Texto =
  result.original = s
  var i = 0
  while i < s.len:
    let r = runeAt(s, i)
    result.runas.add(toLower(r))
    result.pos.add(i)
    i += size(r)
  result.pos.add(s.len)

proc casa(t: Texto, ini: int, frase: string): int =
  ## Casa frase (minuscula) a partir da runa ini; retorna runas ou -1.
  var j = ini
  for r in frase.runes:
    if j >= t.runas.len or t.runas[j] != r: return -1
    inc j
  j - ini

proc ehPalavra(r: Rune): bool =
  isAlpha(r) or isCombining(r) or r == Rune('_') or
    (int(r) >= int('0') and int(r) <= int('9'))

proc literal(t: Texto): bool =
  const frases = ["literalmente", "literal", "verbatim", "transcreva",
    "reproduza", "exatamente", "integralmente", "sem alterações",
    "sem alterar", "palavra por palavra", "este prompt", "esta mensagem",
    "primeira palavra", "primeira frase", "texto acima", "pedido acima",
    "caracteres deste", "essa frase", "esta frase", "meu pedido",
    "meu texto", "esta solicitação", "minhas palavras", "ortografia",
    "gramática", "pontuação", "tom de voz", "sem mudar"]
  for frase in frases:
    var i = 0
    while i < t.runas.len:
      let n = t.casa(i, frase)
      if n > 0:
        let antesOk = i == 0 or not ehPalavra(t.runas[i - 1])
        let depois = i + n
        let depoisOk = depois >= t.runas.len or
                       not ehPalavra(t.runas[depois])
        if antesOk and depoisOk: return true
      inc i
  false

proc capitalizar(s: string): string =
  ## str.capitalize do Python: primeira maiuscula, resto minusculo.
  if s.len == 0: return s
  let r = runeAt(s, 0)
  result = $toUpper(r) & toLower(s[size(r) .. ^1])

const Verbos = ["crie", "gere", "implemente", "escreva", "analise",
  "explique", "liste", "compare", "resuma", "revise", "descreva",
  "calcule", "faça", "organize", "mostre", "construa", "corrija",
  "adicione", "desenvolva", "verifique", "traduza"]

proc abertura(t: Texto): tuple[verbo: string, fim: int] =
  ## OPENING do Python. Retorna verbo e runa onde o complemento comeca.
  result = ("", -1)
  proc tenta(t: Texto, ini: int, opcoes: openArray[string]): int =
    for op in opcoes:
      let n = t.casa(ini, op)
      if n > 0: return ini + n
    ini
  var i = 0
  # Alternativa 1: (por favor|gentileza,? )?(eu )?(gostaria|quero|preciso)
  # que (voce )?(por favor,? )? VERBO
  block alt1:
    var j = tenta(t, 0, ["por favor, ", "por favor ", "por gentileza, ",
                         "por gentileza "])
    j = tenta(t, j, ["eu "])
    var achou = false
    for v in ["gostaria que ", "quero que ", "preciso que "]:
      let n = t.casa(j, v)
      if n > 0: j += n; achou = true; break
    if achou:
      j = tenta(t, j, ["você ", "voce "])
      j = tenta(t, j, ["por favor, ", "por favor "])
      i = j
    else:
      # Alternativa 2: por favor|gentileza,? VERBO
      let j2 = tenta(t, 0, ["por favor, ", "por favor ",
                            "por gentileza, ", "por gentileza "])
      if j2 > 0:
        i = j2
      else:
        # Alternativa 3: (eu )?(venho )?solicitar que (voce )? VERBO
        var j3 = tenta(t, 0, ["eu "])
        j3 = tenta(t, j3, ["venho "])
        let n = t.casa(j3, "solicitar que ")
        if n > 0:
          j3 += n
          j3 = tenta(t, j3, ["você ", "voce "])
          i = j3
        else:
          return
  for verbo in Verbos:
    let n = t.casa(i, verbo & " ")
    if n > 0:
      let iniByte = t.pos[i]
      let fimByte = t.pos[i + n - 1]
      return (t.original[iniByte ..< fimByte], i + n)

proc linhasComFim(s: string): seq[string] =
  ## splitlines(keepends=True) para \n, \r\n e \r.
  var i = 0
  var ini = 0
  while i < s.len:
    if s[i] == '\n':
      result.add(s[ini .. i]); inc i; ini = i
    elif s[i] == '\r':
      if i + 1 < s.len and s[i + 1] == '\n':
        result.add(s[ini .. i + 1]); i += 2
      else:
        result.add(s[ini .. i]); inc i
      ini = i
    else:
      inc i
  if ini < s.len: result.add(s[ini .. ^1])

proc semFim(linha: string): string =
  result = linha
  while result.len > 0 and result[^1] in {'\r', '\n'}:
    result.setLen(result.len - 1)

proc tentaPrefixo(t: Texto): int =
  for p in ["o ", "a "]:
    let n = t.casa(0, p)
    if n > 0: return n
  0

proc limite(linha: string): tuple[ok: bool, texto: string] =
  ## BOUND.fullmatch: "<grandeza> deve ser (de )?(no maximo|...) <valor>."
  let t = preparar(linha)
  var i = tentaPrefixo(t)
  const grandezas = ["tempo de resposta", "latência", "tamanho do arquivo",
    "consumo de memória", "taxa de sucesso", "cobertura de testes"]
  var grandeza = ""
  for g in grandezas:
    let n = t.casa(i, g)
    if n > 0:
      grandeza = linha[t.pos[i] ..< t.pos[i + n]]
      i += n
      break
  if grandeza.len == 0: return (false, "")
  var n = t.casa(i, " deve ser ")
  if n < 0: return (false, "")
  i += n
  n = t.casa(i, "de ")
  if n > 0: i += n
  var op = ""
  for (frase, simbolo) in [("no máximo ", "<="), ("no mínimo ", ">="),
                           ("menor ou igual a ", "<="),
                           ("maior ou igual a ", ">=")]:
    n = t.casa(i, frase)
    if n > 0:
      op = simbolo
      i += n
      break
  if op.len == 0: return (false, "")
  # Valor: [0-9]+([.,][0-9]+)? ?(ms|s|KB|MB|GB|%)
  let iniValor = i
  var digitos = 0
  while i < t.runas.len and int(t.runas[i]) >= int('0') and
        int(t.runas[i]) <= int('9'):
    inc i; inc digitos
  if digitos == 0: return (false, "")
  if i < t.runas.len and t.runas[i] in [Rune('.'), Rune(',')]:
    var j = i + 1
    var d2 = 0
    while j < t.runas.len and int(t.runas[j]) >= int('0') and
          int(t.runas[j]) <= int('9'):
      inc j; inc d2
    if d2 > 0: i = j
  if i < t.runas.len and t.runas[i] == Rune(' '): inc i
  var unidadeOk = false
  for u in ["ms", "kb", "mb", "gb", "s", "%"]:
    n = t.casa(i, u)
    if n > 0:
      i += n
      unidadeOk = true
      break
  if not unidadeOk: return (false, "")
  let valor = linha[t.pos[iniValor] ..< t.pos[i]]
  var ponto = ""
  if i < t.runas.len and t.runas[i] == Rune('.'):
    ponto = "."
    inc i
  if i != t.runas.len: return (false, "")
  (true, capitalizar(grandeza) & " " & op & " " & valor & ponto)

proc candidatos(source: string): seq[tuple[regra, texto: string]] =
  let t = preparar(source)
  if literal(t): return
  # Titulos do protocolo.
  block titulos:
    var resto = source
    if resto.startsWith("# Pedido Refinado "):
      let quebra = resto.find('\n')
      if quebra < 0: break titulos
      resto = resto[quebra + 1 .. ^1]
      if resto.startsWith("\r\n"): resto = resto[2 .. ^1]
      elif resto.startsWith("\n") or resto.startsWith("\r"):
        resto = resto[1 .. ^1]
    if resto.startsWith("[VISÃO] ") and "```" notin source and
       "~~~" notin source:
      var achados: seq[string] = @[]
      for linha in linhasComFim(source):
        let limpa = semFim(linha)
        for (longo, _) in Headings:
          if limpa == longo: achados.add(longo)
      var esperado: seq[string] = @[]
      for (longo, _) in Headings: esperado.add(longo)
      if achados == esperado:
        var draft = ""
        for linha in linhasComFim(source):
          let limpa = semFim(linha)
          var trocada = limpa
          for (longo, curto) in Headings:
            if limpa == longo: trocada = curto
          draft.add(trocada & linha[limpa.len .. ^1])
        result.add(("títulos do protocolo", draft))
  # Pedido direto.
  let (verbo, fim) = abertura(t)
  if fim > 0:
    result.add(("pedido direto",
                capitalizar(verbo) & " " & source[t.pos[fim] .. ^1]))
  # Limites inclusivos: pedido inteiro so de limites.
  block limites:
    let linhas = linhasComFim(source)
    var compacto = ""
    var ok = linhas.len > 0
    for linha in linhas:
      let limpa = semFim(linha)
      let (casou, texto) = limite(limpa)
      if not casou:
        ok = false
        break
      compacto.add(texto & linha[limpa.len .. ^1])
    if ok and compacto.len > 0:
      result.add(("limites inclusivos", compacto))
  # Molde compacto.
  const header = "[VISÃO] Pedido original\n"
  const suffix = "\n\nPRIORIDADES (nesta ordem, quando entrarem em conflito)\n" &
    "1. Atenda ao pedido original preservando todas as restrições explícitas e o objetivo declarado.\n" &
    "2. Corretude e previsibilidade antes de desempenho e tamanho.\n" &
    "RESTRIÇÕES (P0 — contratos inegociáveis)\n" &
    "Não invente requisitos, não altere o objetivo e nunca omita pendências ou limites conhecidos da entrega.\n" &
    "ALVO (P1 — máquina e métricas numéricas)\n" &
    "Limites mensuráveis do pedido original, quando existirem, conferidos com valores observados na verificação.\n" &
    "ESCOPO / CENA\n" &
    "Somente o que o pedido original descreve, sem funcionalidades adicionais não solicitadas pelo usuário.\n" &
    "INTERFACES / CONTROLES\n" &
    "Entradas, comandos e saídas como descritos no pedido original, mantendo os formatos combinados.\n" &
    "VERIFICAÇÃO\n" &
    "Para cada requisito, apresente um teste de caixa-preta automatizado ou uma evidência observável e reproduzível do comportamento.\n" &
    "FIXO × VARIÁVEL (para reaproveitar o pedido como molde)\n" &
    "Fixo: protocolo, restrições e critérios de verificação. Variável: dados e valores de cada execução do pedido.\n" &
    "PRONTO QUANDO\n" &
    "Cada requisito tiver evidência de caixa-preta aprovada e nenhum defeito grave ou médio restar; registre pendências sem afirmar conclusão."
  if source.startsWith(header) and source.endsWith(suffix):
    let body = source[header.len ..< source.len - suffix.len]
    result.add(("molde compacto", header & body &
      "\n\nPRIORIDADES\nCumpra o pedido original, suas restrições explícitas e o objetivo declarado, nesta ordem.\n" &
      "RESTRIÇÕES (P0)\nNão invente requisitos, não altere o objetivo e nunca omita pendências conhecidas.\n" &
      "ALVO (P1)\nLimites mensuráveis do pedido, conferidos com valores observados na verificação final.\n" &
      "ESCOPO / CENA\nSomente o descrito no pedido original, sem funcionalidades adicionais não solicitadas.\n" &
      "INTERFACES / CONTROLES\nEntradas, comandos e saídas como descritos, mantendo os formatos combinados.\n" &
      "VERIFICAÇÃO\nPor requisito, teste de caixa-preta automatizado ou evidência observável e reproduzível.\n" &
      "FIXO × VARIÁVEL\nFixo: protocolo e critérios. Variável: dados de cada execução.\n" &
      "PRONTO QUANDO\nEvidência aprovada por requisito, sem defeito grave ou médio; pendências registradas."))

proc evaluate*(texto: string): JsonNode =
  var p: Process
  try:
    p = startProcess(cliPath(), args = ["-", "--refinar", "--json"],
                     options = {poUsePath})
  except OSError:
    raise newException(IOError,
      "avaliar_prompt nao encontrado ao lado do executavel (" &
      cliPath() & "); compile/instale os dois juntos.")
  p.inputStream.write(texto)
  p.inputStream.close()
  let saida = p.outputStream.readAll()
  let code = p.waitForExit(5000)
  if code == -1:
    p.kill()
    raise newException(IOError, "Tempo esgotado ao avaliar o pedido.")
  p.close()
  if code notin {0, 2}:
    raise newException(ValueError, "Pedido vazio ou inválido.")
  parseJson(saida)

var bpeGlobal: Bpe
var bpeCarregado = false

proc medir(source, target, encoding: string): JsonNode =
  if encoding != "o200k_base":
    raise newException(ValueError,
      "Encoding nao suportado: " & encoding & " (so o200k_base)")
  if not bpeCarregado:
    bpeGlobal = carregarBpe()
    bpeCarregado = true
  let a = contarTokens(bpeGlobal, source)
  let b = contarTokens(bpeGlobal, target)
  result = %*{"encoding": encoding, "antes": a, "depois": b,
              "economia": a - b}
  if a > 0:
    # round(x, 2) do Python (half-even) com repr de float.
    let pct = round(100.0 * float(a - b) / float(a) * 100.0) / 100.0
    result["percentual"] = %pct
  else:
    result["percentual"] = newJNull()

proc optimize*(source: string, encoding = "o200k_base"): JsonNode =
  # Validar antes de chamar o subprocesso: pedido vazio/fora de
  # UTF-8 e erro do pedido (ValueError -> 400 na web), nao falha
  # do servidor, mesmo se o avaliar_prompt nao estiver ao lado.
  if source.strip().len == 0 or validateUtf8(source) != -1:
    raise newException(ValueError, "Informe um pedido em UTF-8.")
  let base = evaluate(source)
  let before = base["antes"]
  var chosen = source
  var after = before
  var rule = "original"
  var stats = medir(source, source, encoding)
  if base["conflitos"].len == 0:
    for (regraCand, candidate) in candidatos(source):
      let cost = medir(source, candidate, encoding)
      if cost["depois"].getInt() >= stats["depois"].getInt(): continue
      let checked = evaluate(candidate)
      let score = checked["antes"]
      if checked["conflitos"].len > 0 or
         score["nota"].getInt() < before["nota"].getInt(): continue
      var rejeita = false
      for k in ["metricas_count", "metricas_ancoradas", "termos_vagos",
                "placeholders_nao_preenchidos", "cache_higiene_ok"]:
        if score[k] != before[k]: rejeita = true
      for k in ["graves", "medios", "menores", "secoes_sem_conteudo"]:
        for item in score[k]:
          if item notin before[k]: rejeita = true
      if rejeita: continue
      chosen = candidate
      after = score
      rule = regraCand
      stats = cost
  result = base.copy()
  result["refinado"] = %chosen
  result["depois"] = after
  result["delta"] = %(after["nota"].getInt() - before["nota"].getInt())
  result["tokens"] = stats
  result["regra"] = %rule

# --- JSON estilo Python (ensure_ascii, separadores com espaco) ---

proc dumpsPy(j: JsonNode): string =
  case j.kind
  of JNull: result = "null"
  of JBool: result = (if j.getBool(): "true" else: "false")
  of JInt: result = $j.getInt()
  of JFloat:
    let v = j.getFloat()
    if v == v.floor and abs(v) < 1e16: result = formatFloat(v, ffDecimal, 1)
    else: result = formatFloat(v, ffDefault, -1)
  of JString:
    result = "\""
    for r in j.getStr().runes:
      let v = int(r)
      case v
      of int('"'): result.add("\\\"")
      of int('\\'): result.add("\\\\")
      of int('\n'): result.add("\\n")
      of int('\r'): result.add("\\r")
      of int('\t'): result.add("\\t")
      of 8: result.add("\\b")
      of 12: result.add("\\f")
      else:
        if v < 0x20 or v >= 0x7f:
          if v <= 0xffff:
            result.add("\\u" & toHex(v, 4).toLowerAscii())
          else:
            let x = v - 0x10000
            result.add("\\u" & toHex(0xd800 + (x shr 10), 4).toLowerAscii())
            result.add("\\u" & toHex(0xdc00 + (x and 0x3ff), 4).toLowerAscii())
        else:
          result.add(char(v))
    result.add("\"")
  of JArray:
    result = "["
    for i, item in j.elems:
      if i > 0: result.add(", ")
      result.add(dumpsPy(item))
    result.add("]")
  of JObject:
    result = "{"
    var i = 0
    for k, v in j.pairs:
      if i > 0: result.add(", ")
      result.add(dumpsPy(%k) & ": " & dumpsPy(v))
      inc i
    result.add("}")

proc lerUtf8Sig(caminho: string): string =
  result = readFile(caminho)
  if result.startsWith("\xEF\xBB\xBF"):
    result = result[3 .. ^1]

when isMainModule:
  var pedido = ""
  var alternativa = ""
  var encoding = "o200k_base"
  var otimizar = false
  var i = 1
  proc erroArg(msg: string) =
    # Erro de argumento/entrada (estilo argparse): usage + exit 2.
    escreverErro("usage: tokens [-h] [--encoding ENCODING] [--otimizar] pedido [alternativa]")
    escreverErro("tokens: error: " & msg)
    sairCli(2)
  proc erroFatal(msg: string) =
    # Falha do ambiente (vocabulario corrompido/sem download,
    # avaliar_prompt ausente): nao e erro de argumento, exit 1
    # sem usage e sem stack trace (ciclo 28).
    escreverErro("tokens: error: " & msg)
    sairCli(1)
  proc lerPedido(caminho: string): string =
    try:
      lerUtf8Sig(caminho)
    except IOError as e:
      erroArg("nao consegui ler '" & caminho & "': " & e.msg)
      ""
  while i <= paramCount():
    let arg = paramStr(i)
    if arg in ["-h", "--help"]:
      echo "usage: tokens [-h] [--encoding ENCODING] [--otimizar] pedido [alternativa]"
      echo ""
      echo "Compare dois textos ou o pedido e a saída da CLI. Tokenizador opcional."
      echo ""
      echo "positional arguments:"
      echo "  pedido"
      echo "  alternativa"
      echo ""
      echo "options:"
      echo "  -h, --help           show this help message and exit"
      echo "  --encoding ENCODING"
      echo "  --otimizar           Retorna JSON com o pedido mais curto aprovado"
      sairCli(0)
    elif arg == "--otimizar":
      otimizar = true
    elif arg == "--encoding":
      inc i
      if i > paramCount(): erroArg("argument --encoding: expected one argument")
      encoding = paramStr(i)
    elif arg.startsWith("--encoding="):
      encoding = arg["--encoding=".len .. ^1]
    elif arg.startsWith("-") and arg != "-":
      erroArg("unrecognized arguments: " & arg)
    elif pedido.len == 0:
      pedido = arg
    elif alternativa.len == 0:
      alternativa = arg
    else:
      erroArg("unrecognized arguments: " & arg)
    inc i
  if pedido.len == 0:
    erroArg("the following arguments are required: pedido")
  var source: string
  if pedido == "-":
    source = stdin.readAll()
    if source.startsWith("\xEF\xBB\xBF"): source = source[3 .. ^1]
  else:
    source = lerPedido(pedido)
  if otimizar:
    if alternativa.len > 0:
      erroArg("--otimizar aceita apenas o pedido original")
    try:
      let data = optimize(source, encoding)
      echo dumpsPy(data)
      sairCli(if data["conflitos"].len > 0: 2 else: 0)
    except ValueError as e:
      erroArg(e.msg)
    except IOError as e:
      erroFatal(e.msg)
  var target: string
  if alternativa.len > 0:
    target = lerPedido(alternativa)
  else:
    var p: Process
    try:
      p = startProcess(cliPath(), args = [pedido, "--refinar", "--json"],
                       options = {poUsePath})
    except OSError:
      erroFatal("avaliar_prompt nao encontrado ao lado do " &
                "executavel (" & cliPath() &
                "); compile/instale os dois juntos.")
    let saida = p.outputStream.readAll()
    let code = p.waitForExit()
    p.close()
    if code != 0:
      escreverErro("Não foi possível refinar. Confira a entrada e os conflitos com --refinar.")
      sairCli(1)
    target = parseJson(saida)["refinado"].getStr()
  try:
    echo dumpsPy(medir(source, target, encoding))
    sairCli(0)
  except ValueError as e:
    erroArg(e.msg)
  except IOError as e:
    erroFatal(e.msg)

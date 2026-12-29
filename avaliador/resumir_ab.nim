## Valida os pares e calcula totais a partir dos registros, sem chamar modelos.
##
## Porta de resumir_ab.py para Nim puro (stdlib apenas).
import std/[algorithm, json, math, os, strutils, unicode]
import ab_modelos

{.emit: """
static double mp_media_exata(double* xs, int n) {
  long double s = 0;
  for (int i = 0; i < n; i++) s += (long double)xs[i];
  return (double)(s / (long double)n);
}
static double mp_soma_exata(double* xs, int n) {
  long double s = 0;
  for (int i = 0; i < n; i++) s += (long double)xs[i];
  return (double)s;
}
""".}

proc require(cond: bool, msg: string) =
  if not cond: raise newException(ValueError, msg)

proc maiusculaInicial(s: string): string =
  if s.len == 0: return s
  result = s
  result[0] = s[0].toUpperAscii()

type Par* = tuple[original, otimizado: JsonNode]

proc load*(path: string): tuple[meta: JsonNode, pairs: seq[Par]] =
  let linhas = readFile(path).splitLines()
  var registros: seq[JsonNode]
  for linha in linhas:
    if linha.len > 0: registros.add(parseJson(linha))
  require(registros.len >= 1, "arquivo vazio")
  result.meta = registros[0]
  let rows = registros[1 .. ^1]
  require(result.meta["params"] == paramsJson(), "Parâmetros divergentes")
  require(rows.len == 2 * Cases.len, "Amostra incompleta")
  for i, (nome, corpo, esperado) in Cases:
    var original, otimizado: JsonNode
    if i mod 2 == 0:
      original = rows[2 * i]; otimizado = rows[2 * i + 1]
    else:
      otimizado = rows[2 * i]; original = rows[2 * i + 1]
    let raw = Prefix[i mod Prefix.len] & corpo
    require(original["prompt"].getStr() == raw, nome)
    require(otimizado["prompt"].getStr() in [raw, maiusculaInicial(corpo)], nome)
    for (row, variant) in [(original, "original"), (otimizado, "otimizado")]:
      require(row["case"].getStr() == nome and
              row["variant"].getStr() == variant, nome)
      require(row["expected"] == esperado and row["ms"].getFloat() > 0, nome)
      require(row["ok"].getBool() ==
              correct(row["answer"].getStr(), esperado,
                      row["finish"].getStr()), nome)
      let u = row["usage"]
      require(u["total_tokens"].getInt() ==
              u["prompt_tokens"].getInt() + u["completion_tokens"].getInt(), nome)
      require(u["prompt_tokens"].getInt() > 0 and
              u["completion_tokens"].getInt() in 0 .. 64, nome)
    result.pairs.add((original, otimizado))

proc semEspacosAoRedorDaVirgula(s: string): string =
  ## re.sub(r"\s*,\s*", ",", s)
  var i = 0
  while i < s.len:
    if s[i] == ',':
      while result.len > 0 and result[^1] in Whitespace:
        result.setLen(result.len - 1)
      result.add(',')
      inc i
      while i < s.len and s[i] in Whitespace: inc i
    else:
      result.add(s[i])
      inc i

proc contentOk*(row: JsonNode): bool =
  ## Análise exploratória posterior. Só flexibiliza a apresentação.
  var answer = row["answer"].getStr().strip()
  var expected = row["expected"]
  if expected.kind == JString:
    if row["case"].getStr() in ["ordem", "filtro"]:
      answer = semEspacosAoRedorDaVirgula(answer)
    if row["case"].getStr() in ["traducao", "negacao", "logica"]:
      answer = unicode.toLower(answer.strip(leading = false,
                                            chars = {'.', '!'}))
      expected = %unicode.toLower(expected.getStr())
  else:
    # re.fullmatch(r"```(?:json)?\s*(.*?)\s*```", answer, re.S | re.I)
    if answer.startsWith("```") and answer.endsWith("```") and
       answer.len >= 6:
      var meio = answer[3 ..< answer.len - 3]
      if meio.toLowerAscii().startsWith("json"):
        meio = meio[4 .. ^1]
      answer = meio.strip()
  correct(answer, expected, row["finish"].getStr())

proc roundHalfEven(x: float, casas: int): float =
  ## round(x, casas) do Python.
  let fator = pow(10.0, float(casas))
  let escalado = x * fator
  let piso = floor(escalado)
  let frac = escalado - piso
  var arredondado: float
  if frac > 0.5: arredondado = piso + 1
  elif frac < 0.5: arredondado = piso
  else: arredondado = if int(piso) mod 2 == 0: piso else: piso + 1
  arredondado / fator

proc totals*(rows: seq[JsonNode], precos: seq[float]): JsonNode =
  var times: seq[float]
  for r in rows: times.add(r["ms"].getFloat())
  times.sort()
  var usage = [0, 0, 0]
  let chaves = ["prompt_tokens", "completion_tokens", "total_tokens"]
  for i, chave in chaves:
    for r in rows: usage[i] += r["usage"][chave].getInt()
  var acertos, conteudo, limite = 0
  for r in rows:
    if r["ok"].getBool(): inc acertos
    if contentOk(r): inc conteudo
    if r["finish"].getStr() == "length": inc limite
  # round(mean, 2) do Python: half-even sobre o valor binario exato.
  # %.17g expoe os digitos reais do float64; arredondamos em decimal.
  proc snprintf(buf: cstring, n: csize_t, fmt: cstring): cint
    {.importc, varargs, header: "<stdio.h>".}
  proc arredonda2(v: float): float =
    var buf: array[64, char]
    discard snprintf(cast[cstring](addr buf[0]), csize_t(buf.len),
                     "%.17g", v)
    let texto = $cast[cstring](addr buf[0])
    let partes = texto.split('e')
    let mantissa = partes[0]
    let expoente = if partes.len > 1: parseInt(partes[1]) else: 0
    let negativo = mantissa.startsWith("-")
    let limpa = mantissa.strip(chars = {'-', '+'})
    let ponto = limpa.find('.')
    var digitos = limpa.replace(".", "")
    var casas = if ponto >= 0: limpa.len - ponto - 1 else: 0
    casas -= expoente
    while digitos.len > 1 and digitos[0] == '0': digitos = digitos[1 .. ^1]
    # valor = digitos * 10^-casas; queremos centavos = round(valor*100)
    let descartar = casas - 2
    var centavos: int64
    if descartar <= 0:
      centavos = parseBiggestInt(digitos) * int64(pow(10.0, float(-descartar)))
    else:
      let manter = digitos.len - descartar
      let parte = if manter > 0: digitos[0 ..< manter] else: "0"
      centavos = parseBiggestInt(parte)
      let resto = if manter >= 0: digitos[max(manter, 0) .. ^1]
                  else: "0".repeat(-manter) & digitos
      let metade = "5" & "0".repeat(resto.len - 1)
      if resto > metade or (resto == metade and centavos mod 2 != 0):
        inc centavos
    result = float(centavos) / 100.0
    if negativo: result = -result
  # statistics.mean soma exatamente e divide com arredondamento correto;
  # long double do C (80 bits no x86_64) reproduz isso antes do float64.
  proc mediaExata(xs: ptr float, n: cint): float {.importc: "mp_media_exata".}
  proc somaExata(xs: ptr float, n: cint): float {.importc: "mp_soma_exata".}
  let soma = somaExata(addr times[0], cint(times.len))
  let media = mediaExata(addr times[0], cint(times.len))
  result = %*{
    "n": rows.len, "acertos": acertos, "conteudo": conteudo,
    "limite": limite, "entrada": usage[0], "saida": usage[1],
    "total": usage[2],
    "media_ms": arredonda2(media),
    "p99_ms": times[ceil(0.99 * float(times.len)).int - 1],
    "max_ms": times[^1],
    "soma_ms": arredonda2(soma),
    "custo_api_local": 0}
  if precos.len == 2:
    # zip(usage, prices): só entrada e saída entram, total fica de fora.
    let custo = (float(usage[0]) * precos[0] +
                 float(usage[1]) * precos[1]) / 1e6
    result["custo_hipotetico"] = %roundHalfEven(custo, 9)

proc summarize*(pairs: seq[Par], precos: seq[float] = @[]): JsonNode =
  if pairs.len == 0: return newJObject()
  var a, b: seq[JsonNode]
  for (x, y) in pairs: a.add(x); b.add(y)
  var ganhosConteudo, perdasConteudo, ganhos, perdas: seq[string]
  var identicas = 0
  for (x, y) in pairs:
    if contentOk(y) and not contentOk(x): ganhosConteudo.add(x["case"].getStr())
    if contentOk(x) and not contentOk(y): perdasConteudo.add(x["case"].getStr())
    if y["ok"].getBool() and not x["ok"].getBool(): ganhos.add(x["case"].getStr())
    if x["ok"].getBool() and not y["ok"].getBool(): perdas.add(x["case"].getStr())
    if x["answer"].getStr() == y["answer"].getStr(): inc identicas
  %*{"original": totals(a, precos), "otimizado": totals(b, precos),
     "ganhos_conteudo": ganhosConteudo, "perdas_conteudo": perdasConteudo,
     "ganhos": ganhos, "perdas": perdas,
     "respostas_identicas": identicas}

proc report*(path: string, precos: seq[float] = @[]): JsonNode =
  let (meta, pairs) = load(path)
  var alterados, controles: seq[Par]
  for par in pairs:
    if par.original["prompt"].getStr() != par.otimizado["prompt"].getStr():
      alterados.add(par)
    else:
      controles.add(par)
  %*{"modelo": meta["model"], "todos": summarize(pairs, precos),
     "alterados": summarize(alterados, precos),
     "controles": summarize(controles, precos)}

when isMainModule: import ambiente  # pipe quebrado: stderr seguro + exit 141

when isMainModule:
  var files: seq[string]
  var precos: seq[float]
  let args = commandLineParams()
  var i = 0
  while i < args.len:
    if args[i] == "--precos":
      if i + 2 >= args.len:
        escreverErro("Uso: resumir_ab <arquivo.jsonl>... [--precos ENTRADA SAIDA]")
        sairCli(2)
      precos = @[parseFloat(args[i + 1]), parseFloat(args[i + 2])]
      i += 3
    else:
      files.add(args[i])
      inc i
  if files.len == 0:
    escreverErro("Uso: resumir_ab <arquivo.jsonl>... [--precos ENTRADA SAIDA]")
    sairCli(2)
  for p in precos:
    if p.classify in {fcInf, fcNegInf, fcNan} or p < 0:
      escreverErro("Preços precisam ser finitos e não negativos")
      sairCli(2)
  var relatorios = newJArray()
  for f in files:
    relatorios.add(report(f, precos))
  echo relatorios.pretty()
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

import std/[os, strutils, strformat, math, algorithm, tables]

type
  PairMetrics = object
    caso: string
    rep: int
    notaSem: float
    notaCom: float
    surpSem: float
    surpCom: float
    bytesSem: float
    bytesCom: float
    msSem: float
    msCom: float
    gravesSem: float
    gravesCom: float
    vencedor: string # "com", "sem", "empate"

proc binomCoeff(n, k: int): float =
  if k < 0 or k > n: return 0.0
  var res = 1.0
  let kk = min(k, n - k)
  for i in 0 ..< kk:
    res = res * float(n - i) / float(i + 1)
  return res

proc exactSignTestTwoSided*(diffs: openArray[float]): tuple[pos, neg, ties: int, pValue: float] =
  var pos, neg, ties = 0
  for d in diffs:
    if d > 1e-9: inc pos
    elif d < -1e-9: inc neg
    else: inc ties
  let n = pos + neg
  if n == 0:
    return (pos, neg, ties, 1.0)
  let k = min(pos, neg)
  var oneTail = 0.0
  let denom = pow(2.0, float(n))
  for i in 0 .. k:
    oneTail += binomCoeff(n, i) / denom
  let p = min(1.0, 2.0 * oneTail)
  return (pos, neg, ties, p)

proc exactWilcoxonTwoSided*(diffs: openArray[float]): tuple[wPlus, wMinus: float, nNonZero: int, pValue: float] =
  ## Calcula Wilcoxon signed-rank com p-valor exato por enumeracao das 2^n combinacoes de sinais (n <= 20).
  var absList: seq[tuple[val: float, sign: int]] = @[]
  for d in diffs:
    if d > 1e-9: absList.add((abs(d), 1))
    elif d < -1e-9: absList.add((abs(d), -1))
  let n = absList.len
  if n == 0:
    return (0.0, 0.0, 0, 1.0)

  absList.sort(proc(a, b: tuple[val: float, sign: int]): int = cmp(a.val, b.val))

  # Atribuicao de postos medios para empates
  var ranks = newSeq[float](n)
  var i = 0
  while i < n:
    var j = i
    while j + 1 < n and abs(absList[j + 1].val - absList[i].val) < 1e-9:
      inc j
    let avgRank = float(i + 1 + j + 1) / 2.0
    for k in i .. j:
      ranks[k] = avgRank
    i = j + 1

  var wPlus = 0.0
  var wMinus = 0.0
  for k in 0 ..< n:
    if absList[k].sign > 0: wPlus += ranks[k]
    else: wMinus += ranks[k]

  let wObs = min(wPlus, wMinus)
  let totalComb = 1 shl n
  var extreme = 0
  for mask in 0 ..< totalComb:
    var wp = 0.0
    var wm = 0.0
    for k in 0 ..< n:
      if ((mask shr k) and 1) == 1: wp += ranks[k]
      else: wm += ranks[k]
    if min(wp, wm) <= wObs + 1e-9:
      inc extreme

  return (wPlus, wMinus, n, float(extreme) / float(totalComb))

proc meanStd(vals: openArray[float]): tuple[mean, median, std: float] =
  if vals.len == 0: return (0.0, 0.0, 0.0)
  var s = 0.0
  for v in vals: s += v
  let m = s / float(vals.len)
  var sorted = @vals
  sorted.sort()
  let med =
    if sorted.len mod 2 == 1: sorted[sorted.len div 2]
    else: (sorted[sorted.len div 2 - 1] + sorted[sorted.len div 2]) / 2.0
  var sq = 0.0
  for v in vals: sq += (v - m) * (v - m)
  let sd = if vals.len > 1: sqrt(sq / float(vals.len - 1)) else: 0.0
  return (m, med, sd)

proc analyzeMetric(nome: string, semVals, comVals: openArray[float], higherIsBetter: bool): string =
  let n = semVals.len
  var diffs = newSeq[float](n)
  for i in 0 ..< n:
    diffs[i] = if higherIsBetter: comVals[i] - semVals[i] else: semVals[i] - comVals[i]

  let stSem = meanStd(semVals)
  let stCom = meanStd(comVals)
  let stDiff = meanStd(diffs)
  # t_crit(0.975, df=11) = 2.201; fallback geral ~2.201 para n=12
  let tCrit = if n == 12: 2.201 else: 2.0
  let se = if n > 1: stDiff.std / sqrt(float(n)) else: 0.0
  let ciLow = stDiff.mean - tCrit * se
  let ciHigh = stDiff.mean + tCrit * se
  let cohenD = if stDiff.std > 1e-9: stDiff.mean / stDiff.std else: 0.0

  let signT = exactSignTestTwoSided(diffs)
  let wilcT = exactWilcoxonTwoSided(diffs)
  let sigLabel = if wilcT.pValue < 0.05: "SIGNIFICATIVO (p < 0.05)" else: "NAO SIGNIFICATIVO (p >= 0.05)"

  result = &"""### {nome}
- **Sem protocolo**: média={stSem.mean:.2f} | mediana={stSem.median:.2f} | DP={stSem.std:.2f}
- **Com protocolo**: média={stCom.mean:.2f} | mediana={stCom.median:.2f} | DP={stCom.std:.2f}
- **Diferença pareada ($\bar{{d}}$ favorável ao protocolo)**: {stDiff.mean:.2f} (IC 95%: [{ciLow:.2f}, {ciHigh:.2f}]) | **Cohen's $d$**: {cohenD:.2f}
- **Teste exato de sinais (bilateral)**: +{signT.pos} / -{signT.neg} / empates={signT.ties} -> **$p$ = {signT.pValue:.6f}**
- **Wilcoxon signed-rank (exato)**: $W^+$={wilcT.wPlus:.1f}, $W^-$={wilcT.wMinus:.1f} ($n_{{!=0}}$={wilcT.nNonZero}) -> **$p$ = {wilcT.pValue:.6f}** — **{sigLabel}**
"""

when isMainModule: import ambiente  # pipe quebrado: stderr seguro + exit 141

when isMainModule:
  let raiz = parentDir(getAppDir())
  let expRoot = raiz / "trabalho" / "experimento"
  let resCsv = expRoot / "resultados.csv"
  let verdCsv = expRoot / "vereditos_cegos.csv"
  let chaveTxt = expRoot / "chave_global.txt"

  if not fileExists(resCsv) or not fileExists(verdCsv) or not fileExists(chaveTxt):
    escreverErro("Erro: resultados.csv, vereditos_cegos.csv ou chave_global.txt ausente.")
    sairCli(1)

  var chaveMap = initTable[string, tuple[a, b: string]]()
  for line in readFile(chaveTxt).splitLines():
    let t = line.strip()
    if t.len == 0 or t.startsWith("par_id"): continue
    let p = t.split(',')
    chaveMap[p[0]] = (p[1], p[2])

  var verdMap = initTable[string, tuple[gA, mA, mnA, gB, mB, mnB: int, venc: string]]()
  for line in readFile(verdCsv).splitLines():
    let t = line.strip()
    if t.len == 0 or t.startsWith("par_id"): continue
    let p = t.split(',')
    verdMap[p[0]] = (parseInt(p[1]), parseInt(p[2]), parseInt(p[3]), parseInt(p[4]), parseInt(p[5]), parseInt(p[6]), p[7].toLowerAscii().strip())

  var pairs: seq[PairMetrics] = @[]
  var winsCom, winsSem, ties = 0
  for line in readFile(resCsv).splitLines():
    let t = line.strip()
    if t.len == 0 or t.startsWith("caso"): continue
    let p = t.split(',')
    let caso = p[0]
    let rep = parseInt(p[1])
    let parId = &"par-{caso}-rep-{rep}"
    let ch = chaveMap[parId]
    let vd = verdMap[parId]

    let (gSem, gCom) =
      if ch.a == "sem": (float(vd.gA), float(vd.gB))
      else: (float(vd.gB), float(vd.gA))

    var vencReal = "empate"
    if vd.venc == "a":
      vencReal = ch.a
    elif vd.venc == "b":
      vencReal = ch.b
    if vencReal == "com": inc winsCom
    elif vencReal == "sem": inc winsSem
    else: inc ties

    pairs.add(PairMetrics(
      caso: caso, rep: rep,
      notaSem: parseFloat(p[2]), notaCom: parseFloat(p[3]),
      surpSem: parseFloat(p[4]), surpCom: parseFloat(p[5]),
      bytesSem: parseFloat(p[6]), bytesCom: parseFloat(p[7]),
      msSem: parseFloat(p[8]), msCom: parseFloat(p[9]),
      gravesSem: gSem, gravesCom: gCom,
      vencedor: vencReal
    ))

  var notaSem, notaCom, surpSem, surpCom, gravSem, gravCom, bytesSem, bytesCom, msSem, msCom: seq[float] = @[]
  for pr in pairs:
    notaSem.add(pr.notaSem); notaCom.add(pr.notaCom)
    surpSem.add(pr.surpSem); surpCom.add(pr.surpCom)
    gravSem.add(pr.gravesSem); gravCom.add(pr.gravesCom)
    bytesSem.add(pr.bytesSem); bytesCom.add(pr.bytesCom)
    msSem.add(pr.msSem); msCom.add(pr.msCom)

  echo &"# Análise Estatística Exata (n = {pairs.len} pares)\n"
  echo &"- **Vereditos cegos**: Com protocolo venceu **{winsCom}/{pairs.len}** | Sem protocolo venceu **{winsSem}/{pairs.len}** | Empates: **{ties}/{pairs.len}**\n"
  echo analyzeMetric("1. Pontuação Objetiva de Caixa-Preta (0–100 pts)", notaSem, notaCom, true)
  echo analyzeMetric("2. Aprovação em Casos Surpresa Held-out (%)", surpSem, surpCom, true)
  echo analyzeMetric("3. Defeitos Graves (Crítico Cego — menor é melhor)", gravSem, gravCom, false)
  echo analyzeMetric("4. Tamanho do Binário em bytes (menor é melhor)", bytesSem, bytesCom, false)
  echo analyzeMetric("5. Latência Média em ms (menor é melhor)", msSem, msCom, false)
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

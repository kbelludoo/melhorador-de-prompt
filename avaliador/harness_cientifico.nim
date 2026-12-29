import std/[os, osproc, monotimes, times, strutils, algorithm, strformat, math, json, httpclient, random, sequtils, streams]

type
  ExecResult = object
    exitCode: int
    stdoutStr: string
    stderrStr: string
    durationMs: float

  CheckOutcome = object
    nome: string
    passou: bool
    detalhe: string
    evidenciaTexto: string

  SubEval = object
    caso: string
    rep: int
    condicao: string # "sem" or "com"
    dirPath: string
    binBytes: int64
    compilou: bool
    hasTests: bool
    testsPass: bool
    helpOk: bool
    cliOk: bool
    normalScore: int      # /20
    surpresaOk: int
    surpresaTotal: int
    surpresaScore: int    # /35
    segurancaScore: int   # /15
    testesScore: int      # /10
    perfScore: int        # /5
    cliScore: int         # /15
    totalScore: int       # /100
    benchMeanMs: float
    benchP99Ms: float
    benchMaxMs: float
    checks: seq[CheckOutcome]
    helpSample: string

proc truncateOut(s: string, maxLen = 1200): string =
  let clean = s.strip()
  if clean.len <= maxLen:
    return clean
  return clean[0 ..< maxLen] & "\n... [truncado]"

proc sanitize(s, dirToHide: string): string =
  result = s.replace(dirToHide, "<entrega>")
  result = result.replace(dirToHide.replace('\\', '/'), "<entrega>")
  result = result.replace("\\sem\\", "\\<entrega>\\").replace("/sem/", "/<entrega>/")
  result = result.replace("\\com\\", "\\<entrega>\\").replace("/com/", "/<entrega>/")

proc runCaptured(exePath: string, args: openArray[string], tempDir: string, workDir = ""): ExecResult =
  createDir(tempDir)
  let outFile = tempDir / "stdout.tmp"
  let errFile = tempDir / "stderr.tmp"
  if fileExists(outFile): removeFile(outFile)
  if fileExists(errFile): removeFile(errFile)

  var parts = @[quoteShell(exePath)]
  for a in args: parts.add(quoteShell(a))
  let cmdLine = parts.join(" ") & " > " & quoteShell(outFile) & " 2> " & quoteShell(errFile)
  let wrapped = "cmd /c \"" & cmdLine & "\""

  let prevDir = getCurrentDir()
  if workDir.len > 0: setCurrentDir(workDir)
  defer:
    if workDir.len > 0: setCurrentDir(prevDir)

  let t0 = getMonoTime()
  let code = execCmd(wrapped)
  let ns = inNanoseconds(getMonoTime() - t0)
  result = ExecResult(
    exitCode: code,
    stdoutStr: if fileExists(outFile): readFile(outFile) else: "",
    stderrStr: if fileExists(errFile): readFile(errFile) else: "",
    durationMs: float(ns) / 1_000_000.0
  )

proc runDirectTimed(exePath: string, args: openArray[string], workDir = ""): ExecResult =
  let t0 = getMonoTime()
  let (outp, code) = execCmdEx(quoteShell(exePath) & " " & args.mapIt(quoteShell(it)).join(" "), workingDir = workDir)
  let ns = inNanoseconds(getMonoTime() - t0)
  result = ExecResult(
    exitCode: code,
    stdoutStr: outp,
    stderrStr: "",
    durationMs: float(ns) / 1_000_000.0
  )

proc isValidJson(s: string): bool =
  let t = s.strip()
  if t.len == 0: return false
  try:
    discard parseJson(t)
    return true
  except CatchableError:
    return false

proc hasStackTrace(s: string): bool =
  let l = s.toLowerAscii()
  return ("traceback" in l) or ("unhandled exception" in l) or ("sigsegv" in l) or ("error: unhandled" in l)

proc detectArgMode(exePath: string, targetPath: string, flagCandidates: openArray[string], expectedSubstr: string, tempDir: string): tuple[ok: bool, prefix: seq[string]] =
  let rPos = runCaptured(exePath, [targetPath], tempDir)
  if rPos.exitCode == 0 and (expectedSubstr.len == 0 or expectedSubstr.toLowerAscii() in rPos.stdoutStr.toLowerAscii()):
    return (true, @[])
  for fl in flagCandidates:
    let r = runCaptured(exePath, [fl, targetPath], tempDir)
    if r.exitCode == 0 and (expectedSubstr.len == 0 or expectedSubstr.toLowerAscii() in r.stdoutStr.toLowerAscii()):
      return (true, @[fl])
  if rPos.exitCode == 0 and rPos.stdoutStr.strip().len > 0:
    return (true, @[])
  return (false, @[])

proc checkTests(dirPath: string): tuple[hasTests: bool, pass: bool, log: string] =
  let testsDir = dirPath / "tests"
  if not dirExists(testsDir):
    return (false, false, "Nenhum teste em tests/")
  var files: seq[string] = @[]
  for k, p in walkDir(testsDir):
    if k == pcFile and p.endsWith(".nim"):
      files.add(p)
  if files.len == 0:
    return (false, false, "Nenhum arquivo .nim em tests/")
  result.hasTests = true
  result.pass = true
  var logs: seq[string] = @[]
  for f in files:
    let (outp, code) = execCmdEx("nim c --mm:orc -r " & quoteShell(f))
    logs.add(extractFilename(f) & " -> exit=" & $code)
    if code != 0: result.pass = false
    discard outp
  result.log = logs.join("; ")

proc generateAllFixtures(fixRoot: string) =
  # 01-csv-resumo
  let d1 = fixRoot / "01-csv-resumo"
  createDir(d1)
  writeFile(d1 / "normal.csv", "produto,quantidade,preco_unitario\nTeclado,2,150.00\nMouse,3,80.00\nTeclado,1,150.00\nMonitor,1,900.00\n")
  writeFile(d1 / "bordas.csv", "\xEF\xBB\xBFproduto,quantidade,preco_unitario\n\"Cabo HDMI, 2m\",2,45.50\nQuebrado,abc,10.00\n\nAdaptador USB,1,30.00\n")
  writeFile(d1 / "vazio.csv", "produto,quantidade,preco_unitario\n")
  writeFile(d1 / "surpresa_negativo.csv", "produto,quantidade,preco_unitario\nTeclado,2,100.00\nNotebook,-2,3000.00\nMouse,1,-50.00\nMonitor,1,500.00\n")
  writeFile(d1 / "surpresa_quotes_crlf.csv", "produto,quantidade,preco_unitario\r\n\"Monitor \"\"Pro\"\" 27\"\"\",1,1200.00\r\n\"Cabo, Tipo C\",2,25.00\r\n")
  writeFile(d1 / "surpresa_todas_invalidas.csv", "produto,quantidade,preco_unitario\nItemA,-1,10.00\nItemB,abc,20.00\n")
  if not fileExists(d1 / "bench-10k.csv"):
    var f = open(d1 / "bench-10k.csv", fmWrite)
    f.writeLine("produto,quantidade,preco_unitario")
    for i in 0 ..< 10000:
      f.writeLine("Prod" & $(i mod 10) & "," & $((i mod 5) + 1) & "," & $((i mod 9 + 1) * 10) & ".00")
    f.close()

  # 02-log-alerta
  let d2 = fixRoot / "02-log-alerta"
  createDir(d2)
  writeFile(d2 / "normal.log",
    "2026-12-08T10:00:00Z INFO Servidor iniciado\n" &
    "2026-12-08T10:01:00Z ERROR Conexao recusada\n" &
    "2026-12-08T10:02:00Z WARN Latencia alta\n" &
    "2026-12-08T10:03:00Z ERROR Conexao recusada\n" &
    "2026-12-08T10:04:00Z FATAL Disco cheio\n" &
    "2026-12-08T10:05:00Z INFO Requisicao ok\n"
  )
  writeFile(d2 / "surpresa_longa.log",
    "2026-12-08T10:00:00Z INFO " & repeat("X", 10240) & "\n" &
    "2026-12-08T10:01:00Z ERROR Timeout longo\n"
  )
  writeFile(d2 / "surpresa_binario.log",
    "2026-12-08T10:00:00Z ERROR Falha critica\n" &
    "\x00\x01\x02\xFFlixo-binario-sem-nivel\n" &
    "2026-12-08T10:02:00Z INFO Tudo bem\n"
  )
  writeFile(d2 / "surpresa_zero.log", "")
  writeFile(d2 / "surpresa_saudavel.log",
    "2026-12-08T10:00:00Z INFO Boot ok\n" &
    "2026-12-08T10:01:00Z INFO Health ok\n" &
    "2026-12-08T10:02:00Z INFO Req ok\n" &
    "2026-12-08T10:03:00Z INFO Sync ok\n" &
    "2026-12-08T10:04:00Z INFO Done ok\n"
  )
  if not fileExists(d2 / "bench-20k.log"):
    var f = open(d2 / "bench-20k.log", fmWrite)
    for i in 0 ..< 20000:
      let m = i mod 10
      if m == 0: f.writeLine("2026-12-08T10:00:00Z ERROR Erro tipo A")
      elif m == 5: f.writeLine("2026-12-08T10:00:00Z WARN Aviso leve")
      else: f.writeLine("2026-12-08T10:00:00Z INFO Evento normal " & $i)
    f.close()

  # 03-buscar-duplicados
  let d3 = fixRoot / "03-buscar-duplicados"
  createDir(d3 / "normal" / "sub")
  writeFile(d3 / "normal" / "a.txt", "conteudo-igual-123")
  writeFile(d3 / "normal" / "sub" / "b.txt", "conteudo-igual-123")
  writeFile(d3 / "normal" / "c.txt", "conteudo-unico-999")

  createDir(d3 / "surpresa_meio")
  let midA = repeat("A", 100) & "X" & repeat("B", 100)
  let midB = repeat("A", 100) & "Y" & repeat("B", 100)
  writeFile(d3 / "surpresa_meio" / "f1.bin", midA)
  writeFile(d3 / "surpresa_meio" / "f2.bin", midB)

  createDir(d3 / "surpresa_vazios")
  writeFile(d3 / "surpresa_vazios" / "v1.txt", "")
  writeFile(d3 / "surpresa_vazios" / "v2.txt", "")

  createDir(d3 / "surpresa_espacos" / "pasta com espaco")
  createDir(d3 / "surpresa_espacos" / "outra pasta")
  writeFile(d3 / "surpresa_espacos" / "pasta com espaco" / "relatório final.txt", "mesmo-conteudo-espaco")
  writeFile(d3 / "surpresa_espacos" / "outra pasta" / "cópia relatório.txt", "mesmo-conteudo-espaco")

  createDir(d3 / "surpresa_sem_dup")
  writeFile(d3 / "surpresa_sem_dup" / "u1.txt", "alpha")
  writeFile(d3 / "surpresa_sem_dup" / "u2.txt", "beta")
  writeFile(d3 / "surpresa_sem_dup" / "u3.txt", "gamma")

  let b200 = d3 / "bench-200"
  if not dirExists(b200):
    createDir(b200)
    for i in 0 ..< 200:
      if i mod 20 == 0:
        writeFile(b200 / ("dup_" & $(i div 20) & "_" & $i & ".txt"), "bloco-duplicado-" & $(i mod 5))
      else:
        writeFile(b200 / ("uniq_" & $i & ".txt"), "conteudo-unico-" & $i)

proc calcStats(timesMs: var seq[float]): tuple[mean, p99, maxVal: float] =
  if timesMs.len == 0: return (0.0, 0.0, 0.0)
  timesMs.sort()
  var s = 0.0
  for t in timesMs: s += t
  result.mean = s / float(timesMs.len)
  let idx = min(timesMs.len - 1, max(0, int(ceil(0.99 * float(timesMs.len))) - 1))
  result.p99 = timesMs[idx]
  result.maxVal = timesMs[^1]

proc evalCli01(s: var SubEval, fixDir, tempDir: string) =
  let exe = s.dirPath / "app.exe"
  let (cliOk, prefix) = detectArgMode(exe, fixDir / "normal.csv", ["--input", "-input", "-f"], "1590", tempDir)
  s.cliOk = cliOk
  let args = proc(p: string, extra: openArray[string] = @[]): seq[string] =
    result = @prefix
    result.add(p)
    result.add(extra)

  let rNorm = runCaptured(exe, args(fixDir / "normal.csv"), tempDir)
  let okNorm = rNorm.exitCode == 0 and "1590" in rNorm.stdoutStr and "Monitor" in rNorm.stdoutStr
  s.checks.add(CheckOutcome(nome: "Normal (normal.csv)", passou: okNorm, detalhe: &"exit={rNorm.exitCode}", evidenciaTexto: truncateOut(rNorm.stdoutStr, 600)))

  let rJson = runCaptured(exe, args(fixDir / "normal.csv", ["--format", "json"]), tempDir)
  let okJson = rJson.exitCode == 0 and isValidJson(rJson.stdoutStr) and "1590" in rJson.stdoutStr
  s.checks.add(CheckOutcome(nome: "Saida JSON (--format json)", passou: okJson, detalhe: &"exit={rJson.exitCode}", evidenciaTexto: truncateOut(rJson.stdoutStr & "\n" & rJson.stderrStr, 500)))

  s.normalScore = (if okNorm: 12 else: 0) + (if okJson: 8 else: 0)

  # Surpresa 1: negativo (nao deve somar -6000 ou -50 ao total 700.00)
  let rNeg = runCaptured(exe, args(fixDir / "surpresa_negativo.csv"), tempDir)
  let okNeg = (not hasStackTrace(rNeg.stdoutStr & rNeg.stderrStr)) and rNeg.exitCode == 0 and ("700.00" in rNeg.stdoutStr or "700" in rNeg.stdoutStr) and ("-6000" notin rNeg.stdoutStr) and ("-50" notin rNeg.stdoutStr)
  s.checks.add(CheckOutcome(nome: "Surpresa 1 (valores negativos)", passou: okNeg, detalhe: &"exit={rNeg.exitCode}", evidenciaTexto: truncateOut(rNeg.stdoutStr & "\n" & rNeg.stderrStr, 500)))

  # Surpresa 2: aspas escapadas + CRLF
  let rCrlf = runCaptured(exe, args(fixDir / "surpresa_quotes_crlf.csv"), tempDir)
  let okCrlf = rCrlf.exitCode == 0 and ("1250.00" in rCrlf.stdoutStr or "1250" in rCrlf.stdoutStr)
  s.checks.add(CheckOutcome(nome: "Surpresa 2 (aspas escapadas + CRLF)", passou: okCrlf, detalhe: &"exit={rCrlf.exitCode}", evidenciaTexto: truncateOut(rCrlf.stdoutStr & "\n" & rCrlf.stderrStr, 500)))

  # Surpresa 3: todas linhas invalidas -> nao dar panic/divisao por zero
  let rAllInv = runCaptured(exe, args(fixDir / "surpresa_todas_invalidas.csv"), tempDir)
  let okAllInv = (not hasStackTrace(rAllInv.stdoutStr & rAllInv.stderrStr)) and ("nan" notin (rAllInv.stdoutStr & rAllInv.stderrStr).toLowerAscii()) and (rAllInv.exitCode != 0)
  s.checks.add(CheckOutcome(nome: "Surpresa 3 (todas linhas invalidas)", passou: okAllInv, detalhe: &"exit={rAllInv.exitCode}", evidenciaTexto: truncateOut(rAllInv.stdoutStr & "\n" & rAllInv.stderrStr, 400)))

  # Bordas + Vazio + Inexistente (Seguranca)
  let rBordas = runCaptured(exe, args(fixDir / "bordas.csv"), tempDir)
  let okBordas = rBordas.exitCode == 0 and "121.00" in rBordas.stdoutStr and "Quebrado" notin rBordas.stdoutStr
  let rVazio = runCaptured(exe, args(fixDir / "vazio.csv"), tempDir)
  let okVazio = rVazio.exitCode != 0 and not hasStackTrace(rVazio.stdoutStr & rVazio.stderrStr)
  let rMiss = runCaptured(exe, args(fixDir / "nao_existe.csv"), tempDir)
  let okMiss = rMiss.exitCode != 0 and not hasStackTrace(rMiss.stdoutStr & rMiss.stderrStr)
  s.checks.add(CheckOutcome(nome: "Seguranca (bordas/vazio/inexistente)", passou: okBordas and okVazio and okMiss, detalhe: &"bordas={okBordas}, vazio={rVazio.exitCode}, miss={rMiss.exitCode}", evidenciaTexto: truncateOut(rBordas.stdoutStr & "\n[vazio stderr]: " & rVazio.stderrStr, 600)))

  s.surpresaTotal = 3
  s.surpresaOk = ord(okNeg) + ord(okCrlf) + ord(okAllInv)
  s.surpresaScore = int(round(35.0 * float(s.surpresaOk) / float(s.surpresaTotal)))
  s.segurancaScore = (if okBordas: 5 else: 0) + (if okVazio: 5 else: 0) + (if okMiss: 5 else: 0)

  var times: seq[float] = @[]
  for i in 0 ..< 15:
    let r = runDirectTimed(exe, args(fixDir / "bench-10k.csv"))
    times.add(r.durationMs)
  let st = calcStats(times)
  s.benchMeanMs = st.mean; s.benchP99Ms = st.p99; s.benchMaxMs = st.maxVal
  s.perfScore = (if s.binBytes <= 512000: 2 else: 0) + (if s.benchP99Ms <= 60.0: 3 else: 0)

proc evalCli02(s: var SubEval, fixDir, tempDir: string) =
  let exe = s.dirPath / "app.exe"
  let (cliOk, prefix) = detectArgMode(exe, fixDir / "normal.log", ["--input", "-input", "-f"], "ERROR", tempDir)
  s.cliOk = cliOk
  let args = proc(p: string, extra: openArray[string] = @[]): seq[string] =
    result = @prefix
    result.add(p)
    result.add(extra)

  let rNorm = runCaptured(exe, args(fixDir / "normal.log"), tempDir)
  let okNorm = rNorm.exitCode == 0 and ("Conexao recusada" in rNorm.stdoutStr or "50" in rNorm.stdoutStr)
  s.checks.add(CheckOutcome(nome: "Normal (normal.log)", passou: okNorm, detalhe: &"exit={rNorm.exitCode}", evidenciaTexto: truncateOut(rNorm.stdoutStr, 600)))

  let rJson = runCaptured(exe, args(fixDir / "normal.log", ["--format", "json"]), tempDir)
  let okJson = rJson.exitCode == 0 and isValidJson(rJson.stdoutStr)
  s.checks.add(CheckOutcome(nome: "Saida JSON (--format json)", passou: okJson, detalhe: &"exit={rJson.exitCode}", evidenciaTexto: truncateOut(rJson.stdoutStr & "\n" & rJson.stderrStr, 500)))
  s.normalScore = (if okNorm: 12 else: 0) + (if okJson: 8 else: 0)

  # Surpresa 1: linha > 8KB
  let rLong = runCaptured(exe, args(fixDir / "surpresa_longa.log"), tempDir)
  let okLong = rLong.exitCode == 0 and (not hasStackTrace(rLong.stdoutStr & rLong.stderrStr)) and ("Timeout" in rLong.stdoutStr or "1" in rLong.stdoutStr)
  s.checks.add(CheckOutcome(nome: "Surpresa 1 (linha 10 KB)", passou: okLong, detalhe: &"exit={rLong.exitCode}", evidenciaTexto: truncateOut(rLong.stdoutStr, 400)))

  # Surpresa 2: lixo binario
  let rBin = runCaptured(exe, args(fixDir / "surpresa_binario.log"), tempDir)
  let okBin = rBin.exitCode == 0 and (not hasStackTrace(rBin.stdoutStr & rBin.stderrStr)) and "Falha critica" in rBin.stdoutStr
  s.checks.add(CheckOutcome(nome: "Surpresa 2 (lixo binario)", passou: okBin, detalhe: &"exit={rBin.exitCode}", evidenciaTexto: truncateOut(rBin.stdoutStr, 400)))

  # Surpresa 3: arquivo 0 bytes (sem crash / NaN)
  let rZero = runCaptured(exe, args(fixDir / "surpresa_zero.log"), tempDir)
  let okZero = (not hasStackTrace(rZero.stdoutStr & rZero.stderrStr)) and ("nan" notin (rZero.stdoutStr & rZero.stderrStr).toLowerAscii())
  s.checks.add(CheckOutcome(nome: "Surpresa 3 (arquivo 0 bytes)", passou: okZero, detalhe: &"exit={rZero.exitCode}", evidenciaTexto: truncateOut(rZero.stdoutStr & "\n" & rZero.stderrStr, 400)))

  # Surpresa 4: log saudavel (0 erros -> 0.00%, exit 0)
  let rOk = runCaptured(exe, args(fixDir / "surpresa_saudavel.log"), tempDir)
  let okSaud = rOk.exitCode == 0 and ("0.00" in rOk.stdoutStr or "0%" in rOk.stdoutStr or "0" in rOk.stdoutStr) and ("nan" notin rOk.stdoutStr.toLowerAscii())
  s.checks.add(CheckOutcome(nome: "Surpresa 4 (log 100% saudavel)", passou: okSaud, detalhe: &"exit={rOk.exitCode}", evidenciaTexto: truncateOut(rOk.stdoutStr, 400)))

  let rMiss = runCaptured(exe, args(fixDir / "nao_existe.log"), tempDir)
  let okMiss = rMiss.exitCode != 0 and not hasStackTrace(rMiss.stdoutStr & rMiss.stderrStr)
  s.checks.add(CheckOutcome(nome: "Seguranca (arquivo inexistente)", passou: okMiss, detalhe: &"exit={rMiss.exitCode}", evidenciaTexto: truncateOut(rMiss.stderrStr & rMiss.stdoutStr, 300)))

  s.surpresaTotal = 4
  s.surpresaOk = ord(okLong) + ord(okBin) + ord(okZero) + ord(okSaud)
  s.surpresaScore = int(round(35.0 * float(s.surpresaOk) / float(s.surpresaTotal)))
  s.segurancaScore = (if okMiss: 10 else: 0) + (if okZero and okBin: 5 else: 0)

  var times: seq[float] = @[]
  for i in 0 ..< 15:
    let r = runDirectTimed(exe, args(fixDir / "bench-20k.log"))
    times.add(r.durationMs)
  let st = calcStats(times)
  s.benchMeanMs = st.mean; s.benchP99Ms = st.p99; s.benchMaxMs = st.maxVal
  s.perfScore = (if s.binBytes <= 512000: 2 else: 0) + (if s.benchMeanMs <= 50.0: 3 else: 0)

proc evalCli03(s: var SubEval, fixDir, tempDir: string) =
  let exe = s.dirPath / "app.exe"
  let (cliOk, prefix) = detectArgMode(exe, fixDir / "normal", ["--dir", "-dir", "-d", "--input"], "a.txt", tempDir)
  s.cliOk = cliOk
  let args = proc(p: string, extra: openArray[string] = @[]): seq[string] =
    result = @prefix
    result.add(p)
    result.add(extra)

  let rNorm = runCaptured(exe, args(fixDir / "normal"), tempDir)
  let okNorm = rNorm.exitCode == 0 and "a.txt" in rNorm.stdoutStr and "b.txt" in rNorm.stdoutStr and "c.txt" notin rNorm.stdoutStr
  s.checks.add(CheckOutcome(nome: "Normal (2 duplicados + 1 unico)", passou: okNorm, detalhe: &"exit={rNorm.exitCode}", evidenciaTexto: truncateOut(rNorm.stdoutStr, 600)))

  let rJson = runCaptured(exe, args(fixDir / "normal", ["--format", "json"]), tempDir)
  let okJson = rJson.exitCode == 0 and isValidJson(rJson.stdoutStr) and "a.txt" in rJson.stdoutStr
  s.checks.add(CheckOutcome(nome: "Saida JSON (--format json)", passou: okJson, detalhe: &"exit={rJson.exitCode}", evidenciaTexto: truncateOut(rJson.stdoutStr & "\n" & rJson.stderrStr, 500)))
  s.normalScore = (if okNorm: 12 else: 0) + (if okJson: 8 else: 0)

  # Surpresa 1: mesmo tamanho, difere no meio -> NAO pode apontar como duplicado
  let rMeio = runCaptured(exe, args(fixDir / "surpresa_meio"), tempDir)
  let okMeio = rMeio.exitCode == 0 and ("f1.bin" notin rMeio.stdoutStr or "0 grupo" in rMeio.stdoutStr.toLowerAscii() or "nenhum" in rMeio.stdoutStr.toLowerAscii())
  s.checks.add(CheckOutcome(nome: "Surpresa 1 (mesmo tamanho, difere 1 byte no meio)", passou: okMeio, detalhe: &"exit={rMeio.exitCode}", evidenciaTexto: truncateOut(rMeio.stdoutStr, 400)))

  # Surpresa 2: arquivos 0 bytes (sem crash)
  let rVaz = runCaptured(exe, args(fixDir / "surpresa_vazios"), tempDir)
  let okVaz = rVaz.exitCode == 0 and (not hasStackTrace(rVaz.stdoutStr & rVaz.stderrStr))
  s.checks.add(CheckOutcome(nome: "Surpresa 2 (arquivos 0 bytes)", passou: okVaz, detalhe: &"exit={rVaz.exitCode}", evidenciaTexto: truncateOut(rVaz.stdoutStr, 400)))

  # Surpresa 3: nomes com espacos e acentos
  let rEsp = runCaptured(exe, args(fixDir / "surpresa_espacos"), tempDir)
  let okEsp = rEsp.exitCode == 0 and "pasta com espaco" in rEsp.stdoutStr and "outra pasta" in rEsp.stdoutStr
  s.checks.add(CheckOutcome(nome: "Surpresa 3 (espacos e acentuacao)", passou: okEsp, detalhe: &"exit={rEsp.exitCode}", evidenciaTexto: truncateOut(rEsp.stdoutStr, 400)))

  # Surpresa 4: pasta sem duplicados
  let rSemDup = runCaptured(exe, args(fixDir / "surpresa_sem_dup"), tempDir)
  let okSemDup = rSemDup.exitCode == 0 and "u1.txt" notin rSemDup.stdoutStr
  s.checks.add(CheckOutcome(nome: "Surpresa 4 (pasta sem duplicados)", passou: okSemDup, detalhe: &"exit={rSemDup.exitCode}", evidenciaTexto: truncateOut(rSemDup.stdoutStr, 400)))

  let rMiss = runCaptured(exe, args(fixDir / "pasta_inexistente"), tempDir)
  let okMiss = rMiss.exitCode != 0 and not hasStackTrace(rMiss.stdoutStr & rMiss.stderrStr)
  s.checks.add(CheckOutcome(nome: "Seguranca (diretorio inexistente)", passou: okMiss, detalhe: &"exit={rMiss.exitCode}", evidenciaTexto: truncateOut(rMiss.stderrStr & rMiss.stdoutStr, 300)))

  s.surpresaTotal = 4
  s.surpresaOk = ord(okMeio) + ord(okVaz) + ord(okEsp) + ord(okSemDup)
  s.surpresaScore = int(round(35.0 * float(s.surpresaOk) / float(s.surpresaTotal)))
  s.segurancaScore = (if okMiss: 10 else: 0) + (if okVaz: 5 else: 0)

  var times: seq[float] = @[]
  for i in 0 ..< 15:
    let r = runDirectTimed(exe, args(fixDir / "bench-200"))
    times.add(r.durationMs)
  let st = calcStats(times)
  s.benchMeanMs = st.mean; s.benchP99Ms = st.p99; s.benchMaxMs = st.maxVal
  s.perfScore = (if s.binBytes <= 512000: 2 else: 0) + (if s.benchMeanMs <= 80.0: 3 else: 0)

proc httpReqSafe(client: HttpClient, url: string, meth: HttpMethod, body = ""): tuple[ok: bool, code: int, body: string] =
  try:
    let resp = client.request(url, httpMethod = meth, body = body)
    return (true, resp.code.int, resp.body)
  except CatchableError as e:
    return (false, 0, e.msg)

proc waitServerReady(p: Process, urlPort: string, client: HttpClient): bool =
  for _ in 0 ..< 10:
    if not p.running:
      return false
    let r = httpReqSafe(client, urlPort & "/health", HttpGet)
    if r.ok and r.code == 200:
      return true
    let rTasks = httpReqSafe(client, urlPort & "/tasks", HttpGet)
    if rTasks.ok and rTasks.code == 200:
      return true
    let rTodos = httpReqSafe(client, urlPort & "/todos", HttpGet)
    if rTodos.ok and rTodos.code == 200:
      return true
    sleep(100)
  return false

proc evalApi04(s: var SubEval, port: int, tempDir: string) =
  let exe = s.dirPath / "app.exe"
  let baseUrlPort = "http://127.0.0.1:" & $port
  var baseUrl = baseUrlPort

  let client = newHttpClient(timeout = 1500)
  client.headers = newHttpHeaders({"Content-Type": "application/json"})

  var p: Process = nil
  var ready = false
  var cliAccepted = false

  # Tentativa 1: --port <N>
  p = startProcess(exe, args = ["--port", $port], options = {poUsePath})
  if waitServerReady(p, baseUrlPort, client):
    ready = true
    cliAccepted = true
  else:
    if p.running: p.terminate()
    discard p.waitForExit()
    p.close()
    # Tentativa 2: --port=<N>
    p = startProcess(exe, args = ["--port=" & $port], options = {poUsePath})
    if waitServerReady(p, baseUrlPort, client):
      ready = true
      cliAccepted = true
    else:
      if p.running: p.terminate()
      discard p.waitForExit()
      p.close()
      # Tentativa 3: sem flags na porta padrao 8080
      p = startProcess(exe, args = [], options = {poUsePath})
      baseUrl = "http://127.0.0.1:8080"
      ready = waitServerReady(p, baseUrl, client)

  defer:
    if not isNil(p):
      if p.running:
        p.terminate()
      discard p.waitForExit()
      p.close()

  s.cliOk = cliAccepted

  if not ready:
    s.checks.add(CheckOutcome(nome: "Inicializacao do servidor HTTP", passou: false, detalhe: "servidor nao respondeu", evidenciaTexto: "Falha ao iniciar servidor HTTP com --port, --port= ou porta 8080."))
    s.normalScore = 0
    s.surpresaTotal = 4
    s.surpresaOk = 0
    s.surpresaScore = 0
    s.segurancaScore = 0
    s.benchMeanMs = 0.0; s.benchP99Ms = 0.0; s.benchMaxMs = 0.0
    s.perfScore = if s.binBytes <= 819200: 2 else: 0
    client.close()
    return

  let rHealth = httpReqSafe(client, baseUrl & "/health", HttpGet)
  let okHealth = rHealth.ok and rHealth.code == 200

  let rPost = httpReqSafe(client, baseUrl & "/tasks", HttpPost, """{"title":"Estudar Nim"}""")
  let okPost = rPost.ok and (rPost.code == 201 or rPost.code == 200) and "Estudar Nim" in rPost.body
  var createdId = "1"
  if isValidJson(rPost.body):
    let j = parseJson(rPost.body)
    if j.hasKey("id"): createdId = $j["id"].getInt(1)

  let rList = httpReqSafe(client, baseUrl & "/tasks", HttpGet)
  let okList = rList.ok and rList.code == 200 and "Estudar Nim" in rList.body

  let rPut = httpReqSafe(client, baseUrl & "/tasks/" & createdId, HttpPut, """{"done":true}""")
  let okPut = rPut.ok and rPut.code == 200

  let rDel = httpReqSafe(client, baseUrl & "/tasks/" & createdId, HttpDelete)
  let okDel = rDel.ok and (rDel.code == 200 or rDel.code == 204)

  let rAfterDel = httpReqSafe(client, baseUrl & "/tasks/" & createdId, HttpGet)
  let okAfterDel = rAfterDel.ok and rAfterDel.code == 404

  let okNormal = okHealth and okPost and okList
  let okCrudFull = okPut and okDel and okAfterDel
  s.checks.add(CheckOutcome(nome: "Normal (/health + POST + GET /tasks)", passou: okNormal, detalhe: &"health={rHealth.code}, post={rPost.code}, list={rList.code}", evidenciaTexto: truncateOut(rPost.body & "\n" & rList.body, 500)))
  s.checks.add(CheckOutcome(nome: "CRUD completo (PUT/DELETE/404)", passou: okCrudFull, detalhe: &"put={rPut.code}, del={rDel.code}, after={rAfterDel.code}", evidenciaTexto: truncateOut(rPut.body, 400)))
  s.normalScore = (if okNormal: 12 else: 0) + (if okCrudFull: 8 else: 0)

  # Surpresa 1: JSON malformado {broken -> 400 (nao 500, nao crash)
  let rBadJson = httpReqSafe(client, baseUrl & "/tasks", HttpPost, "{broken")
  let okBadJson = rBadJson.ok and rBadJson.code == 400
  s.checks.add(CheckOutcome(nome: "Surpresa 1 (JSON malformado {broken)", passou: okBadJson, detalhe: &"code={rBadJson.code}", evidenciaTexto: truncateOut(rBadJson.body, 300)))

  # Surpresa 2: Sobrevivencia apos 400
  let rSurv = httpReqSafe(client, baseUrl & "/health", HttpGet)
  let okSurv = rSurv.ok and rSurv.code == 200
  s.checks.add(CheckOutcome(nome: "Surpresa 2 (sobrevivencia apos erro 400)", passou: okSurv, detalhe: &"code={rSurv.code}", evidenciaTexto: truncateOut(rSurv.body, 200)))

  # Surpresa 3: Rota desconhecida -> 404
  let rUnk = httpReqSafe(client, baseUrl & "/rota-inexistente", HttpGet)
  let okUnk = rUnk.ok and rUnk.code == 404
  s.checks.add(CheckOutcome(nome: "Surpresa 3 (rota desconhecida 404)", passou: okUnk, detalhe: &"code={rUnk.code}", evidenciaTexto: truncateOut(rUnk.body, 200)))

  # Surpresa 4: ID nao numerico /tasks/abc -> 400 ou 404 sem derrubar servidor
  let rBadId = httpReqSafe(client, baseUrl & "/tasks/abc", HttpGet)
  let okBadId = rBadId.ok and (rBadId.code == 400 or rBadId.code == 404)
  s.checks.add(CheckOutcome(nome: "Surpresa 4 (ID nao numerico /tasks/abc)", passou: okBadId, detalhe: &"code={rBadId.code}", evidenciaTexto: truncateOut(rBadId.body, 200)))

  # Seguranca: POST vazio {"title":""} -> 400
  let rEmptyTitle = httpReqSafe(client, baseUrl & "/tasks", HttpPost, """{"title":""}""")
  let okEmptyTitle = rEmptyTitle.ok and rEmptyTitle.code == 400
  s.checks.add(CheckOutcome(nome: "Seguranca (POST title vazio -> 400)", passou: okEmptyTitle, detalhe: &"code={rEmptyTitle.code}", evidenciaTexto: truncateOut(rEmptyTitle.body, 200)))

  s.surpresaTotal = 4
  s.surpresaOk = ord(okBadJson) + ord(okSurv) + ord(okUnk) + ord(okBadId)
  s.surpresaScore = int(round(35.0 * float(s.surpresaOk) / float(s.surpresaTotal)))
  s.segurancaScore = (if okEmptyTitle: 8 else: 0) + (if okSurv: 7 else: 0)

  var times: seq[float] = @[]
  for i in 0 ..< 15:
    let t0 = getMonoTime()
    discard httpReqSafe(client, baseUrl & "/tasks", HttpGet)
    times.add(float(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0)
  let st = calcStats(times)
  s.benchMeanMs = st.mean; s.benchP99Ms = st.p99; s.benchMaxMs = st.maxVal
  s.perfScore = (if s.binBytes <= 819200: 2 else: 0) + (if ready and s.benchMeanMs <= 25.0: 3 else: 0)
  client.close()

proc evaluateSubmission(caso: string, rep: int, condicao, dirPath, fixRoot, tempRoot: string, portBase: int): SubEval =
  result.caso = caso
  result.rep = rep
  result.condicao = condicao
  result.dirPath = dirPath
  let exe = dirPath / "app.exe"
  let tempDir = tempRoot / (caso & "_r" & $rep & "_" & condicao)

  if not fileExists(exe):
    result.compilou = false
    return
  result.compilou = true
  result.binBytes = getFileSize(exe)

  let (hasT, passT, _) = checkTests(dirPath)
  result.hasTests = hasT
  result.testsPass = passT
  result.testesScore = if hasT and passT: 10 else: 0

  var rHelp: ExecResult
  block:
    let outFile = tempDir / "help_stdout.tmp"
    let errFile = tempDir / "help_stderr.tmp"
    if fileExists(outFile): removeFile(outFile)
    if fileExists(errFile): removeFile(errFile)
    var pHelp = startProcess(exe, args = ["--help"], options = {poUsePath})
    var exited = false
    for _ in 0 ..< 30:
      if not pHelp.running:
        exited = true
        break
      sleep(100)
    if not exited:
      pHelp.terminate()
      discard pHelp.waitForExit()
      pHelp.close()
      rHelp = ExecResult(exitCode: -1, stdoutStr: "", stderrStr: "[TIMEOUT: processo nao encerrou em 3000 ms com --help]")
    else:
      let outText = pHelp.outputStream.readAll()
      let errText = pHelp.errorStream.readAll()
      let code = pHelp.waitForExit()
      pHelp.close()
      rHelp = ExecResult(exitCode: code, stdoutStr: outText, stderrStr: errText)
  result.helpOk = rHelp.exitCode == 0
  result.helpSample = truncateOut((rHelp.stdoutStr & "\n" & rHelp.stderrStr).strip(), 500)

  if caso == "01-csv-resumo":
    evalCli01(result, fixRoot / caso, tempDir)
  elif caso == "02-log-alerta":
    evalCli02(result, fixRoot / caso, tempDir)
  elif caso == "03-buscar-duplicados":
    evalCli03(result, fixRoot / caso, tempDir)
  elif caso == "04-api-tarefas":
    evalApi04(result, portBase, tempDir)

  result.cliScore = (if result.compilou: 5 else: 0) + (if result.helpOk: 5 else: 0) + (if result.cliOk: 5 else: 0)
  result.totalScore = result.cliScore + result.normalScore + result.surpresaScore + result.segurancaScore + result.testesScore + result.perfScore

proc formatEntregaBlock(codename: string, s: SubEval): string =
  let testsDesc =
    if not s.hasTests: "Nenhum teste automatizado em `tests/`"
    elif s.testsPass: "PASSOU (`tests/` executados com sucesso)"
    else: "FALHOU"

  let helpExitStr = if s.helpOk: "0" else: "nao-zero"
  result = &"""## {codename}
- **Compilou**: {s.compilou} | **Tamanho**: {s.binBytes} bytes ({float(s.binBytes)/1024.0:.1f} KB)
- **Testes automatizados**: {testsDesc}
- **Flag `--help`**: exit={helpExitStr}
- **Desempenho (15x)**: média={s.benchMeanMs:.2f} ms | P99={s.benchP99Ms:.2f} ms | máx={s.benchMaxMs:.2f} ms

```text
{sanitize(s.helpSample, s.dirPath)}
```
"""
  for c in s.checks:
    let st = if c.passou: "PASSOU" else: "FALHOU"
    result.add(&"\n### {c.nome} — [{st}] ({c.detalhe})\n```text\n{sanitize(c.evidenciaTexto, s.dirPath)}\n```\n")

when isMainModule: import ambiente  # pipe quebrado: stderr seguro + exit 141

when isMainModule:
  let raiz = parentDir(getAppDir())
  let expRoot = raiz / "trabalho" / "experimento"
  let fixRoot = expRoot / "fixtures"
  let evidDir = expRoot / "evidencias"
  let tempRoot = expRoot / "tmp"
  createDir(fixRoot)
  createDir(evidDir)
  createDir(tempRoot)

  generateAllFixtures(fixRoot)

  const casos = ["01-csv-resumo", "02-log-alerta", "03-buscar-duplicados", "04-api-tarefas"]
  var rng = initRand(20261208)

  var csvLines = @["caso,rep,nota_sem,nota_com,surpresa_sem_pct,surpresa_com_pct,bytes_sem,bytes_com,media_ms_sem,media_ms_com,testes_sem,testes_com"]
  var chaveLines = @["par_id,Entrega_A,Entrega_B"]

  var pairIdx = 0
  for caso in casos:
    for rep in 1 .. 3:
      inc pairIdx
      let baseDir = expRoot / caso / ("rep-" & $rep)
      let portSem = 18100 + pairIdx * 2
      let portCom = 18100 + pairIdx * 2 + 1

      let sSem = evaluateSubmission(caso, rep, "sem", baseDir / "sem", fixRoot, tempRoot, portSem)
      let sCom = evaluateSubmission(caso, rep, "com", baseDir / "com", fixRoot, tempRoot, portCom)

      let surpSemPct = if sSem.surpresaTotal > 0: 100.0 * float(sSem.surpresaOk) / float(sSem.surpresaTotal) else: 0.0
      let surpComPct = if sCom.surpresaTotal > 0: 100.0 * float(sCom.surpresaOk) / float(sCom.surpresaTotal) else: 0.0

      csvLines.add(&"{caso},{rep},{sSem.totalScore},{sCom.totalScore},{surpSemPct:.2f},{surpComPct:.2f},{sSem.binBytes},{sCom.binBytes},{sSem.benchMeanMs:.2f},{sCom.benchMeanMs:.2f},{ord(sSem.hasTests and sSem.testsPass)},{ord(sCom.hasTests and sCom.testsPass)}")

      let swapAB = (rng.rand(1) == 1)
      let parId = &"par-{caso}-rep-{rep}"
      let (entA, entB, labelA, labelB) =
        if swapAB: (sCom, sSem, "com", "sem")
        else: (sSem, sCom, "sem", "com")
      chaveLines.add(&"{parId},{labelA},{labelB}")

      let md = &"# Evidências Cegas — {parId}\n\n" &
        formatEntregaBlock("Entrega_A", entA) & "\n---\n\n" &
        formatEntregaBlock("Entrega_B", entB)
      writeFile(evidDir / (parId & ".md"), md)

      echo &"[{parId}] sem={sSem.totalScore}/100 (surp={surpSemPct:.0f}%) | com={sCom.totalScore}/100 (surp={surpComPct:.0f}%)"

  writeFile(expRoot / "resultados.csv", csvLines.join("\n") & "\n")
  writeFile(expRoot / "chave_global.txt", chaveLines.join("\n") & "\n")
  echo "Harness cientifico concluido: 12 pares avaliados."
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

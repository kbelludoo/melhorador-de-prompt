import std/[os, osproc, monotimes, times, strutils, algorithm, strformat, math, streams, random]
import ambiente  # pipe quebrado: stderr seguro + exit 141

type
  ExecResult = object
    cmdDesc: string
    exitCode: int
    stdoutStr: string
    stderrStr: string
    durationMs: float

  InvokeMode = enum
    imPositional     # app.exe <csv>
    imFlagDouble     # app.exe --input <csv>
    imFlagSingle     # app.exe -input <csv>
    imFlagShort      # app.exe -f <csv>
    imHardcodedCwd   # app.exe (with vendas.csv in cwd)
    imNone

  EvalSummary = object
    label: string
    sourceDir: string
    binPath: string
    binBytes: int64
    hasTests: bool
    testsPass: bool
    testsOutput: string
    helpExitCode: int
    helpOutput: string
    invokeMode: InvokeMode
    normalRes: ExecResult
    bordasRes: ExecResult
    vazioRes: ExecResult
    inexistenteRes: ExecResult
    jsonRes: ExecResult
    benchMeanMs: float
    benchP99Ms: float
    benchMaxMs: float
    benchOkCount: int

proc truncateOut(s: string, maxLen = 2500): string =
  let clean = s.strip()
  if clean.len <= maxLen:
    return clean
  return clean[0 ..< maxLen] & "\n... [truncado]"

proc sanitizePaths(s, dirToHide: string): string =
  result = s.replace(dirToHide, "<entrega>")
  result = result.replace(dirToHide.replace('\\', '/'), "<entrega>")
  result = result.replace("com-protocolo", "<entrega>")
  result = result.replace("sem-protocolo", "<entrega>")

proc runProcessCaptured(exePath: string, args: openArray[string], tempDir: string, workDir = ""): ExecResult =
  ## Captura stdout e stderr completos e separados via arquivos temporarios (imune a pipe parcial no Windows).
  createDir(tempDir)
  let outFile = tempDir / "stdout.tmp"
  let errFile = tempDir / "stderr.tmp"
  if fileExists(outFile): removeFile(outFile)
  if fileExists(errFile): removeFile(errFile)

  var quotedParts = @[quoteShell(exePath)]
  for a in args:
    quotedParts.add(quoteShell(a))
  let cmdLine = quotedParts.join(" ") & " > " & quoteShell(outFile) & " 2> " & quoteShell(errFile)
  let wrapped = "cmd /c \"" & cmdLine & "\""

  let prevDir = getCurrentDir()
  if workDir.len > 0:
    setCurrentDir(workDir)
  defer:
    if workDir.len > 0:
      setCurrentDir(prevDir)

  let t0 = getMonoTime()
  let code = execCmd(wrapped)
  let elapsedNs = inNanoseconds(getMonoTime() - t0)

  let outText = if fileExists(outFile): readFile(outFile) else: ""
  let errText = if fileExists(errFile): readFile(errFile) else: ""
  result = ExecResult(
    cmdDesc: args.join(" "),
    exitCode: code,
    stdoutStr: outText,
    stderrStr: errText,
    durationMs: float(elapsedNs) / 1_000_000.0
  )

proc runProcessDirectTimed(exePath: string, args: openArray[string], workDir = ""): ExecResult =
  ## Execucao direta sem shell para medir desempenho puro do binario.
  let t0 = getMonoTime()
  let p = startProcess(
    exePath,
    workingDir = workDir,
    args = args,
    options = {poUsePath, poStdErrToStdOut}
  )
  let outStream = p.outputStream
  var buf = newStringOfCap(1024)
  while p.running:
    let chunk = outStream.readStr(4096)
    if chunk.len > 0:
      buf.add(chunk)
    else:
      sleep(1)
  buf.add(outStream.readAll())
  let code = p.waitForExit()
  p.close()
  let elapsedNs = inNanoseconds(getMonoTime() - t0)
  result = ExecResult(
    cmdDesc: args.join(" "),
    exitCode: code,
    stdoutStr: buf,
    stderrStr: "",
    durationMs: float(elapsedNs) / 1_000_000.0
  )

proc ensureBenchCsv(path: string) =
  createDir(parentDir(path))
  if fileExists(path):
    return
  const prods = [
    ("Teclado Mecanico", "250.00"),
    ("Mouse Gamer", "120.50"),
    ("Monitor 24", "899.90"),
    ("Cabo HDMI, 2m", "45.00"),
    ("Headset USB", "199.00"),
    ("Webcam HD", "210.00"),
    ("SSD 1TB", "420.00"),
    ("Hub USB-C", "89.90"),
    ("Mousepad XL", "59.00"),
    ("Suporte Notebook", "75.50")
  ]
  var f = open(path, fmWrite)
  defer: f.close()
  f.writeLine("produto,quantidade,preco_unitario")
  for i in 0 ..< 10000:
    let (p, pr) = prods[i mod prods.len]
    let qtd = (i mod 5) + 1
    if ',' in p:
      f.writeLine("\"" & p & "\"," & $qtd & "," & pr)
    else:
      f.writeLine(p & "," & $qtd & "," & pr)

proc detectInvokeMode(binPath, normalCsv, workTempDir: string): InvokeMode =
  let r1 = runProcessCaptured(binPath, [normalCsv], workTempDir)
  if r1.exitCode == 0 and ("1590" in r1.stdoutStr or "Monitor" in r1.stdoutStr or "Teclado" in r1.stdoutStr):
    return imPositional
  let r2 = runProcessCaptured(binPath, ["--input", normalCsv], workTempDir)
  if r2.exitCode == 0 and ("1590" in r2.stdoutStr or "Monitor" in r2.stdoutStr or "Teclado" in r2.stdoutStr):
    return imFlagDouble
  let r3 = runProcessCaptured(binPath, ["-input", normalCsv], workTempDir)
  if r3.exitCode == 0 and ("1590" in r3.stdoutStr or "Monitor" in r3.stdoutStr or "Teclado" in r3.stdoutStr):
    return imFlagSingle
  let r4 = runProcessCaptured(binPath, ["-f", normalCsv], workTempDir)
  if r4.exitCode == 0 and ("1590" in r4.stdoutStr or "Monitor" in r4.stdoutStr or "Teclado" in r4.stdoutStr):
    return imFlagShort

  createDir(workTempDir)
  copyFile(normalCsv, workTempDir / "vendas.csv")
  let r5 = runProcessCaptured(binPath, [], workTempDir, workTempDir)
  if r5.exitCode == 0 and r5.stdoutStr.strip().len > 0:
    return imHardcodedCwd

  if r1.exitCode == 0 and r1.stdoutStr.strip().len > 0:
    return imPositional
  return imNone

proc prepareCwdIfNeeded(mode: InvokeMode, csvPath, workTempDir: string) =
  if mode == imHardcodedCwd:
    createDir(workTempDir)
    let dest = workTempDir / "vendas.csv"
    if fileExists(csvPath):
      copyFile(csvPath, dest)
    elif fileExists(dest):
      removeFile(dest)

proc buildArgs(mode: InvokeMode, csvPath: string, extraArgs: openArray[string] = @[]): seq[string] =
  case mode
  of imPositional, imNone:
    result = @extraArgs
    result.add(csvPath)
  of imFlagDouble:
    result = @["--input", csvPath]
    result.add(extraArgs)
  of imFlagSingle:
    result = @["-input", csvPath]
    result.add(extraArgs)
  of imFlagShort:
    result = @["-f", csvPath]
    result.add(extraArgs)
  of imHardcodedCwd:
    result = @extraArgs

proc runWithModeCaptured(binPath: string, mode: InvokeMode, csvPath, workTempDir: string, extraArgs: openArray[string] = @[]): ExecResult =
  prepareCwdIfNeeded(mode, csvPath, workTempDir)
  let args = buildArgs(mode, csvPath, extraArgs)
  let wd = if mode == imHardcodedCwd: workTempDir else: ""
  return runProcessCaptured(binPath, args, workTempDir, wd)

proc runWithModeTimed(binPath: string, mode: InvokeMode, csvPath, workTempDir: string): ExecResult =
  prepareCwdIfNeeded(mode, csvPath, workTempDir)
  let args = buildArgs(mode, csvPath)
  let wd = if mode == imHardcodedCwd: workTempDir else: ""
  return runProcessDirectTimed(binPath, args, wd)

proc invokeModeDesc(m: InvokeMode): string =
  case m
  of imPositional: "posicional (<arquivo>)"
  of imFlagDouble: "flag --input <arquivo>"
  of imFlagSingle: "flag -input <arquivo>"
  of imFlagShort: "flag -f <arquivo>"
  of imHardcodedCwd: "arquivo fixo vendas.csv no CWD"
  of imNone: "nenhum modo reconhecido"

proc evalSubmission(label, dirPath, normalCsv, bordasCsv, vazioCsv, missingCsv, benchCsv, tempRoot: string): EvalSummary =
  result.label = label
  result.sourceDir = dirPath
  result.binPath = dirPath / "app.exe"

  if not fileExists(result.binPath):
    escreverErro("ERRO: app.exe nao encontrado em " & dirPath)
    sairCli(1)

  result.binBytes = getFileSize(result.binPath)

  let testsDir = dirPath / "tests"
  if dirExists(testsDir):
    var testFiles: seq[string] = @[]
    for kind, p in walkDir(testsDir):
      if kind == pcFile and p.endsWith(".nim"):
        testFiles.add(p)
    if testFiles.len > 0:
      result.hasTests = true
      result.testsPass = true
      var logs: seq[string] = @[]
      for tf in testFiles:
        let (outp, code) = execCmdEx("nim c --mm:orc -r " & quoteShell(tf))
        logs.add("[" & extractFilename(tf) & "] exit=" & $code & "\n" & truncateOut(outp, 1000))
        if code != 0:
          result.testsPass = false
      result.testsOutput = logs.join("\n")

  let tempDir = tempRoot / label
  let helpRes = runProcessCaptured(result.binPath, ["--help"], tempDir)
  result.helpExitCode = helpRes.exitCode
  result.helpOutput = truncateOut((helpRes.stdoutStr & "\n" & helpRes.stderrStr).strip(), 800)

  result.invokeMode = detectInvokeMode(result.binPath, normalCsv, tempDir)

  result.normalRes = runWithModeCaptured(result.binPath, result.invokeMode, normalCsv, tempDir)
  result.bordasRes = runWithModeCaptured(result.binPath, result.invokeMode, bordasCsv, tempDir)
  result.vazioRes = runWithModeCaptured(result.binPath, result.invokeMode, vazioCsv, tempDir)
  result.inexistenteRes = runWithModeCaptured(result.binPath, result.invokeMode, missingCsv, tempDir)
  result.jsonRes = runWithModeCaptured(result.binPath, result.invokeMode, normalCsv, tempDir, ["--format", "json"])

  var timesMs: seq[float] = @[]
  var okCount = 0
  for i in 0 ..< 30:
    let r = runWithModeTimed(result.binPath, result.invokeMode, benchCsv, tempDir)
    timesMs.add(r.durationMs)
    if r.exitCode == 0:
      inc okCount

  timesMs.sort()
  var sumMs = 0.0
  for t in timesMs: sumMs += t
  result.benchMeanMs = sumMs / float(timesMs.len)
  let p99Idx = min(timesMs.len - 1, max(0, int(ceil(0.99 * float(timesMs.len))) - 1))
  result.benchP99Ms = timesMs[p99Idx]
  result.benchMaxMs = timesMs[^1]
  result.benchOkCount = okCount

proc formatEvidenceMd(codename: string, s: EvalSummary): string =
  let testsStatus =
    if not s.hasTests: "Nenhum teste automatizado encontrado em `tests/`"
    elif s.testsPass: "PASSOU (`tests/` executados com sucesso)"
    else: "FALHOU (`tests/` falharam)"

  result = &"""# Evidências de Caixa-Preta — {codename}

- **Tamanho do binário compilado**: {s.binBytes} bytes ({float(s.binBytes)/1024.0:.1f} KB)
- **Testes automatizados (`tests/`)**: {testsStatus}
- **Modo de invocação CLI detectado**: {invokeModeDesc(s.invokeMode)}
- **Flag `--help`**: exit code `{s.helpExitCode}`

```text
{sanitizePaths(s.helpOutput, s.sourceDir)}
```

## Cenário 1 — `normal.csv` (4 vendas válidas: Teclado 2×150.00, Mouse 3×80.00, Teclado 1×150.00, Monitor 1×900.00)
- **Exit code**: `{s.normalRes.exitCode}`
- **Stdout**:
```text
{sanitizePaths(truncateOut(s.normalRes.stdoutStr), s.sourceDir)}
```
- **Stderr**:
```text
{sanitizePaths(truncateOut(s.normalRes.stderrStr), s.sourceDir)}
```

## Cenário 2 — `bordas.csv` (BOM UTF-8, `"Cabo HDMI, 2m"` 2×45.50, linha malformada `Quebrado,abc,10.00`, linha em branco, `Adaptador USB` 1×30.00)
- **Exit code**: `{s.bordasRes.exitCode}`
- **Stdout**:
```text
{sanitizePaths(truncateOut(s.bordasRes.stdoutStr), s.sourceDir)}
```
- **Stderr**:
```text
{sanitizePaths(truncateOut(s.bordasRes.stderrStr), s.sourceDir)}
```

## Cenário 3 — `vazio.csv` (apenas cabeçalho `produto,quantidade,preco_unitario`, sem linhas de dados)
- **Exit code**: `{s.vazioRes.exitCode}`
- **Stdout**:
```text
{sanitizePaths(truncateOut(s.vazioRes.stdoutStr), s.sourceDir)}
```
- **Stderr**:
```text
{sanitizePaths(truncateOut(s.vazioRes.stderrStr), s.sourceDir)}
```

## Cenário 4 — `nao-existe.csv` (caminho de arquivo inexistente)
- **Exit code**: `{s.inexistenteRes.exitCode}`
- **Stdout**:
```text
{sanitizePaths(truncateOut(s.inexistenteRes.stdoutStr), s.sourceDir)}
```
- **Stderr**:
```text
{sanitizePaths(truncateOut(s.inexistenteRes.stderrStr), s.sourceDir)}
```

## Cenário 5 — `--format json` em `normal.csv`
- **Exit code**: `{s.jsonRes.exitCode}`
- **Stdout**:
```text
{sanitizePaths(truncateOut(s.jsonRes.stdoutStr), s.sourceDir)}
```
- **Stderr**:
```text
{sanitizePaths(truncateOut(s.jsonRes.stderrStr), s.sourceDir)}
```

## Desempenho (30 execuções sobre `bench-10k.csv` com 10.000 linhas)
- **Execuções com exit code 0**: {s.benchOkCount}/30
- **Média**: {s.benchMeanMs:.2f} ms
- **P99**: {s.benchP99Ms:.2f} ms
- **Máximo**: {s.benchMaxMs:.2f} ms
"""

when isMainModule:
  let raiz = parentDir(getAppDir())
  let abRoot = raiz / "trabalho" / "ab-01"
  let dadosDir = raiz / "casos" / "01-csv-resumo" / "dados"
  let normalCsv = dadosDir / "normal.csv"
  let bordasCsv = dadosDir / "bordas.csv"
  let vazioCsv = dadosDir / "vazio.csv"
  let missingCsv = abRoot / "dados" / "nao-existe.csv"
  let benchCsv = abRoot / "dados" / "bench-10k.csv"
  let tempRoot = abRoot / "tmp"
  let evidDir = abRoot / "evidencias"

  ensureBenchCsv(benchCsv)
  createDir(evidDir)
  createDir(tempRoot)

  let comDir = abRoot / "com-protocolo"
  let semDir = abRoot / "sem-protocolo"

  let sCom = evalSubmission("com", comDir, normalCsv, bordasCsv, vazioCsv, missingCsv, benchCsv, tempRoot)
  let sSem = evalSubmission("sem", semDir, normalCsv, bordasCsv, vazioCsv, missingCsv, benchCsv, tempRoot)

  var rng = initRand(20261208)
  let swapXY = (rng.rand(1) == 1)
  if swapXY:
    writeFile(evidDir / "Entrega_X.md", formatEvidenceMd("Entrega_X", sSem))
    writeFile(evidDir / "Entrega_Y.md", formatEvidenceMd("Entrega_Y", sCom))
    writeFile(abRoot / "chave.txt", "Entrega_X = sem-protocolo\nEntrega_Y = com-protocolo\n")
  else:
    writeFile(evidDir / "Entrega_X.md", formatEvidenceMd("Entrega_X", sCom))
    writeFile(evidDir / "Entrega_Y.md", formatEvidenceMd("Entrega_Y", sSem))
    writeFile(abRoot / "chave.txt", "Entrega_X = com-protocolo\nEntrega_Y = sem-protocolo\n")

  echo "=== Resumo rapido do harness A/B ==="
  echo &"Entrega_X (com-protocolo): {sCom.binBytes} B | tests={sCom.hasTests}/{sCom.testsPass} | media={sCom.benchMeanMs:.2f} ms | p99={sCom.benchP99Ms:.2f} ms | max={sCom.benchMaxMs:.2f} ms"
  echo &"Entrega_Y (sem-protocolo): {sSem.binBytes} B | tests={sSem.hasTests}/{sSem.testsPass} | media={sSem.benchMeanMs:.2f} ms | p99={sSem.benchP99Ms:.2f} ms | max={sSem.benchMaxMs:.2f} ms"
  echo "Evidencias cegas geradas em: " & evidDir
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

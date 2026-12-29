import std/[os, osproc, monotimes, times, strutils, algorithm, strformat, math, json, parseopt]

proc estTokens(bytesLen: int): int =
  int(ceil(float(bytesLen) / 4.0))

when isMainModule: import ambiente  # pipe quebrado: stderr seguro + exit 141

when isMainModule:
  var mbvmExe = getEnv("MBVM_EXE", findExe("mbvm"))
  if mbvmExe.len == 0:
    mbvmExe = r"D:\projetos\mbvm-db\mbvm.exe"
  var p = initOptParser()
  while true:
    p.next()
    case p.kind
    of cmdEnd: break
    of cmdShortOption, cmdLongOption:
      if p.key == "mbvm":
        if p.val.len > 0: mbvmExe = p.val
        else:
          p.next()
          if p.kind == cmdArgument: mbvmExe = p.key
    of cmdArgument:
      discard

  if not fileExists(mbvmExe):
    escreverErro("Erro: mbvm.exe nao encontrado em: " & mbvmExe)
    sairCli(1)

  let raiz = parentDir(getAppDir())
  let avalDir = raiz / "avaliador"
  let benchDir = raiz / "trabalho" / "cache-bench"
  createDir(benchDir)
  let dbPath = benchDir / "avaliador.mbvm8k2"

  # 1. Mede total bruto de todos os fontes avaliador/*.nim
  var rawBytes = 0
  var nimCount = 0
  for kind, f in walkDir(avalDir):
    if kind == pcFile and f.endsWith(".nim"):
      rawBytes += int(getFileSize(f))
      inc nimCount
  let rawTokens = estTokens(rawBytes)

  # 2. Compila o container .mbvm8k2 via mbvm.exe build
  let tBuild0 = getMonoTime()
  let (buildOut, buildCode) = execCmdEx(quoteShell(mbvmExe) & " build " & quoteShell(avalDir) & " -o " & quoteShell(dbPath))
  let buildMs = float(inNanoseconds(getMonoTime() - tBuild0)) / 1_000_000.0
  if buildCode != 0 or not fileExists(dbPath):
    escreverErro("Erro em mbvm build: " & buildOut)
    sairCli(1)
  let dbBytes = getFileSize(dbPath)

  # 3. Consulta slice-budget para evaluatePrompt (30 execucoes cronometradas)
  let sliceCmd = quoteShell(mbvmExe) & " slice-budget " & quoteShell(dbPath) & " evaluatePrompt 200"
  var timesMs: seq[float] = @[]
  var sliceSample = ""
  for i in 0 ..< 30:
    let t0 = getMonoTime()
    let (outp, code) = execCmdEx(sliceCmd)
    let dt = float(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
    if code != 0:
      escreverErro("Erro em mbvm slice-budget: " & outp)
      sairCli(1)
    if i == 0: sliceSample = outp.strip()
    timesMs.add(dt)

  timesMs.sort()
  var sumMs = 0.0
  for t in timesMs: sumMs += t
  let meanMs = sumMs / float(timesMs.len)
  let p99Idx = min(timesMs.len - 1, max(0, int(ceil(0.99 * float(timesMs.len))) - 1))
  let p99Ms = timesMs[p99Idx]
  let maxMs = timesMs[^1]

  let sliceBytes = sliceSample.len
  let sliceTokens = estTokens(sliceBytes)
  let ctxReducPct = 100.0 * (1.0 - float(sliceBytes) / float(rawBytes))

  # 4. Exercita Nivel 0 (--cache-db + --record-veredito -> 2a chamada retorna exit=3 CACHE_LOCAL_HIT)
  let montarExe = avalDir / "montar_pacote_cego.exe"
  let pedidoRef = raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"
  let evidPath = raiz / "trabalho" / "ab-01" / "evidencias" / "Entrega_X.md"
  let cacheDb = benchDir / "vereditos_cache.jsonl"
  let outPkg = benchDir / "pkg_nivel0_test.md"
  if fileExists(cacheDb): removeFile(cacheDb)
  if fileExists(outPkg): removeFile(outPkg)

  let (recOut, recCode) = execCmdEx(quoteShell(montarExe) &
    " --pedido " & quoteShell(pedidoRef) &
    " --evidencia " & quoteShell(evidPath) &
    " --rodada 1 --cache-db " & quoteShell(cacheDb) &
    " --record-veredito " & quoteShell("APROVADA (0 graves, 0 medios)"))
  if recCode != 0:
    escreverErro("Erro ao gravar --cache-db: " & recOut)
    sairCli(1)

  let tHit0 = getMonoTime()
  let (hitOut, hitCode) = execCmdEx(quoteShell(montarExe) &
    " --pedido " & quoteShell(pedidoRef) &
    " --evidencia " & quoteShell(evidPath) &
    " --rodada 2 --cache-db " & quoteShell(cacheDb) &
    " --out " & quoteShell(outPkg) & " --json-stats")
  let hitMs = float(inNanoseconds(getMonoTime() - tHit0)) / 1_000_000.0

  if hitCode != 3 or fileExists(outPkg):
    escreverErro("Falha esperada CACHE_LOCAL_HIT (exit=3), obtido code=" & $hitCode & " out=" & hitOut)
    sairCli(1)

  let hitJson = parseJson(hitOut)
  let report = &"""# Integração MBVM-DB + Cache-First (3 Níveis de Economia)

- **Motor externo utilizado**: `{mbvmExe}` (sem alterações em `D:\projetos\mbvm-db`)
- **Ambiente**: Windows x64, Nim 2.4.2 (`--mm:orc -d:release`)

## Nível 0 — Cache Local de Vereditos (`--cache-db`, 0 tokens)
- **Chave composta (`audit_key`)**: `{hitJson["audit_key"].getStr()}` (`sha1(prefix_sha1 + ":" + evid_sha1)`)
- **2ª auditoria com mesma especificação e evidência**: `exit=3`, `local_cache_hit={hitJson["local_cache_hit"].getBool()}`, tempo = **{hitMs:.2f} ms**, pacote `--out` não gerado (**0 tokens** enviados ao LLM).

## Nível 1 — Executor com `mbvm slice-budget` (`avaliador/*.nim` vs fatia cirúrgica)
- **Container gerado (`mbvm build`)**: `{dbPath}` = **{dbBytes} bytes** (`{float(dbBytes)/1024.0:.1f} KB`) em **{buildMs:.2f} ms**
- **Fontes brutos (`{nimCount}` arquivos em `avaliador/*.nim`)**: **{rawBytes} bytes** (~**{rawTokens} tokens** estimados)
- **Saída de `mbvm slice-budget ... evaluatePrompt 200`**: **{sliceBytes} bytes** (~**{sliceTokens} tokens** estimados)
- **Redução real de contexto para o Executor**: **-{ctxReducPct:.1f}%**
- **Desempenho de `slice-budget` (N = 30 execuções)**: média = **{meanMs:.2f} ms** | P99 = **{p99Ms:.2f} ms** | máximo = **{maxMs:.2f} ms**

```text
{sliceSample}
```

## Nível 2 — Crítico Cego (`FIXO → VARIÁVEL` com `montar_pacote_cego.exe`)
- O Crítico Cego **nunca** recebe `.mbvm8k2` nem trechos de `src/`; recebe apenas `Bloco 1 + Bloco 2` fixos (**7.062 bytes** / ~**1.766 tokens**) no KV-cache + evidências compactas no bloco variável (**70,24%** em cache entre rodadas).
"""
  writeFile(benchDir / "mbvm-integracao.md", report)
  echo report
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

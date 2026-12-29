import std/[os, osproc, monotimes, times, strutils, algorithm, strformat, math, json]

proc estTokens(bytesLen: int): int =
  int(ceil(float(bytesLen) / 4.0))

proc commonPrefixLen(a, b: string): int =
  let lim = min(a.len, b.len)
  while result < lim and a[result] == b[result]:
    inc result

when isMainModule: import ambiente  # pipe quebrado: stderr seguro + exit 141

when isMainModule:
  let raiz = parentDir(getAppDir())
  let montarExe = getAppDir() / "montar_pacote_cego.exe"
  let pedidoRef = raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"
  let realEvidPath = raiz / "trabalho" / "ab-01" / "evidencias" / "Entrega_X.md"
  let benchDir = raiz / "trabalho" / "cache-bench"
  createDir(benchDir)

  if not fileExists(montarExe):
    escreverErro("Erro: montar_pacote_cego.exe nao encontrado.")
    sairCli(1)

  let pedidoText = readFile(pedidoRef)
  let baseEvid = if fileExists(realEvidPath): readFile(realEvidPath) else: "Saida de teste padrao OK\n"
  let verboseLog = repeat("[DEBUG] linha processada com sucesso no parser CSV; status=ok; tempo=0.002ms\n", 140) # ~11.6 KB log bruto

  # Prepara 5 rodadas: rodadas 1 e 3 falham no Gate 0; rodadas 2, 4 e 5 passam no Gate 0
  type RoundSpec = object
    num: int
    gatePass: bool
    evidFile: string
    rawVerboseText: string

  var specs: seq[RoundSpec] = @[]
  for r in 1 .. 5:
    let gatePass = r in [2, 4, 5]
    let evCompact = &"# Evidencia Rodada {r}\n" & baseEvid & &"\nResumo da rodada {r}: gate={gatePass}\n"
    let evPath = benchDir / &"evidencia_r{r}.md"
    writeFile(evPath, evCompact)
    let rawVerbose = &"Rodada {r} - 2026-12-08T15:0{r}:00Z\n" & pedidoText & "\n\n" & evCompact & "\n" & verboseLog
    specs.add(RoundSpec(num: r, gatePass: gatePass, evidFile: evPath, rawVerboseText: rawVerbose))

  # 1. Simulacao Modo Ingenuo (5 rodadas enviadas ao critico, cabecalho variavel no topo, log sem compactar)
  var naiveDocs: seq[string] = @[]
  var naiveRawTokens = 0
  var naive3ValidTokens = 0
  var naiveCommon12 = 0
  var naiveCommon23 = 0
  for sp in specs:
    naiveDocs.add(sp.rawVerboseText)
    let toks = estTokens(sp.rawVerboseText.len)
    naiveRawTokens += toks
    if sp.gatePass:
      naive3ValidTokens += toks

  # Mede prefixo comum entre as 3 rodadas validas do modo ingenuo
  let validNaiveDocs = @[specs[1].rawVerboseText, specs[3].rawVerboseText, specs[4].rawVerboseText]
  naiveCommon12 = commonPrefixLen(validNaiveDocs[0], validNaiveDocs[1])
  naiveCommon23 = commonPrefixLen(validNaiveDocs[1], validNaiveDocs[2])

  # 2. Simulacao Modo Cache-First (Gate 0 bloqueia rodadas 1 e 3; montar_pacote_cego monta rodadas 2, 4 e 5)
  var cachePackages: seq[string] = @[]
  var cacheStats: seq[JsonNode] = @[]
  var prevPkg = ""
  var blockedCount = 0

  for sp in specs:
    let outPkg = benchDir / &"pacote_r{sp.num}.md"
    if fileExists(outPkg): removeFile(outPkg)
    let gateStr = if sp.gatePass: "pass" else: "fail"
    var cmd = quoteShell(montarExe) &
      " --pedido " & quoteShell(pedidoRef) &
      " --evidencia " & quoteShell(sp.evidFile) &
      " --rodada " & $sp.num &
      " --gate " & gateStr &
      " --out " & quoteShell(outPkg) &
      " --json-stats"
    if sp.gatePass and prevPkg.len > 0:
      cmd.add(" --prev " & quoteShell(prevPkg))

    let (outp, code) = execCmdEx(cmd)
    if not sp.gatePass:
      if code != 2:
        escreverErro("Erro inesperado no Gate 0: code=" & $code)
        sairCli(1)
      inc blockedCount
    else:
      if code != 0:
        escreverErro("Erro inesperado ao montar pacote: " & outp)
        sairCli(1)
      cacheStats.add(parseJson(outp))
      cachePackages.add(outPkg)
      prevPkg = outPkg

  # Calculo de tokens brutos e equivalentes a preco cheio
  var cfRawTokens = 0
  var cfAnthropicEq = 0.0
  var cfGeminiEq = 0.0
  var isoAnthropicEq = 0.0
  var isoGeminiEq = 0.0
  var isoNoCacheTokens = 0

  for idx, st in cacheStats:
    let prefTok = st["prefix_tokens_est"].getInt()
    let totTok = st["total_tokens_est"].getInt()
    let varTok = max(0, totTok - prefTok)
    cfRawTokens += totTok
    isoNoCacheTokens += totTok

    if idx == 0:
      # Rodada 1 de cache: write (Anthropic 1.25x, Gemini/OpenAI 1.00x)
      cfAnthropicEq += float(prefTok) * 1.25 + float(varTok)
      cfGeminiEq += float(prefTok) * 1.00 + float(varTok)
      isoAnthropicEq += float(prefTok) * 1.25 + float(varTok)
      isoGeminiEq += float(prefTok) * 1.00 + float(varTok)
    else:
      # Rodadas 2+ de cache: read (Anthropic 0.10x, Gemini/OpenAI 0.25x)
      cfAnthropicEq += float(prefTok) * 0.10 + float(varTok)
      cfGeminiEq += float(prefTok) * 0.25 + float(varTok)
      isoAnthropicEq += float(prefTok) * 0.10 + float(varTok)
      isoGeminiEq += float(prefTok) * 0.25 + float(varTok)

  let econTotalAnthPct = 100.0 * (1.0 - cfAnthropicEq / float(naiveRawTokens))
  let econTotalGemPct = 100.0 * (1.0 - cfGeminiEq / float(naiveRawTokens))
  let econIsoAnthPct = 100.0 * (1.0 - isoAnthropicEq / float(isoNoCacheTokens))
  let econIsoGemPct = 100.0 * (1.0 - isoGeminiEq / float(isoNoCacheTokens))

  # 3. Benchmark de 30 execucoes do montar_pacote_cego.exe
  var timesMs: seq[float] = @[]
  for i in 0 ..< 30:
    let cmd = quoteShell(montarExe) &
      " --pedido " & quoteShell(pedidoRef) &
      " --evidencia " & quoteShell(specs[1].evidFile) &
      " --rodada 2 --prev " & quoteShell(cachePackages[0]) &
      " --json-stats"
    let t0 = getMonoTime()
    let (_, code) = execCmdEx(cmd)
    let dt = float(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
    if code == 0:
      timesMs.add(dt)
  timesMs.sort()
  var sumMs = 0.0
  for t in timesMs: sumMs += t
  let meanMs = sumMs / float(timesMs.len)
  let p99Idx = min(timesMs.len - 1, max(0, int(ceil(0.99 * float(timesMs.len))) - 1))
  let p99Ms = timesMs[p99Idx]
  let maxMs = timesMs[^1]
  let binBytes = getFileSize(montarExe)

  let r1PrefBytes = cacheStats[0]["prefix_bytes"].getInt()
  let r1PrefTok = cacheStats[0]["prefix_tokens_est"].getInt()
  let r2CommonBytes = cacheStats[1]["common_prefix_bytes"].getInt()
  let r2HitPct = cacheStats[1]["cache_hit_pct"].getFloat()
  let r3CommonBytes = cacheStats[2]["common_prefix_bytes"].getInt()
  let r3HitPct = cacheStats[2]["cache_hit_pct"].getFloat()

  let report = &"""## 1. Ambiente, Metodologia e Premissas
- **Ambiente**: Windows x64, Nim 2.4.2 (`--mm:orc -d:release`), binário `montar_pacote_cego.exe` (**{binBytes} bytes** / {float(binBytes)/1024.0:.1f} KB).
- **Desempenho local (N = 30 execuções cronometradas)**: média = **{meanMs:.2f} ms** | P99 = **{p99Ms:.2f} ms** | máximo = **{maxMs:.2f} ms** *(com N=30, o percentil 99 coincide com a 30ª amostra)*.
- **O que é medição direta vs projeção analítica**:
  - **Medidos diretamente em disco/SO**: tamanhos em bytes, hashes SHA-1, tamanho do prefixo comum byte a byte, bloqueios do Gate 0 e tempos de execução.
  - **Estimativa analítica de tokens e desconto**: tokens estimados pela heurística `ceil(bytes / 4)` (texto técnico em português pode variar ~3,5–4 bytes/token) e multiplicadores públicos de tabela (Anthropic: `1.25×` escrita / `0.10×` leitura; Gemini/OpenAI: `1.00×` escrita / `0.25×` leitura), **sem chamada real a endpoint de API pago** (`cached_tokens` / `cache_read_input_tokens` não medidos diretamente em faturamento real).

## 2. Invariância de Prefixo Byte a Byte (3 rodadas enviadas ao crítico)
- **Modo Ingênuo (`Rodada N - timestamp` no topo)**:
  - Prefixo comum R1→R2: **{naiveCommon12} bytes** | R2→R3: **{naiveCommon23} bytes** (cache = **0%**, quebrado no byte 7 no dígito da rodada).
- **Modo Cache-First (`montar_pacote_cego.exe`)**:
  - Prefixo fixo (Bloco 1 + Bloco 2 + delimitador): **{r1PrefBytes} bytes** (~**{r1PrefTok} tokens**, elegível a KV-cache `>= 1024` tokens: **{cacheStats[0]["cache_eligible"].getBool()}**).
  - SHA-1 do prefixo fixo: `{cacheStats[0]["prefix_sha1"].getStr()}`.
  - Prefixo comum R1→R2: **{r2CommonBytes} bytes** (**{r2HitPct:.2f}%** do pacote total em cache — `7062` bytes do prefixo fixo + `8` bytes de `"Rodada: "` antes do número).
  - Prefixo comum R2→R3: **{r3CommonBytes} bytes** (**{r3HitPct:.2f}%** do pacote total em cache).

## 3. Economia Estimada de Tokens (Ciclo de 5 Rodadas: 2 falhas no Gate 0 + 3 rodadas válidas)
- **Detalhamento das 5 rodadas do Modo Ingênuo** (sem Gate 0, sem compactação de log ~11,6 KB): R1–R5 = `{estTokens(specs[0].rawVerboseText.len)}`, `{estTokens(specs[1].rawVerboseText.len)}`, `{estTokens(specs[2].rawVerboseText.len)}`, `{estTokens(specs[3].rawVerboseText.len)}`, `{estTokens(specs[4].rawVerboseText.len)}` tokens -> total = **{naiveRawTokens} tokens**.

| Cenário | Chamadas ao Crítico | Tokens Brutos (est.) | Equiv. Anthropic (1.25× write / 0.10× read) | Equiv. Gemini/OpenAI (1.00× write / 0.25× read) |
|---|---:|---:|---:|---:|
| **Ingênuo (sem Gate 0, sem cache, log bruto)** | 5 | {naiveRawTokens} | {float(naiveRawTokens):.1f} | {float(naiveRawTokens):.1f} |
| **Cache-First (Gate 0 + compactação <= 4 KB + cache)** | 3 (2 bloqueadas) | {cfRawTokens} | **{cfAnthropicEq:.1f}** (**-{econTotalAnthPct:.1f}%**) | **{cfGeminiEq:.1f}** (**-{econTotalGemPct:.1f}%**) |
| **Ganho isolado só do Prompt Cache (mesmas 3 rodadas)** | 3 vs 3 | {isoNoCacheTokens} | **{isoAnthropicEq:.1f}** (**-{econIsoAnthPct:.1f}%**) | **{isoGeminiEq:.1f}** (**-{econIsoGemPct:.1f}%**) |

- **Rodadas bloqueadas pelo Gate 0 (custo zero)**: {blockedCount}/5.
"""
  echo report

  # Gera pacote cego para o critico auditar (sem src/)
  let testarExe = getAppDir() / "testar_cache.exe"
  let (testOut, testCode) = if fileExists(testarExe): execCmdEx(quoteShell(testarExe)) else: ("(testar_cache.exe nao rodado)", -1)
  let avalExe = getAppDir() / "testar_avaliador.exe"
  let (avalOut, avalCode) = if fileExists(avalExe): execCmdEx(quoteShell(avalExe)) else: ("(testar_avaliador.exe nao rodado)", -1)

  let evCega = &"""# Evidências de Caixa-Preta — Sistema Cache-First do Protocolo Corretor Cego

{report}

## 4. Saída dos Testes Automatizados (`testar_cache.exe`, exit={testCode})
```text
{testOut.strip()}
```

## 5. Saída do Avaliador Estático com Higiene de Cache (`testar_avaliador.exe`, exit={avalCode})
```text
{avalOut.strip()}
```
"""
  writeFile(benchDir / "evidencias.md", evCega)
  echo "Evidencias cegas gravadas em: " & (benchDir / "evidencias.md")
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

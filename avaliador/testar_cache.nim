import std/[unittest, os, osproc, json, strutils, sha1, unicode]

proc acharRaiz(): string =
  for cand in [parentDir(parentDir(currentSourcePath())),
               parentDir(getAppDir()), getAppDir(), getCurrentDir()]:
    if dirExists(cand / "casos"):
      return cand
  return parentDir(parentDir(currentSourcePath()))

proc acharExe(nome, envVar, raiz: string): string =
  let doEnv = getEnv(envVar)
  if doEnv.len > 0 and fileExists(doEnv):
    return doEnv
  for dir in [getAppDir(), raiz / "bin", raiz / "avaliador", raiz]:
    for ext in ["", ".exe"]:
      let cand = dir / (nome & ext)
      if fileExists(cand):
        return cand
  return ""

let raiz = acharRaiz()
let montarExe = acharExe("montar_pacote_cego", "MONTAR_EXE", raiz)
let pedidoRef = raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"
let tmpDir = getTempDir() / "corretor-cego-test-cache"

proc runMontar(args: openArray[string]): tuple[outp: string, code: int] =
  var cmd = quoteShell(montarExe)
  for a in args: cmd.add(" " & quoteShell(a))
  let (o, c) = execCmdEx(cmd)
  result = (outp: o, code: c)

suite "montar_pacote_cego — Invariancia de Prefixo e Gate 0":
  setup:
    createDir(tmpDir)

  test "1. Invariancia byte a byte do prefixo entre Rodada 1, 2 e 3 (cache_hit_pct >= 70%)":
    let ev1 = tmpDir / "ev1.md"
    let ev2 = tmpDir / "ev2.md"
    let ev3 = tmpDir / "ev3.md"
    writeFile(ev1, "Saida rodada 1: erro em bordas\n")
    writeFile(ev2, "Saida rodada 2: corrigido bordas, falta json\n")
    writeFile(ev3, "Saida rodada 3: todos testes passaram, 25ms\n")

    let p1 = tmpDir / "pacote_r1.md"
    let p2 = tmpDir / "pacote_r2.md"
    let p3 = tmpDir / "pacote_r3.md"

    let r1 = runMontar(["--pedido", pedidoRef, "--evidencia", ev1, "--rodada", "1", "--out", p1, "--json-stats"])
    check r1.code == 0
    let j1 = parseJson(r1.outp)

    let r2 = runMontar(["--pedido", pedidoRef, "--evidencia", ev2, "--rodada", "2", "--out", p2, "--prev", p1, "--json-stats"])
    check r2.code == 0
    let j2 = parseJson(r2.outp)

    let r3 = runMontar(["--pedido", pedidoRef, "--evidencia", ev3, "--rodada", "3", "--out", p3, "--prev", p2, "--json-stats"])
    check r3.code == 0
    let j3 = parseJson(r3.outp)

    check j1["cache_eligible"].getBool() == true
    check j1["prefix_tokens_est"].getInt() >= 1024
    check j1["prefix_sha1"].getStr() == j2["prefix_sha1"].getStr()
    check j2["prefix_sha1"].getStr() == j3["prefix_sha1"].getStr()
    check j2["common_prefix_bytes"].getInt() >= j2["prefix_bytes"].getInt()
    check j3["common_prefix_bytes"].getInt() >= j3["prefix_bytes"].getInt()
    check j2["cache_hit_pct"].getFloat() >= 70.0
    check j3["cache_hit_pct"].getFloat() >= 70.0

  test "2. Normalizacao CRLF vs LF gera exatamente o mesmo prefix_sha1":
    let pedLf = tmpDir / "ped_lf.md"
    let pedCrlf = tmpDir / "ped_crlf.md"
    let ev = tmpDir / "ev_eol.md"
    let content = readFile(pedidoRef).replace("\r\n", "\n")
    writeFile(pedLf, content)
    writeFile(pedCrlf, content.replace("\n", "\r\n"))
    writeFile(ev, "Evidencia simples")

    let rLf = runMontar(["--pedido", pedLf, "--evidencia", ev, "--rodada", "1", "--json-stats"])
    let rCrlf = runMontar(["--pedido", pedCrlf, "--evidencia", ev, "--rodada", "1", "--json-stats"])
    check rLf.code == 0
    check rCrlf.code == 0
    check parseJson(rLf.outp)["prefix_sha1"].getStr() == parseJson(rCrlf.outp)["prefix_sha1"].getStr()

  test "3. Portao deterministico (--gate fail) retorna exit 2 e nao gera --out":
    let ev = tmpDir / "ev_gate.md"
    let outFail = tmpDir / "nao_deve_existir.md"
    if fileExists(outFail): removeFile(outFail)
    writeFile(ev, "Erro de compilacao")
    let rFail = runMontar(["--pedido", pedidoRef, "--evidencia", ev, "--rodada", "1", "--gate", "fail", "--out", outFail])
    check rFail.code == 2
    check "GATE_FAIL" in rFail.outp
    check not fileExists(outFail)

  test "4. Truncamento de evidencia de 20 KB limita bloco de evidencia a <= 4096 bytes e preserva prefixo":
    let evBig = tmpDir / "ev_20k.md"
    writeFile(evBig, repeat("Linha de log repetitiva 0123456789\n", 600))
    let pBase = tmpDir / "pacote_base_trunc.md"
    let pBig = tmpDir / "pacote_big_trunc.md"

    let rBase = runMontar(["--pedido", pedidoRef, "--evidencia", tmpDir / "ev1.md", "--rodada", "1", "--out", pBase, "--json-stats"])
    let rBig = runMontar(["--pedido", pedidoRef, "--evidencia", evBig, "--rodada", "2", "--max-evidencia", "4096", "--prev", pBase, "--out", pBig, "--json-stats"])
    check rBase.code == 0
    check rBig.code == 0
    let jBig = parseJson(rBig.outp)
    check jBig["common_prefix_bytes"].getInt() >= jBig["prefix_bytes"].getInt()
    let docBig = readFile(pBig)
    const delim = "--- INICIO DO BLOCO VARIAVEL (NAO CACHEADO) ---\nRodada: 2\n\n"
    let idx = docBig.find(delim)
    check idx >= 0
    let evidResult = docBig[idx + delim.len .. ^1].strip(leading = false, trailing = true)
    check evidResult.len <= 4096
    # Ciclo 23: o corte e explicito no pacote e no JSON (bytes
    # cortados de total, limite), e o alias --evidencia-max vale
    # tambem no montar_pacote_cego.
    check jBig["evidencia_cortados"].getInt() > 0
    check jBig["evidencia_max"].getInt() == 4096
    check ("evidencia truncada: cortados " &
           $jBig["evidencia_cortados"].getInt() & " de " &
           $jBig["evidencia_bytes"].getInt() &
           " bytes (limite 4096)") in evidResult
    let rAlias = runMontar(["--pedido", pedidoRef, "--evidencia", evBig,
      "--rodada", "2", "--evidencia-max", "100000", "--json-stats"])
    check rAlias.code == 0
    check parseJson(rAlias.outp)["evidencia_cortados"].getInt() == 0

  test "5. Controle negativo: cabecalho com Rodada N e timestamp na linha 1 destroi o prefixo comum":
    let pedText = readFile(pedidoRef)
    let naive1 = "Rodada 1 - 2026-12-08T15:01:00Z\n" & pedText & "\nEvidencia 1"
    let naive2 = "Rodada 2 - 2026-12-08T15:02:00Z\n" & pedText & "\nEvidencia 2"
    var common = 0
    let lim = min(naive1.len, naive2.len)
    while common < lim and naive1[common] == naive2[common]:
      inc common
    check common < 20
    check ($secureHash(naive1[0 ..< 50])) != ($secureHash(naive2[0 ..< 50]))

  test "6. Flag --gate pass gera saida e prefixo curto (< 1024 tokens) marca cache_eligible=false":
    let pedCurto = tmpDir / "ped_curto.md"
    let evCurta = tmpDir / "ev_curta.md"
    let outPass = tmpDir / "out_gate_pass.md"
    writeFile(pedCurto, "Pedido minimo de teste.")
    writeFile(evCurta, "Evidencia minima.")
    let rPass = runMontar(["--pedido", pedCurto, "--evidencia", evCurta, "--rodada", "1", "--gate", "pass", "--out", outPass, "--json-stats"])
    check rPass.code == 0
    check fileExists(outPass)
    let jShort = parseJson(rPass.outp)
    check jShort["prefix_tokens_est"].getInt() < 1024
    check jShort["cache_eligible"].getBool() == false

  test "7. Nivel 0 (--cache-db + --record-veredito) evita re-auditoria (exit 3) e invalida quando evidencia muda":
    let cacheDb = tmpDir / "cache_nivel0.jsonl"
    if fileExists(cacheDb): removeFile(cacheDb)
    let evSame = tmpDir / "ev_same.md"
    let evDiff = tmpDir / "ev_diff.md"
    let outHit = tmpDir / "out_should_not_exist.md"
    let outMiss = tmpDir / "out_should_exist.md"
    if fileExists(outHit): removeFile(outHit)
    if fileExists(outMiss): removeFile(outMiss)
    writeFile(evSame, "Evidencia identica rodada 1")
    writeFile(evDiff, "Evidencia modificada rodada 2")

    let rRec = runMontar(["--pedido", pedidoRef, "--evidencia", evSame, "--rodada", "1", "--cache-db", cacheDb, "--record-veredito", "APROVADA_0_GRAVES"])
    check rRec.code == 0

    let rHit = runMontar(["--pedido", pedidoRef, "--evidencia", evSame, "--rodada", "2", "--cache-db", cacheDb, "--out", outHit, "--json-stats"])
    check rHit.code == 3
    check not fileExists(outHit)
    let jHit = parseJson(rHit.outp)
    check jHit["local_cache_hit"].getBool() == true
    check jHit["veredito_cache"].getStr() == "APROVADA_0_GRAVES"

    let rMiss = runMontar(["--pedido", pedidoRef, "--evidencia", evDiff, "--rodada", "2", "--cache-db", cacheDb, "--out", outMiss, "--json-stats"])
    check rMiss.code == 0
    check fileExists(outMiss)
    check parseJson(rMiss.outp)["local_cache_hit"].getBool() == false

  test "8. Integracao real com mbvm.exe (build + slice-budget menor que fontes brutos)":
    var mbvmExe = getEnv("MBVM_EXE", findExe("mbvm"))
    if mbvmExe.len == 0 and fileExists(r"D:\projetos\mbvm-db\mbvm.exe"):
      mbvmExe = r"D:\projetos\mbvm-db\mbvm.exe"
    if mbvmExe.len == 0 or not fileExists(mbvmExe):
      echo "  [SKIP] mbvm nao encontrado no PATH/MBVM_EXE; pulando teste opcional."
    else:
      let avalDir = raiz / "avaliador"
      let dbOut = tmpDir / "test_aval.mbvm8k2"
      if fileExists(dbOut): removeFile(dbOut)
      let (_, bCode) = execCmdEx(quoteShell(mbvmExe) & " build " & quoteShell(avalDir) & " -o " & quoteShell(dbOut))
      check bCode == 0
      check fileExists(dbOut)

      let (sOut, sCode) = execCmdEx(quoteShell(mbvmExe) & " slice-budget " & quoteShell(dbOut) & " evaluatePrompt 200")
      check sCode == 0
      check sOut.strip().len > 0

      var rawBytes = 0
      for kind, f in walkDir(avalDir):
        if kind == pcFile and f.endsWith(".nim"):
          rawBytes += int(getFileSize(f))
      check sOut.len < rawBytes

  test "9. Truncamento UTF-8 seguro nao corta caractere multi-byte ao meio":
    let evUtf8 = tmpDir / "ev_utf8.md"
    # Repete "ação " (6 bytes: a, c-cedilha 2B, a-til 2B, espaco) para forcar corte em fronteira multi-byte
    writeFile(evUtf8, repeat("ação ", 1000))
    let outUtf8 = tmpDir / "out_utf8.md"
    let rU = runMontar(["--pedido", pedidoRef, "--evidencia", evUtf8, "--rodada", "1", "--max-evidencia", "256", "--out", outUtf8])
    check rU.code == 0
    let doc = readFile(outUtf8)
    const delim = "--- INICIO DO BLOCO VARIAVEL (NAO CACHEADO) ---\nRodada: 1\n\n"
    let idx = doc.find(delim)
    check idx >= 0
    let body = doc[idx + delim.len .. ^1].strip(leading = false, trailing = true)
    check body.len <= 256
    # Garante que o corte nao partiu caractere multi-byte: o trecho
    # antes do marcador e UTF-8 valido inteiro (terminar em byte de
    # continuacao e legitimo quando o caractere esta completo --
    # o marcador mais longo do ciclo 23 mudou o alinhamento e o
    # teste antigo, que proibia continuacao no fim, reprovava corte
    # correto).
    let markerPos = body.find("\n... [evidencia truncada")
    check markerPos > 0
    check validateUtf8(body[0 ..< markerPos]) == -1
    check validateUtf8(body) == -1

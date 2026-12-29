## Testes de caixa-preta do refinador (porte de testar_refino.py).
## Requer os binarios avaliar_prompt e web compilados ao lado deste arquivo
## (ou no diretorio do executavel de teste / variaveis AVALIADOR_EXE e WEB_EXE).
import std/[unittest, os, osproc, json, strutils, net, monotimes, times,
            algorithm, math, streams]

proc acharExe(nome, envVar: string): string =
  let doEnv = getEnv(envVar)
  if doEnv.len > 0 and fileExists(doEnv):
    return doEnv
  for dir in [parentDir(currentSourcePath()), getAppDir(), getCurrentDir()]:
    for ext in ["", ".exe"]:
      let cand = dir / (nome & ext)
      if fileExists(cand):
        return cand
  return ""

let cli = acharExe("avaliar_prompt", "AVALIADOR_EXE")
let web = acharExe("web", "WEB_EXE")
let sample = "Faça algo robusto."
let tmpDir = getTempDir() / "corretor-cego-teste-refino"
let path = tmpDir / "pedido com espaços.txt"

proc run(exe: string, args: openArray[string],
         timeoutMs = 5000): tuple[outp, err: string, code: int] =
  let p = startProcess(exe, args = @args, options = {poUsePath})
  # Ler stdout antes de esperar: no Windows o pipe trava/trunca acima de
  # 4096 bytes se o pai so le depois que o filho termina.
  result.outp = p.outputStream.readAll()
  result.err = p.errorStream.readAll()
  let code = p.waitForExit(timeoutMs)
  if code < 0:
    p.terminate()
    discard p.waitForExit(2000)
    p.close()
    raise newException(IOError, "timeout executando " & exe)
  result.code = code
  p.close()

proc check(text: string, code = 0): JsonNode =
  writeFile(path, text)
  let r = run(cli, [path, "--refinar", "--json"])
  check r.code == code
  if code == 1:
    return nil
  result = parseJson(r.outp)
  check text in result["refinado"].getStr()
  check result["depois"]["nota"].getInt() - result["antes"]["nota"].getInt() ==
        result["delta"].getInt()
  check (result["conflitos"].len > 0) == (code == 2)

var port = 0

proc request(metodo, rota: string, body = "",
             headers: openArray[(string, string)] = []): tuple[code: int, body: string] =
  ## HTTP cru: controle total de Host/Origin, sem excecao em 4xx.
  let sock = newSocket()
  defer: sock.close()
  sock.connect("127.0.0.1", Port(port), timeout = 3000)
  var req = metodo & " " & rota & " HTTP/1.1\r\nHost: 127.0.0.1:" & $port &
            "\r\nContent-Length: " & $body.len & "\r\nConnection: close\r\n"
  for (k, v) in headers:
    req.add(k & ": " & v & "\r\n")
  req.add("\r\n" & body)
  sock.send(req)
  var resp = ""
  var buf = newString(8192)
  while true:
    let n = sock.recv(buf, buf.len, timeout = 3000)
    if n <= 0: break
    resp.add(buf[0 ..< n])
  let sep = resp.find("\r\n\r\n")
  check sep >= 0
  result.code = parseInt(resp.split(' ')[1])
  result.body = resp[sep + 4 .. ^1]

suite "refinador local (CLI + HTTP)":
  setup:
    createDir(tmpDir)
    check cli.len > 0
    check web.len > 0

  test "help, arquivo inexistente, UTF-8 invalido e pedido vazio":
    check run(cli, ["--help"]).outp.startsWith("Uso:")
    if fileExists(path): removeFile(path)
    check run(cli, [path]).code == 1
    writeFile(path, "\xff")
    check run(cli, [path, "--refinar"]).code == 1
    discard check("  ", 1)

  test "delta positivo, exemplos descartados e dedup de metricas":
    let base = check(sample)
    check base["delta"].getInt() > 0
    check base["pendencias"].len > 0
    for extra in [" Exemplo descartado: `10 ms 10 ms 10 ms 10 ms 10 ms`",
                  "\nExemplo: 10 ms 20 ms", " \"20 ms\"", "\n> 1 MB",
                  "\n```\n100 ms\n```",
                  "\nExemplo descartado: " & repeat("10 ms ", 30)]:
      let a = check(sample & extra)["antes"]
      check a["metricas_count"].getInt() == 0
      check a["nota"].getInt() == base["antes"]["nota"].getInt()
    check check("10 ms 10ms 10 MS 10 ms 10 ms")["antes"]["metricas_count"].getInt() == 1
    check check("2,5 s 2.5s 4 MB 400x300 400×300")["antes"]["metricas_count"].getInt() == 3

  test "conflitos saem com 2 e preservam o original":
    for text in ["Usar SQLite; não usar SQLite.",
                 "Tempo >= 100ms\nTempo <= 50 ms"]:
      check check(text, 2)["refinado"].getStr() == text
    discard check("Tempo >= 100ms\nTempo <= 100 ms")
    discard check("Tempo >= 100ms\nOutro <= 50 ms")

  test "parcial nao duplica RESTRIÇÕES e sinais de qualidade":
    let parcial = check("VISAO\nBaixar videos de URL publica retomando interrupcoes sem corromper o arquivo final entregue.\n\nRESTRIÇÕES (P0)\nNunca sobrescrever arquivo existente sem confirmacao explicita do usuario final.\n")
    check parcial["refinado"].getStr().count("RESTRIÇÕES") == 1
    check parcial["delta"].getInt() > 0
    let bom = check("Escreva uma funcao que soma vendas por produto e imprime os 10 maiores. Nunca altere o arquivo original. Deve processar 100 mil linhas usando no maximo 50 MB de memoria. Inclua testes com arquivo vazio e linha malformada. Pronto quando os testes passarem e a saida bater com o exemplo calculado a mao para conferencia final do resultado entregue ao usuario.")
    check bom["antes"]["sinais_qualidade"].len >= 3

  test "rascunho refinado e idempotente":
    let draft = check("Não excluir arquivos.\r\nPreserve os acentos 🐍.")["refinado"].getStr()
    check check(draft)["refinado"].getStr() == draft
    let base = check(sample)
    echo "CLI OK ", base["antes"]["nota"].getInt(), " -> ",
         base["depois"]["nota"].getInt()

  test "refine sugere metrica como comentario sem inflar a nota":
    let r = check("Faca um programa rapido e robusto para somar vendas.")
    let refinado = r["refinado"].getStr()
    check "# Sugestao (nao e requisito): 'rapido'" in refinado
    check "P99 <= 200 ms" in refinado
    # Sugestao e comentario: nao conta como metrica ancorada do pedido.
    check r["depois"]["metricas_ancoradas"].getInt() == 0
    let semVago = check("Some vendas por produto e imprima os 10 maiores valores do arquivo.")
    check "Sugestao (nao e requisito)" notin semVago["refinado"].getStr()

  test "HTTP: 200 na raiz, 403/400/404 e refinar igual ao CLI":
    let base = check(sample)
    let probe = newSocket()
    probe.bindAddr(Port(0), "127.0.0.1")
    port = int(probe.getLocalAddr()[1])
    probe.close()
    let procWeb = startProcess(web, workingDir = tmpDir, args = [$port],
                               options = {poUsePath})
    defer:
      procWeb.terminate()
      discard procWeb.waitForExit(5000)
      procWeb.close()
    var status = 0
    var html = ""
    for attempt in 1 .. 50:
      try:
        (status, html) = request("GET", "/")
        break
      except OSError:
        sleep(40)
    check status == 200
    check "Melhorador de Prompt" in html
    let h = [("X-Prompt", "1")]
    check request("POST", "/refinar", sample).code == 403
    check request("POST", "/refinar", sample,
                  [("X-Prompt", "1"), ("Origin", "http://example.org")]).code == 403
    check request("POST", "/refinar", " ", h).code == 400
    check request("GET", "/arquivo").code == 404
    let (code, body) = request("POST", "/refinar", sample, h)
    check code == 200
    check parseJson(body) == base
    echo "HTTP OK"

  test "tempos e tamanho dos binarios":
    var timesMs: seq[float] = @[]
    for i in 1 .. 100:
      let start = getMonoTime()
      discard check(sample)
      timesMs.add(float((getMonoTime() - start).inNanoseconds) / 1e6)
    timesMs.sort()
    let avg = sum(timesMs) / float(timesMs.len)
    let p99 = timesMs[98]
    let peak = timesMs[^1]
    let cliSize = getFileSize(cli)
    let webSize = getFileSize(web)
    echo "n=100 média=", avg.formatFloat(ffDecimal, 2),
         " P99=", p99.formatFloat(ffDecimal, 2),
         " máximo=", peak.formatFloat(ffDecimal, 2),
         " ms CLI=", cliSize, " web=", webSize, " bytes"
    check avg <= 50
    check p99 <= 150
    check peak <= 300
    check max(cliSize, webSize) <= 5_000_000

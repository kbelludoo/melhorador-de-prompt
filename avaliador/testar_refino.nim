## Testes de caixa-preta do refinador (porte de testar_refino.py).
## Requer os binarios avaliar_prompt e web compilados ao lado deste arquivo
## (ou no diretorio do executavel de teste / variaveis AVALIADOR_EXE e WEB_EXE).
import std/[unittest, os, osproc, json, strutils, net, monotimes, times,
            algorithm, math, streams, sha1, strtabs]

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
             headers: openArray[(string, string)] = [],
             host = ""): tuple[code: int, body: string] =
  ## HTTP cru: controle total de Host/Origin, sem excecao em 4xx.
  let sock = newSocket()
  defer: sock.close()
  sock.connect("127.0.0.1", Port(port), timeout = 3000)
  var req = metodo & " " & rota & " HTTP/1.1\r\nHost: " &
            (if host.len > 0: host else: "127.0.0.1:" & $port) &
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

  test "HTTP melhorar: cache semeado sem rede, molde+aviso sem pesquisa":
    # Ciclo 22: web ganha o melhorar (mesmo nucleo da CLI). Cache
    # semeado + PATH vazio no processo da web provam que nao tocou
    # a rede externa; pesquisa=0 e o parametro de teste/sem rede.
    let cacheDir = tmpDir / "cache-fontes-ciclo22"
    createDir(cacheDir / "fontes")
    let chave = $secureHash("Uno 94|rapida|en-US|5")
    writeFile(cacheDir / "fontes" / (chave & ".json"),
      $(%*{"gravado_em": epochTime(), "fontes": [
        {"titulo": "Fiat Uno 1994 ficha tecnica",
         "url": "https://exemplo.invalid/uno94",
         "trecho": "O Uno 1994 tem motor 1.0, 58 cv"}]}))
    let probe = newSocket()
    probe.bindAddr(Port(0), "127.0.0.1")
    port = int(probe.getLocalAddr()[1])
    probe.close()
    var env = newStringTable()
    for k, v in envPairs(): env[k] = v
    env["CORRETOR_CEGO_CACHE_DIR"] = cacheDir
    env["PATH"] = "/nonexistent"
    let procWeb = startProcess(web, workingDir = tmpDir, args = [$port],
                               env = env, options = {poUsePath})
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
    check "id=\"improve\"" in html
    check "/melhorar" in html
    check "pesquisar o assunto" in html
    let h = [("X-Prompt", "1")]
    let pedido = "faca um Uno 94 rapido"
    # Seguranca local igual a do /refinar: sem X-Prompt, Origin de
    # fora ou Host errado nao dispara pesquisa nem le resposta.
    check request("POST", "/melhorar", pedido).code == 403
    check request("POST", "/melhorar", pedido,
                  [("X-Prompt", "1"),
                   ("Origin", "http://example.org")]).code == 403
    check request("POST", "/melhorar", pedido, h,
                  host = "example.org").code == 403
    check request("GET", "/melhorar").code == 405
    # Com cache semeado: molde, fato citado no ESCOPO, dicas, nota
    # e placeholders num JSON so.
    let inicio = getMonoTime()
    let (code, body) = request("POST", "/melhorar", pedido, h)
    let ms = float((getMonoTime() - inicio).inNanoseconds) / 1e6
    check code == 200
    let d = parseJson(body)
    check d["consulta_pesquisa"].getStr() == "Uno 94"
    check d["fontes"].len == 1
    check d["fontes"][0]["url"].getStr() ==
          "https://exemplo.invalid/uno94"
    check "aviso_pesquisa" notin d
    let molde = d["molde"].getStr()
    check "[VISAO] faca um Uno 94 rapido" in molde
    let escopo = molde[molde.find("ESCOPO / CENA") ..<
                       molde.find("INTERFACES / CONTROLES")]
    check "Referencia a confirmar (nao e requisito): " &
          "O Uno 1994 tem motor 1.0, 58 cv" in escopo
    check d["dicas"].len == 1
    check d["dicas"][0]["termo"].getStr() == "rapido"
    check "P99" in d["dicas"][0]["metrica_sugerida"].getStr()
    check d["nota"].getInt() == d["depois"]["nota"].getInt()
    check "penalidades: placeholders -15 (13 nao preenchidos)" in
          d["resumo_nota"].getStr()
    check d["placeholders_nao_preenchidos"].getInt() == 13
    check d["placeholders_lista"].len == 13
    check "<N>" in $d["placeholders_lista"]
    check d["secoes_sem_conteudo"].len > 0
    echo "HTTP melhorar com cache semeado: ", ms.formatFloat(ffDecimal, 1),
         " ms, nota ", d["nota"].getInt(), "/100"
    check ms < 3000
    # Sem pesquisa (pesquisa=0): molde com aviso, sem fato, mesma
    # nota (fato citado nao infla) e mesmas dicas/placeholders.
    let (codeSem, bodySem) = request(
      "POST", "/melhorar?pesquisa=0", pedido, h)
    check codeSem == 200
    let sem = parseJson(bodySem)
    check "pesquisa desligada" in sem["aviso_pesquisa"].getStr()
    check sem["fontes"].len == 0
    check "O Uno 1994 tem motor" notin sem["molde"].getStr()
    check sem["nota"].getInt() == d["nota"].getInt()
    check sem["placeholders_lista"] == d["placeholders_lista"]
    check sem["dicas"] == d["dicas"]
    # So stopwords: molde com aviso, 200, sem buscar lixo.
    let (codeStop, bodyStop) = request("POST", "/melhorar", "faca um", h)
    check codeStop == 200
    check "sem assunto" in parseJson(bodyStop)["aviso_pesquisa"].getStr()
    # Parametro/pedido invalido: 400 com erro, sem molde.
    for rota in ["/melhorar?nivel=turbo", "/melhorar?timeout=0",
                 "/melhorar?timeout=121", "/melhorar?max=abc",
                 "/melhorar?max=0", "/melhorar?mercado=pt_BR!",
                 "/melhorar?pesquisa=2"]:
      let (c, b) = request("POST", rota, pedido, h)
      check c == 400
      check parseJson(b)["erro"].getStr().len > 0
    check request("POST", "/melhorar", " ", h).code == 400
    check request("POST", "/melhorar", "\xff", h).code == 400

  test "HTTP robustez: hostil vira erro claro, servidor segue vivo":
    # Ciclo 26: marretada na web local. Defeitos provados antes:
    # /otimizar vazio/UTF-8 = 500 generico (validava so depois de
    # chamar o subprocesso); corpo >64 KB enviado inteiro cortava
    # a conexao sem resposta; mercado=-- passava; parametro
    # desconhecido/duplicado/sem '=' era ignorado em silencio;
    # metodo errado e rota inexistente = 404 vazio.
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
    for attempt in 1 .. 50:
      try:
        (status, _) = request("GET", "/")
        break
      except OSError:
        sleep(40)
    check status == 200
    let h = [("X-Prompt", "1")]
    let pedido = "faca um Uno 94 rapido"
    # Seguranca local: 403 com erro generico em JSON (sem revelar
    # qual checagem falhou), nao corpo vazio.
    let (c403, b403) = request("POST", "/refinar", pedido)
    check c403 == 403
    check "Acesso negado" in parseJson(b403)["erro"].getStr()
    # Metodo errado em rota conhecida: 405 com erro; rota
    # desconhecida: 404 com erro (antes: 404 vazio pros dois).
    let (cPut, bPut) = request("PUT", "/refinar", pedido, h)
    check cPut == 405
    check "POST" in parseJson(bPut)["erro"].getStr()
    check request("POST", "/", pedido, h).code == 405
    check request("GET", "/melhorar").code == 405
    let (c404, b404) = request("POST", "/nada", pedido, h)
    check c404 == 404
    check "/nada" in parseJson(b404)["erro"].getStr()
    # Query hostil do /melhorar: desconhecido, duplicado, sem '='
    # e mercado fora do formato sao 400; formato valido passa.
    for rota in ["/melhorar?pesquisa=0&turbo=1",
                 "/melhorar?pesquisa=0&max=5&max=0",
                 "/melhorar?pesquisa=0&max",
                 "/melhorar?pesquisa=0&mercado=--",
                 "/melhorar?pesquisa=0&mercado=a-",
                 "/melhorar?pesquisa=0&mercado=abcdefghij"]:
      let (c, b) = request("POST", rota, pedido, h)
      check c == 400
      check parseJson(b)["erro"].getStr().len > 0
    check request("POST", "/melhorar?pesquisa=0&mercado=pt",
                  pedido, h).code == 200
    check request("POST", "/melhorar?pesquisa=0&mercado=zh-Hans",
                  pedido, h).code == 200
    # Corpo grande dentro do limite novo (200 KB): 200, nao corte.
    check request("POST", "/refinar", repeat("a ", 100_000), h).code == 200
    # Acima do limite util, enviado inteiro: 413 com erro em JSON,
    # nao conexao cortada sem resposta.
    let (c413, b413) = request("POST", "/refinar",
                               repeat("a", 2_000_000), h)
    check c413 == 413
    check "grande demais" in parseJson(b413)["erro"].getStr()
    check request("POST", "/refinar",
                  repeat("a", 17_000_000), h).code == 413
    # Acima do teto de leitura: 413 (so cabecalho, sem mandar o corpo).
    block:
      let sock = newSocket()
      defer: sock.close()
      sock.connect("127.0.0.1", Port(port), timeout = 3000)
      sock.send("POST /refinar HTTP/1.1\r\nHost: 127.0.0.1:" & $port &
                "\r\nContent-Length: 513000000\r\nX-Prompt: 1\r\n" &
                "Connection: close\r\n\r\n")
      var resp = ""
      var buf = newString(4096)
      while true:
        let n = sock.recv(buf, buf.len, timeout = 3000)
        if n <= 0: break
        resp.add(buf[0 ..< n])
      check resp.startsWith("HTTP/1.1 413")
    # /otimizar com a web isolada (sem avaliar_prompt ao lado):
    # pedido invalido e 400 do pedido, nao 500 do servidor; pedido
    # valido sem o binario irmao e 500 dizendo o que falta.
    let isolado = tmpDir / "web-isolada-ciclo26"
    createDir(isolado)
    let webIso = isolado / ("web" & splitFile(web).ext)
    copyFile(web, webIso)
    setFilePermissions(webIso, {fpUserExec, fpUserRead, fpUserWrite})
    let probe2 = newSocket()
    probe2.bindAddr(Port(0), "127.0.0.1")
    let portIso = int(probe2.getLocalAddr()[1])
    probe2.close()
    let procIso = startProcess(webIso, workingDir = isolado,
                               args = [$portIso], options = {poUsePath})
    defer:
      procIso.terminate()
      discard procIso.waitForExit(5000)
      procIso.close()
    port = portIso
    status = 0
    for attempt in 1 .. 50:
      try:
        (status, _) = request("GET", "/")
        break
      except OSError:
        sleep(40)
    check status == 200
    check request("POST", "/otimizar", "", h).code == 400
    check request("POST", "/otimizar", "   ", h).code == 400
    check request("POST", "/otimizar", "\xff\xfe", h).code == 400
    let (c500, b500) = request("POST", "/otimizar",
                               "Faca algo robusto.", h)
    check c500 == 500
    check "avaliar_prompt" in parseJson(b500)["erro"].getStr()
    echo "HTTP robustez OK"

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

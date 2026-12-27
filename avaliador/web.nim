import std/[asynchttpserver, asyncdispatch, json, strutils, os, osproc, streams]
import avaliar_prompt

const page = staticRead("index.html")
let port = if paramCount() == 0: 18768 else: parseInt(paramStr(1))
if port notin 1024..65535: quit("Porta inválida", 1)
proc address(): string = "127.0.0.1:" & $port

proc optimize(text: string): JsonNode =
  if paramCount() != 2 or not fileExists(paramStr(2)):
    raise newException(ValueError, "Inicie web com a porta e o caminho do Python com tiktoken.")
  let child = startProcess(absolutePath(paramStr(2)),
    args = ["-I", getAppDir() / "tokens.py", "-", "--otimizar"], options = {})
  defer: child.close()
  child.inputStream.write(text)
  child.inputStream.close()
  let answer = child.outputStream.readAll()
  if child.waitForExit() notin [0, 2] or not answer.startsWith("{"):
    raise newException(ValueError, "Confira o tokenizador, o pedido e o binário avaliar_prompt.")
  result = parseJson(answer)

proc handle(req: Request) {.async, gcsafe.} =
  let host = address()
  let headers = newHttpHeaders({"Cache-Control":"no-store",
    "X-Content-Type-Options":"nosniff",
    "Content-Security-Policy":"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'"})
  if req.headers.getOrDefault("Host") != host or
      (req.headers.hasKey("Origin") and req.headers["Origin"] != "http://" & host):
    await req.respond(Http403, "", headers)
  elif req.reqMethod == HttpGet and req.url.path == "/":
    headers["Content-Type"] = "text/html; charset=utf-8"
    await req.respond(Http200, page, headers)
  elif req.reqMethod == HttpPost and req.url.path in ["/refinar", "/otimizar"]:
    if req.headers.getOrDefault("X-Prompt") != "1":
      await req.respond(Http403, "", headers)
      return
    headers["Content-Type"] = "application/json; charset=utf-8"
    try:
      let data = if req.url.path == "/otimizar": optimize(req.body) else: refine(req.body)
      await req.respond(Http200, $data, headers)
    except ValueError as e:
      await req.respond(Http400, $(%*{"erro":e.msg}), headers)
    except CatchableError:
      await req.respond(Http500, $(%*{"erro":"Falha no processamento local."}), headers)
  else:
    await req.respond(Http404, "", headers)

echo "http://", address()
waitFor newAsyncHttpServer(maxBody = 65536).serve(Port(port), handle, "127.0.0.1")

## Web local do melhorador: refinar/otimizar texto colado (fica na
## maquina) e melhorar pedido curto (molde + pesquisa do assunto
## com teto de tempo e cache, igual ao `corretor-cego melhorar`).
##
## Seguranca local: bind so em 127.0.0.1, Host tem que ser o
## endereco local, Origin (quando vem) tem que ser a propria
## origem e POST exige o cabecalho X-Prompt: 1 (site de fora nao
## dispara refinar/melhorar nem le a resposta). A pesquisa do
## /melhorar sai para a internet (Bing/Wikipedia, via pesquisa.nim)
## com a consulta do assunto; `?pesquisa=0` desliga (teste/sem
## rede) e entrega so o molde com aviso. Durante a pesquisa o
## servidor local espera (uma por vez, ate o teto): e ferramenta
## de um usuario so, nao servico.
##
## POST /melhorar[?nivel=rapida|profunda&mercado=pt-BR&max=5&
##                timeout=45&pesquisa=0|1]
##   corpo = pedido curto; resposta JSON de melhorarJson (molde com
##   fato citado, fontes, dicas, nota, placeholders). Sem rede/sem
##   fonte: 200 com molde + aviso_pesquisa. Parametro invalido ou
##   pedido vazio/fora de UTF-8: 400 {erro}.

import std/[asynchttpserver, asyncdispatch, json, strutils, os, uri]
import avaliar_prompt, tokens, melhorar, pesquisa

const page = staticRead("index.html")
let port = if paramCount() == 0: 18768 else: parseInt(paramStr(1))
if port notin 1024..65535: quit("Porta inválida", 1)
proc address(): string = "127.0.0.1:" & $port

proc parametro(query, nome, padrao: string): string =
  ## Um parametro da query (decodificado); ausente = padrao.
  for parte in query.split('&'):
    let eq = parte.find('=')
    if eq > 0 and decodeUrl(parte[0 ..< eq]) == nome:
      return decodeUrl(parte[eq + 1 .. ^1])
  padrao

proc inteiroNaFaixa(bruto, nome: string, minimo, maximo: int): int =
  try:
    result = parseInt(bruto)
  except ValueError:
    raise newException(ValueError,
      nome & " deve ser um numero inteiro; recebido: '" & bruto & "'")
  if result < minimo or result > maximo:
    raise newException(ValueError,
      nome & " deve ficar entre " & $minimo & " e " & $maximo &
      "; recebido: " & $result)

proc melhorarDaQuery(corpo, query: string): JsonNode =
  ## Valida os parametros da rota e roda o nucleo compartilhado.
  ## ValueError = parametro/pedido invalido (400); sem rede nao e
  ## erro (molde + aviso, dentro do nucleo).
  let nivel = parametro(query, "nivel", "rapida").toLowerAscii()
  let profundo = case nivel
    of "rapida", "rápida": false
    of "profunda": true
    else:
      raise newException(ValueError,
        "nivel deve ser rapida ou profunda; recebido: '" & nivel & "'")
  let mercado = parametro(query, "mercado", "en-US")
  if mercado.len < 2 or mercado.len > 10 or
     not mercado.allCharsInSet({'A'..'Z', 'a'..'z', '-'}):
    raise newException(ValueError,
      "mercado invalido (ex.: en-US, pt-BR); recebido: '" &
      mercado & "'")
  let maximo = inteiroNaFaixa(parametro(query, "max", "5"),
                              "max", 1, 10)
  let timeout = inteiroNaFaixa(
    parametro(query, "timeout", $TetoPesquisaSegundos),
    "timeout", 1, MaxTimeoutPesquisaSegundos)
  let pesquisaParam = parametro(query, "pesquisa", "1")
  if pesquisaParam notin ["0", "1"]:
    raise newException(ValueError,
      "pesquisa deve ser 0 ou 1; recebido: '" & pesquisaParam & "'")
  melhorarJson(melhorarPedido(corpo, profundo, mercado, $maximo,
                              usarCache = true,
                              timeoutSeg = timeout.float,
                              pesquisar = pesquisaParam == "1"))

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
  elif req.reqMethod == HttpPost and
      req.url.path in ["/refinar", "/otimizar", "/melhorar"]:
    if req.headers.getOrDefault("X-Prompt") != "1":
      await req.respond(Http403, "", headers)
      return
    headers["Content-Type"] = "application/json; charset=utf-8"
    try:
      let data = if req.url.path == "/otimizar":
                     (block:
                        var r: JsonNode
                        {.cast(gcsafe).}: r = tokens.optimize(req.body)
                        r)
                   elif req.url.path == "/melhorar":
                     (block:
                        var r: JsonNode
                        # Pesquisa bloqueia ate o teto (ver cabecalho):
                        # servidor local de um usuario so.
                        {.cast(gcsafe).}:
                          r = melhorarDaQuery(req.body, req.url.query)
                        r)
                   else: refine(req.body)
      await req.respond(Http200, $data, headers)
    except ValueError as e:
      await req.respond(Http400, $(%*{"erro":e.msg}), headers)
    except CatchableError:
      await req.respond(Http500, $(%*{"erro":"Falha no processamento local."}), headers)
  else:
    await req.respond(Http404, "", headers)

echo "http://", address()
waitFor newAsyncHttpServer(maxBody = 65536).serve(Port(port), handle, "127.0.0.1")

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
##   fonte: 200 com molde + aviso_pesquisa. Parametro invalido,
##   desconhecido ou duplicado, ou pedido vazio/fora de UTF-8:
##   400 {erro}. Rota desconhecida: 404 {erro}; rota conhecida com
##   metodo errado: 405 {erro} + Allow. Corpo util ate 1 MB (a
##   pagina avisa antes de enviar); entre 1 MB e o teto de leitura
##   do servidor (512 MB) o handler responde 413 {erro} sem
##   processar, em vez de a conexao cortar sem resposta.

import std/[asynchttpserver, asyncdispatch, json, strutils, os, uri]
import avaliar_prompt, tokens, melhorar, pesquisa
import ambiente  # pipe quebrado: stderr seguro + exit 141

const page = staticRead("index.html")
const MaxBodyBytes = 1_000_000
# Teto de leitura do asynchttpserver: maior que o limite util
# para o handler conseguir responder 413 {erro} a corpo grande
# enviado inteiro (acima do teto de leitura ele rejeita antes do
# handler e a conexao pode cortar sem resposta). Ferramenta
# local de um usuario so; 512 MB transitorios por requisicao.
const MaxLeituraBytes = 512_000_000
let port = if paramCount() == 0: 18768 else: parseInt(paramStr(1))
if port notin 1024..65535:
  escreverErro("Porta inválida")
  sairCli(1)
proc address(): string = "127.0.0.1:" & $port

const ParametrosMelhorar = ["nivel", "mercado", "max", "timeout",
                            "pesquisa"]

proc parametros(query: string): seq[(string, string)] =
  ## Parametros da query validados: parte sem '=', nome
  ## desconhecido ou repetido e erro (400), nao lixo ignorado em
  ## silencio (quem chamou acha que configurou). Parte vazia
  ## ('&&', '&' no fim) e tolerada.
  for parte in query.split('&'):
    if parte.len == 0: continue
    let eq = parte.find('=')
    if eq <= 0:
      raise newException(ValueError,
        "parametro malformado (esperado nome=valor): '" & parte & "'")
    let nome = decodeUrl(parte[0 ..< eq])
    if nome notin ParametrosMelhorar:
      raise newException(ValueError,
        "parametro desconhecido: '" & nome & "' (validos: " &
        ParametrosMelhorar.join(", ") & ")")
    for (existente, _) in result:
      if existente == nome:
        raise newException(ValueError,
          "parametro duplicado: '" & nome & "'")
    result.add((nome, decodeUrl(parte[eq + 1 .. ^1])))

proc parametro(params: seq[(string, string)], nome,
               padrao: string): string =
  for (n, v) in params:
    if n == nome: return v
  padrao

proc mercadoValido(mercado: string): bool =
  ## Formato de mercado da busca: 2 letras, com regiao/escrita
  ## opcional de 2 a 4 letras (pt, pt-BR, zh-Hans). '--', 'a-' ou
  ## 'abcdefghij' nao sao mercado e nao vao para a pesquisa.
  let partes = mercado.split('-')
  if partes.len notin {1, 2}: return false
  if partes[0].len != 2 or
     not partes[0].allCharsInSet({'A'..'Z', 'a'..'z'}): return false
  partes.len == 1 or (partes[1].len in 2..4 and
    partes[1].allCharsInSet({'A'..'Z', 'a'..'z'}))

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
  let params = parametros(query)
  let nivel = parametro(params, "nivel", "rapida").toLowerAscii()
  let profundo = case nivel
    of "rapida", "rápida": false
    of "profunda": true
    else:
      raise newException(ValueError,
        "nivel deve ser rapida ou profunda; recebido: '" & nivel & "'")
  let mercado = parametro(params, "mercado", "en-US")
  if not mercadoValido(mercado):
    raise newException(ValueError,
      "mercado invalido (ex.: en-US, pt-BR); recebido: '" &
      mercado & "'")
  let maximo = inteiroNaFaixa(parametro(params, "max", "5"),
                              "max", 1, 10)
  let timeout = inteiroNaFaixa(
    parametro(params, "timeout", $TetoPesquisaSegundos),
    "timeout", 1, MaxTimeoutPesquisaSegundos)
  let pesquisaParam = parametro(params, "pesquisa", "1")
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
    headers["Content-Type"] = "application/json; charset=utf-8"
    await req.respond(Http403, $(%*{"erro":
      "Acesso negado: a web local so aceita a propria origem."}),
      headers)
  elif req.reqMethod == HttpGet and req.url.path == "/":
    headers["Content-Type"] = "text/html; charset=utf-8"
    await req.respond(Http200, page, headers)
  elif req.reqMethod == HttpPost and
      req.url.path in ["/refinar", "/otimizar", "/melhorar"]:
    if req.headers.getOrDefault("X-Prompt") != "1":
      headers["Content-Type"] = "application/json; charset=utf-8"
      await req.respond(Http403, $(%*{"erro":
        "Acesso negado: a web local so aceita a propria origem."}),
        headers)
      return
    headers["Content-Type"] = "application/json; charset=utf-8"
    if req.body.len > MaxBodyBytes:
      await req.respond(Http413, $(%*{"erro":
        "Pedido grande demais para a web local (limite de " &
        $MaxBodyBytes & " bytes; recebido: " & $req.body.len &
        "). Para texto maior, use a CLI com arquivo."}), headers)
      return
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
    except CatchableError as e:
      # Ferramenta local do dono da maquina: a causa na mensagem
      # (ex.: avaliar_prompt faltando ao lado) vale mais que o
      # generico sem pista.
      await req.respond(Http500, $(%*{"erro":
        "Falha no processamento local: " & e.msg}), headers)
  else:
    headers["Content-Type"] = "application/json; charset=utf-8"
    let metodoCerto =
      if req.url.path == "/": "GET"
      elif req.url.path in ["/refinar", "/otimizar", "/melhorar"]: "POST"
      else: ""
    if metodoCerto.len > 0:
      headers["Allow"] = metodoCerto
      await req.respond(Http405, $(%*{"erro":
        "Metodo nao permitido nesta rota; use " & metodoCerto & "."}),
        headers)
    else:
      await req.respond(Http404, $(%*{"erro":
        "Rota nao encontrada: " & req.url.path}), headers)

echo "http://", address()
# Consumidor fechou o pipe antes da URL: nao servir as cegas.
if codigoSaidaPipe(0) == 141: sairCli(0)
waitFor newAsyncHttpServer(maxBody = MaxLeituraBytes).serve(Port(port), handle, "127.0.0.1")

## A/B pareado local. Sem serviços pagos ou execução do texto gerado.
##
## Porta de ab_modelos.py para Nim puro (stdlib apenas).
##
## Ponto de integração com o otimizador de tokens: `prepare` chama o
## binário `tokens` compilado ao lado deste executável (ou o caminho em
## TOKENS_EXE), com argumentos `- --otimizar`, o pedido cru no stdin e
## JSON na stdout com os campos `refinado` e `delta` — mesma interface
## CLI de tokens.py. Quando tokens.nim estiver pronto, basta compilar
## `tokens` no mesmo diretório; nenhum outro acoplamento existe.
import std/[httpclient, json, net, os, osproc, streams, strutils, times]
import ambiente  # pipe quebrado: stderr seguro + exit 141

type Caso* = tuple[nome, corpo: string, esperado: JsonNode]

# Critério definido antes das chamadas. Aceitar apenas a saída pedida.
let Cases*: seq[Caso] = @[
  ("soma", "calcule 17 + 28. Responda só com o número.", %"45"),
  ("ordem", "organize 9, 2, 5 em ordem crescente. Responda só com os números separados por vírgulas sem espaços.", %"2,5,9"),
  ("json", "gere somente um objeto JSON com a chave \"total\" e o inteiro 7.", %*{"total": 7}),
  ("negacao", "liste apenas a cor que NÃO é azul em [azul, verde, azul]. Responda com uma palavra minúscula.", %"verde"),
  ("traducao", "traduza \"good morning\" para português. Responda apenas com duas palavras minúsculas, sem pontuação.", %"bom dia"),
  ("filtro", "liste os números maiores que 3 e menores ou iguais a 7 entre 3, 4, 7 e 8. Use só dígitos separados por vírgula sem espaços.", %"4,7"),
  ("codigo", "escreva apenas o código do pedido aprovado. A12 recusado, B34 aprovado, C56 pendente.", %"B34"),
  ("unidade", "calcule quantos minutos há em 2 horas e 30 minutos. Responda só com o número.", %"150"),
  ("comparacao", "compare 12 e 21 e mostre somente o maior número.", %"21"),
  ("vazio", "gere apenas uma lista JSON vazia.", %*[]),
  ("logica", "analise a afirmação 'Todos os gatos são animais. Mimi é um gato. Mimi é um animal.' Responda apenas SIM ou NÃO para a conclusão.", %"SIM"),
  ("copia", "mostre apenas o identificador entre colchetes, sem os colchetes: [XP-007]. Preserve os zeros.", %"XP-007"),
]
const Prefix* = ["Por gentileza, ", "Eu gostaria que você ", "Por favor, "]

proc paramsJson*(): JsonNode =
  %*{"temperature": 0, "seed": 42, "max_tokens": 64,
     "cache_prompt": false, "stream": false}

proc contarChavesTopo(texto: string): int =
  ## Conta pares chave:valor do objeto JSON de topo, incluindo duplicadas
  ## (o parseJson as colapsaria; o Python as detecta via object_pairs_hook).
  var i = 0
  while i < texto.len and texto[i] in Whitespace: inc i
  if i >= texto.len or texto[i] != '{': return -1
  inc i
  var profundidade = 1
  var emString = false
  var escapado = false
  var esperandoChave = true
  while i < texto.len and profundidade > 0:
    let c = texto[i]
    if emString:
      if escapado: escapado = false
      elif c == '\\': escapado = true
      elif c == '"':
        emString = false
        if profundidade == 1 and esperandoChave:
          inc result
          esperandoChave = false
    else:
      case c
      of '"': emString = true
      of '{', '[': inc profundidade
      of '}', ']': dec profundidade
      of ',':
        if profundidade == 1: esperandoChave = true
      else: discard
    inc i

proc correct*(answer: string, expected: JsonNode, finish: string): bool =
  if finish != "stop": return false
  if expected.kind == JString:
    return answer.strip() == expected.getStr()
  try:
    let parsed = parseJson(answer)
    if expected.kind == JObject:
      if contarChavesTopo(answer) != expected.len: return false
    result = parsed == expected
  except CatchableError:
    result = false

proc tokensExe(): string =
  let doEnv = getEnv("TOKENS_EXE")
  if doEnv.len > 0: return doEnv
  let ext = when defined(windows): ".exe" else: ""
  getAppDir() / ("tokens" & ext)

proc optimize(raw: string): JsonNode =
  ## Chama o binário tokens (ver integração no topo do arquivo).
  let exe = tokensExe()
  if not fileExists(exe):
    raise newException(IOError,
      "binário tokens não encontrado em " & exe &
      " (compile tokens.nim ao lado ou defina TOKENS_EXE)")
  let p = startProcess(exe, args = ["-", "--otimizar"],
                       options = {poUsePath})
  p.inputStream.write(raw)
  p.inputStream.close()
  let saida = p.outputStream.readAll()
  let codigo = p.waitForExit()
  p.close()
  if codigo != 0:
    raise newException(ValueError, "tokens --otimizar saiu com " & $codigo)
  parseJson(saida)

type Tarefa* = tuple[nome, raw, compact: string, esperado: JsonNode]

proc maiusculaInicial(s: string): string =
  ## body[0].upper() + body[1:] do Python (primeiro caractere ASCII aqui).
  if s.len == 0: return s
  result = s
  result[0] = s[0].toUpperAscii()

proc prepare*(): seq[Tarefa] =
  for i, (nome, corpo, esperado) in Cases:
    let raw = Prefix[i mod Prefix.len] & corpo
    let data = optimize(raw)
    let compact = data["refinado"].getStr()
    if compact notin [raw, maiusculaInicial(corpo)] or
       data["delta"].getInt() < 0:
      raise newException(ValueError, nome & ": " & compact)
    result.add((nome, raw, compact, esperado))

# --- SHA-256 puro (a stdlib só traz SHA-1) ---
const K256: array[64, uint32] = [
  0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32, 0x3956c25b'u32, 0x59f111f1'u32,
  0x923f82a4'u32, 0xab1c5ed5'u32, 0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
  0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32, 0xe49b69c1'u32, 0xefbe4786'u32,
  0x0fc19dc6'u32, 0x240ca1cc'u32, 0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
  0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32, 0xc6e00bf3'u32, 0xd5a79147'u32,
  0x06ca6351'u32, 0x14292967'u32, 0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
  0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32, 0xa2bfe8a1'u32, 0xa81a664b'u32,
  0xc24b8b70'u32, 0xc76c51a3'u32, 0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
  0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32, 0x391c0cb3'u32, 0x4ed8aa4a'u32,
  0x5b9cca4f'u32, 0x682e6ff3'u32, 0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
  0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32]

proc rotr(x: uint32, n: int): uint32 {.inline.} =
  (x shr n) or (x shl (32 - n))

proc sha256HexArquivo*(path: string): string =
  var h: array[8, uint32] = [0x6a09e667'u32, 0xbb67ae85'u32, 0x3c6ef372'u32,
    0xa54ff53a'u32, 0x510e527f'u32, 0x9b05688c'u32, 0x1f83d9ab'u32, 0x5be0cd19'u32]
  let dados = readFile(path)
  var msg = dados
  let bits = uint64(dados.len) * 8
  msg.add('\x80')
  while msg.len mod 64 != 56: msg.add('\0')
  for i in countdown(7, 0):
    msg.add(char((bits shr (i * 8)) and 0xff))
  for bloco in countup(0, msg.len - 64, 64):
    var w: array[64, uint32]
    for i in 0 ..< 16:
      let j = bloco + i * 4
      w[i] = (uint32(msg[j]) shl 24) or (uint32(msg[j + 1]) shl 16) or
             (uint32(msg[j + 2]) shl 8) or uint32(msg[j + 3])
    for i in 16 ..< 64:
      let s0 = rotr(w[i - 15], 7) xor rotr(w[i - 15], 18) xor (w[i - 15] shr 3)
      let s1 = rotr(w[i - 2], 17) xor rotr(w[i - 2], 19) xor (w[i - 2] shr 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1
    var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
    for i in 0 ..< 64:
      let s1 = rotr(e, 6) xor rotr(e, 11) xor rotr(e, 25)
      let ch = (e and f) xor ((not e) and g)
      let t1 = hh + s1 + ch + K256[i] + w[i]
      let s0 = rotr(a, 2) xor rotr(a, 13) xor rotr(a, 22)
      let maj = (a and b) xor (a and c) xor (b and c)
      let t2 = s0 + maj
      hh = g; g = f; f = e; e = d + t1
      d = c; c = b; b = a; a = t1 + t2
    h[0] += a; h[1] += b; h[2] += c; h[3] += d
    h[4] += e; h[5] += f; h[6] += g; h[7] += hh
  for v in h:
    result.add(toHex(v, 8).toLowerAscii())

proc portaLivre(): int =
  let sock = newSocket()
  sock.bindAddr(Port(0), "127.0.0.1")
  result = int(sock.getLocalAddr()[1])
  sock.close()

proc round2(x: float): float =
  ## round(x, 2) do Python (half-even sobre o valor binário).
  let escalado = x * 100.0
  let piso = float(int(escalado))
  let frac = escalado - piso
  var arredondado: float
  if frac > 0.5: arredondado = piso + 1
  elif frac < 0.5: arredondado = piso
  else: arredondado = if int(piso) mod 2 == 0: piso else: piso + 1
  arredondado / 100.0

proc run*(server, model, folder: string, tasks: seq[Tarefa]) =
  let port = portaLivre()
  let base = "http://127.0.0.1:" & $port
  let opts = @["--host", "127.0.0.1", "-ngl", "0", "-t", "4", "-c", "2048",
               "-np", "1", "--cache-ram", "0", "--reasoning", "off"]
  let digest = sha256HexArquivo(model)
  let versao = execCmdEx(quoteShell(server) & " --version")
  if versao.exitCode != 0:
    raise newException(OSError, "falha em " & server & " --version")
  let meta = %*{"model": extractFilename(model), "sha256": digest,
                "options": opts, "params": paramsJson(),
                "version": versao.output.strip()}
  let stem = splitFile(model).name
  let log = open(folder / (stem & ".log"), fmWrite)
  let p = startProcess(server,
    args = @["-m", model, "--port", $port] & opts,
    options = {poUsePath, poStdErrToStdOut})
  # Drena a saída do servidor para o log sem bloquear.
  try:
    let cliente = newHttpClient(timeout = 2000)
    let limite = epochTime() + 120.0
    while true:
      if not p.running or epochTime() > limite:
        raise newException(IOError, "Falha ao carregar " & extractFilename(model))
      try:
        let resp = cliente.getContent(base & "/health")
        if parseJson(resp)["status"].getStr() == "ok": break
      except CatchableError:
        sleep(250)
    cliente.close()
    let outPath = folder / (stem & ".jsonl")
    if fileExists(outPath):
      raise newException(IOError, "arquivo já existe: " & outPath)
    let outFile = open(outPath, fmWrite)
    defer: outFile.close()
    outFile.writeLine($meta)
    outFile.flushFile()
    for i, (nome, raw, compact, esperado) in tasks:
      let variantes = if i mod 2 == 0: ["original", "otimizado"]
                      else: ["otimizado", "original"]
      for variant in variantes:
        let prompt = if variant == "original": raw else: compact
        var payload = paramsJson()
        payload["messages"] = %*[{"role": "user", "content": prompt}]
        let http = newHttpClient(timeout = 120_000)
        http.headers = newHttpHeaders({"Content-Type": "application/json"})
        let inicio = epochTime()
        let resp = http.postContent(base & "/v1/chat/completions", $payload)
        let elapsed = round2(1000.0 * (epochTime() - inicio))
        http.close()
        let data = parseJson(resp)
        let choice = data["choices"][0]
        let answer = choice["message"]["content"].getStr("")
        let finish = choice["finish_reason"].getStr()
        let usage = data["usage"]
        let ok = correct(answer, esperado, finish)
        let row = %*{"case": nome, "variant": variant, "prompt": prompt,
                     "expected": esperado, "answer": answer,
                     "finish": finish, "ms": elapsed, "usage": usage,
                     "ok": ok}
        outFile.writeLine($row)
        outFile.flushFile()
        echo extractFilename(model), " ", nome, " ", variant, " ", ok,
             " ", usage["total_tokens"].getInt(), " ", elapsed
  finally:
    if p.running: p.terminate()
    discard p.waitForExit(15_000)
    # Registra o que o servidor imprimiu (equivalente ao log do Python).
    try: log.write(p.outputStream.readAll())
    except CatchableError: discard
    log.close()
    p.close()

when isMainModule:
  let args = commandLineParams()
  if args.len < 3:
    escreverErro("Uso: ab_modelos <server> <out> <modelo> [modelo...]")
    sairCli(2)
  let tasks = prepare()
  createDir(args[1])
  for model in args[2 .. ^1]:
    run(absolutePath(args[0]), absolutePath(model), args[1], tasks)
  sairCli(0)  # 141 se o consumidor fechou o pipe no meio

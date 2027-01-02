## Porte de testar_otimizacao.py para Nim puro (so stdlib).
##
## Requer os binarios `tokens` e `avaliar_prompt` compilados ao lado
## deste teste (tokens.nim e CLI, sem interface importavel; a contagem
## independente de tokens usa bpe.nim importado). Sem chamadas a
## modelos. Vocabulario BPE com cache em ~/.cache/corretor-cego.
##
## Compilar e rodar (na raiz do repo):
##   nim c --mm:orc -d:release -o:avaliador/avaliar_prompt avaliador/avaliar_prompt.nim
##   nim c --mm:orc -d:release -o:avaliador/tokens avaliador/tokens.nim
##   nim c --mm:orc -d:release -o:avaliador/testar_otimizacao avaliador/testar_otimizacao.nim
##   ./avaliador/testar_otimizacao

import std/[os, osproc, streams, json, strutils, algorithm, monotimes,
            times, math]
import bpe, tokens, ambiente

when defined(windows):
  # O Windows pode resolver curl.exe antes de curl.bat em PATH.
  # Este modo e somente uma fixture do teste, executada por copias
  # do proprio binario, com nome e marcador restritos ao diretorio
  # temporario. Nenhuma URL e aberta.
  proc executarFakeDownloadWindows() {.noreturn.} =
    let pasta = getAppDir()
    let nome = extractFilename(getAppFilename()).toLowerAscii
    let marcador = pasta / "fake-download.fixture"
    if not fileExists(marcador): quit(2)
    let fonte = readFile(marcador).strip()
    if fonte notin ["valido.tiktoken", "download-truncado.tiktoken"]:
      quit(2)
    let args = argumentosUtf8()
    if args == @["--fixture-probe"]:
      echo "corretor-cego-fake-download:", nome, ":", extractFilename(pasta)
      quit(0)
    if nome == "wget.exe": quit(1)
    if args.len != 4 or args[0] != "-fsSL" or args[1] != "-o":
      quit(2)
    let raizFake = parentDir(pasta)
    let destino = absolutePath(args[2]).normalizedPath
    let pai = parentDir(destino)
    if parentDir(pai) != raizFake or
       extractFilename(pai) notin ["cache1", "cache2", "cache3", "cache4"] or
       not extractFilename(destino).startsWith("o200k_base.tiktoken.tmp-"):
      quit(2)
    if fileExists(pasta / "dormir.fixture"): sleep(1000)
    copyFile(raizFake / fonte, destino)
    quit(0)

  if extractFilename(getAppFilename()).toLowerAscii in ["curl.exe", "wget.exe"]:
    executarFakeDownloadWindows()

let dirTeste = getAppDir()
let avaliadorExe = dirTeste / (when defined(windows): "avaliar_prompt.exe"
                               else: "avaliar_prompt")

proc rodar(exe: string, args: openArray[string], entrada: string): JsonNode =
  let p = startProcess(exe, args = args, options = {poUsePath})
  p.inputStream.write(entrada)
  p.inputStream.close()
  let saida = p.outputStream.readAll()
  let code = p.waitForExit()
  p.close()
  doAssert code in {0, 2}, exe & " saiu com " & $code & ": " & saida
  parseJson(saida)

proc evaluate(texto: string): JsonNode =
  rodar(avaliadorExe, ["-", "--refinar", "--json"], texto)

# Ciclo 26: pedido vazio/fora de UTF-8 e ValueError do pedido,
# validado antes de chamar o subprocesso (na web vira 400, nao 500).
for invalido in ["", "   \n\t", "\xff\xfe"]:
  var levantou = false
  try:
    discard optimize(invalido)
  except ValueError:
    levantou = true
  doAssert levantou, "optimize devia rejeitar pedido invalido"

# (fonte, esperado); esperado vazio = fonte inalterada
let pairs = [
  ("Eu gostaria que você crie uma tabela de vendas.",
   "Crie uma tabela de vendas."),
  ("Por favor, quero que você crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos.",
   "Crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos."),
  ("Por gentileza, gere o JSON `{\"id\":42}` sem alterar o ID.", ""),
  ("Por favor, liste só os nomes.\r\nNão exiba CPF. 🐍",
   "Liste só os nomes.\r\nNão exiba CPF. 🐍"),
  ("Preciso que você escreva o valor \"A & B\".",
   "Escreva o valor \"A & B\"."),
  ("O tempo de resposta deve ser de no máximo 100 ms.",
   "Tempo de resposta <= 100 ms."),
  ("A cobertura de testes deve ser de no mínimo 95%.",
   "Cobertura de testes >= 95%."),
  ("A latência deve ser menor ou igual a 2,5 ms.\r\nO consumo de memória deve ser de no máximo 2 GB.",
   "Latência <= 2,5 ms.\r\nConsumo de memória <= 2 GB."),
  ("A taxa de sucesso deve ser maior ou igual a 99,9%.",
   "Taxa de sucesso >= 99,9%."),
  ("Por favor, gere o JSON `{\"id\":42}` sem excluir o ID.",
   "Gere o JSON `{\"id\":42}` sem excluir o ID."),
  ("Crie um CSV.", ""),
  ("Por favor, analise a primeira palavra desta frase.", ""),
  ("Por favor, traduza esta mensagem literalmente.", ""),
  ("Por favor, liste os itens.\nUsar X; não usar X", ""),
  ("A latência deve ser de no máximo 5 ms.\nA latência deve ser de no mínimo 10 ms.", ""),
  ("A latência deve ser menor que 5 ms.", ""),
  ("O tempo de resposta deve ser de no máximo 1 ms em laboratório.", ""),
  ("```\nPor favor, crie algo.\n```", ""),
  ("Se possível, crie um relatório.", ""),
  ("Não quero que você gere arquivos.", ""),
]

proc lerUtf8Sig(caminho: string): string =
  result = readFile(caminho)
  if result.startsWith("\xEF\xBB\xBF"):
    result = result[3 .. ^1]

let raiz = parentDir(dirTeste)
var corpus: seq[string] = @[]
# walkDirRec em vez de glob: o padrao com separadores nao casa no Windows.
for caminho in walkDirRec(raiz / "casos"):
  if extractFilename(caminho).startsWith("pedido-"):
    corpus.add(caminho)
corpus.sort()
doAssert corpus.len >= 10, "corpus com " & $corpus.len & " casos"

let enc = carregarBpe()

# Ciclo 28: vocabulario BPE sob corrupcao/concorrencia, sem rede
# externa (curl/wget falsos em PATH). Truncado (mesmo a 90%),
# linha invalida, rank duplicado/fora da faixa e campo a
# mais/menos sao erro claro nomeando arquivo/linha -- nunca
# contagem errada em silencio. Cache gerenciado ruim se cura
# baixando de novo; download lixo nao envenena o cache; arquivo
# explicito via CORRETOR_CEGO_O200K nunca e substituido.
block vocabularioCorrompido:
  let caminhoValido =
    if getEnv("CORRETOR_CEGO_O200K").len > 0:
      getEnv("CORRETOR_CEGO_O200K")
    else:
      dirCacheBase() / "o200k_base.tiktoken"
  let linhas = readFile(caminhoValido).splitLines()
  doAssert linhas.len >= 199_998, caminhoValido
  let dir = getTempDir() / "corretor-cego-test-bpe-ciclo28"
  if dirExists(dir): removeDir(dir)
  createDir(dir)
  let envOriginal = getEnv("CORRETOR_CEGO_O200K")
  let cacheOriginal = getEnv("CORRETOR_CEGO_CACHE_DIR")
  let pathOriginal = getEnv("PATH")
  let cwdOriginal = getCurrentDir()
  defer:
    if envOriginal.len > 0: putEnv("CORRETOR_CEGO_O200K", envOriginal)
    else: delEnv("CORRETOR_CEGO_O200K")
    if cacheOriginal.len > 0:
      putEnv("CORRETOR_CEGO_CACHE_DIR", cacheOriginal)
    else: delEnv("CORRETOR_CEGO_CACHE_DIR")
    putEnv("PATH", pathOriginal)
    setCurrentDir(cwdOriginal)
    removeDir(dir)

  proc esperaInvalido(nome, conteudo, trecho: string) =
    let caminho = dir / nome
    writeFile(caminho, conteudo)
    putEnv("CORRETOR_CEGO_O200K", caminho)
    var msg = ""
    try:
      discard carregarBpe()
    except IOError as e:
      msg = e.msg
    doAssert trecho in msg, nome & ": " & msg
    # Arquivo explicito ruim nunca e substituido/apagado.
    doAssert readFile(caminho) == conteudo, nome

  let inteiro = linhas[0 ..< 199_998].join("\n") & "\n"
  esperaInvalido("trunc90.tiktoken",
                 linhas[0 ..< 180_000].join("\n") & "\n", "180000 ranks")
  esperaInvalido("trunc-menos1.tiktoken",
                 linhas[0 ..< 199_997].join("\n") & "\n", "199997 ranks")
  esperaInvalido("vazio.tiktoken", "", "0 ranks")
  esperaInvalido("linha-invalida.tiktoken",
                 inteiro & "!!!nao-base64!!! xyz\n", "linha 199999")
  esperaInvalido("rank-negativo.tiktoken",
                 inteiro & "aGVsbG8= -5\n", "rank nao numerico")
  esperaInvalido("rank-duplicado.tiktoken",
                 inteiro & "aGVsbG8= 5\n", "repete o rank 5")
  esperaInvalido("tres-campos.tiktoken",
                 inteiro & "aGVsbG8= 5 extra\n", "3 campo(s)")
  esperaInvalido("um-campo.tiktoken", inteiro & "aGVsbG8=\n",
                 "1 campo(s)")
  var tokenDup = linhas[0 ..< 199_997]
  tokenDup.add("IQ== 199997")
  esperaInvalido("token-duplicado.tiktoken",
                 tokenDup.join("\n") & "\n", "repete um token")
  var b64Ruim = linhas[0 ..< 199_997]
  b64Ruim.add("!!! 199997")
  esperaInvalido("base64-ruim.tiktoken", b64Ruim.join("\n") & "\n",
                 "base64 invalido")
  # Diretorio e inexistente via variavel: erro nomeando a
  # variavel, sem baixar nem criar nada.
  createDir(dir / "dir.tiktoken")
  putEnv("CORRETOR_CEGO_O200K", dir / "dir.tiktoken")
  var msgDir = ""
  try: discard carregarBpe()
  except IOError as e: msgDir = e.msg
  doAssert "CORRETOR_CEGO_O200K aponta para um diretorio" in msgDir,
           msgDir
  putEnv("CORRETOR_CEGO_O200K", dir / "nao" / "existe.tiktoken")
  var msgNao = ""
  try: discard carregarBpe()
  except IOError as e: msgNao = e.msg
  doAssert "arquivo inexistente" in msgNao, msgNao
  doAssert not dirExists(dir / "nao")
  delEnv("CORRETOR_CEGO_O200K")

  # Curl/wget falsos: curl copia `fonte` para o destino do -o
  # (com pausa opcional p/ alargar a janela da concorrencia),
  # wget sempre falha. Sem rede externa nos dois sistemas.
  proc fakeDownload(pasta, fonte: string, dormir: bool) =
    createDir(pasta)
    when defined(windows):
      doAssert parentDir(fonte) == parentDir(pasta)
      writeFile(pasta / "fake-download.fixture", extractFilename(fonte))
      if dormir: writeFile(pasta / "dormir.fixture", "")
      copyFile(getAppFilename(), pasta / "curl.exe")
      copyFile(getAppFilename(), pasta / "wget.exe")
    else:
      writeFile(pasta / "curl",
        "#!/bin/sh\n" &
        (if dormir: "sleep 1\n" else: "") &
        "out=\"\"\n" &
        "while [ $# -gt 0 ]; do " &
        "if [ \"$1\" = \"-o\" ]; then shift; out=\"$1\"; fi; " &
        "shift; done\n" &
        "cp \"" & fonte & "\" \"$out\"\n")
      writeFile(pasta / "wget", "#!/bin/sh\nexit 1\n")
      setFilePermissions(pasta / "curl",
                         {fpUserExec, fpUserRead, fpUserWrite})
      setFilePermissions(pasta / "wget",
                         {fpUserExec, fpUserRead, fpUserWrite})

  proc selecionarFakeDownload(pasta: string) =
    when defined(windows):
      # O shell do Windows procura executaveis no diretorio atual
      # antes de PATH. Use uma fixture .exe real no CWD e prove a
      # selecao pelos mesmos execCmdEx usados em bpe.nim, sem URL.
      # Se outro executavel for resolvido, o teste para antes de
      # carregarBpe() (nunca tenta uma transferencia real).
      setCurrentDir(pasta)
      putEnv("PATH", pasta)
      for nome in ["curl", "wget"]:
        let (saida, codigo) = execCmdEx(nome & " --fixture-probe")
        doAssert codigo == 0 and saida.strip() ==
          "corretor-cego-fake-download:" & nome & ".exe:" &
          extractFilename(pasta), "fixture de download nao selecionada: " & nome
    else:
      putEnv("PATH", pasta & $PathSep & pathOriginal)

  let valido = dir / "valido.tiktoken"
  writeFile(valido, inteiro)
  # Cache gerenciado truncado se cura com o download valido.
  let cache1 = dir / "cache1"
  createDir(cache1)
  writeFile(cache1 / "o200k_base.tiktoken",
            linhas[0 ..< 90_000].join("\n") & "\n")
  fakeDownload(dir / "fake-bom", valido, dormir = false)
  selecionarFakeDownload(dir / "fake-bom")
  putEnv("CORRETOR_CEGO_CACHE_DIR", cache1)
  let curado = carregarBpe()
  doAssert contarTokens(curado, "crie um relatorio") ==
           contarTokens(enc, "crie um relatorio")
  doAssert readFile(cache1 / "o200k_base.tiktoken") == inteiro
  # Download truncado/lixo nao envenena cache vazio nem deixa tmp.
  let cache2 = dir / "cache2"
  createDir(cache2)
  let truncado = dir / "download-truncado.tiktoken"
  writeFile(truncado, linhas[0 ..< 180_000].join("\n") & "\n")
  fakeDownload(dir / "fake-ruim", truncado, dormir = false)
  selecionarFakeDownload(dir / "fake-ruim")
  putEnv("CORRETOR_CEGO_CACHE_DIR", cache2)
  var msgLixo = ""
  try: discard carregarBpe()
  except IOError as e: msgLixo = e.msg
  doAssert "nao era o vocabulario valido" in msgLixo, msgLixo
  doAssert not fileExists(cache2 / "o200k_base.tiktoken")
  for _, caminho in walkDir(cache2):
    doAssert ".tmp-" notin caminho, caminho
  # Cache ruim + download falhando: erro com os dois fatos e o
  # arquivo ruim intacto.
  let cache3 = dir / "cache3"
  createDir(cache3)
  let ruim3 = linhas[0 ..< 90_000].join("\n") & "\n"
  writeFile(cache3 / "o200k_base.tiktoken", ruim3)
  putEnv("CORRETOR_CEGO_CACHE_DIR", cache3)
  var msgDois = ""
  try: discard carregarBpe()
  except IOError as e: msgDois = e.msg
  doAssert "90000 ranks" in msgDois and
           "tentei baixar de novo e falhou" in msgDois, msgDois
  doAssert readFile(cache3 / "o200k_base.tiktoken") == ruim3
  # Duas instancias baixando ao mesmo tempo no cache vazio:
  # as duas terminam bem, cache inteiro, nenhum tmp orfao.
  let tokensExe = dirTeste / (when defined(windows): "tokens.exe"
                              else: "tokens")
  doAssert fileExists(tokensExe), tokensExe
  let pedido = dir / "pedido.txt"
  let alternativa = dir / "alt.txt"
  writeFile(pedido, "crie um relatorio simples de vendas\n")
  writeFile(alternativa, "crie um relatorio\n")
  let cache4 = dir / "cache4"
  createDir(cache4)
  fakeDownload(dir / "fake-lento", valido, dormir = true)
  selecionarFakeDownload(dir / "fake-lento")
  putEnv("CORRETOR_CEGO_CACHE_DIR", cache4)
  var processos: seq[Process] = @[]
  for i in 1 .. 2:
    processos.add(startProcess(tokensExe,
                               args = [pedido, alternativa],
                               options = {poUsePath,
                                          poStdErrToStdOut}))
  for p in processos:
    let saida = p.outputStream.readAll()
    doAssert p.waitForExit() == 0, saida
    doAssert "\"antes\": 9" in saida, saida
    p.close()
  doAssert readFile(cache4 / "o200k_base.tiktoken") == inteiro
  for _, caminho in walkDir(cache4):
    doAssert ".tmp-" notin caminho, caminho
  # Defeito 5: tokens com pedido inexistente ou diretorio e
  # erro claro exit 2 nomeando o arquivo, sem stack trace.
  for entrada in [dir / "nao-existe.txt", dir / "dir.tiktoken"]:
    let (saida, codigo) = execCmdEx(
      quoteShell(tokensExe) & " " & quoteShell(entrada) & " " &
      quoteShell(alternativa))
    doAssert codigo == 2, entrada & ": " & saida
    doAssert "nao consegui ler" in saida, saida
    doAssert "unhandled" notin saida, saida
  echo "vocabulario BPE ciclo 28: corrupcao/autocura/concorrencia OK"
var total, saved, changes = 0
for (source, esperado) in pairs:
  let data = optimize(source)
  let target = data["refinado"].getStr()
  doAssert target == (if esperado.len > 0: esperado else: source),
    source & " -> " & target & " (" & data["regra"].getStr() & ")"
  let a = contarTokens(enc, source)
  let b = contarTokens(enc, target)
  doAssert a >= b and a - b == data["tokens"]["economia"].getInt() and
           data["delta"].getInt() >= 0
  doAssert optimize(target)["refinado"].getStr() == target
  total += a
  saved += a - b
  if a > b: inc changes
echo "pares ", pairs.len, " reduções ", changes, " tokens ", total,
     " -> ", total - saved, " economia ", saved

total = 0; saved = 0; changes = 0
for caminho in corpus:
  let source = lerUtf8Sig(caminho)
  let data = optimize(source)
  let target = data["refinado"].getStr()
  let a = contarTokens(enc, source)
  let b = contarTokens(enc, target)
  doAssert a >= b and data["delta"].getInt() >= 0, caminho
  if source != target:
    doAssert data["regra"].getStr() == "títulos do protocolo", caminho
    var restored = target
    for (full, short) in Headings:
      restored = restored.replace(short, full)
    doAssert restored == source, caminho
    doAssert data["depois"]["nota"].getInt() == 100, caminho
    inc changes
  doAssert optimize(target)["refinado"].getStr() == target, caminho
  total += a
  saved += a - b
echo "corpus ", corpus.len, " reduções ", changes, " tokens ", total,
     " -> ", total - saved
doAssert changes >= 1

let body = "Crie um relatório."
let wrapped = evaluate(body)["refinado"].getStr()
let meta = optimize(wrapped)
doAssert body in meta["refinado"].getStr() and
         meta["tokens"]["economia"].getInt() > 0 and
         meta["delta"].getInt() >= 0
echo "molde ", meta["tokens"]

var tempos: seq[float] = @[]
for i in 0 ..< 100:
  let inicio = getMonoTime()
  discard optimize(pairs[i mod pairs.len][0])
  tempos.add(float((getMonoTime() - inicio).inNanoseconds) / 1e6)
let avg = sum(tempos) / float(tempos.len)
tempos.sort()
let p99 = tempos[98]
let peak = tempos[^1]
echo "100 chamadas aquecidas média=", avg.formatFloat(ffDecimal, 2),
     " P99=", p99.formatFloat(ffDecimal, 2),
     " máximo=", peak.formatFloat(ffDecimal, 2), " ms"
doAssert avg <= 100 and p99 <= 300 and peak <= 500

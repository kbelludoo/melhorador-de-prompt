## Ambiente por sistema operacional: caminho de cache, console e
## argumentos em UTF-8 no Windows.
##
## No Windows, o argv do C chega na pagina de codigo ANSI do sistema
## (1252 no pt-BR): "faca coracao" com acentos virava byte solto
## invalido em UTF-8 dentro do molde, e o console imprimia a saida
## UTF-8 na pagina errada (acento quebrado na tela). A correcao e
## ler a linha de comando larga (GetCommandLineW) e converter
## UTF-16 -> UTF-8, e por o console em 65001 (UTF-8). Arquivo
## continua igual: o Nim ja abre caminho UTF-8 via _wfopen.
##
## Cache: Linux/macOS seguem em ~/.cache/corretor-cego; no Windows
## o lugar certo e %LOCALAPPDATA%\corretor-cego (antes era
## %USERPROFILE%\.cache\corretor-cego). CORRETOR_CEGO_CACHE_DIR
## continua mandando nos dois.

import std/[os, times, monotimes]

proc dirCachePadrao*(home, localAppData: string, windows: bool): string =
  ## Base do cache sem a variavel de ambiente. Puro, testavel em
  ## qualquer sistema (o separador e o do sistema que roda).
  if windows and localAppData.len > 0:
    localAppData / "corretor-cego"
  else:
    home / ".cache" / "corretor-cego"

proc dirCacheBase*(): string =
  ## Base do cache: fontes em <base>/fontes, vocabulario BPE em
  ## <base>/o200k_base.tiktoken.
  let doEnv = getEnv("CORRETOR_CEGO_CACHE_DIR")
  if doEnv.len > 0: return doEnv
  dirCachePadrao(getHomeDir(), getEnv("LOCALAPPDATA"),
                 defined(windows))

proc utf16ParaUtf8*(unidades: openArray[uint16]): string =
  ## UTF-16 (com pares substitutos) -> UTF-8. Substituto solto
  ## vira U+FFFD, nunca byte invalido. Puro, testavel sem Windows.
  var i = 0
  while i < unidades.len:
    var cp = int(unidades[i])
    inc i
    if cp >= 0xD800 and cp <= 0xDBFF:
      if i < unidades.len and int(unidades[i]) >= 0xDC00 and
         int(unidades[i]) <= 0xDFFF:
        cp = 0x10000 + ((cp - 0xD800) shl 10) +
             (int(unidades[i]) - 0xDC00)
        inc i
      else:
        cp = 0xFFFD
    elif cp >= 0xDC00 and cp <= 0xDFFF:
      cp = 0xFFFD
    if cp < 0x80:
      result.add(char(cp))
    elif cp < 0x800:
      result.add(char(0xC0 or (cp shr 6)))
      result.add(char(0x80 or (cp and 0x3F)))
    elif cp < 0x10000:
      result.add(char(0xE0 or (cp shr 12)))
      result.add(char(0x80 or ((cp shr 6) and 0x3F)))
      result.add(char(0x80 or (cp and 0x3F)))
    else:
      result.add(char(0xF0 or (cp shr 18)))
      result.add(char(0x80 or ((cp shr 12) and 0x3F)))
      result.add(char(0x80 or ((cp shr 6) and 0x3F)))
      result.add(char(0x80 or (cp and 0x3F)))

when defined(windows):
  type WStr = ptr UncheckedArray[uint16]
  proc getCommandLineW(): WStr {.
    importc: "GetCommandLineW", stdcall, dynlib: "kernel32".}
  proc commandLineToArgvW(linha: WStr, total: ptr cint):
      ptr UncheckedArray[WStr] {.
    importc: "CommandLineToArgvW", stdcall, dynlib: "shell32".}
  proc localFree(p: pointer): pointer {.
    importc: "LocalFree", stdcall, dynlib: "kernel32".}
  proc setConsoleOutputCP(cp: cuint): cint {.
    importc: "SetConsoleOutputCP", stdcall, dynlib: "kernel32".}
  proc setConsoleCP(cp: cuint): cint {.
    importc: "SetConsoleCP", stdcall, dynlib: "kernel32".}

proc prepararConsoleUtf8*() =
  ## Console do Windows em UTF-8 (65001) p/ acento nao quebrar na
  ## tela. Sem console (saida redirecionada p/ arquivo) a chamada
  ## falha sem efeito: o arquivo ja recebe os bytes UTF-8 certos.
  when defined(windows):
    discard setConsoleOutputCP(65001)
    discard setConsoleCP(65001)

proc argumentosUtf8*(rejeitarUtf16Invalido = false): seq[string] =
  ## Argumentos sem o nome do programa, sempre em UTF-8. No
  ## Windows le a linha larga; qualquer falha cai no argv comum.
  ## Modo estrito da CLI rejeita substitutos UTF-16 soltos, sem
  ## confundir U+FFFD legitimo com conversao invalida.
  when defined(windows):
    var total: cint = 0
    let argv = commandLineToArgvW(getCommandLineW(), addr total)
    if argv != nil and total >= 1:
      defer: discard localFree(argv)
      for i in 1 ..< int(total):
        var unidades: seq[uint16] = @[]
        var j = 0
        while argv[i][j] != 0:
          unidades.add(argv[i][j])
          inc j
        if rejeitarUtf16Invalido:
          var k = 0
          while k < unidades.len:
            let u = unidades[k]
            inc k
            if u in 0xD800'u16 .. 0xDBFF'u16:
              if k >= unidades.len or unidades[k] notin
                  0xDC00'u16 .. 0xDFFF'u16:
                raise newException(ValueError,
                  "Argumento UTF-16 invalido. Informe um pedido curto em UTF-8.")
              inc k
            elif u in 0xDC00'u16 .. 0xDFFF'u16:
              raise newException(ValueError,
                "Argumento UTF-16 invalido. Informe um pedido curto em UTF-8.")
        result.add(utf16ParaUtf8(unidades))
      return
    if rejeitarUtf16Invalido:
      raise newException(ValueError,
        "Nao consegui interpretar os argumentos UTF-16.")
  commandLineParams()

# --- Arquivo sob concorrencia: escrita atomica e trava exclusiva ---
# Ciclo 27: duas CLI/web ao mesmo tempo no mesmo cache/--out/record.
# Rename por cima e atomico no POSIX (leitor ve o velho inteiro ou o
# novo inteiro, nunca truncado); no Windows o rename por cima falha
# e o caminho e remover+renomear com repeticao curta (outro processo
# pode recriar o destino na janela). Falha nao deixa .tmp orfao nem
# destroi o arquivo anterior: o temporario e unico por processo e
# por chamada (PID sozinho colidia em PID reusado/chamada repetida).

var contadorTmp = 0

proc sufixoTmpUnico*(): string =
  inc contadorTmp
  $getCurrentProcessId() & "-" & $contadorTmp & "-" &
    $getMonoTime().ticks

proc moverPorCima*(tmp, destino: string) =
  ## Rename do temporario sobre o destino. Destino que e diretorio
  ## e erro (nao apaga diretorio alheio); destino arquivo no
  ## Windows: remove e renomeia, repetindo se outro processo
  ## recriar o destino entre o remover e o renomear.
  if dirExists(destino):
    raise newException(IOError,
      "destino e um diretorio, nao um arquivo: " & destino)
  try:
    moveFile(tmp, destino)
    return
  except OSError as e:
    when not defined(windows):
      # POSIX renomeia por cima: se falhou e erro de verdade
      # (permissao/disco), remover o destino so destruiria o
      # conteudo anterior sem conseguir gravar o novo.
      raise newException(IOError, e.msg)
  var ultimoErro = ""
  for tentativa in 1 .. 5:
    try:
      if fileExists(destino): removeFile(destino)
      moveFile(tmp, destino)
      return
    except OSError as e:
      ultimoErro = e.msg
      sleep(10 * tentativa)
  raise newException(IOError, ultimoErro)

proc gravarArquivoAtomico*(caminho, conteudo: string,
                           rotulo = "arquivo") =
  ## Grava via temporario na mesma pasta + rename: leitor
  ## concorrente nunca ve arquivo truncado e falha no meio
  ## preserva o conteudo anterior. Erro nomeia o rotulo (ex.:
  ## --out) e o caminho, em vez do "cannot open" cru do sistema,
  ## e o temporario e limpo em qualquer falha.
  let pai = parentDir(caminho)
  let tmp = caminho & ".tmp-" & sufixoTmpUnico()
  try:
    if pai.len > 0: createDir(pai)
    writeFile(tmp, conteudo)
    moverPorCima(tmp, caminho)
  except CatchableError as e:
    try:
      if fileExists(tmp): removeFile(tmp)
    except CatchableError:
      discard
    raise newException(IOError,
      "nao consegui gravar " & rotulo & " '" & caminho &
      "' (nada foi gravado; confira a pasta e a permissao): " & e.msg)

proc utf8ParaUtf16*(texto: string): seq[uint16] =
  ## UTF-8 -> UTF-16 (com pares substitutos), p/ CreateDirectoryW.
  ## Byte invalido vira U+FFFD. Puro, testavel sem Windows.
  var i = 0
  while i < texto.len:
    var cp = int(texto[i])
    var largura = 1
    if cp >= 0xC2 and cp <= 0xDF: largura = 2
    elif cp >= 0xE0 and cp <= 0xEF: largura = 3
    elif cp >= 0xF0 and cp <= 0xF4: largura = 4
    if largura > 1:
      if i + largura > texto.len:
        cp = 0xFFFD
        largura = 1
      else:
        var valor = cp and (0x7F shr largura)
        var valido = true
        for j in 1 ..< largura:
          let cont = int(texto[i + j])
          if cont < 0x80 or cont > 0xBF: valido = false
          valor = (valor shl 6) or (cont and 0x3F)
        let minimo = [0, 0, 0x80, 0x800, 0x10000][largura]
        if not valido or valor < minimo or valor > 0x10FFFF or
           (valor >= 0xD800 and valor <= 0xDFFF):
          cp = 0xFFFD
          largura = 1
        else:
          cp = valor
    elif cp >= 0x80:
      cp = 0xFFFD
    if cp >= 0x10000:
      let v = cp - 0x10000
      result.add(uint16(0xD800 + (v shr 10)))
      result.add(uint16(0xDC00 + (v and 0x3FF)))
    else:
      result.add(uint16(cp))
    i += largura

when defined(windows):
  proc createDirectoryW(caminho: ptr uint16, seguranca: pointer): cint {.
    importc: "CreateDirectoryW", stdcall, dynlib: "kernel32".}
else:
  proc mkdirPosix(caminho: cstring, modo: cint): cint {.
    importc: "mkdir", header: "<sys/stat.h>".}

proc criarDirExclusivo(caminho: string): bool =
  ## mkdir que falha se ja existe (createDir do Nim e mkdir -p e
  ## nao serve de trava): e a primitiva de exclusao mutua entre
  ## processos nos dois sistemas, sem dependencia externa.
  when defined(windows):
    var unidades = utf8ParaUtf16(caminho)
    unidades.add(0)
    createDirectoryW(addr unidades[0], nil) != 0
  else:
    mkdirPosix(caminho.cstring, 0o777) == 0

const TravaObsoletaSegundos = 30
  ## Trava mais velha que isso e de processo que morreu no meio
  ## (a secao critica e ler/anexar uma linha: milissegundos);
  ## e roubada em vez de travar o record para sempre.

proc adquirirTravaArquivo*(caminho: string,
                           timeoutMs = 15_000): string =
  ## Trava exclusiva entre processos p/ o arquivo `caminho`
  ## (diretorio `<caminho>.lock` criado com mkdir exclusivo).
  ## Espera ate timeoutMs outro processo terminar; trava obsoleta
  ## (> 30 s) e roubada. Devolve o caminho da trava p/ liberar.
  ## Timeout: IOError nomeando a trava (apagar a pasta .lock a mao
  ## destrava, se nenhum corretor-cego estiver rodando).
  let pai = parentDir(caminho)
  if pai.len > 0:
    try:
      createDir(pai)
    except CatchableError as e:
      raise newException(IOError,
        "nao consegui criar a pasta de '" & caminho & "': " & e.msg)
  result = caminho & ".lock"
  let inicio = getMonoTime()
  var semTravaSeguidas = 0
  while true:
    if criarDirExclusivo(result): return
    if not dirExists(result):
      # mkdir falhou e a trava nao existe: nao e contencao, e a
      # pasta que nao aceita escrita (somente-leitura, pai e
      # arquivo). Esperar o timeout so atrasaria o erro claro.
      # 3 tentativas seguidas p/ nao confundir com a trava que
      # o outro processo acabou de liberar entre as checagens.
      inc semTravaSeguidas
      if semTravaSeguidas >= 3:
        raise newException(IOError,
          "nao consegui criar a trava '" & result &
          "' (pasta somente-leitura ou sem permissao?)")
      sleep(15)
      continue
    semTravaSeguidas = 0
    # Trava de processo morto: rouba e tenta de novo.
    try:
      let idade = epochTime() -
        getLastModificationTime(result).toUnix().float
      if idade > TravaObsoletaSegundos.float:
        removeDir(result)
        continue
    except CatchableError:
      discard  # sumiu entre a tentativa e a leitura: tenta de novo
    if (getMonoTime() - inicio).inMilliseconds >= timeoutMs:
      raise newException(IOError,
        "outro processo esta gravando '" & caminho &
        "' e nao terminou em " & $(timeoutMs div 1000) &
        " s; tente de novo (se nenhum corretor-cego estiver " &
        "rodando, apague a pasta de trava '" & result & "')")
    sleep(15)

proc liberarTravaArquivo*(trava: string) =
  try:
    if dirExists(trava): removeDir(trava)
  except CatchableError:
    discard

# --- Pipe quebrado (SIGPIPE) ---
# Ciclo 28: `corretor-cego refine grande.md | head -c 80` saia
# exit 0 com a saida truncada (o `echo` do Nim engole o EPIPE) e,
# com stderr no mesmo pipe, exit 1 com stack trace perdido no
# pipe quebrado (stderr.writeLine levanta Broken pipe e o catch
# tentava escrever o erro no mesmo pipe). Contrato: escrever no
# stderr nunca levanta; no fim, se stdout/stderr marcaram erro de
# escrita (pipe fechado pelo consumidor, /dev/full), o codigo de
# saida vira 141 (128+SIGPIPE, convencao Unix), sem ruido. O
# trabalho ja feito (arquivo --out, veredito gravado) nao e
# desfeito: 141 diz "a saida nao chegou inteira", nao "nada foi
# feito". ferror/fflush sao stdio nos dois sistemas.

proc fflushC(f: File): cint {.importc: "fflush", header: "<stdio.h>".}
proc ferrorC(f: File): cint {.importc: "ferror", header: "<stdio.h>".}

var escritaErroFalhou = false
  ## Ciclo 29: stderr sozinho quebrado nao marcava ferror (o
  ## writeLine do Nim levanta IOError sem passar pelo indicador
  ## do stdio), entao `binario 2>&-` saia com o codigo normal e
  ## a mensagem perdida em silencio. A falha fica registrada
  ## aqui e o codigo final vira 141 igual ao stdout quebrado.

proc escreverErro*(mensagem: string) =
  ## Linha no stderr que nunca levanta: pipe de stderr fechado
  ## nao vira stack trace nem mascara o erro original.
  try:
    stderr.writeLine(mensagem)
  except IOError:
    escritaErroFalhou = true

proc codigoSaidaPipe*(codigo: int): int =
  ## Codigo final da CLI: 141 se stdout ou stderr falharam ao
  ## escrever (consumidor fechou o pipe), senao o codigo normal.
  ## fflush antes p/ saida pequena ainda no buffer tambem contar.
  discard fflushC(stdout)
  discard fflushC(stderr)
  if escritaErroFalhou or ferrorC(stdout) != 0 or
     ferrorC(stderr) != 0: 141
  else: codigo

proc sairC(codigo: cint) {.importc: "exit", header: "<stdlib.h>".}

proc sairCli*(codigo: int) {.noreturn.} =
  ## Encerra a CLI com o codigo final (141 em pipe quebrado).
  ## O `quit` do Nim limita o codigo a 127, entao o 141 precisa
  ## do exit do C; nos dois sistemas exit(141) e valido.
  sairC(cint(codigoSaidaPipe(codigo)))
  quit(codigo)  # inalcancavel; satisfaz o noreturn

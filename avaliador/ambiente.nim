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

import std/os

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

proc argumentosUtf8*(): seq[string] =
  ## Argumentos sem o nome do programa, sempre em UTF-8. No
  ## Windows le a linha larga; qualquer falha cai no argv comum.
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
        result.add(utf16ParaUtf8(unidades))
      return
  commandLineParams()

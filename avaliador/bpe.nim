## Contagem BPE o200k_base compativel com tiktoken (encode_ordinary).
##
## Zero dependencias de codigo: so stdlib do Nim. O vocabulario (3,6 MB)
## nao vai no repo; e baixado na primeira execucao e guardado em cache
## local, como o proprio tiktoken faz:
##   $CORRETOR_CEGO_CACHE_DIR/o200k_base.tiktoken, ou
##   ~/.cache/corretor-cego/o200k_base.tiktoken (Windows:
##   %LOCALAPPDATA%\corretor-cego\o200k_base.tiktoken)
## Download via curl/wget do sistema (o httpclient com -d:ssl depende de
## libssl e nao atravessa proxy HTTP; curl.exe existe no Windows 10+).
## Para uso offline, aponte CORRETOR_CEGO_O200K para um arquivo ja baixado.
##
## O pre-tokenizador e manual (sem PCRE, que nao existe neste ambiente
## nem e garantido no Windows): replica as alternativas do regex oficial
## do o200k_base usando categorias Unicode aproximadas de std/unicode.
## Limite conhecido: categorias raras (Lm/Lo/Nl/No e marcas) sao
## aproximadas; textos comuns em pt/en, codigo e emoji batem com o
## tiktoken nos testes de equivalencia.

import std/[os, osproc, strutils, tables, base64, unicode]
import ambiente  # base do cache por sistema (LOCALAPPDATA no Windows)

const VocabUrl = "https://openaipublic.azureedge.net/encodings/o200k_base.tiktoken"

type Bpe* = object
  ranks: Table[string, int]

proc cachePath(): string =
  let direto = getEnv("CORRETOR_CEGO_O200K")
  if direto.len > 0: return direto
  dirCacheBase() / "o200k_base.tiktoken"

proc baixar(destino: string) =
  createDir(parentDir(destino))
  let tmp = destino & ".tmp-" & $getCurrentProcessId()
  for cmd in ["curl -fsSL -o " & quoteShell(tmp) & " " & quoteShell(VocabUrl),
              "wget -q -O " & quoteShell(tmp) & " " & quoteShell(VocabUrl)]:
    # No Windows, programa ausente levanta OSError em vez de
    # devolver codigo: tratar como tentativa falhada e seguir
    # para o proximo (mesmo padrao da pesquisa).
    var code = -1
    try:
      (_, code) = execCmdEx(cmd)
    except OSError:
      code = -1
    if code == 0 and fileExists(tmp) and getFileSize(tmp) > 1_000_000:
      try:
        moveFile(tmp, destino)
      except OSError:
        # Windows nao renomeia por cima de arquivo existente.
        if fileExists(destino): removeFile(destino)
        moveFile(tmp, destino)
      return
  raise newException(IOError,
    "Nao foi possivel baixar o vocabulario o200k_base de " & VocabUrl &
    " (precisa de curl ou wget e rede na primeira execucao; " &
    "ou aponte CORRETOR_CEGO_O200K para o arquivo ja baixado)")

proc carregarBpe*(): Bpe =
  let caminho = cachePath()
  if not fileExists(caminho):
    baixar(caminho)
  result.ranks = initTable[string, int](262144)
  for linha in lines(caminho):
    let partes = strutils.splitWhitespace(linha)
    if partes.len == 2:
      result.ranks[decode(partes[0])] = parseInt(partes[1])
  if result.ranks.len < 100_000:
    raise newException(IOError, "Vocabulario o200k_base invalido em " & caminho)

# --- Pre-tokenizador (regex oficial do o200k_base, manual) ---

type Cat = enum
  cOutro, cUpper, cLower, cLetra, cMarca, cNumero, cEspaco, cQuebra

proc categoria(r: Rune): Cat =
  let v = int(r)
  if r == Rune('\r') or r == Rune('\n'): return cQuebra
  if isWhiteSpace(r): return cEspaco
  if v >= int('0') and v <= int('9'): return cNumero
  # Digitos de outros sistemas (Nd/Nl/No mais comuns).
  if (v >= 0x660 and v <= 0x669) or (v >= 0x6F0 and v <= 0x6F9) or
     (v >= 0x966 and v <= 0x96F) or (v >= 0x9E6 and v <= 0x9EF) or
     (v >= 0xA66 and v <= 0xA6F) or (v >= 0xAE6 and v <= 0xAEF) or
     (v >= 0xB66 and v <= 0xB6F) or (v >= 0xBE6 and v <= 0xBEF) or
     (v >= 0xC66 and v <= 0xC6F) or (v >= 0xCE6 and v <= 0xCEF) or
     (v >= 0xD66 and v <= 0xD6F) or (v >= 0xDE6 and v <= 0xDEF) or
     (v >= 0xE50 and v <= 0xE59) or (v >= 0xED0 and v <= 0xED9) or
     (v >= 0xF20 and v <= 0xF29) or (v >= 0x1040 and v <= 0x1049) or
     (v >= 0x17E0 and v <= 0x17E9) or (v >= 0x1810 and v <= 0x1819) or
     (v >= 0x1946 and v <= 0x194F) or (v >= 0x19D0 and v <= 0x19D9) or
     (v >= 0x1A80 and v <= 0x1A89) or (v >= 0x1A90 and v <= 0x1A99) or
     (v >= 0x1B50 and v <= 0x1B59) or (v >= 0x1BB0 and v <= 0x1BB9) or
     (v >= 0x1C40 and v <= 0x1C49) or (v >= 0x1C50 and v <= 0x1C59) or
     (v >= 0xA620 and v <= 0xA629) or (v >= 0xA8D0 and v <= 0xA8D9) or
     (v >= 0xA900 and v <= 0xA909) or (v >= 0xA9D0 and v <= 0xA9D9) or
     (v >= 0xA9F0 and v <= 0xA9F9) or (v >= 0xAA50 and v <= 0xAA59) or
     (v >= 0xABF0 and v <= 0xABF9) or (v >= 0xFF10 and v <= 0xFF19) or
     (v >= 0x104A0 and v <= 0x104A9) or (v >= 0x10D30 and v <= 0x10D39) or
     (v >= 0x11066 and v <= 0x1106F) or (v >= 0x110F0 and v <= 0x110F9) or
     (v >= 0x11136 and v <= 0x1113F) or (v >= 0x111D0 and v <= 0x111D9) or
     (v >= 0x112F0 and v <= 0x112F9) or (v >= 0x11450 and v <= 0x11459) or
     (v >= 0x114D0 and v <= 0x114D9) or (v >= 0x11650 and v <= 0x11659) or
     (v >= 0x116C0 and v <= 0x116C9) or (v >= 0x11730 and v <= 0x11739) or
     (v >= 0x118E0 and v <= 0x118E9) or (v >= 0x11950 and v <= 0x11959) or
     (v >= 0x11C50 and v <= 0x11C59) or (v >= 0x11D50 and v <= 0x11D59) or
     (v >= 0x11DA0 and v <= 0x11DA9) or (v >= 0x11F50 and v <= 0x11F59) or
     (v >= 0x16A60 and v <= 0x16A69) or (v >= 0x16AC0 and v <= 0x16AC9) or
     (v >= 0x16B50 and v <= 0x16B59) or (v >= 0x1D7CE and v <= 0x1D7FF) or
     (v >= 0x1E140 and v <= 0x1E149) or (v >= 0x1E2F0 and v <= 0x1E2F9):
    return cNumero
  if isCombining(r): return cMarca
  if isUpper(r) or isTitle(r): return cUpper
  if isLower(r): return cLower
  if isAlpha(r): return cLetra
  cOutro

proc ehLetra(c: Cat): bool = c in {cUpper, cLower, cLetra}
proc ehUpperLike(c: Cat): bool = c in {cUpper, cLetra, cMarca}
proc ehLowerLike(c: Cat): bool = c in {cLower, cLetra, cMarca}

proc contracao(runas: seq[Rune], i: int): int =
  ## (?i:'s|'t|'re|'ve|'m|'ll|'d) — retorna runas consumidas ou 0.
  if i >= runas.len or runas[i] != Rune('\''): return 0
  proc letra(j: int): char =
    if j < runas.len and int(runas[j]) < 128:
      toLowerAscii(char(int(runas[j])))
    else: '\0'
  let a = letra(i + 1)
  if a in {'s', 't', 'm', 'd'}: return 2
  let b = letra(i + 2)
  if (a == 'r' and b == 'e') or (a == 'v' and b == 'e') or
     (a == 'l' and b == 'l'): return 3
  0

proc preTokenizar*(texto: string): seq[string] =
  ## Divide como o regex oficial; cada pedaco vai para o BPE em bytes.
  var runas: seq[Rune] = @[]
  var pos: seq[int] = @[] # byte inicial de cada runa
  var i = 0
  while i < texto.len:
    let r = runeAt(texto, i)
    runas.add(r)
    pos.add(i)
    i += size(r)
  pos.add(texto.len)
  let n = runas.len
  var cats = newSeq[Cat](n)
  for j in 0 ..< n: cats[j] = categoria(runas[j])

  proc pedaco(a, b: int): string = texto[pos[a] ..< pos[b]]

  var k = 0
  while k < n:
    var fim = -1
    # Alternativas 1 e 2 (palavras), com prefixo opcional nao-letra/numero.
    block palavra:
      var ini = k
      if cats[k] != cQuebra and not ehLetra(cats[k]) and cats[k] != cNumero:
        ini = k + 1
      if ini < n and ehLetra(cats[ini]):
        var j = ini
        while j < n and ehUpperLike(cats[j]) and cats[j] != cLower: inc j
        var m = j
        while m < n and ehLowerLike(cats[m]): inc m
        if m > ini:
          var temLetra = false
          for t in ini ..< m:
            if ehLetra(cats[t]): temLetra = true
          if temLetra:
            fim = m + contracao(runas, m)
    if fim > k:
      result.add(pedaco(k, fim)); k = fim; continue
    # Alt 3: numeros de 1 a 3 digitos.
    if cats[k] == cNumero:
      var j = k
      while j < n and cats[j] == cNumero and j - k < 3: inc j
      result.add(pedaco(k, j)); k = j; continue
    # Alt 4: espaco opcional + pontuacao/simbolos + quebras/barras.
    block pontuacao:
      var ini = k
      if runas[k] == Rune(' '): ini = k + 1
      var j = ini
      while j < n and cats[j] == cOutro: inc j
      if j > ini:
        while j < n and (cats[j] == cQuebra or runas[j] == Rune('/')): inc j
        fim = j
    if fim > k:
      result.add(pedaco(k, fim)); k = fim; continue
    # Alternativas 5-7: espacos.
    if cats[k] in {cEspaco, cQuebra}:
      var j = k
      var ultimoQuebra = -1
      while j < n and cats[j] in {cEspaco, cQuebra}:
        if cats[j] == cQuebra: ultimoQuebra = j
        inc j
      if ultimoQuebra >= 0:
        # Alt 5 gulosa: ate a ultima quebra do trecho de espacos.
        result.add(pedaco(k, ultimoQuebra + 1)); k = ultimoQuebra + 1
      elif j < n and j - k >= 2:
        # Alt 6: deixa o ultimo espaco para o proximo pedaco.
        result.add(pedaco(k, j - 1)); k = j - 1
      else:
        result.add(pedaco(k, j)); k = j
      continue
    result.add(pedaco(k, k + 1)); inc k

proc contarPedaco(bpe: Bpe, pedaco: string): int =
  if pedaco.len == 0: return 0
  if pedaco in bpe.ranks: return 1
  # BPE classico: funde repetidamente o par de menor rank.
  var partes: seq[string] = @[]
  for i in 0 ..< pedaco.len:
    partes.add(pedaco[i .. i])
  while partes.len > 1:
    var melhorRank = int.high
    var melhorIdx = -1
    for i in 0 ..< partes.len - 1:
      let par = partes[i] & partes[i + 1]
      let rank = bpe.ranks.getOrDefault(par, int.high)
      if rank < melhorRank:
        melhorRank = rank
        melhorIdx = i
    if melhorIdx < 0: break
    partes[melhorIdx] = partes[melhorIdx] & partes[melhorIdx + 1]
    partes.delete(melhorIdx + 1)
  partes.len

proc contarTokens*(bpe: Bpe, texto: string): int =
  for pedaco in preTokenizar(texto):
    result += contarPedaco(bpe, pedaco)

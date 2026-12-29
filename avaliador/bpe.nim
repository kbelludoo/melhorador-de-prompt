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
## Para uso offline, aponte CORRETOR_CEGO_O200K para um arquivo ja
## baixado: arquivo explicito nunca e baixado por cima nem substituido
## (inexistente/diretorio/corrompido e erro claro nomeando a variavel).
##
## Corrupcao (ciclo 28): o vocabulario so e aceito inteiro e exato --
## 199.998 ranks contiguos 0..199.997, uma linha "<base64> <rank>" por
## token, sem duplicado. Truncado (mesmo a 90%), linha invalida, rank
## negativo/duplicado ou campo a mais/menos e erro nomeando arquivo e
## linha, nunca contagem errada em silencio. Cache gerenciado
## corrompido se cura: baixa de novo, valida o temporario ANTES de
## renomear por cima (download lixo/truncado nao envenena o cache) e
## so entao substitui; se o download falhar, o arquivo ruim fica onde
## esta e o erro diz os dois fatos. Duas instancias baixando ao mesmo
## tempo duplicam o download (temporario unico por processo, rename
## atomico; quem termina depois aproveita o cache valido do outro em
## vez de renomear por cima) -- travar prenderia uma na espera da
## outra por um download lento, mesmo limite do cache de fontes.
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
const TotalRanksO200k = 199_998
  ## Ranks do o200k_base oficial (0..199.997). O encoding e fixo:
  ## contagem diferente e arquivo truncado/adulterado, nao versao nova.

type Bpe* = object
  ranks: Table[string, int]

proc invalido(caminho, detalhe: string): ref IOError =
  newException(IOError, "Vocabulario o200k_base invalido em " &
               caminho & ": " & detalhe)

proc lerVocabulario(caminho: string): Bpe =
  ## Parse estrito: qualquer desvio e IOError nomeando arquivo e
  ## linha. Linha em branco e tolerada (nao muda rank nenhum); o
  ## total exato no fim pega truncamento em fronteira de linha.
  result.ranks = initTable[string, int](262144)
  var vistos = newSeq[bool](TotalRanksO200k)
  var numeroLinha = 0
  try:
    for linha in lines(caminho):
      inc numeroLinha
      let partes = strutils.splitWhitespace(linha)
      if partes.len == 0: continue
      if partes.len != 2:
        raise invalido(caminho, "linha " & $numeroLinha &
          " devia ser '<base64> <rank>' e tem " & $partes.len &
          " campo(s)")
      if partes[1].len == 0 or partes[1].len > 6 or
         not partes[1].allCharsInSet(Digits):
        raise invalido(caminho, "linha " & $numeroLinha &
          " com rank nao numerico: '" & partes[1] & "'")
      let rank = parseInt(partes[1])
      if rank >= TotalRanksO200k:
        raise invalido(caminho, "linha " & $numeroLinha &
          " com rank fora da faixa 0.." & $(TotalRanksO200k - 1) &
          ": " & $rank)
      if vistos[rank]:
        raise invalido(caminho, "linha " & $numeroLinha &
          " repete o rank " & $rank)
      var token: string
      try:
        token = decode(partes[0])
      except ValueError:
        raise invalido(caminho, "linha " & $numeroLinha &
          " com base64 invalido")
      if token.len == 0:
        raise invalido(caminho, "linha " & $numeroLinha &
          " com token vazio")
      if token in result.ranks:
        raise invalido(caminho, "linha " & $numeroLinha &
          " repete um token ja visto")
      vistos[rank] = true
      result.ranks[token] = rank
  except IOError as e:
    # IOError nosso (invalido) ja nomeia arquivo/linha; o do
    # sistema (sumiu/permissao no meio da leitura) ganha contexto.
    if e.msg.startsWith("Vocabulario o200k_base invalido"):
      raise
    raise invalido(caminho, "nao consegui ler (" & e.msg & ")")
  if result.ranks.len != TotalRanksO200k:
    raise invalido(caminho, "tem " & $result.ranks.len &
      " ranks e o o200k_base tem " & $TotalRanksO200k &
      " (arquivo truncado ou de outro encoding)")

proc baixar(destino: string): Bpe =
  ## Baixa, valida o temporario e so entao renomeia por cima do
  ## destino: download truncado/lixo nao envenena o cache, e falha
  ## nao deixa temporario orfao nem destroi o arquivo anterior.
  let pai = parentDir(destino)
  try:
    if pai.len > 0: createDir(pai)
  except CatchableError as e:
    raise newException(IOError,
      "Nao consegui criar a pasta do cache do vocabulario '" &
      pai & "' (" & e.msg & "); confira CORRETOR_CEGO_CACHE_DIR " &
      "e a permissao da pasta")
  let tmp = destino & ".tmp-" & sufixoTmpUnico()
  defer:
    try:
      if fileExists(tmp): removeFile(tmp)
    except CatchableError:
      discard
  var ultimoDetalhe = ""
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
        result = lerVocabulario(tmp)
      except IOError as e:
        # Baixou mas nao e o vocabulario (proxy devolvendo pagina,
        # truncamento que o curl nao viu): tenta o proximo
        # programa e nao instala nada no cache.
        ultimoDetalhe = e.msg
        continue
      # Outra instancia pode ter instalado um cache valido
      # enquanto baixavamos: aproveitar o dela em vez de renomear
      # por cima (no Windows o rename por cima tem janela
      # remover+renomear em que um leitor veria o arquivo sumir).
      if fileExists(destino):
        try:
          return lerVocabulario(destino)
        except IOError:
          discard  # destino ruim: o nosso valido renomeia por cima
      moverPorCima(tmp, destino)
      return
  raise newException(IOError,
    "Nao foi possivel baixar o vocabulario o200k_base de " & VocabUrl &
    " (precisa de curl ou wget e rede na primeira execucao; " &
    "ou aponte CORRETOR_CEGO_O200K para o arquivo ja baixado)" &
    (if ultimoDetalhe.len > 0:
       "; o que baixou nao era o vocabulario valido (" &
       ultimoDetalhe & ")"
     else: ""))

proc carregarBpe*(): Bpe =
  let direto = getEnv("CORRETOR_CEGO_O200K")
  if direto.len > 0:
    # Arquivo explicito do usuario: nunca baixar por cima, criar
    # pasta ou substituir. Erro nomeia a variavel e o caminho.
    if dirExists(direto):
      raise newException(IOError,
        "CORRETOR_CEGO_O200K aponta para um diretorio, nao para " &
        "o arquivo do vocabulario: " & direto)
    if not fileExists(direto):
      raise newException(IOError,
        "CORRETOR_CEGO_O200K aponta para arquivo inexistente: " &
        direto & " (baixe o o200k_base.tiktoken ou remova a " &
        "variavel para usar o cache com download automatico)")
    return lerVocabulario(direto)
  let caminho = dirCacheBase() / "o200k_base.tiktoken"
  if dirExists(caminho):
    raise newException(IOError,
      "O cache do vocabulario e um diretorio, nao um arquivo: " &
      caminho & " (remova/renomeie essa pasta para o download " &
      "automatico voltar a funcionar)")
  if fileExists(caminho):
    try:
      return lerVocabulario(caminho)
    except IOError as e:
      # Cache gerenciado corrompido/truncado se cura baixando de
      # novo (antes: erro para sempre ate apagar a mao, ou pior,
      # truncado a 90% contando errado em silencio). Se o
      # download falhar, os dois fatos vao no erro e o arquivo
      # ruim permanece intacto.
      try:
        return baixar(caminho)
      except IOError as falhaDownload:
        raise newException(IOError, e.msg &
          "; tentei baixar de novo e falhou: " &
          falhaDownload.msg)
  baixar(caminho)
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

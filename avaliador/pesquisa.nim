## Pesquisa na internet em Nim puro (zero dependencias, sem chave de API).
##
## Fonte: Bing RSS (https://www.bing.com/search?q=...&format=rss), que
## responde XML com <item><title><link><description> sem autenticacao.
## O download usa curl/wget do sistema, mesmo padrao do vocabulario BPE
## (bpe.nim): o httpclient com -d:ssl depende de libssl e nao atravessa
## proxy HTTP; curl.exe existe no Windows 10+.
##
## O parser (parseRss) e puro e testavel sem rede; a rede so entra em
## pesquisar(). Fontes sao evidencia citada, nao verdade: quem usa deve
## conferir a URL antes de afirmar.

import std/[os, osproc, strutils, json, uri, unicode]

type
  Fonte* = object
    titulo*: string
    url*: string
    trecho*: string

const UserAgent* = "corretor-cego/0.3.0 " &
  "(https://github.com/kbelludoo/melhorador-de-prompt)"
  ## Identificavel: a Wikipedia bloqueia (403) agente generico/falso.

proc semAcento(s: string): string =
  result = s.toLower()
  for (de, para) in [("á", "a"), ("à", "a"), ("â", "a"), ("ã", "a"),
                     ("é", "e"), ("ê", "e"), ("í", "i"), ("ó", "o"),
                     ("ô", "o"), ("õ", "o"), ("ú", "u"), ("ç", "c")]:
    result = result.replace(de, para)

proc limparConsulta*(pedido: string): string =
  ## Pedido curto vira consulta do assunto: tira verbo imperativo e
  ## stopword pt/en ("faca um Uno 94" -> "Uno 94"). Pesquisar a frase
  ## inteira traz lixo (Facebook, FACA). Vazio -> pedido original.
  const fora = ["faca", "crie", "criar", "monte", "montar", "construa",
    "construir", "implemente", "implementar", "quero", "preciso",
    "gostaria", "desenvolva", "desenvolver", "gere", "gerar", "escreva",
    "make", "create", "build", "implement", "write", "generate",
    "please", "por", "favor", "um", "uma", "uns", "umas", "o", "a",
    "os", "as", "de", "do", "da", "dos", "das", "para", "pra", "com",
    "em", "no", "na", "nos", "nas", "ao", "aos", "e", "que", "me",
    "the", "an", "of", "for", "to", "with", "in", "on", "and"]
  var termos: seq[string] = @[]
  for palavra in strutils.splitWhitespace(pedido):
    let limpa = palavra.strip(chars = {'.', ',', ';', ':', '!', '?',
                                       '"', '\'', '(', ')'})
    if limpa.len > 0 and semAcento(limpa) notin fora:
      termos.add(limpa)
  if termos.len == 0: pedido.strip() else: termos.join(" ")

proc desescaparXml(s: string): string =
  ## Entidades XML/HTML comuns + numericas decimais/hexadecimais.
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '&':
      let fim = s.find(';', i)
      if fim > i and fim - i <= 10:
        let ent = s[i + 1 ..< fim]
        case ent
        of "amp": result.add('&')
        of "lt": result.add('<')
        of "gt": result.add('>')
        of "quot": result.add('"')
        of "apos": result.add('\'')
        of "nbsp": result.add(' ')
        else:
          var codigo = -1
          if ent.startsWith("#x") or ent.startsWith("#X"):
            try: codigo = parseHexInt(ent[2 .. ^1])
            except ValueError: discard
          elif ent.startsWith("#"):
            try: codigo = parseInt(ent[1 .. ^1])
            except ValueError: discard
          if codigo >= 0 and codigo < 0x110000:
            result.add(Rune(codigo))
          else:
            result.add(s[i .. fim])
        i = fim + 1
        continue
    result.add(s[i])
    inc i

proc limparTexto(s: string): string =
  ## Remove tags HTML residuais, desescapa e colapsa espacos.
  var semTags = newStringOfCap(s.len)
  var dentroTag = false
  for c in s:
    if c == '<': dentroTag = true
    elif c == '>': dentroTag = false
    elif not dentroTag: semTags.add(c)
  result = desescaparXml(semTags).splitWhitespace(maxsplit = -1).join(" ")

proc extrairTag(bloco, tag: string): string =
  ## Conteudo da primeira <tag>...</tag>, com suporte a CDATA.
  let abre = "<" & tag & ">"
  let fecha = "</" & tag & ">"
  let ini = bloco.find(abre)
  if ini < 0: return ""
  let iniConteudo = ini + abre.len
  let fim = bloco.find(fecha, iniConteudo)
  if fim < 0: return ""
  var conteudo = bloco[iniConteudo ..< fim]
  if conteudo.startsWith("<![CDATA[") and conteudo.endsWith("]]>"):
    conteudo = conteudo[9 ..< conteudo.len - 3]
  limparTexto(conteudo)

proc parseRss*(xml: string, maximo = 10): seq[Fonte] =
  ## Parser puro do RSS do Bing: um Fonte por <item> com titulo e link.
  var pos = 0
  while result.len < maximo:
    let ini = xml.find("<item>", pos)
    if ini < 0: break
    let fim = xml.find("</item>", ini)
    if fim < 0: break
    let bloco = xml[ini ..< fim]
    let titulo = extrairTag(bloco, "title")
    let url = extrairTag(bloco, "link")
    if titulo.len > 0 and url.len > 0:
      result.add(Fonte(titulo: titulo, url: url,
                       trecho: extrairTag(bloco, "description")))
    pos = fim + 7

proc baixar(url: string): string =
  ## curl/wget do sistema (padrao bpe.nim). Erro claro se ambos falharem.
  let tmp = getTempDir() / ("corretor-cego-pesquisa-" & $getCurrentProcessId() & ".xml")
  defer:
    if fileExists(tmp): removeFile(tmp)
  for cmd in ["curl -fsL -s --max-time 30 -A " & quoteShell(UserAgent) &
                " -o " & quoteShell(tmp) & " " & quoteShell(url),
              "wget -q --timeout=30 --user-agent=" & quoteShell(UserAgent) &
                " -O " & quoteShell(tmp) & " " & quoteShell(url)]:
    if execCmd(cmd) == 0 and fileExists(tmp) and getFileSize(tmp) > 0:
      return readFile(tmp)
  raise newException(IOError,
    "Nao foi possivel buscar na internet (precisa de curl ou wget e rede): " & url)

proc pesquisar*(consulta: string, maximo = 5, mercado = "en-US"): seq[Fonte] =
  ## Busca real no Bing RSS. Levanta IOError sem rede; seq vazia se
  ## a busca nao retornar itens.
  let url = "https://www.bing.com/search?q=" & encodeUrl(consulta) &
            "&format=rss&mkt=" & encodeUrl(mercado)
  parseRss(baixar(url), maximo)

proc formatarMarkdown*(consulta: string, fontes: seq[Fonte]): string =
  result = "## Fontes da internet: " & consulta & "\n\n"
  for i, f in fontes:
    result.add("[" & $(i + 1) & "] " & f.titulo & "\n")
    result.add("    " & f.url & "\n")
    if f.trecho.len > 0:
      result.add("    " & f.trecho & "\n")
    result.add("\n")

proc fontesJson*(consulta: string, fontes: seq[Fonte]): JsonNode =
  var arr = newJArray()
  for f in fontes:
    arr.add(%*{"titulo": f.titulo, "url": f.url, "trecho": f.trecho})
  %*{"consulta": consulta, "fontes": arr}

proc anexarFontes*(documento, consulta: string, fontes: seq[Fonte]):
    tuple[documento, fontesMd: string] =
  ## Anexa as fontes ao pacote (puro, testavel sem rede). Usado pelo
  ## bundle --pesquisa, inclusive com a fonte Wikipedia do nivel profunda.
  let md = formatarMarkdown(consulta, fontes)
  (documento & "\nFONTES DA INTERNET (evidencia adicional, conferir URLs)\n\n" & md, md)

const PrefixoReferencia* = "# Referencia a confirmar (nao e requisito): "
  ## Prefixo que o avaliador ignora (relevant em avaliar_prompt.nim):
  ## fato citado ajuda a preencher, mas nao pontua nem vira requisito
  ## ate o humano/agente confirmar e reescrever sem o prefixo.

proc linhaReferencia(texto: string): string =
  ## Uma linha so, sem <...> que vire placeholder do molde.
  PrefixoReferencia &
    strutils.splitWhitespace(texto).join(" ").replace("<", "(").replace(">", ")") & "\n"

proc ehWikipedia(f: Fonte): bool =
  ## Wikipedia/Wikidata pela URL (o titulo tambem marca "(Wikipedia pt)").
  let u = f.url.toLowerAscii()
  ".wikipedia.org/" in u or "wikidata.org/" in u or
    "(wikipedia" in f.titulo.toLowerAscii()

proc prePreencherEscopo*(documento: string, fontes: seq[Fonte]): string =
  ## Pre-preenche ESCOPO/CENA com um fato citado por fonte (trecho,
  ## titulo e URL), cada um na linha ignorada pelo avaliador. O
  ## placeholder do molde continua: confirmar o fato e reescrever
  ## sem o prefixo e o passo humano que faz a secao pontuar.
  ## Wikipedia/Wikidata primeiro e so ela: o Bing em ingles poe o
  ## jogo de cartas UNO antes do Fiat Uno da Wikipedia pt, e fato
  ## errado no ESCOPO contamina o pedido. Bing so entra no ESCOPO
  ## quando nao ha Wikipedia; as demais fontes seguem anexadas como
  ## referencia no fim do documento.
  var escolhidas: seq[Fonte] = @[]
  for f in fontes:
    if f.ehWikipedia: escolhidas.add(f)
  if escolhidas.len == 0: escolhidas = fontes
  var fatos = ""
  for f in escolhidas:
    let fato = if f.trecho.strip().len > 0: f.trecho.strip()
               else: f.titulo.strip()
    var curto = fato
    if curto.len > 240: curto = curto[0 ..< 240] & "..."
    fatos.add(linhaReferencia(curto & " [" & f.titulo & "] " & f.url))
  if fatos.len == 0: return documento
  let cabecalho = "ESCOPO / CENA\n"
  let pos = documento.find(cabecalho)
  if pos < 0:
    return documento & "\n" & cabecalho & fatos
  let corte = pos + cabecalho.len
  documento[0 ..< corte] & fatos & documento[corte .. ^1]

proc anexarFontesReferencia*(documento, consulta: string,
                             fontes: seq[Fonte]): string =
  ## Pedido curto + pesquisa: anexa as fontes como referencia para
  ## parametrizar o molde (puro, testavel sem rede). Fonte nao e
  ## requisito: numero so entra no ALVO/ESCOPO citando a URL, e o que
  ## a fonte nao disser continua pergunta, nunca invencao. Toda linha
  ## leva o prefixo ignorado pelo avaliador: referencia nao infla nota.
  result = documento &
    "\n" & linhaReferencia(
      "REFERENCIAS PESQUISADAS (referencia, nao sao requisitos)") &
    linhaReferencia("Use as fontes abaixo para parametrizar ALVO (P1) e " &
      "ESCOPO/CENA do pedido curto, sem pedir ao usuario o que a fonte " &
      "ja responde.") &
    linhaReferencia("Numero vindo de fonte so entra citando a URL dela; " &
      "o que nenhuma fonte disser continua <...> ou pergunta -- nao " &
      "invente requisito.")
  for linha in formatarMarkdown(consulta, fontes).splitLines():
    if linha.strip().len > 0:
      result.add(linhaReferencia(linha.strip()))



proc textoPagina(html: string): string =
  ## HTML -> texto corrido sem script/style.
  var limpo = html
  for tag in ["script", "style", "noscript"]:
    while true:
      let ini = limpo.toLowerAscii().find("<" & tag)
      if ini < 0: break
      let fim = limpo.toLowerAscii().find("</" & tag & ">", ini)
      if fim < 0: break
      limpo = limpo[0 ..< ini] & " " & limpo[fim + tag.len + 3 .. ^1]
  limparTexto(limpo)

proc aprofundar*(fontes: var seq[Fonte], consulta: string, maxPaginas = 3) =
  ## Le as primeiras paginas e anexa ao trecho as frases mais relevantes
  ## (palavras da consulta ou padrao de versao). Falha de pagina e ignorada:
  ## o snippet continua valendo como evidencia.
  let palavras = strutils.splitWhitespace(consulta.toLowerAscii())
  var lidas = 0
  for f in fontes.mitems:
    if lidas >= maxPaginas: break
    var html: string
    try:
      html = baixar(f.url)
    except CatchableError:
      continue
    inc lidas
    let texto = textoPagina(html)
    var frases: seq[string] = @[]
    for parte in texto.split({'.', '!', '?'}):
      let frase = parte.strip()
      if frase.len < 25 or frase.len > 300: continue
      let baixa = frase.toLowerAscii()
      var pontos = 0
      for palavra in palavras:
        if palavra.len >= 4 and palavra in baixa: inc pontos
      # padrao de versao N.N ou N.N.N
      for i in 0 ..< frase.len - 2:
        if frase[i].isDigit and frase[i + 1] == '.' and frase[i + 2].isDigit:
          pontos += 2
          break
      if pontos >= 2:
        frases.add(frase & ".")
      if frases.len >= 3: break
    if frases.len > 0:
      f.trecho = (if f.trecho.len > 0: f.trecho & " " else: "") &
                 frases.join(" ")


proc wikiUma(lang: string, termos: seq[string]): seq[Fonte] =
  try:
    # Busca de texto completo, nao opensearch de titulo: "Uno 94" em
    # pt acha Fiat Uno; opensearch achava desambiguacao/jogo de cartas.
    let busca = baixar("https://" & lang &
                       ".wikipedia.org/w/api.php?action=query&list=search" &
                       "&srlimit=1&format=json&srsearch=" &
                       encodeUrl(termos.join(" ")))
    let achados = parseJson(busca){"query"}{"search"}
    if achados == nil or achados.kind != JArray or achados.len == 0:
      return @[]
    let titulo = achados[0]{"title"}.getStr()
    if titulo.len == 0: return @[]
    let url = "https://" & lang & ".wikipedia.org/wiki/" &
              encodeUrl(titulo.replace(" ", "_"))
    let extratoJson = baixar(
      "https://" & lang & ".wikipedia.org/w/api.php?action=query&prop=extracts" &
      "&explaintext=1&exintro=1&format=json&titles=" & encodeUrl(titulo))
    var trecho = ""
    for _, pagina in parseJson(extratoJson)["query"]["pages"]:
      trecho = pagina{"extract"}.getStr()
    if trecho.len > 700: trecho = trecho[0 ..< 700] & "..."
    # Versao estavel via Wikidata P348 (a mais recente por data P577).
    try:
      let props = baixar(
        "https://" & lang & ".wikipedia.org/w/api.php?action=query&prop=pageprops" &
        "&format=json&titles=" & encodeUrl(titulo))
      var entidade = ""
      for _, pagina in parseJson(props)["query"]["pages"]:
        entidade = pagina{"pageprops"}{"wikibase_item"}.getStr()
      if entidade.len > 0:
        let claims = baixar(
          "https://www.wikidata.org/w/api.php?action=wbgetclaims&property=P348" &
          "&format=json&entity=" & encodeUrl(entidade))
        var melhorVersao, melhorData = ""
        # Entidade sem P348 (ex.: Fiat Uno): claims vem {} e o no e nil;
        # iterar nil segfaulta, nao e CatchableError. Guardar sempre.
        let p348 = parseJson(claims){"claims"}{"P348"}
        if p348 != nil and p348.kind == JArray:
          for claim in p348:
            let versao = claim{"mainsnak"}{"datavalue"}{"value"}.getStr()
            var data = ""
            let p577 = claim{"qualifiers"}{"P577"}
            if p577 != nil and p577.kind == JArray:
              for q in p577:
                data = q{"datavalue"}{"value"}{"time"}.getStr()
            if versao.len > 0 and data >= melhorData:
              melhorData = data
              melhorVersao = versao
        if melhorVersao.len > 0:
          trecho.add(" [versao estavel mais recente (Wikidata): " &
                     melhorVersao &
                     (if melhorData.len >= 11: ", " & melhorData[1 ..< 11]
                      else: "") & "]")
    except CatchableError:
      discard
    if trecho.len > 0:
      result = @[Fonte(titulo: titulo & " (Wikipedia " & lang & ")",
                       url: url, trecho: trecho)]
  except CatchableError:
    result = @[]

proc fonteWikipedia*(consulta: string): seq[Fonte] =
  ## Wikipedia pt + en (opensearch + extrato + versao estavel Wikidata).
  ## Pt primeiro e sem ano de 2 digitos: "Uno 94" em en e jogo de
  ## cartas; em pt, "Uno" e o carro. Vazia se nada casar.
  var termos: seq[string] = @[]
  for palavra in strutils.splitWhitespace(limparConsulta(consulta)):
    if palavra.toLowerAscii() notin ["latest", "version", "release",
        "patch", "notes", "final", "score", "host", "cities", "stable"]:
      termos.add(palavra)
  var semAno: seq[string] = @[]
  for t in termos:
    if not (t.len == 2 and t.allCharsInSet(Digits)): semAno.add(t)
  result = wikiUma("pt", if semAno.len > 0: semAno else: termos)
  # En so se pt nao achou: "Uno 94" em en vira Green Day (album 1994).
  if result.len == 0:
    result = wikiUma("en", termos)

# --- Cache de fontes por consulta+nivel+mercado (TTL 6h) ---
# Bundle repetido nao deve buscar na rede nem mudar a audit_key a cada
# execucao: fontes iguais dentro do TTL, chave estavel, hit de verdade.

import std/[sha1, times]

const TtlFontesSegundos* = 6 * 60 * 60

proc dirCacheFontes*(): string =
  let base = getEnv("CORRETOR_CEGO_CACHE_DIR")
  if base.len > 0: base / "fontes"
  else: getHomeDir() / ".cache" / "corretor-cego" / "fontes"

proc caminhoCacheFontes*(consulta, nivel, mercado: string, maximo: int,
                         dir = ""): string =
  let chave = $secureHash(consulta & "|" & nivel & "|" & mercado & "|" & $maximo)
  (if dir.len > 0: dir else: dirCacheFontes()) / (chave & ".json")

proc gravarCacheFontes*(caminho: string, fontes: seq[Fonte],
                        agora = epochTime()) =
  if parentDir(caminho).len > 0: createDir(parentDir(caminho))
  var arr = newJArray()
  for f in fontes:
    arr.add(%*{"titulo": f.titulo, "url": f.url, "trecho": f.trecho})
  writeFile(caminho, $(%*{"gravado_em": agora, "fontes": arr}))

proc lerCacheFontes*(caminho: string, agora = epochTime(),
                     ttl = TtlFontesSegundos.float): seq[Fonte] =
  ## Vazio se ausente, corrompido ou expirado.
  try:
    if not fileExists(caminho): return @[]
    let j = parseJson(readFile(caminho))
    if agora - j{"gravado_em"}.getFloat() > ttl: return @[]
    for f in j{"fontes"}:
      result.add(Fonte(titulo: f{"titulo"}.getStr(), url: f{"url"}.getStr(),
                       trecho: f{"trecho"}.getStr()))
  except CatchableError:
    result = @[]

proc fontesDoCacheSePermitido*(caminho: string,
                               usarCache: bool): seq[Fonte] =
  ## Decisao pura do --sem-cache-fontes: flag ligada ignora o cache
  ## mesmo populado (forca rede); desligada le o cache se valido.
  if usarCache: lerCacheFontes(caminho) else: @[]

proc obterFontes*(consulta: string, maximo = 5, mercado = "en-US",
                  profundo = false, usarCache = true): seq[Fonte] =
  ## Cache primeiro (TTL 6h); rede so no miss ou com usarCache=false.
  let nivel = if profundo: "profunda" else: "rapida"
  let caminho = caminhoCacheFontes(consulta, nivel, mercado, maximo)
  let salvas = fontesDoCacheSePermitido(caminho, usarCache)
  if salvas.len > 0: return salvas
  result = pesquisar(consulta, maximo, mercado)
  if profundo:
    aprofundar(result, consulta)
    result.add(fonteWikipedia(consulta))
  if result.len > 0:
    try: gravarCacheFontes(caminho, result)
    except CatchableError: discard

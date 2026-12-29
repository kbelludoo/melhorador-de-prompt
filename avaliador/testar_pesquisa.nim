## Testes da pesquisa na internet sem rede: parser RSS sobre fixture,
## formatacao Markdown/JSON. A busca real e manual (fora da CI).
import std/[unittest, strutils, json, os]
import pesquisa
import montar_pacote_cego

const RssFixture = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"><channel>
<title>nim - Bing</title>
<item><title>Nim Programming Language</title>
<link>https://nim-lang.org/</link>
<description>Nim is a &lt;b&gt;statically typed&lt;/b&gt; compiled language &amp; more.</description></item>
<item><title><![CDATA[Releases &amp; Downloads]]></title>
<link>https://nim-lang.org/install.html</link>
<description>Vers&#227;o atual dispon&#xED;vel para download.</description></item>
<item><title>Sem link nao entra</title><description>ignorar</description></item>
</channel></rss>"""

suite "pesquisa (parser e formatacao, sem rede)":
  test "parseRss extrai titulo, url e trecho limpo":
    let fontes = parseRss(RssFixture)
    check fontes.len == 2
    check fontes[0].titulo == "Nim Programming Language"
    check fontes[0].url == "https://nim-lang.org/"
    check fontes[0].trecho == "Nim is a <b>statically typed</b> compiled language & more."
    check fontes[1].titulo == "Releases & Downloads"
    check fontes[1].trecho == "Versão atual disponível para download."

  test "limparConsulta tira imperativo e stopword, mantem assunto":
    check limparConsulta("faca um Uno 94") == "Uno 94"
    check limparConsulta("Faça um Uno 94") == "Uno 94"
    check limparConsulta("crie um programa de vendas") == "programa vendas"
    check limparConsulta("quero montar uma planilha para o estoque") ==
          "planilha estoque"
    check limparConsulta("make a Nim web server") == "Nim web server"
    check limparConsulta("Uno 94") == "Uno 94"
    check limparConsulta("faca um") == "faca um"
    check "corretor-cego" in UserAgent
    check "github.com/kbelludoo/melhorador-de-prompt" in UserAgent

  test "parseRss respeita maximo e RSS vazio":
    check parseRss(RssFixture, 1).len == 1
    check parseRss("<rss></rss>").len == 0
    check parseRss("").len == 0

  test "formatarMarkdown numera as fontes com URL":
    let md = formatarMarkdown("nim", parseRss(RssFixture))
    check "[1] Nim Programming Language" in md
    check "https://nim-lang.org/" in md
    check "[2] Releases & Downloads" in md

  test "fontesJson tem consulta e array fontes":
    let j = fontesJson("nim", parseRss(RssFixture))
    check j["consulta"].getStr() == "nim"
    check j["fontes"].len == 2
    check j["fontes"][0]["url"].getStr() == "https://nim-lang.org/"

  test "chave de cache muda com as fontes e nao sem fontes":
    check chaveComFontes("abc", "") == "abc"
    check chaveComFontes("abc", "fontes A") != "abc"
    check chaveComFontes("abc", "fontes A") != chaveComFontes("abc", "fontes B")
    check chaveComFontes("abc", "fontes A") == chaveComFontes("abc", "fontes A")

  test "anexarFontes poe fontes no pacote e devolve markdown p/ chave":
    let fontes = @[Fonte(titulo: "Nim (Wikipedia)", url: "https://en.wikipedia.org/wiki/Nim",
                         trecho: "versao estavel 2.4.4")]
    let (doc, md) = anexarFontes("PACOTE", "nim", fontes)
    check "FONTES DA INTERNET" in doc
    check "Nim (Wikipedia)" in doc
    check md in doc
    check chaveComFontes("abc", md) != "abc"

  test "anexarFontesReferencia marca fonte como referencia, nao requisito":
    let fontes = @[Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
                         url: "https://exemplo.invalid/uno94",
                         trecho: "motor 1.0, 58 cv")]
    let doc = anexarFontesReferencia("MOLDE", "faca um Uno 94", fontes)
    check doc.startsWith("MOLDE")
    check "REFERENCIAS PESQUISADAS (referencia, nao sao requisitos)" in doc
    check "nao invente requisito" in doc
    check "Fiat Uno 1994 ficha tecnica" in doc
    check "https://exemplo.invalid/uno94" in doc
    check "motor 1.0, 58 cv" in doc

  test "prePreencherEscopo poe fato citado dentro do ESCOPO, prefixado":
    let fontes = @[Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
                         url: "https://exemplo.invalid/uno94",
                         trecho: "motor 1.0, 58 cv, 0 a 100 em 16 s")]
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\nINTERFACES / CONTROLES\n"
    let doc = prePreencherEscopo(molde, fontes)
    let posEscopo = doc.find("ESCOPO / CENA")
    let posFato = doc.find("# Referencia a confirmar (nao e requisito):")
    let posInterfaces = doc.find("INTERFACES / CONTROLES")
    check posEscopo >= 0 and posFato > posEscopo and
          posInterfaces > posFato
    check "motor 1.0, 58 cv" in doc
    check "https://exemplo.invalid/uno94" in doc
    check "<itens concretos>" in doc  # placeholder continua p/ confirmar
    check prePreencherEscopo(molde, @[]) == molde

  test "prePreencherEscopo: Wikipedia primeiro, Bing fora do ESCOPO":
    # Ordem real do nivel profunda: Bing (en) primeiro, Wikipedia no fim.
    let mistas = @[
      Fonte(titulo: "UNO card game rules",
            url: "https://www.unorules.com/",
            trecho: "match a card by number or color"),
      Fonte(titulo: "Play UNO online",
            url: "https://example.com/uno-game",
            trecho: "the classic card game"),
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto produzido pela Fiat")]
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\nINTERFACES / CONTROLES\n"
    let doc = prePreencherEscopo(molde, mistas)
    let escopo = doc[doc.find("ESCOPO / CENA") ..< doc.find("INTERFACES")]
    check "Fiat Uno (Wikipedia pt)" in escopo
    check "pt.wikipedia.org/wiki/Fiat_Uno" in escopo
    check "card game" notin escopo
    check "unorules" notin escopo
    # Sem Wikipedia, o Bing continua entrando (nada melhor disponivel).
    let soBing = prePreencherEscopo(molde, mistas[0 .. 1])
    check "UNO card game rules" in soBing

  test "cache de fontes grava, le e expira sem rede":
    let dir = getTempDir() / "cc-cache-fontes-teste"
    createDir(dir)
    let caminho = caminhoCacheFontes("nim versao", "profunda", "en-US", 5, dir)
    check caminho == caminhoCacheFontes("nim versao", "profunda", "en-US", 5, dir)
    check caminho != caminhoCacheFontes("nim versao", "rapida", "en-US", 5, dir)
    let fontes = @[Fonte(titulo: "Nim", url: "https://nim-lang.org/",
                         trecho: "2.4.4")]
    gravarCacheFontes(caminho, fontes, agora = 1_000_000.0)
    let lidas = lerCacheFontes(caminho, agora = 1_000_100.0)
    check lidas.len == 1
    check lidas[0].trecho == "2.4.4"
    check lerCacheFontes(caminho, agora = 1_000_000.0 + TtlFontesSegundos.float + 1).len == 0
    check lerCacheFontes(dir / "inexistente.json").len == 0
    removeDir(dir)

  test "sem-cache-fontes ignora cache populado sem rede":
    let dir = getTempDir() / "cc-sem-cache-teste"
    createDir(dir)
    let caminho = caminhoCacheFontes("nim", "rapida", "en-US", 5, dir)
    gravarCacheFontes(caminho,
      @[Fonte(titulo: "Marcador", url: "https://exemplo.invalid/",
              trecho: "cache")])
    check fontesDoCacheSePermitido(caminho, usarCache = true).len == 1
    check fontesDoCacheSePermitido(caminho, usarCache = false).len == 0
    removeDir(dir)

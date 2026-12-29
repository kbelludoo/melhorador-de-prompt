## Testes da pesquisa na internet sem rede: parser RSS sobre fixture,
## formatacao Markdown/JSON. A busca real e manual (fora da CI).
import std/[unittest, strutils, json, os, net, times, monotimes]
import pesquisa
import montar_pacote_cego
import avaliar_prompt
import ambiente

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
    # Wikipedia cobrindo menos que outra fonte nao esconde a boa:
    # "lista de compras" nao vira lista de paises por PPC.
    let compras = prePreencherEscopo(molde, @[
      Fonte(titulo: "Lista de paises por PPC (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Lista",
            trecho: "listas de paises pelo Poder de Paridade de Compra"),
      Fonte(titulo: "Aplicativo de lista de compras",
            url: "https://exemplo.invalid/app",
            trecho: "aplicativo para montar lista de compras do mercado")],
      "aplicativo lista compras")
    check "Aplicativo de lista de compras" in compras
    check compras.find("Aplicativo de lista") <
          compras.find("Lista de paises")

  test "uso real 3 assuntos: consulta limpa sem formato/verbo":
    # Ciclo 15, uso real --pesquisa --nivel profunda (2026-12-29).
    check limparConsulta("monte uma bicicleta aro 29") ==
          "bicicleta aro 29"
    check limparConsulta("crie um servidor http em nim") ==
          "servidor http nim"
    check limparConsulta("cria um servidor http em nim") ==
          "servidor http nim"
    check limparConsulta("faca um video de tenis de corrida") ==
          "tenis corrida"
    check limparConsulta("faça uma foto da bicicleta aro 29") ==
          "bicicleta aro 29"
    # Formato que e o assunto nao cai.
    check limparConsulta("crie um editor de video") == "editor video"
    check limparConsulta("faca um video game") == "video game"
    check limparConsulta("faca um video") == "video"

  test "uso real 3 assuntos: ESCOPO so com fonte do assunto":
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\nINTERFACES / CONTROLES\n"
    # (a) produto fisico: Bing en-US trouxe lei da Indonesia (5/5);
    # a Wikipedia da bicicleta entra, a lei nao.
    let bike = prePreencherEscopo(molde, @[
      Fonte(titulo: "Indonesia PDP Law Implementing Regulation",
            url: "https://exemplo.invalid/pdp",
            trecho: "Personal Data Protection Law No. 27 of 2022"),
      Fonte(titulo: "Bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Bicicleta",
            trecho: "veiculo com duas rodas, aro de 29 polegadas no modelo adulto")],
      "bicicleta aro 29")
    check "pt.wikipedia.org/wiki/Bicicleta" in bike
    check "Indonesia" notin bike
    # (b) codigo: Python (Wikipedia) nao entra em servidor http nim;
    # Servidor (Wikipedia, vinda do Bing) entra.
    let servidor = prePreencherEscopo(molde, @[
      Fonte(titulo: "Portal do Servidor",
            url: "https://exemplo.invalid/portal",
            trecho: "forca de trabalho do poder Executivo Federal"),
      Fonte(titulo: "Servidor – Wikipédia, a enciclopédia livre",
            url: "https://pt.wikipedia.org/wiki/Servidor",
            trecho: "servidor http: software que responde requisicoes http de uma rede"),
      Fonte(titulo: "Python (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Python",
            trecho: "linguagem de programacao de alto nivel")],
      "servidor http nim")
    check "pt.wikipedia.org/wiki/Servidor" in servidor
    check "Python" notin servidor
    check "Portal do Servidor" notin servidor
    # (c) video: Jogo eletronico nao entra em tenis corrida e, sem
    # fonte do assunto, o ESCOPO fica como estava (sem fato errado).
    let video = prePreencherEscopo(molde, @[
      Fonte(titulo: "Jogo eletrônico (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Jogo_eletronico",
            trecho: "videojogo com controles e imagens na televisao"),
      Fonte(titulo: "Prime Video: Watch movies",
            url: "https://exemplo.invalid/prime",
            trecho: "stream popular movies and TV shows")],
      "tenis corrida")
    check video == molde
    # Uno 94 continua entrando (titulo do assunto).
    let uno = prePreencherEscopo(molde, @[
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto produzido pela Fiat")],
      "Uno 94")
    check "Fiat Uno" in uno

  test "filtrarFontesIrrelevantes e escolherTituloWiki sem rede":
    let fontes = @[
      Fonte(titulo: "Indonesia PDP Law", url: "https://exemplo.invalid/pdp",
            trecho: "Personal Data Protection Law"),
      Fonte(titulo: "Bicicleta aro 29 em promocao",
            url: "https://exemplo.invalid/bike",
            trecho: "bicicleta ideal para sua necessidade"),
      Fonte(titulo: "Pagina qualquer", url: "https://exemplo.invalid/29",
            trecho: "capitulo 29 da lei")]
    let filtradas = filtrarFontesIrrelevantes(fontes, "bicicleta aro 29")
    check filtradas.len == 1
    check filtradas[0].titulo == "Bicicleta aro 29 em promocao"
    check filtrarFontesIrrelevantes(fontes, "").len == 3
    check escolherTituloWiki("servidor http nim",
            @[("Python", "servidor de aplicacao Zope"),
              ("Servidor HTTP", "servidor http responde requisicoes"),
              ("Nim", "linguagem")]) == "Servidor HTTP"
    check escolherTituloWiki("tenis corrida",
            @[("Jogo eletrônico", "videojogo"),
              ("Tênis de mesa", "tenis de mesa ou ping-pong")]) == ""
    check escolherTituloWiki("bicicleta aro 29",
            @[("Bicicleta de montanha", "bicicleta todo o terreno"),
              ("Roda de bicicleta", "aros metalicos de bicicletas")]) ==
          "Roda de bicicleta"  # cobertura maior: bicicleta + aro
    check escolherTituloWiki("Uno 94",
            @[("Fiat Uno", "automovel compacto")]) == "Fiat Uno"
    check escolherTituloWiki("", @[("Qualquer", "")]) == "Qualquer"
    check escolherTituloWiki("bicicleta aro 29", @[]) == ""
    # Subconsultas: completa primeiro, parciais de 2+ termos depois
    # ("jogo cobrinha nim" 0 hits na pt; "jogo cobrinha" acha).
    check subconsultasWiki(@["jogo", "cobrinha", "nim"]) ==
      @[@["jogo", "cobrinha", "nim"], @["jogo", "cobrinha"],
        @["cobrinha", "nim"]]
    check subconsultasWiki(@["Uno", "94"]) == @[@["Uno", "94"]]
    check subconsultasWiki(@["a", "b", "c", "d"]).len == 5
    check subconsultasWiki(@[]).len == 0
    # DuckDuckGo lite (fallback do Bing): URL real do uddg, titulo
    # e snippet limpos, item sem http fora.
    let ddg = parseDdgLite(
      "<a rel=\"nofollow\" href=\"//duckduckgo.com/l/?uddg=" &
      "https%3A%2F%2Fexemplo.com%2Ftreino&amp;rut=abc\" " &
      "class='result-link'>Treino de <b>Academia</b></a></td>" &
      "<td class='result-snippet'>Monte seu <b>treino</b> hoje.</td>" &
      "<a href=\"//duckduckgo.com/l/?uddg=javascript%3Aalert(1)\" " &
      "class='result-link'>Ruim</a>", 5)
    check ddg.len == 1
    check ddg[0].titulo == "Treino de Academia"
    check ddg[0].url == "https://exemplo.com/treino"
    check ddg[0].trecho == "Monte seu treino hoje."
    check escolherTituloWiki("jogo cobrinha",
            @[("Serpente (jogo eletrônico)",
               "tambem conhecido como jogo da cobrinha")]) ==
          "Serpente (jogo eletrônico)"

  test "referencias do prompt exigem cobertura (portal do servidor fora)":
    let servidor = filtrarFontesCobertura(@[
      Fonte(titulo: "Portal do Servidor",
            url: "https://exemplo.invalid/portal",
            trecho: "forca de trabalho do poder Executivo Federal"),
      Fonte(titulo: "Servidor HTTP em Nim",
            url: "https://exemplo.invalid/nim-http",
            trecho: "servidor http escrito em nim com asynchttpserver")],
      "servidor http nim")
    check servidor.len == 1
    check servidor[0].titulo == "Servidor HTTP em Nim"
    let uno = filtrarFontesCobertura(@[
      Fonte(titulo: "UNO Online - Play Free Online",
            url: "https://exemplo.invalid/uno-game",
            trecho: "play the classic card game online"),
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto produzido pela Fiat")],
      "Uno 94")
    # 1 termo com letra e ambiguo: com Wikipedia do assunto, as
    # referencias sao so ela (jogo de cartas fora).
    check uno.len == 1
    check uno[0].titulo == "Fiat Uno (Wikipedia pt)"

  test "referencia citada nao penaliza a nota (termo vago da fonte)":
    # Uso real ciclo 15: trecho "mais rápido é o manejo" da
    # Wikipedia derrubava o molde 37 -> 32. Referencia e ignorada.
    let molde = "[VISAO] monte uma bicicleta aro 29\n\nESCOPO / CENA\n" &
      "- <itens concretos>\n"
    let comRef = prePreencherEscopo(molde, @[
      Fonte(titulo: "Roda de bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
            trecho: "quanto mais ligeiras as rodas de bicicleta, " &
                    "mais rápido é o manejo e maior o aro")],
      "bicicleta aro 29")
    check evaluateText(comRef).nota == evaluateText(molde).nota
    check evaluateText(comRef).termosVagos.len == 0
    # Termo vago fora da referencia continua penalizando.
    check evaluateText(molde & "\n- entrega rápida e barata\n")
            .termosVagos.len >= 1

  test "consultaDoPedido tira o assunto do pedido existente":
    # check/refine --pesquisa sem valor: consulta sai da VISAO.
    check consultaDoPedido(
      "[VISAO] monte uma bicicleta aro 29\n\nPRIORIDADES\n1. x\n") ==
      "bicicleta aro 29"
    check consultaDoPedido("[VISAO] monte uma bicicleta aro 29 rapida e barata\n") ==
      "bicicleta aro 29"  # adjetivo vago nao e assunto
    check consultaDoPedido(
      "[VISÃO] Pedido original\nfaca um Uno 94\n\nPRIORIDADES\n") ==
      "Uno 94"
    check consultaDoPedido("crie um servidor http em nim\n") ==
      "servidor http nim"
    check consultaDoPedido(
      "# Referencia a confirmar (nao e requisito): fato qualquer\n" &
      "[VISAO] faca um video de tenis de corrida\n") == "tenis corrida"
    check consultaDoPedido("") == ""
    check consultaDoPedido("PRIORIDADES\n1. desempenho\n") ==
      "1 desempenho"  # sem VISAO, 1a linha util (limite conhecido)

  test "comFontesReferencia nao infla nota, metricas nem placeholders":
    let refinado = "[VISAO] monte uma bicicleta aro 29\n\n" &
      "ESCOPO / CENA\nSomente o pedido original, sem extras.\n\n" &
      "INTERFACES / CONTROLES\nEntradas como descritas.\n"
    let comFontes = comFontesReferencia(refinado, "bicicleta aro 29", @[
      Fonte(titulo: "Roda de bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
            trecho: "aro de 29 polegadas, manejo rapido e barato")])
    check "REFERENCIAS PESQUISADAS" in comFontes
    check evaluateText(comFontes).nota == evaluateText(refinado).nota
    check evaluateText(comFontes).ancoradas ==
          evaluateText(refinado).ancoradas
    check evaluateText(comFontes).placeholdersNaoPreenchidos ==
          evaluateText(refinado).placeholdersNaoPreenchidos
    check evaluateText(comFontes).termosVagos.len == 0
    check comFontesReferencia(refinado, "x", @[]) == refinado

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

  test "cache corrompido vira miss sem crash e regrava por cima":
    # Ciclo 17: JSON invalido/truncado ja era miss, mas estrutura
    # errada crashava (AssertionDefect iterando JsonNode) ou
    # bloqueava a rede com fonte vazia, e timestamp no futuro era
    # aceito para sempre.
    let dir = getTempDir() / "cc-cache-corrompido-teste"
    createDir(dir)
    let caminho = caminhoCacheFontes("bicicleta aro 29", "rapida",
                                     "en-US", 5, dir)
    let agora = epochTime()
    for conteudo in [
        "lixo nao-json",
        "{\"gravado_em\":" & $agora & ",\"fontes\":[{\"titulo\":\"x\"",
        "{\"gravado_em\":" & $agora & ",\"fontes\":\"lixo\"}",
        "{\"gravado_em\":" & $agora & ",\"fontes\":[123]}",
        "{\"gravado_em\":" & $agora &
          ",\"fontes\":[{\"titulo\":\"\",\"url\":\"\",\"trecho\":\"\"}]}",
        "{\"gravado_em\":" & $agora & ",\"fontes\":[]}",
        "{\"gravado_em\":\"ontem\",\"fontes\":[{\"titulo\":\"Bicicleta\"," &
          "\"url\":\"https://exemplo.invalid/b\"}]}",
        "{\"gravado_em\":" & $(agora + 999999.0) &
          ",\"fontes\":[{\"titulo\":\"Bicicleta aro\"," &
          "\"url\":\"https://exemplo.invalid/b\",\"trecho\":\"aro\"}]}",
        "[1,2,3]"]:
      writeFile(caminho, conteudo)
      check lerCacheFontes(caminho, agora = agora).len == 0
    # Tolerancia declarada de relogio: gravado_em ate 5 min no
    # futuro e aceito (folga entre maquinas); alem disso e miss.
    # Fronteira provada: +299 s le, +301 s nao le.
    for (desloc, esperado) in [(299.0, 1), (301.0, 0)]:
      writeFile(caminho,
        "{\"gravado_em\":" & $(agora + desloc) &
        ",\"fontes\":[{\"titulo\":\"Bicicleta aro\"," &
        "\"url\":\"https://exemplo.invalid/b\",\"trecho\":\"aro\"}]}")
      check lerCacheFontes(caminho, agora = agora).len == esperado
    # Regrava por cima do corrompido e le de volta; sem sobra de tmp.
    gravarCacheFontes(caminho,
      @[Fonte(titulo: "Bicicleta aro 29",
              url: "https://exemplo.invalid/bike", trecho: "aro 29")],
      agora = agora)
    let lidas = lerCacheFontes(caminho, agora = agora + 10)
    check lidas.len == 1
    check lidas[0].titulo == "Bicicleta aro 29"
    var sobras = 0
    for _, f in walkDir(dir):
      if ".tmp-" in f: inc sobras
    check sobras == 0
    removeDir(dir)

  test "consulta vazia ou so stopwords nao tem assunto nem busca":
    for consulta in ["", "   ", "faca um", "de a o para", "the and of",
                     "!!!", "crie uma"]:
      check not temAssuntoConsulta(consulta)
    for consulta in ["Uno 94", "bicicleta aro 29", "nim"]:
      check temAssuntoConsulta(consulta)
    # obterFontes/fonteWikipedia barram antes de cache/rede.
    expect ValueError:
      discard obterFontes("faca um")
    check fonteWikipedia("de a o").len == 0
    # Timeout fora do teto declarado tambem e erro antes da rede.
    expect ValueError:
      discard obterFontes("bicicleta aro 29", timeoutSeg = 0.0)
    expect ValueError:
      discard obterFontes("bicicleta aro 29",
                          timeoutSeg = MaxTimeoutPesquisaSegundos.float + 1)
    check TetoPesquisaSegundos == 45
    check MaxTimeoutPesquisaSegundos == 120
    check restanteSegundos(100.0, agora = 97.5) == 2.5
    check restanteSegundos(100.0, agora = 101.0) == 0.0

  test "teto de espera: fonte travada nao dobra via retry":
    # Servidor localhost que aceita a conexao e nunca responde
    # (sem rede externa): baixar com prazo de 1 s tem que falhar
    # em ~1 s, nao 2 s (curl+dobro no wget) nem 60 s (30+30).
    let servidor = newSocket()
    servidor.setSockOpt(OptReuseAddr, true)
    servidor.bindAddr(Port(0), "127.0.0.1")
    servidor.listen()
    let (_, porta) = servidor.getLocalAddr()
    let url = "http://127.0.0.1:" & $porta.int & "/travado"
    let ini = getMonoTime()
    expect IOError:
      discard baixar(url, agoraMonotonico() + 1.0)
    let decorridoMs = (getMonoTime() - ini).inMilliseconds
    check decorridoMs < 1900
    # Prazo ja esgotado: erro imediato, sem comecar tentativa.
    let ini2 = getMonoTime()
    expect IOError:
      discard baixar(url, agoraMonotonico() - 1.0)
    check (getMonoTime() - ini2).inMilliseconds < 500
    servidor.close()

  test "termo especifico: ano curto/longo, aro/polegadas, sem numero":
    # Ciclo 19: o fato generico da Wikipedia (Uno lancado em 1983,
    # roda sem tamanho) nao parametrizava o pedido especifico.
    check termosEspecificos("Uno 94") == @["1994", "94"]
    check termosEspecificos("Fiat Uno 1994") == @["1994", "94"]
    check termosEspecificos("bicicleta aro 29") ==
          @["aro 29", "29 polegadas", "29 pol", "29er", "29"]
    check termosEspecificos("servidor http nim").len == 0
    check termosEspecificos("iphone 15") == @["15"]  # nao vira 2015
    check consultaComplementar("Uno 94") == "Uno 1994 ficha tecnica"
    check consultaComplementar("Uno 94", @[
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto")]) ==
          "Fiat Uno 1994 ficha tecnica"
    check consultaComplementar("bicicleta aro 29", @[
      Fonte(titulo: "Roda de bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
            trecho: "roda desenhada para bicicletas")]) ==
          "bicicleta aro 29 polegadas"
    check consultaComplementar("servidor http nim") == ""
    let generica = Fonte(titulo: "Fiat Uno (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
      trecho: "lancado na Europa em 1983 e no Brasil em 1984")
    check precisaBuscaComplementar(@[generica], "Uno 94")
    check not precisaBuscaComplementar(@[generica], "servidor http")
    # Titulo especifico com trecho generico nao basta p/ o fato:
    # a complementar ainda cabe; frase com o ano dispensa.
    check precisaBuscaComplementar(@[
      Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
            url: "https://exemplo.invalid/uno94",
            trecho: "motor 1.0")], "Uno 94")
    check not precisaBuscaComplementar(@[
      Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
            url: "https://exemplo.invalid/uno94",
            trecho: "O Uno 1994 tem motor 1.0")], "Uno 94")
    check precisaBuscaComplementar(@[], "bicicleta aro 29")

  test "ESCOPO prefere frase especifica de fontes mistas sem rede":
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\nINTERFACES / CONTROLES\n"
    # Generica primeiro (ordem real profunda), ficha especifica
    # depois, jogo de cartas no meio: fato especifico abre o
    # ESCOPO, Wikipedia generica vira contexto, cartas fora.
    let doc = prePreencherEscopo(molde, @[
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto lancado na Europa em 1983"),
      Fonte(titulo: "UNO card game rules",
            url: "https://exemplo.invalid/cartas",
            trecho: "match a card by number or color"),
      Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
            url: "https://exemplo.invalid/uno94",
            trecho: "O Uno 1994 tem motor 1.0 de 58 cv e cambio manual.")],
      "Uno 94")
    let escopo = doc[doc.find("ESCOPO / CENA") ..< doc.find("INTERFACES")]
    check escopo.find("Uno 1994 tem motor") >= 0
    check escopo.find("Uno 1994 tem motor") <
          escopo.find("automovel compacto")
    check "card game" notin escopo
    check "Limite da pesquisa" notin escopo
    # Mencao depois do corte de 240: a frase especifica vence o
    # comeco generico do mesmo trecho (janela com a mencao dentro).
    let longa = Fonte(titulo: "Fiat Uno (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
      trecho: "O Fiat Uno e um automovel compacto fabricado pela " &
        "Fiat, lancado na Europa em 1983 e no Brasil no ano " &
        "seguinte, com segunda geracao lancada em 2010 para a " &
        "America Latina e producao encerrada em 2021 apos 37 anos " &
        "de vendas no mercado brasileiro. Em 1994, a primazia do " &
        "turbo: primeiro carro nacional com turbocompressor de " &
        "fabrica e motor italiano de 1372 cm3.")
    let fato = fatoDoEscopo(longa, "Uno 94")
    check "1994" in fato
    check fato.len <= 240
    check "lancado na Europa em 1983" notin fato
    # Bicicleta: frase de 29 polegadas vence a definicao generica.
    let bike = prePreencherEscopo(molde, @[
      Fonte(titulo: "Roda de bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
            trecho: "Uma roda de bicicleta e uma roda desenhada " &
              "para bicicletas, composta de pneu, camara de ar, " &
              "aro, cubo central e raios. A pneumatica media de " &
              "bicicleta de montanha de 29 polegadas tem diametro " &
              "exterior de aproximadamente 28,5 polegadas.")],
      "bicicleta aro 29")
    check "29 polegadas tem diametro" in bike
    check "roda desenhada para bicicletas" notin bike
    # Cobertura das referencias mantem a ficha especifica ao lado
    # da Wikipedia e continua barrando o jogo de cartas sem ano.
    let refs = filtrarFontesCobertura(@[
      Fonte(titulo: "UNO Online - Play Free Online",
            url: "https://exemplo.invalid/uno-game",
            trecho: "play the classic card game online"),
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto produzido pela Fiat"),
      Fonte(titulo: "Fiat Uno 1994 ficha tecnica",
            url: "https://exemplo.invalid/uno94",
            trecho: "motor 1.0, 58 cv")], "Uno 94")
    check refs.len == 2
    check refs[0].titulo == "Fiat Uno (Wikipedia pt)"
    check refs[1].titulo == "Fiat Uno 1994 ficha tecnica"
    # Anuncio com aro so no titulo nao abre o ESCOPO: frase
    # especifica no trecho primeiro, Wikipedia generica mantem
    # vaga de contexto no teto de 3 fatos.
    let lojas = prePreencherEscopo(molde, @[
      Fonte(titulo: "Bicicleta Aro 29 Sutton",
            url: "https://exemplo.invalid/loja1",
            trecho: "A bicicleta e leve e confortavel, com bom " &
                    "cambio e freios de qualidade."),
      Fonte(titulo: "Bicicleta Aro 29 Highlevel",
            url: "https://exemplo.invalid/loja2",
            trecho: "Quadro de aluminio aro 29, resistente e " &
                    "agil nas trilhas."),
      Fonte(titulo: "Bicicleta Blitz Aro 29",
            url: "https://exemplo.invalid/loja3",
            trecho: "A Terral de aro 29 e ideal para terra batida."),
      Fonte(titulo: "Roda de bicicleta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
            trecho: "Uma roda de bicicleta e composta de pneu, " &
                    "camara de ar, aro, cubo e raios.")],
      "bicicleta aro 29")
    let escopoLojas = lojas[lojas.find("ESCOPO / CENA") ..<
                            lojas.find("INTERFACES")]
    check escopoLojas.find("Quadro de aluminio aro 29") >= 0
    check escopoLojas.find("Quadro de aluminio aro 29") <
          escopoLojas.find("Uma roda de bicicleta")
    check "leve e confortavel" notin escopoLojas
    # Frase especifica prova relevancia mesmo sem o 2o termo:
    # "Bicicleta" (es) com "29 pulgadas" entra p/ aro 29.
    let espanhola = prePreencherEscopo(molde, @[
      Fonte(titulo: "Bicicleta - Wikipedia",
            url: "https://es.wikipedia.org/wiki/Bicicleta",
            trecho: "La bicicleta 29 son bicicletas de montana " &
                    "que usan ruedas de 29 pulgadas.")],
      "bicicleta aro 29")
    check "29 pulgadas" in espanhola

  test "sem mencao especifica: generico mantido, limite, nota igual":
    let molde = "[VISAO] faca um Uno 94\n\nESCOPO / CENA\n" &
      "- <itens concretos>\n\nINTERFACES / CONTROLES\n"
    let doc = prePreencherEscopo(molde, @[
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto lancado na Europa em 1983")],
      "Uno 94")
    check "automovel compacto" in doc  # generico nao some
    check "Limite da pesquisa: nenhuma fonte citada traz frase " &
          "com o termo especifico '1994' de 'Uno 94'" in doc
    check "1994 tem motor" notin doc  # nada inventado
    check evaluateText(doc).nota == evaluateText(molde).nota
    # Frases do texto completo: cabecalho de secao fora, decimal
    # nao quebra a frase, melhor frase do assunto primeiro.
    let frases = frasesEspecificasDoTexto(
      "== 29 polegadas / aro de 622 mm ==\n" &
      "As rodas de 29 polegadas ajustam-se ao aro de 622 mm. " &
      "O pneu medio de bicicleta aro 29 mede 2.4 polegadas de " &
      "largura. Outra frase sem o termo.", "bicicleta aro 29", 2)
    check frases.len == 2
    check "==" notin frases.join(" ")
    check "2.4 polegadas" in frases.join(" ")

  test "cache negativo da complementar sem rede":
    let dir = getTempDir() / "cc-cache-complementar-teste"
    createDir(dir)
    let caminho = caminhoCacheFontes("Fiat Uno 1994 ficha tecnica",
                                     "complementar", "pt-BR", 5, dir)
    check not cacheComplementarVazio(caminho)
    gravarCacheFontes(caminho, @[], agora = 1_000_000.0)
    check cacheComplementarVazio(caminho, agora = 1_000_100.0)
    check not cacheComplementarVazio(caminho,
      agora = 1_000_000.0 + TtlFontesSegundos.float + 1)
    check lerCacheFontes(caminho, agora = 1_000_100.0).len == 0
    writeFile(caminho, "lixo nao-json")
    check not cacheComplementarVazio(caminho, agora = 1_000_100.0)
    removeDir(dir)

suite "ambiente Windows (cache, UTF-16, rename)":
  test "base do cache por sistema, com separador do sistema":
    # Windows: %LOCALAPPDATA%\corretor-cego; sem LOCALAPPDATA,
    # cai no perfil/.cache. Linux/macOS: ~/.cache/corretor-cego
    # mesmo com LOCALAPPDATA presente no ambiente.
    check dirCachePadrao("C:" / "Users" / "eu",
                         "C:" / "Users" / "eu" / "AppData" / "Local",
                         true) ==
          "C:" / "Users" / "eu" / "AppData" / "Local" / "corretor-cego"
    check dirCachePadrao("C:" / "Users" / "eu", "", true) ==
          "C:" / "Users" / "eu" / ".cache" / "corretor-cego"
    check dirCachePadrao("/home/eu", "C:" / "Local", false) ==
          "/home/eu" / ".cache" / "corretor-cego"
    check dirCacheFontes().endsWith("fontes")

  test "utf16ParaUtf8: acento, par substituto e substituto solto":
    # "faça coração" em UTF-16, como chega da linha de comando
    # larga do Windows; emoji fora do BMP via par substituto.
    let unidades: seq[uint16] = @[0x66'u16, 0x61, 0xE7, 0x61, 0x20,
      0x63, 0x6F, 0x72, 0x61, 0xE7, 0xE3, 0x6F]
    check utf16ParaUtf8(unidades) == "faça coração"
    check utf16ParaUtf8(@[0xD83D'u16, 0xDE00]) == "😀"
    check utf16ParaUtf8(@[0xD83D'u16, 0x61]) == "�a"
    check utf16ParaUtf8(@[0xDE00'u16]) == "�"
    check utf16ParaUtf8(newSeq[uint16]()) == ""

  test "gravarCacheFontes renomeia por cima do existente":
    # O rename do ciclo 17: segunda gravacao substitui a
    # primeira (no Windows, moveFile por cima falha e o
    # fallback remove+renomeia), sem .tmp sobrando.
    let dir = getTempDir() / "cc-cache-rename-teste"
    createDir(dir)
    let caminho = dir / "fontes.json"
    gravarCacheFontes(caminho, @[Fonte(titulo: "primeira",
      url: "https://exemplo.invalid/1", trecho: "a")])
    gravarCacheFontes(caminho, @[Fonte(titulo: "segunda coração",
      url: "https://exemplo.invalid/2", trecho: "b")])
    let lidas = lerCacheFontes(caminho)
    check lidas.len == 1
    check lidas[0].titulo == "segunda coração"
    var tmpRestante = false
    for kind, path in walkDir(dir):
      if ".tmp-" in path: tmpRestante = true
    check not tmpRestante
    removeDir(dir)

suite "concorrencia e relogio (ciclo 27, sem rede)":
  test "TTL exato de 6h e hit; 6h+epsilon e miss (idem folga -300s)":
    let dir = getTempDir() / "cc-cache-ttl-limite-teste"
    createDir(dir)
    let caminho = dir / "fontes.json"
    let agora = 1_000_000.0
    gravarCacheFontes(caminho, @[Fonte(titulo: "T",
      url: "https://exemplo.invalid/", trecho: "x")], agora = agora)
    check lerCacheFontes(caminho,
      agora = agora + TtlFontesSegundos.float).len == 1
    check lerCacheFontes(caminho,
      agora = agora + TtlFontesSegundos.float + 0.001).len == 0
    check lerCacheFontes(caminho, agora = agora - 300.0).len == 1
    check lerCacheFontes(caminho, agora = agora - 300.001).len == 0
    gravarCacheFontes(caminho, @[], agora = agora)
    check cacheComplementarVazio(caminho,
      agora = agora + TtlFontesSegundos.float)
    check not cacheComplementarVazio(caminho,
      agora = agora + TtlFontesSegundos.float + 0.001)
    removeDir(dir)

  test "cache gigante vira miss sem parsear; destino diretorio sem tmp orfao":
    let dir = getTempDir() / "cc-cache-gigante-teste"
    createDir(dir)
    let caminho = dir / "fontes.json"
    # JSON valido mas acima do teto: miss (antes lia/parseava tudo).
    var arr = newJArray()
    for i in 0 ..< 500:
      arr.add(%*{"titulo": "T" & $i, "url": "https://exemplo.invalid/",
                 "trecho": repeat("x", 10_000)})
    writeFile(caminho, $(%*{"gravado_em": epochTime(), "fontes": arr}))
    check getFileSize(caminho) > MaxBytesCacheFontes
    check lerCacheFontes(caminho).len == 0
    check not cacheComplementarVazio(caminho)
    # Destino e diretorio: gravar falha nomeando o cache e nao
    # deixa .tmp orfao (antes deixava um por execucao).
    let destinoDir = dir / "cache.json"
    createDir(destinoDir)
    expect IOError:
      gravarCacheFontes(destinoDir, @[Fonte(titulo: "T",
        url: "https://exemplo.invalid/", trecho: "x")])
    var orfaos = 0
    for _, path in walkDir(dir):
      if ".tmp-" in path: inc orfaos
    check orfaos == 0
    check dirExists(destinoDir)
    removeDir(dir)

  test "gravarArquivoAtomico preserva anterior na falha e nomeia o rotulo":
    let dir = getTempDir() / "cc-atomico-teste"
    createDir(dir)
    let caminho = dir / "saida.md"
    gravarArquivoAtomico(caminho, "original", "--out")
    check readFile(caminho) == "original"
    gravarArquivoAtomico(caminho, "novo", "--out")
    check readFile(caminho) == "novo"
    # Pai e arquivo: erro nomeia --out e o caminho, sem tmp orfao.
    var mensagem = ""
    try:
      gravarArquivoAtomico(caminho / "sub.md", "x", "--out")
    except IOError as e:
      mensagem = e.msg
    check "--out" in mensagem
    check "sub.md" in mensagem
    check readFile(caminho) == "novo"
    var orfaos = 0
    for _, path in walkDir(dir):
      if ".tmp-" in path: inc orfaos
    check orfaos == 0
    removeDir(dir)

  test "trava exclusiva: segunda espera, timeout nomeia, obsoleta e roubada":
    let dir = getTempDir() / "cc-trava-teste"
    createDir(dir)
    let caminho = dir / "vereditos.jsonl"
    let trava = adquirirTravaArquivo(caminho)
    check dirExists(trava)
    var mensagem = ""
    try:
      discard adquirirTravaArquivo(caminho, timeoutMs = 200)
    except IOError as e:
      mensagem = e.msg
    check "outro processo" in mensagem
    check ".lock" in mensagem
    liberarTravaArquivo(trava)
    check not dirExists(trava)
    # Trava de processo morto (> 30 s): roubada, nao trava p/ sempre.
    createDir(caminho & ".lock")
    setLastModificationTime(caminho & ".lock",
                            fromUnix(int(epochTime()) - 3600))
    let trava2 = adquirirTravaArquivo(caminho, timeoutMs = 2000)
    liberarTravaArquivo(trava2)
    # utf8ParaUtf16 (CreateDirectoryW no Windows): acento, emoji,
    # byte invalido vira U+FFFD; ida e volta com utf16ParaUtf8.
    check utf16ParaUtf8(utf8ParaUtf16("faça coração 😀")) ==
      "faça coração 😀"
    check utf8ParaUtf16("\xff") == @[0xFFFD'u16]
    removeDir(dir)

  test "registrarVeredito nao duplica e buscar pula linha truncada":
    let dir = getTempDir() / "cc-veredito-teste"
    createDir(dir)
    let db = dir / "vereditos.jsonl"
    check registrarVereditoChave(db, "chave1", "sha", "APROVADO")
    check not registrarVereditoChave(db, "chave1", "sha", "APROVADO")
    check readFile(db).strip().splitLines().len == 1
    check buscarVeredito(db, "chave1") == "APROVADO"
    check not dirExists(db & ".lock")
    # Linha truncada no meio (append concorrente) e tipos errados
    # nao crasham nem escondem o veredito seguinte.
    writeFile(db, "{\"key\":\"chave1\",\"veredito\":\"cortad\n" &
      "123\n[1,2]\n{\"key\":\"chave2\",\"veredito\":\"OK2\"}\n")
    check buscarVeredito(db, "chave2") == "OK2"
    check buscarVeredito(db, "chave1") == ""
    check buscarVeredito(dir, "chave1") == ""
    removeDir(dir)

  test "prazo da pesquisa usa relogio monotonico":
    # restanteSegundos puro continua igual; o padrao e o prazo
    # nascem do monotonico, nao do relogio de parede.
    check restanteSegundos(100.0, agora = 97.5) == 2.5
    let prazo = agoraMonotonico() + 10.0
    let sobra = restanteSegundos(prazo)
    check sobra > 9.0 and sobra <= 10.0
    check restanteSegundos(agoraMonotonico() - 1.0) == 0.0

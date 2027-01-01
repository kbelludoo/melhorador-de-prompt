## Testes da pesquisa na internet sem rede: parser RSS sobre fixture,
## formatacao Markdown/JSON. A busca real e manual (fora da CI).
import std/[unittest, strutils, json, os, net, times, monotimes]
import pesquisa
import melhorar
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
    # Ciclo 55 (uso real): teto de 10 palavras brutas comia a
    # quantidade do fim e o verbo "planeje" ficava na consulta.
    check consultaDoPedido(
      "monte uma receita de bolo de cenoura para 12 pessoas " &
      "com 300g de farinha") ==
      "receita bolo cenoura 12 pessoas 300g farinha"
    check consultaDoPedido(
      "planeje uma viagem para Lisboa com orcamento de 5000 " &
      "reais em 7 dias") ==
      "viagem Lisboa orcamento 5000 reais 7 dias"
    check consultaDoPedido(
      "monte um treino de agachamento com 60kg para iniciantes") ==
      "treino agachamento 60kg iniciantes"
    # Ciclo 56 (uso real): verbo imperativo novo ("escolha",
    # "abra") ficava na consulta e "ate" tambem; estudo leve e
    # negocio autonomo mantem prazo/valor/quantidade.
    check consultaDoPedido(
      "escolha um celular Samsung Galaxy A55 com 256GB por ate " &
      "2000 reais") ==
      "celular Samsung Galaxy A55 256GB 2000 reais"
    check consultaDoPedido(
      "monte um plano de estudo de fracoes para o ENEM em " &
      "30 dias") == "plano estudo fracoes ENEM 30 dias"
    check consultaDoPedido(
      "abra uma barbearia no bairro com investimento de 15000 " &
      "reais e 2 cadeiras") ==
      "barbearia bairro investimento 15000 reais 2 cadeiras"
    check not temAssuntoConsulta("escolha um")
    check not temAssuntoConsulta("abra uma")
    # Teto continua existindo, em termos do assunto: VISAO longa
    # nao vira consulta inteira.
    check consultaDoPedido(
      "monte um servidor http nim com cache filas workers logs " &
      "metricas testes deploy backup monitoria alertas extras")
      .splitWhitespace().len == 10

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
    # Ciclo 55 (uso real): numero de quantidade/orcamento nao e
    # termo especifico -- sem busca complementar "ficha tecnica"
    # nem aviso falso; modelo/ano/medida continuam especificos.
    check termosEspecificos(
      "receita bolo cenoura 12 pessoas 300g farinha").len == 0
    check termosEspecificos(
      "viagem Lisboa orcamento 5000 reais 7 dias").len == 0
    check termosEspecificos("viagem Lisboa 5.000 reais").len == 0
    check termosEspecificos("treino agachamento 60kg iniciantes").len == 0
    check consultaComplementar(
      "receita bolo cenoura 12 pessoas 300g farinha") == ""
    check not precisaBuscaComplementar(@[],
      "viagem Lisboa orcamento 5000 reais 7 dias")
    check termosEspecificos("Uno 94") == @["1994", "94"]
    check termosEspecificos("iphone 15") == @["15"]
    check termosEspecificos("bicicleta aro 29").len == 5
    # ESCOPO da viagem: fato bom entra sem aviso de limite falso
    # e o artigo de definicao de "Orcamento" fica fora das
    # referencias (generico, igual "plano"/"receita").
    let moldeViagem = "ESCOPO / CENA\n- <itens concretos>\n\n" &
      "INTERFACES / CONTROLES\n"
    let fontesViagem = @[
      Fonte(titulo: "Quanto custa uma viagem para Lisboa",
            url: "https://exemplo.invalid/lisboa",
            trecho: "viagem para Lisboa com R$ 5.000 por pessoa " &
                    "em 7 dias, com voo e hospedagem"),
      Fonte(titulo: "Orcamento (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Orcamento",
            trecho: "Orcamento e a parte de um plano financeiro " &
                    "estrategico que compreende a previsao de " &
                    "receitas e despesas futuras")]
    let docViagem = prePreencherEscopo(moldeViagem, fontesViagem,
      "viagem Lisboa orcamento 5000 reais 7 dias")
    check "R$ 5.000 por pessoa" in docViagem
    check "Limite da pesquisa" notin docViagem
    let refsViagem = filtrarFontesCobertura(fontesViagem,
      "viagem Lisboa orcamento 5000 reais 7 dias")
    check refsViagem.len == 1
    check refsViagem[0].titulo == "Quanto custa uma viagem para Lisboa"
    # Ciclo 56 (uso real): definicao generica de "Escolha" (verbo
    # do pedido) e de "Investimento" (palavra de dinheiro, a mais
    # longa da consulta) entrava como fato do ESCOPO e referencia;
    # fonte do assunto continua entrando e modelo continua
    # especifico (a55), quantidade nao (2000 reais, 30 dias).
    check termosEspecificos(
      "celular Samsung Galaxy A55 256GB 2000 reais").len > 0
    check termosEspecificos("plano estudo fracoes ENEM 30 dias").len == 0
    check termosEspecificos(
      "barbearia bairro investimento 15000 reais 2 cadeiras").len == 0
    let fontesProduto = @[
      Fonte(titulo: "Escolha (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Escolha",
            trecho: "Escolha ou alternativa consiste num processo " &
                    "mental de pensamento envolvendo o julgamento " &
                    "dos meritos de multiplas opinioes"),
      Fonte(titulo: "Samsung Galaxy A55 ficha tecnica",
            url: "https://exemplo.invalid/galaxy-a55",
            trecho: "O Samsung Galaxy A55 tem 256GB de " &
                    "armazenamento e tela de 6,6 polegadas")]
    let docProduto = prePreencherEscopo(moldeViagem, fontesProduto,
      "celular Samsung Galaxy A55 256GB 2000 reais")
    check "Galaxy A55 tem 256GB" in docProduto
    check "processo mental" notin docProduto
    let refsProduto = filtrarFontesCobertura(fontesProduto,
      "celular Samsung Galaxy A55 256GB 2000 reais")
    check refsProduto.len == 1
    check refsProduto[0].titulo == "Samsung Galaxy A55 ficha tecnica"
    let fontesNegocio = @[
      Fonte(titulo: "Investimento (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Investimento",
            trecho: "Em economia, investimento e a aplicacao de " &
                    "capital com a expectativa de um beneficio futuro"),
      Fonte(titulo: "Quanto custa abrir uma barbearia",
            url: "https://exemplo.invalid/barbearia",
            trecho: "Abrir uma barbearia no bairro com 2 cadeiras " &
                    "custa a partir de R$ 15.000 com equipamentos")]
    let docNegocio = prePreencherEscopo(moldeViagem, fontesNegocio,
      "barbearia bairro investimento 15000 reais 2 cadeiras")
    check "barbearia no bairro com 2 cadeiras" in docNegocio
    check "aplicacao de capital" notin docNegocio
    let refsNegocio = filtrarFontesCobertura(fontesNegocio,
      "barbearia bairro investimento 15000 reais 2 cadeiras")
    check refsNegocio.len == 1
    check refsNegocio[0].titulo == "Quanto custa abrir uma barbearia"
    # So a definicao generica: nenhuma fonte do assunto, sem fato
    # inventado no ESCOPO.
    check filtrarFontesCobertura(@[fontesProduto[0]],
      "celular Samsung Galaxy A55 256GB 2000 reais").len == 0
    check filtrarFontesCobertura(@[fontesNegocio[0]],
      "barbearia bairro investimento 15000 reais 2 cadeiras").len == 0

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

  test "ciclo54: numero/generico sozinho nao entra, betta nao cai":
    # Uso real: "monte um plano de aquario 40 litros pra betta"
    # trazia "Plano, Texas" (casou o generico "plano" + o numero
    # 40) e aquario generico sem betta no ESCOPO.
    let pedido = "monte um plano de aquario 40 litros pra betta"
    check consultaDoPedidoCurto(pedido) ==
          "plano aquario 40 litros betta"
    check limparConsulta(pedido) == "plano aquario 40 litros betta"
    check termosObrigatorios("plano aquario 40 litros betta") ==
          @["betta"]
    check termosObrigatorios("alongamento 10 min").len == 0
    # Parcial da Wikipedia nao descarta o betta; tirar o
    # generico "plano" continua permitido.
    let subs = subconsultasWiki(
      @["plano", "aquario", "40", "litros", "betta"])
    check @["plano", "aquario", "40", "litros"] notin subs
    check @["aquario", "40", "litros", "betta"] in subs
    check escolherTituloWiki("plano aquario 40 litros betta", @[
      ("AquaRio", "aquario publico com 40 tanques e litros de agua"),
      ("Betta", "peixe betta de aquario, 40 litros por exemplar")]) ==
          "Betta"
    # Artigo do termo raro com snippet curto tambem entra.
    check escolherTituloWiki("plano aquario 40 litros betta", @[
      ("AquaRio", "aquario publico com 40 tanques e litros de agua"),
      ("Betta", "peixe ornamental de agua doce")]) == "Betta"
    check filtrarFontesCobertura(@[
      Fonte(titulo: "Betta (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Betta",
            trecho: "peixe ornamental de agua doce")],
      "plano aquario 40 litros betta").len == 1
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    let fontes = @[
      Fonte(titulo: "Plano, Texas",
            url: "https://exemplo.invalid/plano-texas",
            trecho: "Plano is a city 40 km from Dallas, Texas."),
      Fonte(titulo: "AquaRio (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/AquaRio",
            trecho: "aquario publico com area de 26 mil metros " &
                    "quadrados e 40 tanques"),
      Fonte(titulo: "Aquario de 40 litros generico",
            url: "https://exemplo.invalid/aquario-40",
            trecho: "aquario de 40 litros para peixes ornamentais"),
      Fonte(titulo: "Betta em aquario de 40 litros",
            url: "https://exemplo.com/betta-40",
            trecho: "Um betta em aquario de 40 litros precisa de " &
                    "filtro suave e tampa.")]
    let refs = filtrarFontesCobertura(fontes,
                                      "plano aquario 40 litros betta")
    check refs.len == 1
    check refs[0].titulo == "Betta em aquario de 40 litros"
    check filtrarFontesIrrelevantes(fontes,
          "plano aquario 40 litros betta").len == 1
    let doc = prePreencherEscopo(molde, fontes,
                                 "plano aquario 40 litros betta")
    check "Plano, Texas" notin doc
    check "AquaRio" notin doc
    check "generico" notin doc
    check "Um betta em aquario de 40 litros" in doc
    # Sem fonte do assunto, ESCOPO fica como estava.
    check prePreencherEscopo(molde, fontes[0 .. 2],
          "plano aquario 40 litros betta") == molde

  test "ciclo54: casos existentes nao quebram com a cobertura nova":
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    # Uno 94, Dom Casmurro, lista de compras, marketing,
    # xadrez nim, cobrinha e pomodoro seguem entrando.
    check "Fiat Uno" in prePreencherEscopo(molde, @[
      Fonte(titulo: "Fiat Uno (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Fiat_Uno",
            trecho: "automovel compacto produzido pela Fiat")],
      "Uno 94")
    check "Dom Casmurro" in prePreencherEscopo(molde, @[
      Fonte(titulo: "Dom Casmurro (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Dom_Casmurro",
            trecho: "livro de Machado de Assis, Dom Casmurro")],
      "resumo detalhado livro dom casmurro")
    check filtrarFontesCobertura(@[
      Fonte(titulo: "Aplicativo de lista de compras",
            url: "https://exemplo.invalid/app",
            trecho: "montar lista de compras do mercado")],
      "aplicativo lista compras").len == 1
    # Marketing: plano+loja (generico+1 termo do assunto) fora,
    # marketing+loja dentro.
    check filtrarFontesCobertura(@[
      Fonte(titulo: "Plano para loja",
            url: "https://exemplo.invalid/plano-loja",
            trecho: "plano de abertura de loja")],
      "plano marketing loja roupas").len == 0
    check filtrarFontesCobertura(@[
      Fonte(titulo: "Marketing para loja",
            url: "https://exemplo.invalid/mkt-loja",
            trecho: "marketing digital para loja de roupas")],
      "plano marketing loja roupas").len == 1
    check filtrarFontesCobertura(@[
      Fonte(titulo: "Xadrez em Nim",
            url: "https://exemplo.invalid/xadrez-nim",
            trecho: "jogo de xadrez escrito em nim")],
      "jogo xadrez nim").len == 1
    check escolherTituloWiki("jogo cobrinha", @[
      ("Serpente (jogo eletrônico)",
       "tambem conhecido como jogo da cobrinha")]) ==
          "Serpente (jogo eletrônico)"
    check "pomodoro" in prePreencherEscopo(molde, @[
      Fonte(titulo: "Tecnica pomodoro (Wikipedia pt)",
            url: "https://pt.wikipedia.org/wiki/Tecnica_pomodoro",
            trecho: "metodo de gerenciamento de tempo")],
      "relogio pomodoro nim")

  test "ciclo54: mesmo dominio nao repete no ESCOPO nem nas referencias":
    check dominioFonte("https://www.exemplo.com/a?x=1") ==
          "exemplo.com"
    check dominioFonte("http://exemplo.com:8080/b") == "exemplo.com"
    check dominioFonte("https://pt.wikipedia.org/wiki/Betta") !=
          dominioFonte("https://en.wikipedia.org/wiki/Betta")
    let fontes = @[
      Fonte(titulo: "Betta aquario guia",
            url: "https://exemplo.com/betta-guia",
            trecho: "betta em aquario de 40 litros, guia curto"),
      Fonte(titulo: "Betta aquario completo",
            url: "https://www.exemplo.com/betta-completo",
            trecho: "betta em aquario de 40 litros precisa de " &
                    "filtro, aquecedor e tampa bem fechada"),
      Fonte(titulo: "Betta outra fonte",
            url: "https://outro.invalid/betta",
            trecho: "betta em aquario de 40 litros com plantas")]
    let refs = filtrarFontesCobertura(fontes,
                                      "plano aquario 40 litros betta")
    check refs.len == 2
    check refs[0].url == "https://www.exemplo.com/betta-completo"
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    let doc = comFontesReferencia(molde,
                                  "plano aquario 40 litros betta",
                                  fontes)
    check doc.count("exemplo.com") == 2  # 1 fato + 1 referencia
    check doc.count("betta-guia") == 0
    check doc.count("outro.invalid") == 2

  test "ciclo54: rigor leve curto, 1 fato, nota sem inflar":
    let moldeLeve = templateRefinado(
      "monte um alongamento de 10 min", "leve")
    var fontes: seq[Fonte] = @[]
    for i in 1 .. 5:
      fontes.add(Fonte(
        titulo: "Alongamento fonte " & $i,
        url: "https://fonte" & $i & ".invalid/alongamento",
        trecho: "Alongamento de 10 min com " &
          repeat("respiracao calma e postura correta ", 12) &
          "fonte " & $i))
    let comFato = comFontesReferencia(moldeLeve,
                                      "alongamento 10 min", fontes,
                                      leve = true)
    check comFato.splitLines().len <= 20
    check "ESCOPO" notin comFato
    check "REFERENCIAS PESQUISADAS" notin comFato
    check comFato.count("# Referencia a confirmar") == 1
    check escolherFonteLeve(fontes, "alongamento 10 min").len == 1
    # Fato citado nao infla nota nem placeholder do molde leve.
    check evaluateText(comFato).nota == evaluateText(moldeLeve).nota
    check evaluateText(comFato).placeholdersNaoPreenchidos ==
          evaluateText(moldeLeve).placeholdersNaoPreenchidos
    # Leve preenchido com o fato citado continua aprovado >= 80.
    let preenchido = """RIGOR: leve

[VISAO] Alongamento guiado de 10 min para comecar o dia

ALVO (P1)
- Sessao completa em <= 10 min e 6 exercicios executados

VERIFICACAO
- Caixa-preta: cronometro marca <= 10 min e checklist com 6 de 6 exercicios, exit code 0

PRONTO QUANDO
- A verificacao passar, com 0 defeitos graves e nada acima de menor

CORTE / NAO-OBJETIVOS
- Sem treino de forca nem equipamento neste pedido
"""
    let preenchidoComFato = comFontesReferencia(
      preenchido, "alongamento 10 min", fontes, leve = true)
    check preenchidoComFato.splitLines().len <= 20
    check evaluateText(preenchidoComFato).nota >= 80
    check evaluateText(preenchidoComFato).graves.len == 0
    check evaluateText(preenchidoComFato).nota ==
          evaluateText(preenchido).nota

  test "ciclo57: unidade/possessivo nao provam assunto (pet)":
    # Uso real: "dieta meu cachorro 5 anos 12 kg" trouxe dieta
    # humana (dieta + kg) como fato do leve. Sem cachorro na
    # fonte, ela fica fora do leve e das referencias; fonte de
    # dieta de cachorro continua entrando.
    let humana = Fonte(
      titulo: "Dieta para perder ate 5 kg em 2 semanas",
      url: "https://exemplo.invalid/dieta-humana",
      trecho: "perder entre 1 kg e 2 kg de forma saudavel, " &
              "metabolismo da pessoa e tipo de dieta")
    let canina = Fonte(
      titulo: "Dieta para cachorro adulto",
      url: "https://exemplo.invalid/dieta-cachorro",
      trecho: "dieta de cachorro de 12 kg ajusta a racao " &
              "pela idade e pelo peso")
    let consulta = "dieta meu cachorro 5 anos 12 kg"
    check escolherFonteLeve(@[humana], consulta).len == 0
    check filtrarFontesCobertura(@[humana], consulta).len == 0
    check escolherFonteLeve(@[humana, canina], consulta)[0].url ==
          canina.url
    # Violao com orcamento (uso real ok) nao quebra: reais ja era
    # generico e violao+iniciante cobrem o assunto.
    check filtrarFontesCobertura(@[Fonte(
      titulo: "Melhor violao ate 800 reais para iniciante",
      url: "https://exemplo.invalid/violao",
      trecho: "violao para iniciante ate 800 reais")],
      "violao iniciante 800 reais").len == 1

  test "ciclo59: comodo/imovel nao prova assunto (mudanca)":
    # Uso real: "mudanca apartamento 3 quartos sala cozinha
    # banheiro 2 dias" trouxe planta de apartamento e anuncio
    # de aluguel nas referencias, provados so por apartamento+
    # quartos. Comodo e tipo de imovel sao contexto/tamanho,
    # nao o servico: sem "mudanca" na fonte, ela fica fora;
    # fonte de mudanca continua entrando.
    let consulta = "mudanca apartamento 3 quartos sala cozinha " &
                   "banheiro 2 dias"
    let planta = Fonte(
      titulo: "16 plantas de apartamentos de 3 quartos",
      url: "https://planta.exemplo.invalid/x",
      trecho: "projetos de plantas de apartamentos de 3 " &
              "quartos com sala e cozinha")
    let aluguel = Fonte(
      titulo: "Apartamentos com 3 quartos para alugar",
      url: "https://aluguel.exemplo.invalid/x",
      trecho: "anuncios de apartamentos com 3 quartos, sala, " &
              "cozinha e banheiro para alugar")
    let servico = Fonte(
      titulo: "Mudanca de apartamento 3 quartos em Sao Paulo",
      url: "https://mudanca.exemplo.invalid/x",
      trecho: "mudanca de apartamento 3 quartos com " &
              "ajudantes, embalagem e seguro")
    let planejador = Fonte(
      titulo: "Planejador de Mudanca Gratis: Caixas e Checklist",
      url: "https://planejador.exemplo.invalid/x",
      trecho: "apartamento de 2 quartos: sala, cozinha, dois " &
              "dormitorios e area de servico")
    let refs = filtrarFontesCobertura(
      @[servico, planta, planejador, aluguel], consulta)
    check refs.len == 2
    check refs[0].url == servico.url
    check refs[1].url == planejador.url
    # Sem termo de servico no pedido, o imovel volta a ser o
    # assunto (fallback por letras): aluguel continua achavel.
    check filtrarFontesCobertura(@[aluguel],
      "apartamento 3 quartos").len == 1
    # Corrida/pesca do uso real nao quebram: treino+corrida e
    # vara+isca+tucunare cobrem o assunto sem comodo nenhum.
    check filtrarFontesCobertura(@[Fonte(
      titulo: "Treino 10km em 50 minutos - 8 Semanas",
      url: "https://exemplo.invalid/caminhada",
      trecho: "plano de treinamento de 8 semanas para " &
              "corrida de 10km em menos de 50 minutos")],
      "treino corrida 10 km 50 minutos 8 semanas").len == 1
    check escolherFonteLeve(@[Fonte(
      titulo: "Kit vara e isca artificial para tucunare",
      url: "https://exemplo.invalid/pesca",
      trecho: "vara de pesca com isca artificial para " &
              "pescar tucunare")],
      "vara pesca isca artificial pescar tucunare 500 reais"
      ).len == 1

  test "ciclo60: contexto depois da quantidade nao e obrigatorio":
    # Uso real: "aquecimento solar 200 litros casa 4 pessoas
    # 8000 reais" (leve) voltou sem fonte em 3 de 4 rodadas,
    # embora a pesquisa da mesma consulta traga o kit certo:
    # casa/pessoas/reais depois de "200 litros" viravam termo
    # obrigatorio (igual o betta do ciclo 54) e a fonte do
    # assunto, sem essas palavras, caia fora. Casa e contexto
    # de imovel (ciclo 59), pessoa e quantidade e reais e
    # dinheiro: nenhum prova assunto nem pode ser obrigatorio
    # ("reais" ainda virava token "reai", que nunca casava com
    # o generico "reais" da lista).
    let consulta = "aquecimento solar 200 litros casa 4 " &
                   "pessoas 8000 reais"
    check termosObrigatorios(consulta).len == 0
    let kit = Fonte(
      titulo: "Kit Aquecedor Solar Com Boiler 200 Litros Com " &
              "2 Placas 1x1m Em Cobre",
      url: "https://exemplo.invalid/kit-solar",
      trecho: "Kit aquecedor solar com boiler 200 litros " &
              "baixa pressao: o aquecimento solar baseia-se " &
              "no uso da energia solar para o aquecimento " &
              "da agua para o banho")
    check escolherFonteLeve(@[kit], consulta).len == 1
    check filtrarFontesCobertura(@[kit], consulta).len == 1
    # Anuncio so com o contexto (casa/pessoas/reais), sem
    # aquecimento solar, continua fora do leve.
    check escolherFonteLeve(@[Fonte(
      titulo: "Casa para 4 pessoas por 8000 reais",
      url: "https://exemplo.invalid/casa",
      trecho: "casa ampla para 4 pessoas, 8000 reais de " &
              "entrada")], consulta).len == 0
    # O betta continua obrigatorio: termo raro depois da
    # quantidade segue sendo o assunto especifico (ciclo 54).
    check termosObrigatorios("plano aquario 40 litros betta") ==
          @["betta"]
    # Fotografia/curso do uso real nao quebram: cobertura de
    # casamento e curso p/ iniciantes continuam entrando.
    check filtrarFontesCobertura(@[Fonte(
      titulo: "Quantas horas de cobertura fotografica " &
              "contratar para o casamento?",
      url: "https://exemplo.invalid/foto",
      trecho: "8 ou 10 horas de cobertura fotografica: " &
              "quantas horas de fotografia contratar para " &
              "casamento com 2 fotografos")],
      "casamento 8 horas cobertura 2 fotografos").len == 1
    check filtrarFontesCobertura(@[Fonte(
      titulo: "Curso de Programacao Gratuito para Iniciantes",
      url: "https://exemplo.invalid/curso",
      trecho: "curso de programacao para iniciantes com " &
              "carga horaria de 120 horas em 12 semanas")],
      "curso programacao carga horaria 120 horas 12 " &
      "semanas iniciantes").len == 1

  test "ciclo61: caloria/produto e quantidade, pagamento generico":
    # Uso real: marmita "1800 calorias" e loja "50 produtos"
    # ganharam aviso de limite falso ("nenhuma fonte traz
    # frase com o termo especifico '1800'/'50'") e busca
    # complementar, embora caloria/produto sejam quantidade
    # (quanto), igual pessoa/reais/litro do ciclo 55 -- nao
    # modelo/ano/medida. E a definicao generica "Pagamento
    # (Wikipedia pt)" entrou nas referencias da loja provada
    # so por "pagamento", palavra de dinheiro igual
    # orcamento/investimento (ciclos 55/56).
    let marmita = "marmitas semanais 1800 calorias dia 5 " &
                  "dias frango arroz"
    let loja = "loja virtual 50 produtos pagamento pix roupas"
    check termosEspecificos(marmita).len == 0
    check termosEspecificos(loja).len == 0
    check consultaComplementar(marmita) == ""
    check consultaComplementar(loja) == ""
    check not precisaBuscaComplementar(@[], marmita)
    check not precisaBuscaComplementar(@[], loja)
    # Modelo/capacidade continuam especificos: ar do uso real
    # (12000 BTU), Uno 94 e bicicleta aro 29 nao mudam.
    check termosEspecificos(
      "ar-condicionado 12000 BTU quarto 15 metros " &
      "quadrados 3500 reais") == @["12000"]
    check termosEspecificos("Uno 94") == @["1994", "94"]
    check termosEspecificos("bicicleta aro 29").len == 5
    # Fato bom entra sem aviso de limite falso nas duas.
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    let fonteMarmita = Fonte(
      titulo: "Marmita fitness de frango para 5 dias",
      url: "https://exemplo.invalid/marmita",
      trecho: "marmita de frango com arroz para 5 dias, " &
              "porcoes e congelamento da semana")
    let docMarmita = prePreencherEscopo(molde, @[fonteMarmita],
                                        marmita)
    check "marmita de frango com arroz" in docMarmita
    check "Limite da pesquisa" notin docMarmita
    let fonteLoja = Fonte(
      titulo: "Loja virtual de roupas com Pix",
      url: "https://exemplo.invalid/loja",
      trecho: "loja virtual de roupas com pagamento por " &
              "pix, grade de tamanhos e entrega")
    let docLoja = prePreencherEscopo(molde, @[fonteLoja], loja)
    check "loja virtual de roupas" in docLoja
    check "Limite da pesquisa" notin docLoja
    # Definicao generica de pagamento fica fora das
    # referencias; a fonte da loja com pix continua dentro.
    let wikiPagamento = Fonte(
      titulo: "Pagamento (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Pagamento",
      trecho: "Um pagamento e a oferta de algo de valor, " &
              "como dinheiro ou seu equivalente, por uma " &
              "parte a outra em troca de bens ou servicos")
    check filtrarFontesCobertura(@[wikiPagamento], loja).len == 0
    check filtrarFontesCobertura(@[fonteLoja], loja).len == 1
    check filtrarFontesCobertura(@[fonteMarmita],
                                 marmita).len == 1

  test "ciclo62: brasileiro e adjetivo generico, nao assunto":
    # Uso real: podcast "12 episodios sobre futebol
    # brasileiro" (autonomo) trouxe como fato do ESCOPO a
    # definicao "Brasileiros (Wikipedia pt)" (Constituicao,
    # direitos de portugueses no Brasil), provada so por
    # "brasileiro" -- a palavra mais longa virava o termo
    # principal e o titulo da Wikipedia casava. Adjetivo de
    # nacionalidade e contexto, igual casa/pagamento
    # (ciclos 60/61); quem prova o podcast e
    # podcast/episodio/futebol.
    let podcast = "podcast semanal 12 episodios futebol " &
                  "brasileiro comecar 2 meses"
    check termoPrincipal(@["podcast", "episodio", "futebol",
                           "brasileiro"]) != "brasileiro"
    # Com brasileiro fora, "episodio" (formato/contagem,
    # igual serie) virava o principal e o fato do ESCOPO
    # virou "Lista de filmes e episodios da Turma da
    # Monica (Wikipedia pt)" no uso real repetido.
    check termoPrincipal(@["podcast", "episodio", "futebol",
                           "brasileiro"]) != "episodio"
    let wikiMonica = Fonte(
      titulo: "Lista de filmes e episodios da Turma da " &
              "Monica (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Lista_de_" &
           "filmes_e_episodios_da_Turma_da_Monica",
      trecho: "12 dos 13 episodios restantes da temporada " &
              "foram lancados com exibicao semanal na " &
              "televisao")
    check filtrarFontesCobertura(@[wikiMonica],
                                 podcast).len == 0
    let wikiBrasileiros = Fonte(
      titulo: "Brasileiros (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Brasileiros",
      trecho: "O artigo 12 da Constituicao concede aos " &
              "cidadaos de Portugal com residencia no " &
              "Brasil os direitos inerentes aos brasileiros")
    check filtrarFontesCobertura(@[wikiBrasileiros],
                                 podcast).len == 0
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    let fontePodcast = Fonte(
      titulo: "Podcast semanal de futebol brasileiro",
      url: "https://exemplo.invalid/podcast",
      trecho: "podcast semanal sobre futebol brasileiro " &
              "com episodios de debate dos jogos")
    let doc = prePreencherEscopo(
      molde, @[wikiBrasileiros, wikiMonica, fontePodcast],
      podcast)
    check "Constituicao" notin doc
    check "Turma da Monica" notin doc
    check "podcast semanal sobre futebol" in doc
    check filtrarFontesCobertura(@[fontePodcast],
                                 podcast).len == 1
    # Festa (leve) e bicicleta do mesmo uso real nao mudam:
    # fonte do assunto continua dentro.
    let festa = "festa infantil 30 convidados bolo " &
                "chocolate salgadinhos"
    let fonteFesta = Fonte(
      titulo: "Calculadora de festa infantil por pessoa",
      url: "https://exemplo.invalid/festa",
      trecho: "para 30 convidados calcule salgadinhos, " &
              "docinhos e bolo de chocolate da festa")
    check filtrarFontesCobertura(@[fonteFesta],
                                 festa).len == 1
    let bicicleta = "bicicleta eletrica autonomia 60 km " &
                    "trabalho gastando 6000 reais"
    let fonteBici = Fonte(
      titulo: "E-bike para trabalho: autonomia e custo",
      url: "https://exemplo.invalid/ebike",
      trecho: "bicicleta eletrica para ir ao trabalho: " &
              "autonomia, peso, conforto e custo por km")
    check filtrarFontesCobertura(@[fonteBici],
                                 bicicleta).len == 1

  test "ciclo63: energia e aula genericos, nao assunto":
    # Uso real: "energia solar em casa para 4 pessoas,
    # conta de luz de 600 reais por mes" (leve) trouxe
    # como fato a definicao de fisica "Energia
    # (Wikipedia es)" -- "energia" e a palavra mais
    # longa, virava o termo principal e o titulo casava.
    # Quem prova o assunto e solar/conta/luz.
    let solar = "energia solar casa 4 pessoas conta " &
                "luz 600 reais mes"
    check termoPrincipal(@["energia", "solar", "conta",
                           "luz"]) != "energia"
    let wikiEnergia = Fonte(
      titulo: "Energia - Wikipedia, la enciclopedia libre",
      url: "https://es.wikipedia.org/wiki/Energia",
      trecho: "La energia es una propiedad o atributo " &
              "de los cuerpos o sistemas materiales")
    check filtrarFontesCobertura(@[wikiEnergia],
                                 solar).len == 0
    let fonteSolar = Fonte(
      titulo: "Energia solar residencial: como funciona",
      url: "https://exemplo.invalid/solar",
      trecho: "painel de energia solar para casa reduz " &
              "a conta de luz conforme o consumo")
    check filtrarFontesCobertura(@[fonteSolar],
                                 solar).len == 1
    let molde = "ESCOPO / CENA\n- <itens concretos>\n\n" &
                "INTERFACES / CONTROLES\n"
    let docSolar = prePreencherEscopo(
      molde, @[wikiEnergia, fonteSolar], solar)
    check "propiedad" notin docSolar
    check "painel de energia solar" in docSolar
    # Uso real: "aula piano online" trouxe teclado da
    # marca AULA provado so por "aula" -- formato, igual
    # episodio (ciclo 62); quem prova e piano/online.
    let piano = "aula piano online meu filho 8 anos 2 " &
                "vezes semana"
    check termoPrincipal(@["aula", "piano", "online",
                           "filho"]) != "aula"
    let teclado = Fonte(
      titulo: "AULA Gaming Keyboard & Mouse",
      url: "https://exemplo.invalid/teclado",
      trecho: "gaming keyboard and mouse designed for " &
              "precision, comfort and performance")
    check filtrarFontesCobertura(@[teclado],
                                 piano).len == 0
    let fontePiano = Fonte(
      titulo: "Aulas de piano online para criancas",
      url: "https://exemplo.invalid/piano",
      trecho: "aulas de piano online ao vivo para " &
              "criancas, com professor e material")
    check filtrarFontesCobertura(@[fontePiano],
                                 piano).len == 1
    # Barbearia (autonomo) do mesmo uso real nao muda:
    # fonte do assunto continua dentro.
    let barbearia = "barbearia bairro 3 cadeiras " &
                    "atender 30 clientes dia"
    let fonteBarb = Fonte(
      titulo: "Quantas cadeiras ter na barbearia",
      url: "https://exemplo.invalid/barbearia",
      trecho: "quantas cadeiras a barbearia precisa " &
              "pela demanda de clientes por dia")
    check filtrarFontesCobertura(@[fonteBarb],
                                 barbearia).len == 1

  test "ciclo64: food generico, nao prova food truck":
    # Uso real: "food truck de hamburguer com cardapio de
    # 8 itens para vender 100 lanches por dia" (autonomo)
    # voltou sem fonte -- no en-US o Bing devolveu so a
    # definicao "Food (Wikipedia en)" e restaurante de
    # Phoenix, provados so por "food", e fonte fraca na
    # lista bloqueia a retentativa no mercado pt-BR
    # (buscarFontesBase so retenta se o filtro esvaziar).
    let foodTruck = "food truck hamburguer cardapio 8 " &
                    "itens 100 lanches dia"
    let wikiFood = Fonte(
      titulo: "Food - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Food",
      trecho: "Food is any substance that is consumed " &
              "by an organism for nutritional support")
    let restaurante = Fonte(
      titulo: "THE BEST 10 RESTAURANTS IN PHOENIX, AZ",
      url: "https://exemplo.invalid/phoenix",
      trecho: "presentation of the food, sauce on the " &
              "side, great restaurants in Phoenix")
    # Sem prova de assunto, o filtro esvazia e a busca
    # retenta no outro mercado, onde o cardapio aparece.
    check filtrarFontesIrrelevantes(
      @[wikiFood, restaurante], foodTruck).len == 0
    check filtrarFontesCobertura(@[wikiFood],
                                 foodTruck).len == 0
    let cardapio = Fonte(
      titulo: "Cardapio de hamburguer artesanal - " &
              "food truck",
      url: "https://exemplo.invalid/cardapio",
      trecho: "cardapio de hamburguer para food truck " &
              "com lanches e precos dos itens")
    check filtrarFontesCobertura(@[cardapio],
                                 foodTruck).len == 1
    # Piscina (leve) e ingles (padrao) do mesmo uso real
    # nao mudam: fonte do assunto continua dentro.
    let piscina = "piscina 6 3 metros 1,4 metro " &
                  "profundidade quantos litros agua"
    let fontePiscina = Fonte(
      titulo: "Calculadora de piscina - quantos " &
              "litros tem a minha piscina?",
      url: "https://exemplo.invalid/piscina",
      trecho: "quantos litros sua piscina tem conforme " &
              "a profundidade e o volume de agua")
    check filtrarFontesCobertura(@[fontePiscina],
                                 piscina).len == 1
    let ingles = "aprender ingles entrevista emprego " &
                 "60 dias 1 hora dia"
    let fonteIngles = Fonte(
      titulo: "Entrevista de emprego em ingles: " &
              "preparo em 7 dias",
      url: "https://exemplo.invalid/ingles",
      trecho: "entrevista de emprego em ingles com " &
              "perguntas comuns e treino diario")
    check filtrarFontesCobertura(@[fonteIngles],
                                 ingles).len == 1

  test "ciclo65: loja generica, nao prova loja virtual":
    # Uso real: "montar loja virtual de camiseta
    # personalizada" (leve) voltou sem fonte e a pesquisa
    # direta trouxe "Loja, Ecuador - Wikipedia" e turismo
    # em Loja, provados so por "loja" -- cidade/formato
    # de comercio nao prova camiseta personalizada, e
    # fonte fraca bloqueia a retentativa (igual food).
    let consulta = "loja virtual camiseta personalizada"
    let cidade = Fonte(
      titulo: "Loja, Ecuador - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Loja,_Ecuador",
      trecho: "Loja is in the bottom of the broad " &
              "glacial Cuxibamba valley")
    let turismo = Fonte(
      titulo: "THE 15 BEST Things to Do in Loja (2026)",
      url: "https://exemplo.invalid/loja-turismo",
      trecho: "best attractions in Loja, Loja Province")
    check filtrarFontesIrrelevantes(
      @[cidade, turismo], consulta).len == 0
    check filtrarFontesCobertura(@[cidade],
                                 consulta).len == 0
    let camiseta = Fonte(
      titulo: "Camiseta personalizada para loja virtual",
      url: "https://exemplo.invalid/camiseta",
      trecho: "venda camiseta personalizada na sua " &
              "loja virtual com estampa sob demanda")
    check filtrarFontesCobertura(@[camiseta],
                                 consulta).len == 1
    # Sem outro termo de assunto, "loja" sozinha segue
    # assunto da busca (fallback por letras).
    check filtrarFontesIrrelevantes(@[cidade],
                                    "loja").len == 1

  test "ciclo66: home generico, nao prova home office":
    # Uso real: "montar home office ergonomico com
    # orcamento fechado" (autonomo) voltou sem fonte e
    # a pesquisa trouxe "Home | LinkedIn" e "The Home
    # Depot" provados so por "home" (casa em ingles).
    let consulta = "home office ergonomico orcamento " &
                   "fechado"
    let linkedin = Fonte(
      titulo: "Home | LinkedIn",
      url: "https://exemplo.invalid/home-linkedin",
      trecho: "HOME is reinventing how people rent " &
              "in Melbourne and Sydney")
    let depot = Fonte(
      titulo: "The Home Depot - LinkedIn",
      url: "https://exemplo.invalid/home-depot",
      trecho: "The Home Depot company page")
    check filtrarFontesIrrelevantes(
      @[linkedin, depot], consulta).len == 0
    check filtrarFontesCobertura(@[linkedin],
                                 consulta).len == 0
    let ergonomico = Fonte(
      titulo: "Home office ergonomico: guia completo",
      url: "https://exemplo.invalid/home-office",
      trecho: "monte um home office ergonomico com " &
              "cadeira e mesa dentro do orcamento")
    check filtrarFontesCobertura(@[ergonomico],
                                 consulta).len == 1
    check filtrarFontesIrrelevantes(@[linkedin],
                                    "home").len == 1

  test "ciclo67: site/pagina genericos, formato web":
    # Uso real: "site barbearia agendamento" e "pagina
    # vendas ebook receitas" sem fonte; pesquisa trouxe
    # Google Sites e dicionario SITE/Pagina so pelo
    # formato.
    let googleSites = Fonte(
      titulo: "Google Sites: Website Creator",
      url: "https://exemplo.invalid/google-sites",
      trecho: "customize site properties such as " &
              "images, fonts and buttons")
    check filtrarFontesIrrelevantes(
      @[googleSites],
      "site barbearia agendamento").len == 0
    let dicionario = Fonte(
      titulo: "Pagina | Spanish to English Translation",
      url: "https://exemplo.invalid/pagina",
      trecho: "search millions of Spanish-English " &
              "example sentences")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "pagina vendas ebook receitas").len == 0
    let barbearia = Fonte(
      titulo: "Site para barbearia com agendamento",
      url: "https://exemplo.invalid/barbearia-site",
      trecho: "site de barbearia com agendamento " &
              "online de horario e servicos")
    check filtrarFontesCobertura(
      @[barbearia],
      "site barbearia agendamento").len == 1
    let ebook = Fonte(
      titulo: "Pagina de vendas de ebook de receitas",
      url: "https://exemplo.invalid/ebook-receitas",
      trecho: "pagina de vendas do ebook de receitas " &
              "com depoimentos e preco")
    check filtrarFontesCobertura(
      @[ebook], "pagina vendas ebook receitas").len == 1
    check filtrarFontesIrrelevantes(@[googleSites],
                                    "site").len == 1

  test "ciclo68: unboxing/tutorial/como genericos":
    # Uso real: definicao de Unboxing como fato do
    # tenis, TutorialsPoint p/ maquiagem e cidade de
    # Como p/ horta, provados so pelo formato.
    let wikiUnboxing = Fonte(
      titulo: "Unboxing - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Unboxing",
      trecho: "Unboxing is the process of unpacking " &
              "consumer products on video")
    check filtrarFontesIrrelevantes(
      @[wikiUnboxing], "unboxing tenis corrida").len == 0
    check filtrarFontesCobertura(
      @[wikiUnboxing], "unboxing tenis corrida").len == 0
    let tutorialsPoint = Fonte(
      titulo: "Coding Practice Problems & Tutorials",
      url: "https://exemplo.invalid/tutorialspoint",
      trecho: "practice coding problems and tutorials")
    check filtrarFontesIrrelevantes(
      @[tutorialsPoint],
      "tutorial maquiagem festa junina").len == 0
    let cidadeComo = Fonte(
      titulo: "Como - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Como",
      trecho: "capital of the Province of Como, " &
              "near Lake Como")
    check filtrarFontesIrrelevantes(
      @[cidadeComo],
      "como fazer horta apartamento pequeno").len == 0
    let tenis = Fonte(
      titulo: "Unboxing tenis de corrida novo",
      url: "https://exemplo.invalid/unboxing-tenis",
      trecho: "unboxing do tenis de corrida com " &
              "primeiras impressoes do amortecimento")
    check filtrarFontesCobertura(
      @[tenis], "unboxing tenis corrida").len == 1
    let horta = Fonte(
      titulo: "Como fazer horta em apartamento",
      url: "https://exemplo.invalid/horta",
      trecho: "como fazer horta em apartamento " &
              "pequeno com vasos e luz natural")
    check filtrarFontesCobertura(
      @[horta],
      "como fazer horta apartamento pequeno").len == 1

  test "ciclo69: agenda/estoque/peca genericos":
    # Uso real: dicionario AGENDA p/ clinica e outlet
    # de roupa Estoque p/ oficina mecanica.
    let dicionario = Fonte(
      titulo: "AGENDA Definition & Meaning",
      url: "https://exemplo.invalid/agenda",
      trecho: "the meaning of agenda is a list of " &
              "things to be considered")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "agenda consultas clinica odontologica").len == 0
    let outlet = Fonte(
      titulo: "Estoque | Outlet Oficial",
      url: "https://exemplo.invalid/estoque-outlet",
      trecho: "na loja online da Estoque voce " &
              "encontra pecas novas de colecoes passadas")
    check filtrarFontesIrrelevantes(
      @[outlet],
      "estoque pecas oficina mecanica").len == 0
    check filtrarFontesCobertura(
      @[outlet],
      "estoque pecas oficina mecanica").len == 0
    let clinica = Fonte(
      titulo: "Agenda de consultas para clinica " &
              "odontologica",
      url: "https://exemplo.invalid/clinica",
      trecho: "agenda de consultas da clinica " &
              "odontologica com lembrete ao paciente")
    check filtrarFontesCobertura(
      @[clinica],
      "agenda consultas clinica odontologica").len == 1
    let oficina = Fonte(
      titulo: "Estoque de pecas para oficina mecanica",
      url: "https://exemplo.invalid/oficina",
      trecho: "controle o estoque de pecas da " &
              "oficina mecanica por giro e custo")
    check filtrarFontesCobertura(
      @[oficina],
      "estoque pecas oficina mecanica").len == 1

  test "ciclo70: escola/fabrica/clinica/delivery":
    # Uso real: Escola de Governo p/ futebol, Fabrica
    # de piso p/ moveis, CLINICA humana p/ veterinaria
    # e DoorDash Reston p/ pizza artesanal.
    let governo = Fonte(
      titulo: "ESCOLAGOV - Fundacao Escola de Governo",
      url: "https://exemplo.invalid/escolagov",
      trecho: "escola de governo para servidores")
    check filtrarFontesIrrelevantes(
      @[governo], "escola futebol criancas").len == 0
    let piso = Fonte(
      titulo: "Homepage - Fabrica",
      url: "https://exemplo.invalid/fabrica-piso",
      trecho: "Fabrica is a manufacturer of flooring")
    check filtrarFontesIrrelevantes(
      @[piso],
      "fabrica moveis planejados sob medida").len == 0
    let humana = Fonte(
      titulo: "CLINICA family health",
      url: "https://exemplo.invalid/clinica-humana",
      trecho: "clinica de saude para familias")
    check filtrarFontesIrrelevantes(
      @[humana],
      "clinica veterinaria banho tosa").len == 0
    let futebol = Fonte(
      titulo: "Escola de futebol para criancas",
      url: "https://exemplo.invalid/escola-futebol",
      trecho: "escola de futebol para criancas de " &
              "5 a 12 anos com treino semanal")
    check filtrarFontesCobertura(
      @[futebol], "escola futebol criancas").len == 1
    let moveis = Fonte(
      titulo: "Fabrica de moveis planejados",
      url: "https://exemplo.invalid/moveis",
      trecho: "fabrica de moveis planejados sob " &
              "medida para cozinha e quarto")
    check filtrarFontesCobertura(
      @[moveis],
      "fabrica moveis planejados sob medida").len == 1
    let vet = Fonte(
      titulo: "Clinica veterinaria com banho e tosa",
      url: "https://exemplo.invalid/vet",
      trecho: "clinica veterinaria com banho e tosa " &
              "para caes e gatos")
    check filtrarFontesCobertura(
      @[vet],
      "clinica veterinaria banho tosa").len == 1

  test "ciclo71: hotel/academia/farmacia/pet/shop":
    # Uso real: Hotels.com, Academia.edu, definicao
    # de farmacia e Petco provados so pelo tipo.
    let hotels = Fonte(
      titulo: "Hotels.com - Hotel Reservations",
      url: "https://exemplo.invalid/hotels",
      trecho: "compare hotel deals and book hotels")
    check filtrarFontesIrrelevantes(
      @[hotels],
      "hotel fazenda familia piscina").len == 0
    let academiaEdu = Fonte(
      titulo: "Academia.edu - Research Papers",
      url: "https://exemplo.invalid/academia-edu",
      trecho: "academia platform to share research")
    check filtrarFontesIrrelevantes(
      @[academiaEdu],
      "academia crossfit iniciantes").len == 0
    let definicao = Fonte(
      titulo: "Farmacia - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Farmacia",
      trecho: "la historia de la farmacia como ciencia")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "farmacia manipulacao veterinaria").len == 0
    let petco = Fonte(
      titulo: "Pet Supply Store - Petco",
      url: "https://exemplo.invalid/petco",
      trecho: "pet store with grooming and training")
    check filtrarFontesIrrelevantes(
      @[petco], "pet shop delivery racao").len == 0
    let fazenda = Fonte(
      titulo: "Hotel fazenda com piscina para familia",
      url: "https://exemplo.invalid/hotel-fazenda",
      trecho: "hotel fazenda para familia com " &
              "piscina e passeio a cavalo")
    check filtrarFontesCobertura(
      @[fazenda],
      "hotel fazenda familia piscina").len == 1
    let crossfit = Fonte(
      titulo: "Academia de crossfit para iniciantes",
      url: "https://exemplo.invalid/crossfit",
      trecho: "academia de crossfit para iniciantes " &
              "com treino adaptado")
    check filtrarFontesCobertura(
      @[crossfit],
      "academia crossfit iniciantes").len == 1
    let racao = Fonte(
      titulo: "Pet shop com delivery de racao",
      url: "https://exemplo.invalid/pet-racao",
      trecho: "pet shop com delivery de racao para " &
              "caes e gatos no mesmo dia")
    check filtrarFontesCobertura(
      @[racao], "pet shop delivery racao").len == 1

  test "ciclo72: chatbot/monitoramento/editor/video":
    # Uso real: Chatbot App holandes, definicao de
    # monitoramento e Clipchamp web provados so pelo
    # formato/ferramenta.
    let app = Fonte(
      titulo: "Chatbot App - AI Chatbot",
      url: "https://exemplo.invalid/chatbot-app",
      trecho: "chatbot app met AI-tools en modellen")
    check filtrarFontesIrrelevantes(
      @[app], "chatbot atendimento clinica").len == 0
    let definicao = Fonte(
      titulo: "Monitoramento - conceito e definicao",
      url: "https://exemplo.invalid/monitoramento",
      trecho: "monitoramento e observacao continua, " &
              "aplicado em seguranca e saude")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "monitoramento cameras seguranca").len == 0
    let clipchamp = Fonte(
      titulo: "Free online video editor - Clipchamp",
      url: "https://exemplo.invalid/clipchamp",
      trecho: "create videos with an easy video " &
              "editor and templates")
    check filtrarFontesIrrelevantes(
      @[clipchamp],
      "editor video celular android").len == 0
    let atendimento = Fonte(
      titulo: "Chatbot de atendimento para clinica",
      url: "https://exemplo.invalid/chatbot-clinica",
      trecho: "chatbot de atendimento da clinica " &
              "para agendar consultas")
    check filtrarFontesCobertura(
      @[atendimento],
      "chatbot atendimento clinica").len == 1
    let cameras = Fonte(
      titulo: "Monitoramento de cameras de seguranca",
      url: "https://exemplo.invalid/cameras",
      trecho: "monitoramento de cameras de " &
              "seguranca 24 horas com gravacao")
    check filtrarFontesCobertura(
      @[cameras],
      "monitoramento cameras seguranca").len == 1
    let celular = Fonte(
      titulo: "Editor de video para celular Android",
      url: "https://exemplo.invalid/editor-android",
      trecho: "editor de video no celular android " &
              "com cortes e legendas")
    check filtrarFontesCobertura(
      @[celular],
      "editor video celular android").len == 1

  test "ciclo73: filme generico, formato de midia":
    # Uso real: playlist de filmes dublados provada
    # so por filme p/ "filme aventura familia".
    let playlist = Fonte(
      titulo: "Filmes Completos Dublados em Portugues",
      url: "https://exemplo.invalid/playlist-filmes",
      trecho: "playlist de filmes dublados, cinema " &
              "classico e cult")
    check filtrarFontesIrrelevantes(
      @[playlist], "filme aventura familia").len == 0
    let aventura = Fonte(
      titulo: "12 filmes de aventura para a familia",
      url: "https://exemplo.invalid/aventura-familia",
      trecho: "filmes de aventura ideais para " &
              "assistir com a familia")
    check filtrarFontesCobertura(
      @[aventura], "filme aventura familia").len == 1
    check filtrarFontesIrrelevantes(@[playlist],
                                    "filme").len == 1

  test "ciclo74: consulta sai sem acento p/ a rede":
    # Uso real: "natacao em aguas abertas" com acento
    # voltava sem fonte nos dois mercados; sem acento
    # acha a Wikipedia pt. Caixa preservada.
    check limparConsulta("natação em águas abertas") ==
      "natacao aguas abertas"
    check limparConsulta("Faça um Uno 94") == "Uno 94"
    check limparConsulta("coração de mãe") ==
      "coracao mae"

  test "ciclo75: fonte fraca retenta outro mercado":
    # Uso real: "natacao aguas abertas" en-US sem
    # fonte, pt-BR com Wikipedia pt; fonte fraca de
    # 1 termo bloqueava a retentativa.
    let consulta = "natacao aguas abertas"
    check precisaRetentarOutroMercado(@[], consulta)
    let fraca = Fonte(
      titulo: "Open water swimming",
      url: "https://exemplo.invalid/open-water",
      trecho: "aguas para nadadores")
    check precisaRetentarOutroMercado(@[fraca], consulta)
    let certa = Fonte(
      titulo: "Natacao de aguas abertas - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Natacao",
      trecho: "a natacao de aguas abertas em Portugal")
    check not precisaRetentarOutroMercado(@[certa],
                                          consulta)
    check not precisaRetentarOutroMercado(
      @[fraca, certa], consulta)

  test "ciclo76: plural irregular casa com o singular":
    # Uso real: "padaria artesanal fermentacao
    # natural" perdia a fonte certa ("paes
    # artesanais", "fermentacoes naturais") porque
    # so o plural simples caia dos dois lados.
    let padaria = Fonte(
      titulo: "Paes artesanais da casa",
      url: "https://exemplo.invalid/paes-artesanais",
      trecho: "fermentacoes naturais em padarias " &
              "de bairro")
    check filtrarFontesCobertura(
      @[padaria],
      "padaria artesanal fermentacao natural").len == 1
    # -eis->-el, -oes->-ao, -ens->-em, -res/-zes.
    let moveis = Fonte(
      titulo: "Moveis planejados para hoteis",
      url: "https://exemplo.invalid/moveis-hoteis",
      trecho: "acoes e licoes de viagens, imagens, " &
              "flores e itens")
    check filtrarFontesCobertura(
      @[moveis], "movel planejado hotel").len == 1
    check filtrarFontesCobertura(
      @[moveis], "acao licao viagem").len == 1
    check filtrarFontesCobertura(
      @[moveis], "imagem flor item").len == 1
    # Curto nao colide: mais/pais nao viram mal/pal.
    let colisao = Fonte(
      titulo: "Mal e pal",
      url: "https://exemplo.invalid/mal-pal",
      trecho: "mal pal lel")
    check filtrarFontesCobertura(
      @[colisao], "mais pais leis").len == 0
    # Reais continua generico (dinheiro nao prova
    # assunto), agora casando com o singular real.
    let moeda = Fonte(
      titulo: "Real brasileiro",
      url: "https://exemplo.invalid/real-moeda",
      trecho: "o real e a moeda, valores em reais")
    check filtrarFontesIrrelevantes(
      @[moeda], "loja roupa reais").len == 0

  test "ciclo78: curso generico, formato de ensino":
    # Uso real: cursos online genericos provados por
    # curso+online p/ "curso violao iniciante online",
    # sem violao/iniciante; dicionario "Curso" idem.
    let generico = Fonte(
      titulo: "Cursos online gratuitos com certificado",
      url: "https://exemplo.invalid/cursos-online",
      trecho: "cursos online gratuitos de varias areas " &
              "com certificado")
    check filtrarFontesCobertura(
      @[generico],
      "curso violao iniciante online").len == 0
    let dicionario = Fonte(
      titulo: "Curso - traducao espanhol ingles",
      url: "https://exemplo.invalid/curso-dicionario",
      trecho: "curso noun, traducoes e exemplos")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "curso violao iniciante online").len == 0
    let violao = Fonte(
      titulo: "Curso de violao para iniciantes online",
      url: "https://exemplo.invalid/violao-iniciante",
      trecho: "curso online de violao para quem pega " &
              "o instrumento pela primeira vez")
    check filtrarFontesCobertura(
      @[violao],
      "curso violao iniciante online").len == 1
    check filtrarFontesIrrelevantes(@[generico],
                                    "curso online").len == 1

  test "ciclo79: fotografia generica, midia nao prova assunto":
    # Uso real: definicao es de fotografia/fotografo
    # como fato, sem produto nem casamento/ensaio.
    let definicao = Fonte(
      titulo: "Fotografia - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Fotografia",
      trecho: "la fotografia es el proceso de " &
              "obtencion de imagenes")
    check filtrarFontesCobertura(
      @[definicao],
      "fotografia produto loja virtual").len == 0
    check filtrarFontesIrrelevantes(
      @[definicao],
      "fotografia produto loja virtual").len == 0
    let casamento = Fonte(
      titulo: "Fotografo de casamento e ensaios",
      url: "https://exemplo.invalid/fotografo-casamento",
      trecho: "fotografia de casamento com ensaio " &
              "pre wedding")
    check filtrarFontesCobertura(
      @[casamento],
      "fotografo casamento ensaio").len == 1
    check filtrarFontesIrrelevantes(@[definicao],
                                    "fotografia").len == 1

  test "ciclo80: jardinagem e musica genericos":
    # Uso real: definicao de jardinagem como fato sem
    # poda/arvore; YouTube provado so por musica.
    let jardim = Fonte(
      titulo: "Jardinagem - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Jardinagem",
      trecho: "jardinagem e a atividade de cultivar " &
              "e manter plantas")
    check filtrarFontesCobertura(
      @[jardim],
      "jardinagem poda arvore quintal").len == 0
    let poda = Fonte(
      titulo: "Poda de arvore dentro do quintal",
      url: "https://exemplo.invalid/poda-arvore",
      trecho: "como fazer a poda da arvore do " &
              "quintal com seguranca")
    check filtrarFontesCobertura(
      @[poda],
      "jardinagem poda arvore quintal").len == 1
    let youtube = Fonte(
      titulo: "Musica - YouTube",
      url: "https://exemplo.invalid/youtube-musica",
      trecho: "musica, podcasts e audiolivros")
    check filtrarFontesIrrelevantes(
      @[youtube],
      "musica casamento banda vivo").len == 0
    let banda = Fonte(
      titulo: "Musica para casamento ao vivo",
      url: "https://exemplo.invalid/banda-casamento",
      trecho: "banda de musica ao vivo para " &
              "casamentos")
    check filtrarFontesCobertura(
      @[banda],
      "musica casamento banda vivo").len == 1

  test "ciclo81: profissao feminina casa fonte masculina":
    # Uso real: entregadora/psicologa/medica nao
    # casavam com entregador/psicologo/medico da fonte.
    let entregador = Fonte(
      titulo: "Bau para entregador de moto",
      url: "https://exemplo.invalid/bau-entregador",
      trecho: "bau de moto para entregadores")
    check filtrarFontesCobertura(
      @[entregador], "entregadora moto bau").len == 1
    let psicologo = Fonte(
      titulo: "Psicologos para ansiedade",
      url: "https://exemplo.invalid/psicologos",
      trecho: "psicologo com terapia para ansiedade")
    check filtrarFontesCobertura(
      @[psicologo],
      "psicologa ansiedade terapia").len == 1
    # Palavra comum nao colide: casa != caso.
    let caso = Fonte(
      titulo: "Caso de policia",
      url: "https://exemplo.invalid/caso",
      trecho: "o caso e o teto da delegacia")
    check filtrarFontesCobertura(
      @[caso], "casa arquiteta reforma").len == 0

  test "ciclo82: verbo de servico sai da consulta":
    # Uso real: consertar/limpar/pintar ficavam na
    # consulta; comprar/vender/alugar ja saiam.
    check limparConsulta(
      "consertar geladeira vazamento") ==
      "geladeira vazamento"
    check limparConsulta("limpar sofa tecido mancha") ==
      "sofa tecido mancha"
    check limparConsulta("pintar parede quarto tinta") ==
      "parede quarto tinta"
    check limparConsulta("editar video reels instagram") ==
      "video reels instagram"
    # Substantivo homonimo fica: teste/grave/toque.
    check limparConsulta("teste automatizado") ==
      "teste automatizado"
    check limparConsulta("erro grave sistema") ==
      "erro grave sistema"

  test "ciclo83: consumo e manutencao genericos":
    # Uso real: definicao de economia e desambiguacao
    # como fato, sem uno/gol/motor.
    let consumo = Fonte(
      titulo: "Consumo - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Consumo",
      trecho: "o consumo e uma atividade economica")
    check filtrarFontesCobertura(
      @[consumo], "uno 94 motor consumo").len == 0
    let manutencao = Fonte(
      titulo: "Manutencao - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Manutencao",
      trecho: "manutencao pode referir-se a " &
              "engenharia de manutencao")
    check filtrarFontesCobertura(
      @[manutencao], "gol g5 manutencao preco").len == 0
    let ficha = Fonte(
      titulo: "Fiat Uno 1994 ficha tecnica e consumo",
      url: "https://exemplo.invalid/uno-1994",
      trecho: "o motor do Uno 1994 faz 9 km/l, " &
              "consumo na cidade")
    check filtrarFontesCobertura(
      @[ficha], "uno 94 motor consumo").len == 1

  test "ciclo84: maquina generica, conceito nao prova roupa":
    let definicao = Fonte(
      titulo: "Maquina - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Maquina",
      trecho: "maquina, ou engenho, em mecanica e " &
              "tudo aquilo que tem forca")
    check filtrarFontesCobertura(
      @[definicao], "maquina roupa frontal").len == 0
    let frontal = Fonte(
      titulo: "Maquina de lavar roupa frontal 11kg",
      url: "https://exemplo.invalid/lava-frontal",
      trecho: "lava roupa frontal com vapor")
    check filtrarFontesCobertura(
      @[frontal], "maquina roupa frontal").len == 1
    check filtrarFontesIrrelevantes(@[definicao],
                                    "maquina").len == 1

  test "ciclo85: banco api app genericos":
    let login = Fonte(
      titulo: "Mi Banco - Login",
      url: "https://exemplo.invalid/banco-login",
      trecho: "acesse sua conta no banco")
    check filtrarFontesIrrelevantes(
      @[login], "banco dados sqlite backup").len == 0
    let sqlite = Fonte(
      titulo: "Backup de banco de dados SQLite",
      url: "https://exemplo.invalid/sqlite-backup",
      trecho: "backup dos dados do sqlite")
    check filtrarFontesCobertura(
      @[sqlite], "banco dados sqlite backup").len == 1
    let definicaoApi = Fonte(
      titulo: "API - Wikipedia",
      url: "https://en.wikipedia.org/wiki/API",
      trecho: "an api is an interface")
    check filtrarFontesIrrelevantes(
      @[definicaoApi],
      "api rest autenticacao token").len == 0
    let lojaApps = Fonte(
      titulo: "App Store",
      url: "https://exemplo.invalid/app-store",
      trecho: "download apps")
    check filtrarFontesIrrelevantes(
      @[lojaApps], "app lista compras celular").len == 0

  test "ciclo86: faculdade e universidade genericas":
    let home = Fonte(
      titulo: "Faculdade Generica - EAD e Presencial",
      url: "https://exemplo.invalid/faculdade",
      trecho: "graduacao e cursos tecnicos na " &
              "faculdade")
    check filtrarFontesIrrelevantes(
      @[home], "faculdade medicina vestibular").len == 0
    let ufrj = Fonte(
      titulo: "Universidade Federal do Rio de Janeiro",
      url: "https://exemplo.invalid/ufrj",
      trecho: "pesquisadores da universidade federal")
    check filtrarFontesCobertura(
      @[ufrj],
      "universidade federal inscricao curso").len == 0
    let inscricao = Fonte(
      titulo: "Inscricao vestibular medicina",
      url: "https://exemplo.invalid/inscricao",
      trecho: "inscricao para o vestibular de " &
              "medicina")
    check filtrarFontesCobertura(
      @[inscricao],
      "faculdade medicina vestibular").len == 1

  test "ciclo87: biblioteca cinema teatro museu genericos":
    let etimologia = Fonte(
      titulo: "Biblioteca - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Biblioteca",
      trecho: "la palabra biblioteca proviene del " &
              "latin bibliotheca")
    check filtrarFontesIrrelevantes(
      @[etimologia],
      "biblioteca livro emprestimo horario").len == 0
    let cartaz = Fonte(
      titulo: "Cartelera de Teatro",
      url: "https://exemplo.invalid/teatro",
      trecho: "horarios, teatros y recomendaciones")
    check filtrarFontesCobertura(
      @[cartaz],
      "teatro peca ingresso horario").len == 0
    let emprestimo = Fonte(
      titulo: "Emprestimo de livros na biblioteca",
      url: "https://exemplo.invalid/emprestimo",
      trecho: "emprestimo de livro por 14 dias")
    check filtrarFontesCobertura(
      @[emprestimo],
      "biblioteca livro emprestimo horario").len == 1

  test "ciclo88: padaria restaurante mercado oficina genericos":
    let diretorio = Fonte(
      titulo: "Padarias em Itatiba - Abertas Agora",
      url: "https://exemplo.invalid/padarias",
      trecho: "padarias com horarios de funcionamento")
    check filtrarFontesIrrelevantes(
      @[diretorio],
      "padaria pao frances encomenda").len == 0
    let encomenda = Fonte(
      titulo: "Encomenda de pao frances na padaria",
      url: "https://exemplo.invalid/pao-encomenda",
      trecho: "encomenda de pao frances para festa")
    check filtrarFontesCobertura(
      @[encomenda],
      "padaria pao frances encomenda").len == 1
    let freio = Fonte(
      titulo: "Troca de pastilha de freio",
      url: "https://exemplo.invalid/freio",
      trecho: "oficina troca pastilha e disco de freio")
    check filtrarFontesCobertura(
      @[freio], "oficina carro freio pastilha").len == 1

  test "ciclo89: salao beleza barbearia otica lavanderia genericos":
    let perfil = Fonte(
      titulo: "Salao de Beleza - Instagram",
      url: "https://exemplo.invalid/salao-instagram",
      trecho: "251 seguidores, salao de beleza")
    check filtrarFontesIrrelevantes(
      @[perfil], "salao beleza unha cabelo").len == 0
    let unha = Fonte(
      titulo: "Unha e cabelo no salao",
      url: "https://exemplo.invalid/unha-cabelo",
      trecho: "manicure, unha em gel e corte de cabelo")
    check filtrarFontesCobertura(
      @[unha], "salao beleza unha cabelo").len == 1
    let lente = Fonte(
      titulo: "Otica com lente de grau",
      url: "https://exemplo.invalid/otica-lente",
      trecho: "lentes de grau e armacao")
    check filtrarFontesCobertura(
      @[lente], "otica lente grau armacao").len == 1

  test "ciclo90: estabelecimento de servico generico":
    let home = Fonte(
      titulo: "Imobiliaria Generica - Imoveis",
      url: "https://exemplo.invalid/imobiliaria",
      trecho: "a imobiliaria vende e aluga imoveis")
    check filtrarFontesIrrelevantes(
      @[home], "imobiliaria casa aluguel bairro").len == 0
    let aluguel = Fonte(
      titulo: "Casa para aluguel no bairro",
      url: "https://exemplo.invalid/casa-aluguel",
      trecho: "casa de aluguel no bairro centro")
    check filtrarFontesCobertura(
      @[aluguel],
      "imobiliaria casa aluguel bairro").len == 1
    let cartao = Fonte(
      titulo: "Cartao de visita impressao grafica",
      url: "https://exemplo.invalid/cartao",
      trecho: "impressao de cartao de visita")
    check filtrarFontesCobertura(
      @[cartao],
      "grafica cartao visita impressao").len == 1

  test "ciclo91: profissao de saude generica":
    let definicao = Fonte(
      titulo: "Fisioterapeuta - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Fisioterapeuta",
      trecho: "un fisioterapeuta es un profesional " &
              "de la salud")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "fisioterapeuta joelho dor exercicio").len == 0
    let joelho = Fonte(
      titulo: "Exercicio para dor no joelho",
      url: "https://exemplo.invalid/joelho",
      trecho: "fisioterapeuta indica exercicio " &
              "para dor no joelho")
    check filtrarFontesCobertura(
      @[joelho],
      "fisioterapeuta joelho dor exercicio").len == 1
    # Feminino cai no generico masculino (ciclo 81).
    check filtrarFontesIrrelevantes(
      @[Fonte(titulo: "Medica - perfil",
              url: "https://exemplo.invalid/medica",
              trecho: "medica pediatra")],
      "medica exame sangue bebe").len == 0

  test "ciclo92: profissao generica, definicao nao prova ramo":
    let definicao = Fonte(
      titulo: "Eletricista - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Eletricista",
      trecho: "eletricista e o profissional de " &
              "instalacoes eletricas")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "eletricista quadro disjuntor fio").len == 0
    let quadro = Fonte(
      titulo: "Quadro de disjuntores e fiacao",
      url: "https://exemplo.invalid/quadro",
      trecho: "eletricista troca disjuntor do quadro " &
              "e o fio")
    check filtrarFontesCobertura(
      @[quadro],
      "eletricista quadro disjuntor fio").len == 1

  test "ciclo93: internet celular computador genericos":
    let internet = Fonte(
      titulo: "Internet - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Internet",
      trecho: "the internet is a network of networks")
    check filtrarFontesIrrelevantes(
      @[internet],
      "internet lenta roteador sinal").len == 0
    # Bicicleta nao e generica: aro 29 continua.
    let aro = Fonte(
      titulo: "Bicicleta aro 29",
      url: "https://exemplo.invalid/bike-aro-29",
      trecho: "rodas de 29 polegadas")
    check filtrarFontesCobertura(
      @[aro], "bicicleta aro 29").len == 1

  test "ciclo94: plural -is casa singular -il":
    let perfis = Fonte(
      titulo: "Perfis de aluminio para janelas",
      url: "https://exemplo.invalid/perfis",
      trecho: "perfis e barris em obras civis")
    check filtrarFontesCobertura(
      @[perfis], "perfil aluminio janela").len == 1
    check filtrarFontesCobertura(
      @[perfis], "barril obra civil").len == 1
    # Curto nao colide: tenis/lapis/mais/pais ficam.
    let colisao = Fonte(
      titulo: "Tenil e lapil",
      url: "https://exemplo.invalid/colisao",
      trecho: "tenil lapil mal pal")
    check filtrarFontesCobertura(
      @[colisao], "tenis lapis mais pais").len == 0

  test "ciclo95: pessoa e familia sao contexto":
    let dicionario = Fonte(
      titulo: "Pai - Dicionario",
      url: "https://exemplo.invalid/pai",
      trecho: "pai e aquele que tem filho")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "pai filho escola tarefa").len == 0
    let tarefa = Fonte(
      titulo: "Tarefa de escola para criancas",
      url: "https://exemplo.invalid/tarefa-escola",
      trecho: "tarefa da escola com o filho")
    check filtrarFontesCobertura(
      @[tarefa], "pai filho escola tarefa").len == 1

  test "ciclo96: lugar e contexto, nao assunto":
    let praia = Fonte(
      titulo: "Praia - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Praia",
      trecho: "Praia is the capital of Cape Verde")
    check filtrarFontesIrrelevantes(
      @[praia], "praia areia mar onda").len == 0
    let floresta = Fonte(
      titulo: "Floresta, Sicily - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Floresta",
      trecho: "Floresta was amalgamated into Sicily")
    check filtrarFontesIrrelevantes(
      @[floresta],
      "floresta arvore animal trilha").len == 0
    let trilha = Fonte(
      titulo: "Trilha na floresta com cachoeira",
      url: "https://exemplo.invalid/trilha",
      trecho: "trilha entre arvores ate a cachoeira")
    check filtrarFontesCobertura(
      @[trilha],
      "floresta arvore trilha cachoeira").len == 1

  test "ciclo97: seguro substantivo fica na consulta":
    check consultaDoPedido("seguro vida cobertura familia") ==
      "seguro vida cobertura familia"
    check consultaDoPedido("seguro auto cobertura roubo") ==
      "seguro auto cobertura roubo"
    check consultaDoPedido("seguro residencial casa incendio") ==
      "seguro residencial casa incendio"
    # Adjetivo vago continua fora.
    check consultaDoPedido("sistema seguro login senha") ==
      "sistema login senha"
    check consultaDoPedido("carro seguro familia viagem") ==
      "carro familia viagem"

  test "ciclo98: conceito abstrato generico":
    let felicidade = Fonte(
      titulo: "Felicidade - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Felicidade",
      trecho: "a felicidade e um estado de plenitude")
    check filtrarFontesIrrelevantes(
      @[felicidade],
      "felicidade proposito gratidao vida").len == 0
    let disciplina = Fonte(
      titulo: "Disciplina - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Disciplina",
      trecho: "la disciplina es la observancia de reglas")
    check filtrarFontesIrrelevantes(
      @[disciplina],
      "disciplina habito rotina acordar").len == 0
    let rotina = Fonte(
      titulo: "Rotina da manha e habito",
      url: "https://exemplo.invalid/rotina",
      trecho: "habito e rotina para acordar cedo")
    check filtrarFontesCobertura(
      @[rotina],
      "disciplina habito rotina acordar").len == 1

  test "ciclo99: evento generico nao prova vestido nem bolo":
    let casamento = Fonte(
      titulo: "Casamento - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Casamento",
      trecho: "casamento e a uniao entre conjuges")
    check filtrarFontesIrrelevantes(
      @[casamento],
      "casamento festa vestido buffet").len == 0
    let aniversario = Fonte(
      titulo: "Aniversario - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Aniversario",
      trecho: "aniversario e a comemoracao anual")
    check filtrarFontesIrrelevantes(
      @[aniversario],
      "aniversario festa bolo decoracao").len == 0
    let bolo = Fonte(
      titulo: "Bolo e decoracao de aniversario",
      url: "https://exemplo.invalid/bolo",
      trecho: "bolo com decoracao para a festa")
    check filtrarFontesCobertura(
      @[bolo],
      "aniversario festa bolo decoracao").len == 1

  test "ciclo100: materia escolar generica":
    let geografia = Fonte(
      titulo: "Geografia - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Geografia",
      trecho: "a geografia passou por quatro fases")
    check filtrarFontesIrrelevantes(
      @[geografia],
      "geografia mapa rio montanha").len == 0
    let quimica = Fonte(
      titulo: "Quimica: que es y ramas",
      url: "https://exemplo.invalid/quimica",
      trecho: "la quimica es la ciencia que estudia " &
              "la materia")
    check filtrarFontesIrrelevantes(
      @[quimica],
      "quimica atomo molecula reacao").len == 0
    let mapa = Fonte(
      titulo: "Mapa de rios e montanhas",
      url: "https://exemplo.invalid/mapa",
      trecho: "mapa com rio e montanha da regiao")
    check filtrarFontesCobertura(
      @[mapa],
      "geografia mapa rio montanha").len == 1

  test "ciclo101: area de conhecimento generica":
    let politica = Fonte(
      titulo: "Politica - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Politica",
      trecho: "a ciencia politica e a atividade dos " &
              "cidadaos nos assuntos publicos")
    check filtrarFontesIrrelevantes(
      @[politica],
      "politica eleicao voto candidato").len == 0
    let psicologia = Fonte(
      titulo: "Psicologia - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Psicologia",
      trecho: "la psicologia es una ciencia")
    check filtrarFontesIrrelevantes(
      @[psicologia],
      "psicologia ansiedade terapia sessao").len == 0
    let terapia = Fonte(
      titulo: "Terapia para ansiedade",
      url: "https://exemplo.invalid/terapia",
      trecho: "sessao de terapia para ansiedade")
    check filtrarFontesCobertura(
      @[terapia],
      "psicologia ansiedade terapia sessao").len == 1

  test "ciclo102: esporte generico nao prova cesta":
    let basquete = Fonte(
      titulo: "Basquete - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Basquete",
      trecho: "basquete e um esporte coletivo")
    check filtrarFontesIrrelevantes(
      @[basquete],
      "basquete cesta quadra jogador").len == 0
    let cesta = Fonte(
      titulo: "Cesta e quadra de basquete",
      url: "https://exemplo.invalid/cesta",
      trecho: "jogador na quadra perto da cesta")
    check filtrarFontesCobertura(
      @[cesta],
      "basquete cesta quadra jogador").len == 1

  test "ciclo103: animal generico nao prova sela":
    let cavalo = Fonte(
      titulo: "Cavalo - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Cavalo",
      trecho: "a domesticacao do cavalo ocorreu na " &
              "Asia central")
    check filtrarFontesIrrelevantes(
      @[cavalo],
      "cavalo sela fazenda pasto").len == 0
    let elefante = Fonte(
      titulo: "Elefante (Mexican band) - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Elefante",
      trecho: "Elefante is an alternative rock band")
    check filtrarFontesIrrelevantes(
      @[elefante],
      "elefante tromba africa manada").len == 0
    let sela = Fonte(
      titulo: "Sela e pasto para cavalo",
      url: "https://exemplo.invalid/sela",
      trecho: "sela no pasto da fazenda")
    check filtrarFontesCobertura(
      @[sela],
      "cavalo sela fazenda pasto").len == 1

  test "ciclo104: natureza generica nao prova orbita":
    let planeta = Fonte(
      titulo: "Planeta - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Planeta",
      trecho: "un planeta es un objeto astronomico")
    check filtrarFontesIrrelevantes(
      @[planeta],
      "planeta orbita telescopio estrela").len == 0
    let neve = Fonte(
      titulo: "O que e neve",
      url: "https://exemplo.invalid/neve",
      trecho: "a neve e um fenomeno meteorologico")
    check filtrarFontesIrrelevantes(
      @[neve],
      "neve esqui montanha frio").len == 0
    let esqui = Fonte(
      titulo: "Esqui na montanha",
      url: "https://exemplo.invalid/esqui",
      trecho: "esqui e frio na montanha")
    check filtrarFontesCobertura(
      @[esqui],
      "neve esqui montanha frio").len == 1

  test "ciclo105: lugar construido generico":
    let estrada = Fonte(
      titulo: "Estrada - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Estrada",
      trecho: "Rafael Estrada, Mexican film actor")
    check filtrarFontesIrrelevantes(
      @[estrada],
      "estrada asfalto pedagio viagem").len == 0
    let pedagio = Fonte(
      titulo: "Pedagio e asfalto da estrada",
      url: "https://exemplo.invalid/pedagio",
      trecho: "asfalto novo e pedagio na viagem")
    check filtrarFontesCobertura(
      @[pedagio],
      "estrada asfalto pedagio viagem").len == 1

  test "ciclo106: cor e contexto, nao assunto":
    let rosa = Fonte(
      titulo: "Rosa - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Rosa",
      trecho: "el genero Rosa esta compuesto por " &
              "plantas arbustivas")
    check filtrarFontesIrrelevantes(
      @[rosa],
      "rosa flor jardim buquet").len == 0
    let buquet = Fonte(
      titulo: "Buquet de flor rosa",
      url: "https://exemplo.invalid/buquet",
      trecho: "flor para buquet de jardim")
    check filtrarFontesCobertura(
      @[buquet],
      "rosa flor jardim buquet").len == 1

  test "ciclo107: tempo e contexto, nao assunto":
    let madrugada = Fonte(
      titulo: "Madrugada (band) - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Madrugada",
      trecho: "Madrugada is a Norwegian rock band")
    check filtrarFontesIrrelevantes(
      @[madrugada],
      "madrugada sono silencio rua").len == 0
    let domingo = Fonte(
      titulo: "Domingo (name) - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Domingo",
      trecho: "Domingo is a Spanish name")
    check filtrarFontesIrrelevantes(
      @[domingo],
      "domingo almoco familia casa").len == 0
    let almoco = Fonte(
      titulo: "Almoco de domingo em familia",
      url: "https://exemplo.invalid/almoco",
      trecho: "almoco em familia no domingo")
    check filtrarFontesCobertura(
      @[almoco],
      "domingo almoco familia casa").len == 1

  test "ciclo108: estacao e mes sao contexto":
    let primavera = Fonte(
      titulo: "Primavera (software) - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Primavera",
      trecho: "Primavera is project management " &
              "software")
    check filtrarFontesIrrelevantes(
      @[primavera],
      "primavera flor jardim polen").len == 0
    let dezembro = Fonte(
      titulo: "Dezembro - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Dezembro",
      trecho: "dezembro e o decimo segundo mes")
    check filtrarFontesIrrelevantes(
      @[dezembro],
      "dezembro natal presente ceia").len == 0
    let jardim = Fonte(
      titulo: "Flor e jardim na primavera",
      url: "https://exemplo.invalid/jardim",
      trecho: "flor com polen no jardim")
    check filtrarFontesCobertura(
      @[jardim],
      "primavera flor jardim polen").len == 1

  test "ciclo109: material e contexto, nao assunto":
    let madeira = Fonte(
      titulo: "Madeira - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Madeira",
      trecho: "Madeira is a year-round resort for " &
              "tourists")
    check filtrarFontesIrrelevantes(
      @[madeira],
      "madeira mesa movel verniz").len == 0
    let cobre = Fonte(
      titulo: "Cobre - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Cobre",
      trecho: "cobre e um elemento quimico de " &
              "simbolo Cu")
    check filtrarFontesIrrelevantes(
      @[cobre],
      "cobre fio eletrico condutor").len == 0
    let mesa = Fonte(
      titulo: "Mesa e movel de madeira",
      url: "https://exemplo.invalid/mesa",
      trecho: "movel com verniz para mesa")
    check filtrarFontesCobertura(
      @[mesa],
      "madeira mesa movel verniz").len == 1

  test "ciclo110: emocao generica nao prova panico":
    let medo = Fonte(
      titulo: "Medo: o que e - Significados",
      url: "https://exemplo.invalid/medo",
      trecho: "o medo e uma sensacao de alerta")
    check filtrarFontesIrrelevantes(
      @[medo],
      "medo susto panico fuga").len == 0
    let coragem = Fonte(
      titulo: "Coragem - Dicio",
      url: "https://exemplo.invalid/coragem",
      trecho: "coragem: postura de quem se mantem " &
              "firme")
    check filtrarFontesIrrelevantes(
      @[coragem],
      "coragem desafio risco aventura").len == 0
    let panico = Fonte(
      titulo: "Panico e fuga",
      url: "https://exemplo.invalid/panico",
      trecho: "susto e panico com fuga")
    check filtrarFontesCobertura(
      @[panico],
      "medo susto panico fuga").len == 1

  test "ciclo111: arte e instrumento genericos":
    let pintura = Fonte(
      titulo: "Pintura - Wikipedia",
      url: "https://es.wikipedia.org/wiki/Pintura",
      trecho: "la pintura es una forma de arte")
    check filtrarFontesIrrelevantes(
      @[pintura],
      "pintura tela pincel tinta").len == 0
    let bateria = Fonte(
      titulo: "Bateria - Wikipedia",
      url: "https://pl.wikipedia.org/wiki/Bateria",
      trecho: "bateria ogniw, zespol elementow")
    check filtrarFontesIrrelevantes(
      @[bateria],
      "bateria baqueta caixa prato").len == 0
    let tela = Fonte(
      titulo: "Tela e pincel para pintura",
      url: "https://exemplo.invalid/tela",
      trecho: "pincel e tinta na tela")
    check filtrarFontesCobertura(
      @[tela],
      "pintura tela pincel tinta").len == 1

  test "ciclo112: instituicao generica nao prova leito":
    let hospital = Fonte(
      titulo: "Hospital - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Hospital",
      trecho: "hospitals are distinguished from " &
              "other medical facilities")
    check filtrarFontesIrrelevantes(
      @[hospital],
      "hospital paciente medico leito").len == 0
    let leito = Fonte(
      titulo: "Paciente em leito de hospital",
      url: "https://exemplo.invalid/leito",
      trecho: "paciente no leito com medico")
    check filtrarFontesCobertura(
      @[leito],
      "hospital paciente medico leito").len == 1

  test "ciclo113: conceito financeiro generico":
    let salario = Fonte(
      titulo: "Salario - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Salario",
      trecho: "o salario e normalmente pago em " &
              "intervalos fixos")
    check filtrarFontesIrrelevantes(
      @[salario],
      "salario pagamento mes trabalho").len == 0
    let condominio = Fonte(
      titulo: "Condominio - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Condominio",
      trecho: "condominio ocorre quando existe " &
              "dominio de mais de uma pessoa")
    check filtrarFontesIrrelevantes(
      @[condominio],
      "condominio taxa sindico assembleia").len == 0
    let taxa = Fonte(
      titulo: "Taxa de condominio e sindico",
      url: "https://exemplo.invalid/taxa",
      trecho: "assembleia aprova taxa do sindico")
    check filtrarFontesCobertura(
      @[taxa],
      "condominio taxa sindico assembleia").len == 1

  test "ciclo114: aparelho generico":
    let telefone = Fonte(
      titulo: "Telefone - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Telefone",
      trecho: "um telefone e um dispositivo de " &
              "telecomunicacoes")
    check filtrarFontesIrrelevantes(
      @[telefone],
      "telefone antigo discagem pulso").len == 0
    let geladeira = Fonte(
      titulo: "Geladeira - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Geladeira",
      trecho: "a geladeira conserva alimentos " &
              "em baixa temperatura")
    check filtrarFontesIrrelevantes(
      @[geladeira],
      "geladeira degelo borracha vedacao").len == 0
    let discagem = Fonte(
      titulo: "Discagem por pulso em telefone antigo",
      url: "https://exemplo.invalid/discagem",
      trecho: "o disco gera pulsos de discagem")
    check filtrarFontesCobertura(
      @[discagem],
      "telefone antigo discagem pulso").len == 1

  test "ciclo115: veiculo generico":
    let anuncio = Fonte(
      titulo: "Carros usados e novos a venda",
      url: "https://exemplo.invalid/carros",
      trecho: "procurando carros novos ou usados " &
              "a venda")
    check filtrarFontesIrrelevantes(
      @[anuncio],
      "carro cambio automatico tranco").len == 0
    let definicao = Fonte(
      titulo: "Aviao - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Aviao",
      trecho: "um aviao e uma aeronave mais " &
              "pesada que o ar")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "aviao turbulencia cinto seguranca").len == 0
    let cambio = Fonte(
      titulo: "Cambio automatico dando tranco",
      url: "https://exemplo.invalid/cambio",
      trecho: "tranco ao trocar de marcha no " &
              "cambio automatico")
    check filtrarFontesCobertura(
      @[cambio],
      "carro cambio automatico tranco").len == 1

  test "ciclo116: refeicao generica":
    let dicionario = Fonte(
      titulo: "Comida - dicionario espanhol",
      url: "https://exemplo.invalid/comida",
      trecho: "la comida es importante para la " &
              "familia")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "comida tempero panela pressao").len == 0
    let definicao = Fonte(
      titulo: "Sobremesa - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Sobremesa",
      trecho: "sobremesa e o prato servido apos " &
              "a refeicao principal")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "sobremesa chocolate forno receita").len == 0
    let panela = Fonte(
      titulo: "Tempero na panela de pressao",
      url: "https://exemplo.invalid/panela",
      trecho: "o tempero entra depois da pressao " &
              "da panela")
    check filtrarFontesCobertura(
      @[panela],
      "comida tempero panela pressao").len == 1

  test "ciclo117: lazer generico":
    let portal = Fonte(
      titulo: "Diversao online gratis",
      url: "https://exemplo.invalid/diversao",
      trecho: "diversao disponivel para toda " &
              "a familia")
    check filtrarFontesIrrelevantes(
      @[portal],
      "diversao tabuleiro dado carta").len == 0
    let loja = Fonte(
      titulo: "Brinquedos em oferta",
      url: "https://exemplo.invalid/brinquedos",
      trecho: "brinquedo para todas as idades " &
              "em promocao")
    check filtrarFontesIrrelevantes(
      @[loja],
      "brinquedo pilha controle remoto").len == 0
    let tabuleiro = Fonte(
      titulo: "Jogo de tabuleiro com dado e carta",
      url: "https://exemplo.invalid/tabuleiro",
      trecho: "role o dado e compre uma carta " &
              "do tabuleiro")
    check filtrarFontesCobertura(
      @[tabuleiro],
      "jogo tabuleiro dado carta").len == 1

  test "ciclo118: turismo generico":
    let agencia = Fonte(
      titulo: "Pacotes de viagem e hoteis",
      url: "https://exemplo.invalid/viagem",
      trecho: "encontre pacotes de viagem para " &
              "destinos nacionais")
    check filtrarFontesIrrelevantes(
      @[agencia],
      "viagem mala aeroporto embarque").len == 0
    let definicao = Fonte(
      titulo: "Turismo - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Turismo",
      trecho: "turismo e o deslocamento de " &
              "pessoas para fora do seu entorno")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "turismo passaporte visto fronteira").len == 0
    let embarque = Fonte(
      titulo: "Mala e embarque no aeroporto",
      url: "https://exemplo.invalid/embarque",
      trecho: "despache a mala antes do embarque " &
              "no aeroporto")
    check filtrarFontesCobertura(
      @[embarque],
      "viagem mala aeroporto embarque").len == 1

  test "ciclo119: publicacao generica":
    let loja = Fonte(
      titulo: "Shop Livro - moda feminina",
      url: "https://exemplo.invalid/livro",
      trecho: "livro e uma marca de roupa " &
              "feminina")
    check filtrarFontesIrrelevantes(
      @[loja],
      "livro editora capitulo pagina").len == 0
    let definicao = Fonte(
      titulo: "Jornal - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Jornal",
      trecho: "jornal e uma publicacao periodica " &
              "de noticias")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "jornal manchete redacao reporter").len == 0
    let editora = Fonte(
      titulo: "Editora publica capitulo do livro",
      url: "https://exemplo.invalid/editora",
      trecho: "cada capitulo ocupa uma pagina " &
              "da editora")
    check filtrarFontesCobertura(
      @[editora],
      "livro editora capitulo pagina").len == 1

  test "ciclo120: animal domestico generico":
    let definicao = Fonte(
      titulo: "Gato - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Gato",
      trecho: "o gato e um mamifero carnivoro " &
              "domesticado")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "gato vacina vermifugo racao").len == 0
    let anuncio = Fonte(
      titulo: "Gatos para adocao",
      url: "https://exemplo.invalid/gatos",
      trecho: "gatos filhotes para adocao " &
              "responsavel")
    check filtrarFontesIrrelevantes(
      @[anuncio],
      "gato castracao coleira arranhador").len == 0
    let vacina = Fonte(
      titulo: "Vacina e vermifugo do cachorro",
      url: "https://exemplo.invalid/vacina",
      trecho: "a vacina e o vermifugo protegem " &
              "o cachorro")
    check filtrarFontesCobertura(
      @[vacina],
      "cachorro vacina vermifugo racao").len == 1

  test "ciclo121: vegetal generico":
    let restaurante = Fonte(
      titulo: "Planta - restaurante vegano",
      url: "https://exemplo.invalid/planta",
      trecho: "planta e um restaurante de " &
              "comida vegana")
    check filtrarFontesIrrelevantes(
      @[restaurante],
      "planta poda adubo vaso").len == 0
    let definicao = Fonte(
      titulo: "Flor - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Flor",
      trecho: "a flor e a estrutura reprodutiva " &
              "das plantas")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "flor buque arranjo casamento").len == 0
    let poda = Fonte(
      titulo: "Poda e adubo da planta no vaso",
      url: "https://exemplo.invalid/poda",
      trecho: "a poda e o adubo renovam a " &
              "planta do vaso")
    check filtrarFontesCobertura(
      @[poda],
      "planta poda adubo vaso").len == 1

  test "ciclo122: corpo generico":
    let dicionario = Fonte(
      titulo: "Cabelo - dicionario",
      url: "https://exemplo.invalid/cabelo",
      trecho: "cabelo e o conjunto de pelos da " &
              "cabeca")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "cabelo tintura raiz descoloracao").len == 0
    let definicao = Fonte(
      titulo: "Pele - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Pele",
      trecho: "a pele e o maior orgao do corpo " &
              "humano")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "pele protetor solar hidratacao").len == 0
    let tintura = Fonte(
      titulo: "Tintura na raiz do cabelo",
      url: "https://exemplo.invalid/tintura",
      trecho: "a tintura cobre a raiz sem " &
              "descoloracao")
    check filtrarFontesCobertura(
      @[tintura],
      "cabelo tintura raiz descoloracao").len == 1

  test "ciclo123: saude generica":
    let dicionario = Fonte(
      titulo: "Saude - dicionario",
      url: "https://exemplo.invalid/saude",
      trecho: "saude e o estado de bem estar " &
              "fisico e mental")
    check filtrarFontesIrrelevantes(
      @[dicionario],
      "saude exame sangue colesterol").len == 0
    let definicao = Fonte(
      titulo: "Doenca - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Doenca",
      trecho: "doenca e uma condicao anormal " &
              "do organismo")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "doenca sintoma tratamento remedio").len == 0
    let exame = Fonte(
      titulo: "Exame de sangue e colesterol",
      url: "https://exemplo.invalid/exame",
      trecho: "o exame de sangue mede o " &
              "colesterol total")
    check filtrarFontesCobertura(
      @[exame],
      "saude exame sangue colesterol").len == 1

  test "ciclo124: mobiliario generico":
    let empresa = Fonte(
      titulo: "Movel Styles - empresa",
      url: "https://exemplo.invalid/movel",
      trecho: "movel e uma empresa de servicos")
    check filtrarFontesIrrelevantes(
      @[empresa],
      "movel madeira verniz lixa").len == 0
    let definicao = Fonte(
      titulo: "Sofa - Wikipedia",
      url: "https://pt.wikipedia.org/wiki/Sofa",
      trecho: "o sofa e um movel para sentar")
    check filtrarFontesIrrelevantes(
      @[definicao],
      "sofa tecido espuma reforma").len == 0
    let verniz = Fonte(
      titulo: "Verniz e lixa no movel de madeira",
      url: "https://exemplo.invalid/verniz",
      trecho: "lixe a madeira antes do verniz " &
              "do movel")
    check filtrarFontesCobertura(
      @[verniz],
      "movel madeira verniz lixa").len == 1

  test "ciclo125: utensilio generico":
    let acucar = Fonte(
      titulo: "Panela - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Panela",
      trecho: "panela is an unrefined whole cane " &
              "sugar")
    check filtrarFontesIrrelevantes(
      @[acucar],
      "panela pressao fogao receita").len == 0
    let uso = Fonte(
      titulo: "Usar panela de pressao",
      url: "https://exemplo.invalid/pressao",
      trecho: "receita na panela de pressao no " &
              "fogao com seguranca")
    check filtrarFontesCobertura(
      @[uso],
      "panela pressao fogao receita").len == 1

  test "ciclo126: vestuario generico":
    let loja = Fonte(
      titulo: "Loja de camisa e moda",
      url: "https://exemplo.invalid/moda",
      trecho: "camisa de mulher e homem, nova " &
              "colecao")
    check filtrarFontesIrrelevantes(
      @[loja],
      "camisa lavagem tecido mancha").len == 0
    let lavagem = Fonte(
      titulo: "Tirar mancha de camisa",
      url: "https://exemplo.invalid/mancha",
      trecho: "lavagem do tecido remove a mancha " &
              "da camisa")
    check filtrarFontesCobertura(
      @[lavagem],
      "camisa lavagem tecido mancha").len == 1

  test "ciclo127: espaco externo generico":
    let prefeitura = Fonte(
      titulo: "Prefeitura de Jardim - MS",
      url: "https://exemplo.invalid/jardim",
      trecho: "portal oficial da prefeitura de " &
              "Jardim")
    check filtrarFontesIrrelevantes(
      @[prefeitura],
      "jardim grama poda adubo").len == 0
    let cuidado = Fonte(
      titulo: "Poda e adubo no jardim",
      url: "https://exemplo.invalid/poda",
      trecho: "grama do jardim com poda e adubo")
    check filtrarFontesCobertura(
      @[cuidado],
      "jardim grama poda adubo").len == 1

  test "ciclo128: trabalho generico":
    let portal = Fonte(
      titulo: "Emprego - portal de vagas",
      url: "https://exemplo.invalid/emprego",
      trecho: "procura de emprego e recrutamento " &
              "global, vaga nova todo dia")
    check filtrarFontesIrrelevantes(
      @[portal],
      "emprego curriculo entrevista vaga").len == 0
    let guia = Fonte(
      titulo: "Curriculo para entrevista",
      url: "https://exemplo.invalid/curriculo",
      trecho: "curriculo e entrevista para a vaga " &
              "de emprego")
    check filtrarFontesCobertura(
      @[guia],
      "emprego curriculo entrevista vaga").len == 1

  test "ciclo129: ensino generico":
    let calculadora = Fonte(
      titulo: "Calculadora de nota da prova",
      url: "https://exemplo.invalid/nota",
      trecho: "calcule a nota da prova pelos " &
              "acertos")
    check filtrarFontesIrrelevantes(
      @[calculadora],
      "escola fracoes prova nota").len == 0
    let plano = Fonte(
      titulo: "Plano de aula da escola",
      url: "https://exemplo.invalid/aula",
      trecho: "fracoes e prova com nota na escola")
    check filtrarFontesCobertura(
      @[plano],
      "escola fracoes prova nota").len == 1

  test "ciclo130: desenho generico":
    let animado = Fonte(
      titulo: "Desenho Animado Classico",
      url: "https://exemplo.invalid/animado",
      trecho: "desenhos animados completos em " &
              "portugues")
    check filtrarFontesIrrelevantes(
      @[animado],
      "desenho lapis sombreamento traco").len == 0
    let tecnica = Fonte(
      titulo: "Sombreamento a lapis",
      url: "https://exemplo.invalid/lapis",
      trecho: "desenho com lapis, traco e " &
              "sombreamento")
    check filtrarFontesCobertura(
      @[tecnica],
      "desenho lapis sombreamento traco").len == 1

  test "ciclo131: comida generica":
    let faca = Fonte(
      titulo: "Bolo - Merriam-Webster",
      url: "https://exemplo.invalid/bolo",
      trecho: "bolo is a long heavy knife of " &
              "Philippine origin")
    check filtrarFontesIrrelevantes(
      @[faca],
      "bolo chocolate forno receita").len == 0
    let receita = Fonte(
      titulo: "Bolo de chocolate de forno",
      url: "https://exemplo.invalid/receita",
      trecho: "receita de bolo de chocolate no " &
              "forno")
    check filtrarFontesCobertura(
      @[receita],
      "bolo chocolate forno receita").len == 1

  test "ciclo132: construcao generica":
    let vila = Fonte(
      titulo: "Parede - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Parede",
      trecho: "Parede is a community near Oeiras " &
              "and Cascais")
    check filtrarFontesIrrelevantes(
      @[vila],
      "parede tinta massa reboco").len == 0
    let pintura = Fonte(
      titulo: "Tinta e reboco na parede",
      url: "https://exemplo.invalid/parede",
      trecho: "massa e reboco antes da tinta da " &
              "parede")
    check filtrarFontesCobertura(
      @[pintura],
      "parede tinta massa reboco").len == 1

  test "ciclo133: banco generico":
    let portal = Fonte(
      titulo: "iDinheiro - decisoes financeiras",
      url: "https://exemplo.invalid/dinheiro",
      trecho: "dinheiro, conta e cartao de " &
              "credito")
    check filtrarFontesIrrelevantes(
      @[portal],
      "conta cartao tarifa limite").len == 0
    let guia = Fonte(
      titulo: "Tarifa e limite do cartao",
      url: "https://exemplo.invalid/tarifa",
      trecho: "conta com cartao, tarifa e limite")
    check filtrarFontesCobertura(
      @[guia],
      "conta cartao tarifa limite").len == 1

  test "ciclo134: exercicio generico":
    let tourada = Fonte(
      titulo: "Caminhada - dicionario",
      url: "https://exemplo.invalid/corrida",
      trecho: "caminhada e o ato de " &
              "andar")
    check filtrarFontesIrrelevantes(
      @[tourada],
      "caminhada maratona pace distancia").len == 0
    let plano = Fonte(
      titulo: "Pace na maratona",
      url: "https://exemplo.invalid/pace",
      trecho: "caminhada de maratona com pace e " &
              "distancia")
    check filtrarFontesCobertura(
      @[plano],
      "caminhada maratona pace distancia").len == 1

  test "ciclo135: tecnologia generica":
    let discurso = Fonte(
      titulo: "Rede - Wikipedia",
      url: "https://de.wikipedia.org/wiki/Rede",
      trecho: "eine Rede ist eine Rede vor " &
              "Publikum")
    check filtrarFontesIrrelevantes(
      @[discurso],
      "rede servidor conexao latencia").len == 0
    let guia = Fonte(
      titulo: "Latencia do servidor",
      url: "https://exemplo.invalid/latencia",
      trecho: "rede com servidor, conexao e " &
              "latencia")
    check filtrarFontesCobertura(
      @[guia],
      "rede servidor conexao latencia").len == 1

  test "ciclo136: moradia generica":
    let sigla = Fonte(
      titulo: "CASAS Homepage",
      url: "https://www.casas.org/",
      trecho: "the CASAS office will close for " &
              "the holidays")
    check filtrarFontesIrrelevantes(
      @[sigla],
      "casa reforma telha pintura").len == 0
    let reforma = Fonte(
      titulo: "Reforma e pintura da casa",
      url: "https://exemplo.invalid/reforma",
      trecho: "casa com reforma, telha e pintura")
    check filtrarFontesCobertura(
      @[reforma],
      "casa reforma telha pintura").len == 1

  test "ciclo137: descanso generico":
    let caixa = Fonte(
      titulo: "Sonos - caixas de som",
      url: "https://www.sonos.com/",
      trecho: "play music and podcasts with Sonos " &
              "speakers")
    check filtrarFontesIrrelevantes(
      @[caixa],
      "sono insonia travesseiro melatonina").len == 0
    let guia = Fonte(
      titulo: "Insonia e melatonina",
      url: "https://exemplo.invalid/insonia",
      trecho: "sono com insonia, travesseiro e " &
              "melatonina")
    check filtrarFontesCobertura(
      @[guia],
      "sono insonia travesseiro melatonina").len == 1

  test "ciclo138: sentido generico":
    let nome = Fonte(
      titulo: "Luz - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Luz",
      trecho: "Luz is a given name and surname")
    check filtrarFontesIrrelevantes(
      @[nome],
      "luz lampada interruptor tomada").len == 0
    let guia = Fonte(
      titulo: "Lampada e interruptor",
      url: "https://exemplo.invalid/lampada",
      trecho: "luz com lampada, interruptor e " &
              "tomada")
    check filtrarFontesCobertura(
      @[guia],
      "luz lampada interruptor tomada").len == 1

  test "ciclo139: medida generica":
    let moeda = Fonte(
      titulo: "Peso - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Peso",
      trecho: "the peso is the monetary unit of " &
              "several countries")
    check filtrarFontesIrrelevantes(
      @[moeda],
      "peso balanca quilo grama").len == 0
    let guia = Fonte(
      titulo: "Balanca em quilo e grama",
      url: "https://exemplo.invalid/balanca",
      trecho: "peso na balanca em quilo e grama")
    check filtrarFontesCobertura(
      @[guia],
      "peso balanca quilo grama").len == 1

  test "ciclo140: conceito generico":
    let empresa = Fonte(
      titulo: "COR - design furniture",
      url: "https://www.cor.de/",
      trecho: "COR stands for timeless designs of " &
              "seating furniture")
    check filtrarFontesIrrelevantes(
      @[empresa],
      "cor tinta parede pintura").len == 0
    let guia = Fonte(
      titulo: "Tinta e pintura de parede",
      url: "https://exemplo.invalid/tinta",
      trecho: "cor da tinta na pintura da parede")
    check filtrarFontesCobertura(
      @[guia],
      "cor tinta parede pintura").len == 1

  test "ciclo141: vida generica":
    let serie = Fonte(
      titulo: "Vida (TV series) - Wikipedia",
      url: "https://en.wikipedia.org/wiki/Vida",
      trecho: "Vida is an American comedy-drama " &
              "television series")
    check filtrarFontesIrrelevantes(
      @[serie],
      "vida nascimento historia biografia").len == 0
    let guia = Fonte(
      titulo: "Biografia e nascimento",
      url: "https://exemplo.invalid/biografia",
      trecho: "vida, nascimento, historia e " &
              "biografia")
    check filtrarFontesCobertura(
      @[guia],
      "vida nascimento historia biografia").len == 1

  test "ciclo142: calendario generico":
    let navegador = Fonte(
      titulo: "Dia - browser",
      url: "https://www.diabrowser.com/",
      trecho: "Dia is the browser for better days " &
              "at work")
    check filtrarFontesIrrelevantes(
      @[navegador],
      "dia calendario feriado agenda").len == 0
    let guia = Fonte(
      titulo: "Calendario de feriados",
      url: "https://exemplo.invalid/calendario",
      trecho: "dia no calendario com feriado e " &
              "agenda")
    check filtrarFontesCobertura(
      @[guia],
      "dia calendario feriado agenda").len == 1

  test "ciclo143: direcao e contexto":
    let regiao = Fonte(
      titulo: "Norte - regiao",
      url: "https://exemplo.invalid/norte",
      trecho: "o norte e uma regiao do pais")
    check filtrarFontesIrrelevantes(
      @[regiao],
      "norte bussola mapa rota").len == 0
    let guia = Fonte(
      titulo: "Bussola e mapa",
      url: "https://exemplo.invalid/bussola",
      trecho: "norte na bussola, mapa e rota")
    check filtrarFontesCobertura(
      @[guia],
      "norte bussola mapa rota").len == 1

  test "ciclo145: coocorrencia prova, termo solto nao":
    # Sem adicionar "rei"/"amigo" a lista de genericos: fonte
    # casando 1 termo nao-principal de consulta com 2+ termos
    # de assunto nao prova assunto.
    let loja = Fonte(
      titulo: "REI Co-op - outdoor",
      url: "https://www.rei.com/",
      trecho: "top-brand gear and clothing at REI")
    check filtrarFontesIrrelevantes(
      @[loja], "rei rainha principe castelo").len == 0
    let dicionario = Fonte(
      titulo: "Amigo - dicionario",
      url: "https://exemplo.invalid/amigo",
      trecho: "significado de amigo")
    check filtrarFontesIrrelevantes(
      @[dicionario], "amigo vizinho colega bairro").len == 0
    # Par de termos prova; principal no titulo prova sozinho;
    # termo longo especifico no titulo prova sozinho.
    let guia = Fonte(
      titulo: "Rei e rainha no castelo",
      url: "https://exemplo.invalid/rei",
      trecho: "rei, rainha, principe e castelo")
    check filtrarFontesIrrelevantes(
      @[guia], "rei rainha principe castelo").len == 1
    let principal = Fonte(
      titulo: "Principe - conto",
      url: "https://exemplo.invalid/principe",
      trecho: "conto curto")
    check filtrarFontesIrrelevantes(
      @[principal], "rei rainha principe castelo").len == 1
    let longo = Fonte(
      titulo: "Cobrinha classica",
      url: "https://exemplo.invalid/cobrinha",
      trecho: "jogue no navegador")
    check filtrarFontesIrrelevantes(
      @[longo], "jogo cobrinha nim").len == 1
    # Consulta de 1 termo de assunto segue como antes.
    check filtrarFontesIrrelevantes(
      @[loja], "rei").len == 1
    # ESCOPO: Wikipedia de titulo de 1 palavra nao prova assunto
    # composto; titulo composto com o principal prova.
    let principe = Fonte(
      titulo: "O Principe (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/O_Principe",
      trecho: "livro de Maquiavel sobre politica")
    check filtrarFontesCobertura(
      @[principe], "castelo rei rainha principe").len == 0
    let pomodoro = Fonte(
      titulo: "Tecnica Pomodoro (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Tecnica_Pomodoro",
      trecho: "metodo de gerenciamento de tempo")
    check filtrarFontesCobertura(
      @[pomodoro], "relogio pomodoro nim").len == 1

  test "ciclo146: contexto final desambigua":
    let clima = Fonte(
      titulo: "Politica Nacional sobre Mudanca " &
              "Climatica (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Mudanca_Climatica",
      trecho: "plano nacional sobre mudanca do clima")
    check filtrarFontesCobertura(
      @[clima], "plano mudanca apartamento").len == 0
    let mudanca = Fonte(
      titulo: "Mudanca de apartamento sem estresse",
      url: "https://exemplo.invalid/mudanca",
      trecho: "plano de mudanca para apartamento novo")
    check filtrarFontesCobertura(
      @[mudanca], "plano mudanca apartamento").len == 1
    let podcast = Fonte(
      titulo: "Podcast (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Podcast",
      trecho: "forma de publicacao de ficheiros " &
              "multimidia na internet")
    check filtrarFontesCobertura(
      @[podcast], "podcast brasileiro historia").len == 0
    # Cobertura de 2+ termos dispensa o contexto final.
    let tabuleiro = Fonte(
      titulo: "Jogos de tabuleiro para grupo",
      url: "https://exemplo.invalid/tabuleiro",
      trecho: "jogo de tabuleiro com amigos")
    check filtrarFontesCobertura(
      @[tabuleiro], "jogo tabuleiro cooperativo").len == 1

  test "ciclo147: sentido pelo titulo, sem lista nova":
    # Principal so no parenteses: bairro, nao viagem.
    let bairro = Fonte(
      titulo: "Boa Viagem (Salvador) (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Boa_Viagem",
      trecho: "Boa Viagem e um bairro de Salvador")
    check filtrarFontesCobertura(
      @[bairro], "viagem Salvador").len == 0
    let cidade = Fonte(
      titulo: "Salvador (Bahia) (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Salvador",
      trecho: "Salvador e a capital da Bahia")
    check filtrarFontesCobertura(
      @[cidade], "viagem Salvador").len == 1
    # Desambiguador de outro sentido + contexto ausente.
    let asa = Fonte(
      titulo: "Alongamento (asa) (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Alongamento",
      trecho: "o alongamento de uma asa e a relacao " &
              "entre envergadura e corda")
    check filtrarFontesCobertura(
      @[asa], "alongamento 10 minutos").len == 0
    let rotina = Fonte(
      titulo: "Alongamento completo em 10 minutos",
      url: "https://exemplo.invalid/alongamento",
      trecho: "alongamento em menos de 10 minutos")
    check filtrarFontesCobertura(
      @[rotina], "alongamento 10 minutos").len == 1
    # Unidade apos numero nao e assunto: marmita volta.
    let marmita = Fonte(
      titulo: "Marmita (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Marmita",
      trecho: "marmitas sao porcoes de comida de " &
              "trabalhadores")
    check filtrarFontesCobertura(
      @[marmita], "marmita 1800 calorias").len == 1
    # Termo curto no titulo nao rouba o principal; o fato
    # certo e o artigo do principal.
    let jogoNim = Fonte(
      titulo: "Jogo de tabuleiro nim - YouTube",
      url: "https://www.youtube.com/watch?v=x",
      trecho: "aula de xadrez com o jogo chamado nim")
    check filtrarFontesCobertura(
      @[jogoNim], "xadrez nim").len == 0
    let xadrez = Fonte(
      titulo: "Xadrez (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Xadrez",
      trecho: "xadrez e um jogo de tabuleiro estrategico")
    check filtrarFontesCobertura(
      @[xadrez], "xadrez nim").len == 1
    # Assunto composto de termos longos segue reprovando
    # titulo de 1 palavra (ciclo 145 nao regrediu).
    let compras = Fonte(
      titulo: "Compras (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Compras",
      trecho: "compras e a aquisicao de bens")
    check filtrarFontesCobertura(
      @[compras], "lista de compras").len == 0
    # Variacoes: nome proprio no inicio da consulta e
    # parenteses descritivo com 2+ termos do assunto.
    check filtrarFontesCobertura(
      @[cidade], "Salvador viagem").len == 1
    let nimLang = Fonte(
      titulo: "Nim (linguagem de programacao) (Wikipedia pt)",
      url: "https://pt.wikipedia.org/wiki/Nim",
      trecho: "Nim e uma linguagem de programacao compilada")
    check filtrarFontesCobertura(
      @[nimLang], "nim linguagem programacao").len == 1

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

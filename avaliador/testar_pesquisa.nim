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
      "monte um plano de estudo de matematica para o ENEM em " &
      "30 dias") == "plano estudo matematica ENEM 30 dias"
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
    check termosEspecificos("plano estudo matematica ENEM 30 dias").len == 0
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
      url: "https://exemplo.invalid/corrida",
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

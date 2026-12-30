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

import std/[os, osproc, strutils, sequtils, json, uri, unicode, times,
            monotimes, algorithm]
import avaliar_prompt  # lista unica de termos vagos (consultaDoPedido)
import ambiente        # base do cache por sistema (LOCALAPPDATA no Windows)

const TetoPesquisaSegundos* = 45
  ## Teto TOTAL de espera de uma pesquisa (padrao): todas as
  ## tentativas (curl->wget, outro mercado, paginas do nivel
  ## profunda, Wikipedia pt/en) dividem o mesmo orcamento. Antes
  ## cada download tinha 30 s proprios (curl + wget = 60 s) e o
  ## nivel profunda somava 13 downloads: pior caso ~13 min.
const MaxTimeoutPesquisaSegundos* = 120
  ## Maior --timeout-pesquisa aceito: configurar nao vira travar.
const MargemParedeSegundos* = 1
  ## Margem declarada alem do teto: o teto limita a espera de
  ## rede; o tempo de parede do processo soma partida do CLI/
  ## curl, parse, gravar cache e imprimir. Contrato: parede
  ## <= teto + 1 s (medido: teto 3 s -> 3019 ms, teto 2 s ->
  ## 2024 ms, ou seja +19/+24 ms de partida/encerramento).
const ToleranciaRelogioSegundos* = 300.0
  ## Folga de relogio do cache: gravado_em ate 5 min no futuro
  ## e aceito (relogios de maquinas diferentes); alem disso o
  ## cache e miss, nao "fresco para sempre".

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

proc termosConsulta(pedido: string): seq[string] =
  ## Termos do assunto: pedido sem verbo imperativo, stopword pt/en
  ## nem formato de entrega. Vazio = pedido sem assunto pesquisavel.
  const fora = ["faca", "faz", "crie", "cria", "criar", "monte", "monta",
    "montar", "construa", "constroi", "construir", "implemente",
    "implementa", "implementar", "quero", "preciso",
    "gostaria", "desenvolva", "desenvolve", "desenvolver", "gere", "gera",
    "gerar", "escreva", "escreve", "planeje", "planeja", "planejar",
    # Ciclo 56 (uso real): "escolha um celular Samsung Galaxy A55"
    # e "abra uma barbearia" mantinham o verbo na consulta e a
    # Wikipedia devolvia a definicao de "Escolha" como fato.
    "escolha", "escolhe", "escolher", "abra", "abre", "abrir",
    "compre", "comprar", "ache", "achar", "encontre", "encontrar",
    "sugira", "sugerir", "recomende", "recomendar", "organize",
    "organizar", "prepare", "preparar", "calcule", "calcular",
    "compare", "comparar", "analise", "analisar", "revise",
    "revisar", "corrija", "corrigir", "melhore", "melhorar",
    "atualize", "atualizar", "instale", "instalar", "configure",
    "configurar", "venda", "vender", "alugue", "alugar",
    "contrate", "contratar", "estude", "estudar",
    "make", "create", "build", "implement", "write", "generate",
    "please", "por", "favor", "um", "uma", "uns", "umas", "o", "a",
    "os", "as", "de", "do", "da", "dos", "das", "para", "pra", "com",
    "em", "no", "na", "nos", "nas", "ao", "aos", "e", "que", "me",
    "ate",
    "the", "an", "of", "for", "to", "with", "in", "on", "and"]
  # Formato da entrega nao e assunto: "video de tenis de corrida"
  # pesquisa "tenis corrida" (com "video", a Wikipedia pt devolve
  # "Jogo eletronico" e o Bing, plataforma de streaming). So cai o
  # formato seguido de de/do/da/sobre com assunto depois dele;
  # "editor de video" e "video game" mantem o termo.
  const formatos = ["video", "foto", "fotografia", "imagem", "desenho",
                    "musica", "audio", "roteiro"]
  let palavras = strutils.splitWhitespace(pedido)
  var formatoFora: seq[int] = @[]
  for i in 0 ..< palavras.len - 1:
    let atual = semAcento(palavras[i].strip(
      chars = {'.', ',', ';', ':', '!', '?', '"', '\'', '(', ')'}))
    let proxima = semAcento(palavras[i + 1].strip(
      chars = {'.', ',', ';', ':', '!', '?', '"', '\'', '(', ')'}))
    if atual in formatos and
       proxima in ["de", "do", "da", "dos", "das", "sobre"]:
      var assuntoDepois = 0
      for j in i + 2 ..< palavras.len:
        let w = semAcento(palavras[j].strip(
          chars = {'.', ',', ';', ':', '!', '?', '"', '\'', '(', ')'}))
        if w.len > 0 and w notin fora: inc assuntoDepois
      if assuntoDepois >= 1: formatoFora.add(i)
  for i, palavra in palavras:
    if i in formatoFora: continue
    let limpa = palavra.strip(chars = {'.', ',', ';', ':', '!', '?',
                                       '"', '\'', '(', ')'})
    if limpa.len > 0 and semAcento(limpa) notin fora:
      result.add(limpa)

proc limparConsulta*(pedido: string): string =
  ## Pedido curto vira consulta do assunto: tira verbo imperativo e
  ## stopword pt/en ("faca um Uno 94" -> "Uno 94"). Pesquisar a frase
  ## inteira traz lixo (Facebook, FACA). Sem termo de assunto,
  ## devolve o pedido original (quem pesquisa barra antes com
  ## temAssuntoConsulta: "faca um" nao vira busca).
  let termos = termosConsulta(pedido)
  if termos.len == 0: pedido.strip() else: termos.join(" ")

proc temAssuntoConsulta*(consulta: string): bool =
  ## False p/ consulta vazia, so stopword/verbo ("faca um",
  ## "de a o para") ou so pontuacao: buscar isso e buscar lixo.
  for termo in termosConsulta(consulta):
    for c in termo:
      if c.isAlphaNumeric or c.ord >= 128: return true
  false

proc exigirAssunto(consulta: string) =
  if not temAssuntoConsulta(consulta):
    raise newException(ValueError,
      "Consulta de pesquisa sem assunto (vazia ou so stopwords): '" &
      consulta.strip() & "'. Informe o assunto, ex.: " &
      "--pesquisa \"bicicleta aro 29\"")

proc consultaDoPedido*(texto: string): string =
  ## Assunto de um pedido EXISTENTE (check/refine --pesquisa sem
  ## valor): a linha da VISAO, ou a primeira linha util, limpa com
  ## limparConsulta. "[VISAO] monte uma bicicleta aro 29" ->
  ## "bicicleta aro 29". Cabecalho de secao, referencia citada e
  ## sugestao nao sao assunto; "[VISAO] Pedido original" (molde do
  ## refine) aponta p/ a linha seguinte. Max. 10 termos do
  ## assunto (depois de limpar verbo/stopword): VISAO longa com
  ## metrica nao vira consulta inteira, mas o teto nao come a
  ## quantidade do fim ("...para 12 pessoas com 300g de farinha"
  ## cortava em 10 palavras brutas e perdia "300g farinha";
  ## "...5000 reais em 7 dias" perdia "7 dias", ciclo 55).
  const cabecalhos = ["prioridades", "restricoes", "alvo", "escopo",
    "interfaces", "verificacao", "pronto quando", "entregas",
    "ambiente", "fixo"]
  var candidato = ""
  for linha in texto.splitLines():
    let t = linha.strip()
    if t.len == 0: continue
    let baixa = semAcento(t)
    if baixa.startsWith("# referencia") or
       baixa.startsWith("# sugestao"): continue
    if baixa.startsWith("[visao]") or baixa.startsWith("visao]") or
       baixa.startsWith("visao:") or baixa == "visao":
      var resto = t
      let fecha = t.find(']')
      if fecha >= 0: resto = t[fecha + 1 .. ^1]
      elif ':' in t: resto = t[t.find(':') + 1 .. ^1]
      else: resto = ""
      resto = resto.strip()
      if resto.len > 0 and semAcento(resto) != "pedido original":
        candidato = resto
        break
      continue  # o assunto esta na proxima linha util
    var ehCabecalho = false
    for cab in cabecalhos:
      if baixa.startsWith(cab): ehCabecalho = true
    if ehCabecalho: continue
    candidato = t
    break
  candidato = candidato.strip(chars = {'#', '-', '*', ' '})
  var palavras = strutils.splitWhitespace(candidato)
  # Adjetivo vago nao e assunto: "bicicleta aro 29 rapida" pesquisa
  # "bicicleta aro 29" (lista unica do avaliador, sem duplicar).
  var vagos: seq[string] = @[]
  for t in TermosVagosLista: vagos.add(semAcento(t))
  palavras = palavras.filterIt(
    semAcento(it.strip(chars = {'.', ',', ';', ':', '!', '?'})) notin vagos)
  if palavras.len == 0: return ""
  # Teto DEPOIS da limpeza: 10 termos do assunto, nao 10 palavras
  # brutas contando verbo/stopword (ciclo 55, ver acima).
  var termos = strutils.splitWhitespace(limparConsulta(palavras.join(" ")))
  if termos.len > 10: termos = termos[0 ..< 10]
  termos.join(" ")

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

proc agoraMonotonico*(): float =
  ## Relogio monotonico em segundos p/ prazos de espera: pulo do
  ## relogio de parede (NTP, ajuste manual, fuso) nao estica nem
  ## encurta o teto da pesquisa. O timestamp gravado no cache
  ## continua epochTime (precisa sobreviver ao processo e ser
  ## comparavel entre maquinas, com a tolerancia de 5 min).
  getMonoTime().ticks.float / 1_000_000_000.0

proc restanteSegundos*(prazo: float, agora = agoraMonotonico()): float =
  ## Orcamento que sobra ate o prazo (0 = esgotado). Puro, testavel.
  max(0.0, prazo - agora)

proc fmtSegundos(x: float): string =
  formatFloat(x, ffDecimal, 3)

proc baixar*(url: string,
             prazo = agoraMonotonico() + TetoPesquisaSegundos.float): string =
  ## curl/wget do sistema (padrao bpe.nim), dentro do prazo TOTAL
  ## da pesquisa: cada tentativa recebe so o que sobra do teto, e
  ## timeout do curl nao dobra via wget (wget so entra se o curl
  ## faltar ou falhar rapido, com o restante). Prazo esgotado:
  ## erro claro imediato, sem comecar tentativa nova.
  if restanteSegundos(prazo) <= 0.05:
    raise newException(IOError,
      "Tempo limite da pesquisa esgotado (teto total de espera); " &
      "nao busquei: " & url)
  let tmp = getTempDir() / ("corretor-cego-pesquisa-" &
                            sufixoTmpUnico() & ".xml")
  defer:
    if fileExists(tmp): removeFile(tmp)
  # Silencia o "curl: not found" do shell: quem avisa e a CLI.
  const calaShell = when defined(windows): " 2>nul" else: " 2>/dev/null"
  # No Windows, execCmd com programa ausente levanta OSError
  # ("File not found.") em vez de devolver codigo: sem este
  # tratamento o wget nem era tentado e o aviso final perdia a
  # mensagem clara. Ausente = tentativa falhada, segue o fluxo.
  proc tentar(comando: string): int =
    try: execCmd(comando)
    except OSError: -1
  let sobra = restanteSegundos(prazo)
  let curl = "curl -fsL -s --max-time " & fmtSegundos(sobra) &
             " --connect-timeout " & fmtSegundos(min(sobra, 10.0)) &
             " -A " & quoteShell(UserAgent) &
             " -o " & quoteShell(tmp) & " " & quoteShell(url) & calaShell
  if tentar(curl) == 0 and fileExists(tmp) and getFileSize(tmp) > 0:
    return readFile(tmp)
  if restanteSegundos(prazo) <= 0.05:
    raise newException(IOError,
      "Tempo limite da pesquisa esgotado esperando a fonte: " & url)
  # wget com --tries=1: o padrao dele (20 tentativas) multiplicava
  # a espera. Timeout inteiro p/ baixo: nunca passa do prazo.
  let sobraWget = int(restanteSegundos(prazo))
  if sobraWget >= 1:
    if fileExists(tmp): removeFile(tmp)
    let wget = "wget -q --tries=1 --timeout=" & $sobraWget &
               " --user-agent=" & quoteShell(UserAgent) &
               " -O " & quoteShell(tmp) & " " & quoteShell(url) & calaShell
    if tentar(wget) == 0 and fileExists(tmp) and getFileSize(tmp) > 0:
      return readFile(tmp)
  if restanteSegundos(prazo) <= 0.05:
    raise newException(IOError,
      "Tempo limite da pesquisa esgotado esperando a fonte: " & url)
  raise newException(IOError,
    "Nao foi possivel buscar na internet (precisa de curl ou wget e rede): " & url)

proc pesquisar*(consulta: string, maximo = 5, mercado = "en-US",
                prazo = agoraMonotonico() + TetoPesquisaSegundos.float):
    seq[Fonte] =
  ## Busca real no Bing RSS. Levanta IOError sem rede; seq vazia se
  ## a busca nao retornar itens. Consulta sem assunto: ValueError
  ## antes de tocar a rede.
  exigirAssunto(consulta)
  let url = "https://www.bing.com/search?q=" & encodeUrl(consulta) &
            "&format=rss&mkt=" & encodeUrl(mercado)
  parseRss(baixar(url, prazo), maximo)

proc parseDdgLite*(html: string, maximo = 5): seq[Fonte] =
  ## DuckDuckGo lite -> fontes (puro, sem rede). Fallback quando o
  ## Bing RSS devolve so lixo p/ consulta pt ("treino academia
  ## iniciantes" vira brilho de tela do Windows nos dois mercados
  ## e o filtro esvazia): o lite acha o tema em pt. URL real sai
  ## do parametro uddg do link de redirecionamento.
  var resto = html
  while result.len < maximo:
    let posLink = resto.find("result-link")
    if posLink < 0: break
    let iniHref = resto.rfind("href=", 0, posLink)
    let fimTitulo = resto.find("</a>", posLink)
    if iniHref < 0 or fimTitulo < 0: break
    let href = resto[iniHref ..< posLink]
    var url = ""
    let posUddg = href.find("uddg=")
    if posUddg >= 0:
      var codificada = href[posUddg + 5 .. ^1]
      let fimParam = codificada.find("&amp;")
      if fimParam >= 0: codificada = codificada[0 ..< fimParam]
      codificada = codificada.strip(chars = {'"', '\'', ' '})
      url = decodeUrl(codificada)
    let iniTitulo = resto.find(">", posLink)
    if iniTitulo < 0: break
    let titulo = limparTexto(resto[iniTitulo + 1 ..< fimTitulo])
    var trecho = ""
    let posSnippet = resto.find("result-snippet", fimTitulo)
    if posSnippet >= 0:
      let iniSnippet = resto.find(">", posSnippet)
      let fimSnippet = resto.find("</td>", posSnippet)
      if iniSnippet >= 0 and fimSnippet > iniSnippet:
        trecho = limparTexto(resto[iniSnippet + 1 ..< fimSnippet])
    if titulo.len > 0 and url.startsWith("http"):
      result.add(Fonte(titulo: titulo, url: url, trecho: trecho))
    resto = resto[fimTitulo + 4 .. ^1]

proc pesquisarDdg*(consulta: string, maximo = 5,
                   prazo = agoraMonotonico() +
                     TetoPesquisaSegundos.float): seq[Fonte] =
  exigirAssunto(consulta)
  parseDdgLite(baixar("https://lite.duckduckgo.com/lite/?q=" &
                      encodeUrl(consulta), prazo), maximo)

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

proc tokensRelevancia(s: string): seq[string] =
  ## Palavras sem acento/caixa, pontuacao vira separador: casa termo
  ## inteiro ("video" nao casa "videojogo", "aro" nao casa "caro").
  ## Plural simples cai dos dois lados ("aros" casa "aro").
  var limpo = ""
  for c in semAcento(s):
    limpo.add(if c.isAlphaNumeric or c.ord >= 128: c else: ' ')
  for t in strutils.splitWhitespace(limpo):
    result.add(if t.len > 3 and t.endsWith("s"): t[0 ..< t.len - 1]
               else: t)

proc termosRelevancia(consulta: string): seq[string] =
  for t in tokensRelevancia(limparConsulta(consulta)):
    if t.len >= 2 and t notin result: result.add(t)

const TermosGenericosAssunto = ["detalhado", "detalhada", "completo",
  "completa", "simples", "rapido", "rapida", "facil", "novo",
  "nova", "melhor", "programa", "aplicativo", "sistema",
  "plano", "resumo", "receita", "roteiro", "controle", "orcamento",
  # Ciclo 56 (uso real): palavra de dinheiro/formato virava o
  # termo principal (mais longa) e o artigo de definicao entrava
  # como fato -- "investimento" na barbearia (profunda) e
  # "escolha" no celular Galaxy A55, igual "orcamento" no 55.
  "investimento", "preco", "valor", "custo", "reais", "real",
  "dinheiro", "escolha", "estudo", "negocio", "empresa",
  # Ciclo 57 (uso real): possessivo e unidade de medida contavam
  # como cobertura do assunto -- "dieta meu cachorro 5 anos 12
  # kg" aceitou dieta humana p/ emagrecer (dieta + kg no titulo)
  # como fato do leve, sem mencionar cachorro. Unidade/idade/
  # possessivo nao provam assunto, igual numero solto.
  "meu", "minha", "meus", "minhas", "kg", "grama", "quilograma",
  "litro", "ml", "cm", "mm", "km", "min", "minuto", "hora",
  "dia", "semana", "mes", "mese", "ano", "polegada",
  # Ciclo 59 (uso real): comodo e tipo de imovel contavam como
  # cobertura do assunto -- "mudanca apartamento 3 quartos sala
  # cozinha banheiro 2 dias" aceitou planta de apartamento e
  # anuncio de aluguel nas referencias (apartamento + quartos
  # no titulo), sem mencionar mudanca. Comodo/imovel e
  # contexto e tamanho do servico, nao o servico; sem termo de
  # servico no pedido, o fallback por letras mantem o imovel
  # como assunto ("apartamento 3 quartos" acha aluguel).
  "apartamento", "quarto", "sala", "cozinha", "banheiro",
  # Ciclo 60 (uso real): "aquecimento solar 200 litros casa 4
  # pessoas 8000 reais" voltou sem fonte embora a pesquisa
  # trouxesse o kit certo -- casa/pessoas/reais depois da
  # quantidade viravam termo obrigatorio (termosObrigatorios
  # so exclui generico) e derrubavam a fonte do assunto, e
  # anuncio so de casa/pessoas/reais entrava provado pelo
  # contexto. Casa e imovel (ciclo 59), pessoa e quantidade
  # e "reai" e o token de "reais" sem o plural, que nunca
  # casava com o generico "reais" acima.
  "casa", "pessoa", "reai",
  # Ciclo 61 (uso real): definicao generica "Pagamento
  # (Wikipedia pt)" entrou nas referencias da loja virtual
  # provada so por "pagamento" -- palavra de dinheiro, igual
  # orcamento/investimento acima; quem prova a loja e
  # loja/virtual/pix/roupa, nao o conceito de pagamento.
  "pagamento",
  # Ciclo 62 (uso real): podcast "12 episodios sobre
  # futebol brasileiro" trouxe como fato do ESCOPO
  # "Brasileiros (Wikipedia pt)" (Constituicao) -- a
  # palavra mais longa virava termo principal e o titulo
  # casava. Adjetivo de nacionalidade e contexto, igual
  # casa/pagamento; quem prova e podcast/episodio/futebol.
  # Sem outro termo de assunto, o fallback por letras
  # mantem "brasileiros" como assunto da busca. Com ele
  # fora, "episodio" virava o principal e o fato virou
  # "Lista de filmes e episodios da Turma da Monica" --
  # episodio e formato/contagem (igual serie), nao prova
  # podcast nem futebol.
  "brasileiro", "brasileira", "episodio",
  # Ciclo 63 (uso real): "energia solar casa 4 pessoas
  # conta luz 600 reais mes" (leve) trouxe como fato a
  # definicao de fisica "Energia (Wikipedia es)" --
  # "energia" e a palavra mais longa e virava o termo
  # principal, casando o titulo; quem prova o assunto e
  # solar/conta/luz, nao o conceito de energia (igual
  # pagamento, ciclo 61). E "aula piano online" trouxe
  # teclado da marca AULA provado so por "aula" -- aula
  # e formato (igual episodio, ciclo 62), quem prova e
  # piano/online. No mesmo pedido, "8 anos 2 vezes
  # semana" fazia "veze" (token de "vezes" sem o plural)
  # virar termo obrigatorio depois da unidade e derrubar
  # a fonte certa de piano -- frequencia e contexto,
  # igual semana/mes acima. Sem outro termo de assunto,
  # o fallback por letras mantem energia/aula como
  # assunto da busca.
  "energia", "aula", "vez", "veze",
  # Ciclo 64 (uso real): "food truck hamburguer cardapio
  # 8 itens 100 lanches dia" (autonomo) voltou sem fonte
  # embora a consulta curta achasse cardapio de food
  # truck -- no mercado en-US o Bing devolveu so a
  # definicao "Food (Wikipedia en)" e restaurante de
  # Phoenix, provados so pela palavra "food", e fonte
  # fraca na lista bloqueia a retentativa no outro
  # mercado (buscarFontesBase so retenta se o filtro
  # esvaziar). "food" e comida em geral, nao prova
  # food truck; quem prova e truck/hamburguer/cardapio.
  # Sem outro termo de assunto, o fallback por letras
  # mantem "food" como assunto da busca.
  "food"]
  ## Formato/adjetivo do pedido, nao assunto: "plano" casando com
  ## "Plano, Texas" nao prova nada sobre o aquario (ciclo 54) e
  ## "orcamento" casando com o artigo de definicao da Wikipedia
  ## nao prova nada sobre a viagem p/ Lisboa (ciclo 55).

proc termosAssunto(termos: seq[string]): seq[string] =
  ## Termos com letra fora os genericos: a cobertura que conta.
  ## Numero sozinho nunca conta ("40" em pagina qualquer nao e
  ## cobertura do assunto) e generico sozinho tambem nao.
  for t in termos:
    if t.anyIt(it.isAlphaAscii) and t notin TermosGenericosAssunto:
      result.add(t)

proc termosObrigatorios*(consulta: string): seq[string] =
  ## Termo raro depois de numero+unidade e o assunto especifico
  ## que nao pode cair da consulta nem da fonte: "aquario 40
  ## litros pra betta" -> betta (a parcial da Wikipedia descartava
  ## o betta e trazia aquario generico/AquaRio, ciclo 54);
  ## "alongamento 10 min" nao tem termo depois da unidade.
  const unidades = ["litro", "ml", "mililitro", "l", "kg", "g",
    "grama", "cm", "mm", "metro", "km", "min", "minuto", "hora",
    "dia", "semana", "mes", "ano", "polegada", "pol", "watt", "w",
    "volt", "v", "ampere", "hz", "gb", "mb", "tb"]
  let toks = tokensRelevancia(limparConsulta(consulta))
  for i in 0 ..< toks.len - 2:
    if toks[i].len > 0 and toks[i].allIt(it.isDigit) and
       toks[i + 1] in unidades:
      for t in toks[i + 2 .. ^1]:
        if t.len >= 2 and t.anyIt(it.isAlphaAscii) and
           t notin TermosGenericosAssunto and t notin result:
          result.add(t)
      break

proc acertos(f: Fonte, termos: seq[string]):
    tuple[titulo, trecho, letras, assunto, tituloAssunto: int] =
  ## Termos distintos da consulta no titulo/trecho; `letras` conta
  ## so termo com letra (numero solto, ex. "29", nao prova
  ## assunto) e `assunto` exclui tambem o generico ("plano").
  let tit = tokensRelevancia(f.titulo)
  let tre = tokensRelevancia(f.trecho)
  for t in termos:
    let noTitulo = t in tit
    let noTrecho = t in tre
    if noTitulo: inc result.titulo
    if noTrecho: inc result.trecho
    if (noTitulo or noTrecho) and t.anyIt(it.isAlphaAscii):
      inc result.letras
      if t notin TermosGenericosAssunto:
        inc result.assunto
        if noTitulo: inc result.tituloAssunto

proc casaObrigatorios(f: Fonte, consulta: string): bool =
  ## Sem termo obrigatorio, sempre casa; com ele ("betta"), a
  ## fonte tem que menciona-lo no titulo ou no trecho.
  let obrigatorios = termosObrigatorios(consulta)
  if obrigatorios.len == 0: return true
  let toks = tokensRelevancia(f.titulo & " " & f.trecho)
  obrigatorios.anyIt(it in toks)

proc filtrarFontesIrrelevantes*(fontes: seq[Fonte],
                                consulta: string): seq[Fonte] =
  ## Fora fonte sem termo do assunto em titulo/trecho:
  ## "bicicleta aro 29" no Bing en-US devolveu 5/5 paginas da lei
  ## de dados da Indonesia, e "plano aquario 40 litros betta"
  ## trazia "Plano, Texas" casando so o generico "plano" + o
  ## numero 40 (ciclo 54). Sem consulta, nao filtra.
  let termos = termosRelevancia(consulta)
  if termos.len == 0: return fontes
  let temAssunto = termosAssunto(termos).len > 0
  for f in fontes:
    let a = f.acertos(termos)
    if (if temAssunto: a.assunto >= 1 else: a.letras >= 1) and
       f.casaObrigatorios(consulta):
      result.add(f)

proc termosComLetra(termos: seq[string]): int =
  for t in termos:
    if t.anyIt(it.isAlphaAscii): inc result

proc mencionaEspecificoTexto(texto, consulta: string): bool
  # Definida abaixo, com os termos especificos (ciclo 19).

proc termoPrincipal*(termos: seq[string]): string =
  ## Termo mais longo fora os genericos: assunto provavel do
  ## pedido ("temporizador cozinha nim" -> temporizador, nao
  ## cozinha; "resumo detalhado livro dom casmurro" -> casmurro,
  ## detalhado e generico; "plano marketing loja roupas" ->
  ## marketing, nao roupas).
  for t in termos:
    if t notin TermosGenericosAssunto and t.len > result.len:
      result = t
  if result.len == 0 and termos.len > 0: result = termos[^1]

proc relevanteParaEscopo(f: Fonte, termos: seq[string],
                         consulta = ""): bool =
  ## Fato do ESCOPO exige titulo do assunto e cobertura do pedido:
  ## com 2+ termos (com letra), a fonte cobre 2+ deles. "Python
  ## (Wikipedia pt)" nao entra em "servidor http nim", "Jogo
  ## eletronico" nem "Tenis de mesa" entram em "tenis corrida" e
  ## definicao generica de "Bicicleta" nao entra em "bicicleta aro
  ## 29" (entra a que fala do aro). ESCOPO sem fato e melhor que
  ## fato de outro assunto ou generico demais p/ parametrizar.
  ## Excecao do termo especifico: frase com o ano/aro no trecho +
  ## termo do assunto ja prova relevancia, mesmo sem cobrir o 2o
  ## termo ("Bicicleta" es com "ruedas de 29 pulgadas" p/
  ## "bicicleta aro 29": falta "aro", sobra especificidade).
  ## Numero sozinho nao conta como cobertura e generico ("plano")
  ## tambem nao: "Plano, Texas" com "40" no trecho fica fora de
  ## "plano aquario 40 litros betta", e aquario generico sem
  ## "betta" (termo obrigatorio) tambem (ciclo 54).
  if termos.len == 0: return true
  if consulta.len > 0 and not f.casaObrigatorios(consulta):
    return false
  let a = f.acertos(termos)
  let assunto = termosAssunto(termos)
  let principal = termoPrincipal(termos)
  let principalCasa = principal.len > 0 and principal in
    tokensRelevancia(f.titulo & " " & f.trecho)
  if consulta.len > 0 and a.titulo >= 1 and a.assunto >= 1 and
     (a.assunto >= 2 or principalCasa or
      termosObrigatorios(consulta).len > 0) and
     mencionaEspecificoTexto(f.trecho, consulta):
    return true
  # Wikipedia com o termo principal no titulo e o assunto, mesmo
  # cobrindo 1 termo so ("Tecnica pomodoro" p/ "relogio pomodoro
  # nim"; "Portal do Servidor" nao tem "http" no titulo).
  if f.ehWikipedia and a.assunto >= 1:
    if principal.len >= 5 and
       principal in tokensRelevancia(f.titulo):
      return true
  # Termo obrigatorio no titulo e o assunto, mesmo cobrindo 1
  # termo so: artigo "Betta" entra p/ "aquario 40 litros betta"
  # mesmo sem citar aquario/litros no trecho (ciclo 54).
  if consulta.len > 0 and a.assunto >= 1 and
     termosObrigatorios(consulta).anyIt(
       it in tokensRelevancia(f.titulo)):
    return true
  let cobertura = if assunto.len > 0: a.assunto else: a.letras
  let minimo = if (if assunto.len > 0: assunto.len
                   else: termosComLetra(termos)) >= 2: 2 else: 1
  cobertura >= minimo and (a.titulo >= 1 or a.trecho >= 2)

proc dominioFonte*(url: string): string =
  ## Host da URL p/ deduplicar: sem esquema, www, porta nem
  ## caminho ("https://www.exemplo.com/a" e
  ## "http://exemplo.com:8080/b" sao o mesmo dominio;
  ## pt.wikipedia.org e en.wikipedia.org sao hosts distintos).
  var resto = url.strip().toLowerAscii()
  let esquema = resto.find("://")
  if esquema >= 0: resto = resto[esquema + 3 .. ^1]
  let arroba = resto.rfind('@')
  if arroba >= 0 and (resto.find('/') < 0 or
                      arroba < resto.find('/')):
    resto = resto[arroba + 1 .. ^1]
  var fim = resto.len
  for sep in ['/', '?', '#', ':']:
    let pos = resto.find(sep)
    if pos >= 0 and pos < fim: fim = pos
  result = resto[0 ..< fim].strip(chars = {'.'})
  if result.startsWith("www."): result = result[4 .. ^1]
  if result.len == 0: result = url.strip().toLowerAscii()

proc pontuarFonte(f: Fonte, termos: seq[string],
                  consulta: string): int =
  ## Melhor fonte do dominio: cobertura do assunto, titulo do
  ## assunto, frase especifica no trecho e Wikipedia pesam;
  ## tamanho do trecho so desempata (teto p/ nao premiar verboso).
  let a = f.acertos(termos)
  result = a.assunto * 10 + a.tituloAssunto * 5 +
    min(f.trecho.len, 300) div 25
  if f.ehWikipedia: result += 8
  if consulta.len > 0 and
     mencionaEspecificoTexto(f.trecho, consulta):
    result += 12

proc dedupeFontesDominio*(fontes: seq[Fonte],
                          consulta = ""): seq[Fonte] =
  ## Uma fonte por dominio no ESCOPO/referencias (ciclo 54): o
  ## mesmo site repetido nao vira 3 fatos nem 3 referencias.
  ## Fica a melhor do dominio (pontuarFonte), na posicao em que
  ## o dominio apareceu primeiro; empate fica a primeira.
  let termos = termosRelevancia(consulta)
  var dominios: seq[string] = @[]
  var pontos: seq[int] = @[]
  for f in fontes:
    let dominio = dominioFonte(f.url)
    let p = f.pontuarFonte(termos, consulta)
    let pos = dominios.find(dominio)
    if pos < 0:
      dominios.add(dominio)
      pontos.add(p)
      result.add(f)
    elif p > pontos[pos]:
      pontos[pos] = p
      result[pos] = f

proc ehNumero(t: string): bool =
  t.len > 0 and t.allIt(it.isDigit)

proc contemFrase(tokens, frase: seq[string]): bool =
  if frase.len == 0 or frase.len > tokens.len: return false
  for i in 0 .. tokens.len - frase.len:
    if tokens[i ..< i + frase.len] == frase: return true
  false

proc frasesEspecificas(consulta: string): seq[seq[string]] =
  ## Alternativas do termo especifico (numerico) da consulta, da
  ## mais especifica p/ a mais solta: "Uno 94" -> 1994, 94;
  ## "bicicleta aro 29" -> aro 29, 29 polegadas, 29 pol, 29er, 29;
  ## "Fiat Uno 1994" -> 1994, 94. Ano curto so expande de 70..99
  ## ("iphone 15" nao vira 2015; 15 continua termo especifico) e
  ## numero depois de aro/tamanho e medida, nao ano. Numero de
  ## QUANTIDADE nao e termo especifico: "12 pessoas", "5000
  ## reais", "300g", "60kg" sao quanto, nao modelo/ano/medida --
  ## tratar como especifico disparava busca complementar "ficha
  ## tecnica" e aviso falso de fato generico mesmo com fonte
  ## trazendo "R$ 5.000" (ciclo 55). Sem numero, vazio: pedido
  ## sem termo especifico nao ganha busca nova.
  let palavras = strutils.splitWhitespace(limparConsulta(consulta))
  var norm: seq[seq[string]] = @[]
  for p in palavras: norm.add(tokensRelevancia(p))
  proc por(i: int): string =
    if i >= 0 and i < norm.len and norm[i].len == 1: norm[i][0]
    else: ""
  # Unidade de quantidade logo depois do numero (token ja sem
  # plural: pessoas->pessoa, reais->reai, dias->dia): o numero
  # e quanto, nao modelo/ano. "polegada/pol" ficam fora: medida
  # de aro continua especifica (tratada abaixo).
  const unidadesQuantidade = ["pessoa", "reai", "real", "dia",
    "semana", "mese", "mes", "ano", "hora", "minuto", "min",
    "segundo", "litro", "ml", "mililitro", "kg", "g", "grama",
    "cm", "mm", "metro", "km", "watt", "w", "volt", "v",
    "ampere", "hz", "gb", "mb", "tb", "unidade", "fatia",
    "xicara", "colher", "dose", "serie", "repeticao", "repeticoe",
    # Ciclo 61 (uso real): "1800 calorias" (marmita) e "50
    # produtos" (loja) viravam termo especifico, com aviso de
    # limite falso e busca complementar -- caloria e produto
    # sao quantidade (quanto), igual pessoa/reais/litro; nao
    # modelo/ano/medida como 12000 BTU, Uno 94 ou aro 29.
    "caloria", "produto"]
  # Unidade colada no numero ("300g", "60kg", "10min"): idem.
  # "29er" (sufixo er) e "rx6600" (letra antes) continuam modelo.
  const unidadesColadas = ["g", "kg", "mg", "ml", "l", "cm",
    "mm", "m", "km", "min", "h", "w", "v", "hz", "gb", "mb", "tb"]
  proc ehQuantidadeColada(t: string): bool =
    var i = 0
    while i < t.len and t[i].isDigit: inc i
    i > 0 and i < t.len and t[i .. ^1] in unidadesColadas
  for i, toks in norm:
    var novas: seq[seq[string]] = @[]
    if toks.len == 1 and ehNumero(toks[0]):
      let n = toks[0]
      let antes = por(i - 1)
      let depois = por(i + 1)
      if depois in unidadesQuantidade:
        discard  # quantidade ("12 pessoas"): sem frase especifica
      elif antes in ["aro", "tamanho", "medida"] or
         depois in ["polegada", "pol"]:
        if antes == "aro": novas.add(@["aro", n])
        novas.add(@[n, "polegada"])
        novas.add(@[n, "pol"])
        novas.add(@[n & "er"])
        novas.add(@[n])
      elif n.len == 4:
        var ano = 0
        try: ano = parseInt(n)
        except ValueError: discard
        if ano >= 1900 and ano <= 2099:
          novas.add(@[n])
          novas.add(@[n[2 .. 3]])
        else:
          novas.add(@[n])
      elif n.len == 2:
        var valor = 0
        try: valor = parseInt(n)
        except ValueError: discard
        if valor >= 70:
          novas.add(@["19" & n])
        novas.add(@[n])
      elif n.len >= 3:
        novas.add(@[n])
      # Numero de 1 digito solto ("iphone 5") e fraco demais p/
      # provar especificidade em frase qualquer: fora (limite).
    elif toks.len >= 2 and toks.anyIt(it.anyIt(it.isDigit)):
      # "2.4", "1.0", "rx-6600": a frase inteira e o termo.
      # "5.000 reais" e quantidade com separador de milhar: fora.
      if por(i + 1) notin unidadesQuantidade:
        novas.add(toks)
    elif toks.len == 1 and toks[0].anyIt(it.isDigit) and
         toks[0].anyIt(it.isAlphaAscii):
      if not ehQuantidadeColada(toks[0]):
        novas.add(toks)  # "29er", "rx6600", "a320"; "300g" nao
    for frase in novas:
      if frase notin result: result.add(frase)

proc termosEspecificos*(consulta: string): seq[string] =
  ## Termos especificos legiveis ("1994", "94" / "aro 29",
  ## "29 polegadas", "29"); vazio sem numero na consulta.
  for frase in frasesEspecificas(consulta):
    # Token interno sem plural ("polegada") volta ao legivel.
    result.add(frase.mapIt(
      if it == "polegada": "polegadas" else: it).join(" "))

proc mencionaEspecificoTexto(texto, consulta: string): bool =
  let tokens = tokensRelevancia(texto)
  for frase in frasesEspecificas(consulta):
    if contemFrase(tokens, frase): return true
  false

proc mencionaEspecifico*(f: Fonte, consulta: string): bool =
  ## Titulo ou trecho menciona o termo especifico da consulta.
  mencionaEspecificoTexto(f.titulo, consulta) or
    mencionaEspecificoTexto(f.trecho, consulta)

proc temFraseEspecifica*(fontes: seq[Fonte], consulta: string): bool =
  ## Alguma fonte traz o termo especifico no trecho (frase p/ o
  ## fato do ESCOPO). Titulo sozinho nao basta: anuncio
  ## "Bicicleta Aro 29..." com trecho de marketing generico nao
  ## parametriza nada.
  for f in fontes:
    if mencionaEspecificoTexto(f.trecho, consulta): return true
  false

proc precisaBuscaComplementar*(fontes: seq[Fonte],
                               consulta: string): bool =
  ## Ha termo especifico e nenhuma fonte traz frase com ele:
  ## cabe a 1 busca complementar. Sem termo ou ja com frase, nao
  ## busca de novo.
  frasesEspecificas(consulta).len > 0 and
    not temFraseEspecifica(fontes, consulta)

proc consultaComplementar*(consulta: string,
                           fontes: seq[Fonte] = @[]): string =
  ## Consulta especifica da busca complementar: ano curto vira
  ## longo e ganha "ficha tecnica" ("Uno 94" -> "Uno 1994 ficha
  ## tecnica"; com a Wikipedia "Fiat Uno" ja achada, o assunto
  ## enriquece p/ "Fiat Uno 1994 ficha tecnica", sem inventar
  ## marca: ela vem do titulo da fonte). Medida ganha a unidade
  ## ("bicicleta aro 29" -> "bicicleta aro 29 polegadas"). Sem
  ## termo especifico, "" (nenhuma busca complementar).
  if frasesEspecificas(consulta).len == 0: return ""
  let palavras = strutils.splitWhitespace(limparConsulta(consulta))
  var base: seq[string] = @[]
  var temAro = false
  for i, p in palavras:
    let toks = tokensRelevancia(p)
    let antes = if i > 0: tokensRelevancia(palavras[i - 1]) else: @[]
    if semAcento(p) == "aro": temAro = true
    if toks.len == 1 and ehNumero(toks[0]) and toks[0].len == 2 and
       antes != @["aro"] and antes != @["tamanho"] and
       antes != @["medida"]:
      var valor = 0
      try: valor = parseInt(toks[0])
      except ValueError: discard
      if valor >= 70:
        base.add("19" & toks[0])
        continue
    base.add(p.strip(chars = {'.', ',', ';', ':', '!', '?', '"',
                              '\'', '(', ')'}))
  if temAro and "polegada" notin tokensRelevancia(base.join(" ")):
    base.add("polegadas")
  # Assunto enriquecido pelo titulo da Wikipedia ja achada, so
  # quando o titulo contem todos os termos com letra da consulta
  # e acrescenta algum ("Fiat Uno" p/ "Uno 94"; "Roda de
  # bicicleta" nao contem "aro", nao enriquece a bicicleta).
  let letras = termosRelevancia(consulta).filterIt(
    it.anyIt(it.isAlphaAscii))
  for f in fontes:
    if not f.ehWikipedia: continue
    let tituloBase = f.titulo.split(" (Wikipedia")[0].strip()
    let titToks = tokensRelevancia(tituloBase)
    if letras.len == 0 or titToks.len <= letras.len: continue
    if not letras.allIt(it in titToks): continue
    var novo = strutils.splitWhitespace(tituloBase)
    for palavra in base:
      let toks = tokensRelevancia(palavra)
      if toks.len > 0 and not toks.allIt(it in titToks) and
         palavra notin novo:
        novo.add(palavra)
    base = novo
    break
  if not temAro and "ficha" notin tokensRelevancia(base.join(" ")):
    base.add("ficha")
    base.add("tecnica")
  result = base.join(" ")
  if result == limparConsulta(consulta):
    result.add(" ficha tecnica")

proc dividirFrases(texto: string): seq[string] =
  ## Frases do trecho/extrato: cabecalho de secao da Wikipedia
  ## (== ... ==) fora, decimal nao quebra ("1.0", "2.4") e
  ## abreviacao seguida de minuscula nao quebra.
  var linhas: seq[string] = @[]
  for linha in texto.splitLines():
    let t = linha.strip()
    if t.startsWith("==") and t.endsWith("=="): continue
    if t.len > 0: linhas.add(t)
  let corrido = linhas.join(" ")
  var inicio = 0
  var i = 0
  while i < corrido.len:
    let c = corrido[i]
    if c in {'.', '!', '?'}:
      let decimal = c == '.' and i > 0 and i + 1 < corrido.len and
                    corrido[i - 1].isDigit and corrido[i + 1].isDigit
      if not decimal:
        var j = i + 1
        while j < corrido.len and corrido[j] == ' ': inc j
        let quebra = j >= corrido.len or corrido[j].isDigit or
          (corrido[j].isAlphaAscii and corrido[j].isUpperAscii) or
          corrido[j].ord >= 128
        if quebra:
          let frase = corrido[inicio .. i].strip()
          if frase.len > 0: result.add(frase)
          inicio = j
          i = j
          continue
    inc i
  let resto = corrido[inicio .. ^1].strip()
  if resto.len > 0: result.add(resto)

proc pontuarFraseEspecifica(frase, consulta: string): int =
  ## Frase especifica melhor: frase do termo mais longa ("aro 29"
  ## > "29" solto), termos do assunto junto e tamanho legivel.
  let tokens = tokensRelevancia(frase)
  for fraseEsp in frasesEspecificas(consulta):
    if contemFrase(tokens, fraseEsp):
      result += 10 + 5 * fraseEsp.len
  for termo in termosRelevancia(consulta):
    if termo.anyIt(it.isAlphaAscii) and termo in tokens:
      result += 3
  if frase.len >= 40 and frase.len <= 240: result += 2
  if frase.len > 300: result -= 2

proc frasesEspecificasDoTexto*(texto, consulta: string,
                               maximo = 2): seq[string] =
  ## Ate `maximo` frases do texto que mencionam o termo
  ## especifico, melhores primeiro na escolha e devolvidas na
  ## ordem do texto. Puro, testavel sem rede.
  var candidatas: seq[(int, int, string)] = @[]  # (pontos, ordem, frase)
  for ordem, frase in dividirFrases(texto):
    if mencionaEspecificoTexto(frase, consulta):
      candidatas.add((pontuarFraseEspecifica(frase, consulta),
                      ordem, frase))
  candidatas.sort(proc(a, b: (int, int, string)): int =
    if a[0] != b[0]: b[0] - a[0] else: a[1] - b[1])
  var escolhidas = candidatas[0 ..< min(maximo, candidatas.len)]
  escolhidas.sort(proc(a, b: (int, int, string)): int = a[1] - b[1])
  for (_, _, frase) in escolhidas: result.add(frase)

proc ajustarInicioRuna(s: string, pos: int): int =
  result = pos
  while result < s.len and (s[result].ord and 0xC0) == 0x80:
    inc result

proc ajustarFimRuna(s: string, pos: int): int =
  result = pos
  while result > 0 and result < s.len and
        (s[result].ord and 0xC0) == 0x80:
    dec result

proc janelaDoFato(texto, consulta: string): string =
  ## Ate 240 caracteres com a mencao especifica dentro: frase
  ## longa vira janela ao redor do numero, nao o corte cego dos
  ## primeiros 240 (que perdia mencao depois do corte).
  if texto.len <= 240: return texto
  let baixa = texto.toLowerAscii()
  var pos = -1
  for fraseEsp in frasesEspecificas(consulta):
    for token in fraseEsp:
      if ehNumero(token):
        let achado = baixa.find(token)
        if achado >= 0 and (pos < 0 or achado < pos): pos = achado
  if pos < 0: pos = 0
  var inicio = max(0, pos - 80)
  var fim = min(texto.len, inicio + 234)
  if fim - inicio < 234: inicio = max(0, fim - 234)
  if inicio > 0:
    let espaco = texto.find(' ', inicio)
    if espaco >= 0 and espaco < pos: inicio = espaco + 1
  if fim < texto.len:
    let espaco = texto.rfind(' ', inicio, fim - 1)
    if espaco > pos: fim = espaco
  inicio = ajustarInicioRuna(texto, inicio)
  fim = ajustarFimRuna(texto, fim)
  (if inicio > 0: "..." else: "") & texto[inicio ..< fim].strip() &
    (if fim < texto.len: "..." else: "")

proc fatoDoEscopo*(f: Fonte, consulta: string): string =
  ## Fato citado da fonte: a frase do trecho que menciona o termo
  ## especifico, se houver; senao o comeco do trecho (generico,
  ## como antes), sempre ate 240 caracteres. Sem trecho, titulo.
  let trecho = f.trecho.strip()
  if trecho.len == 0:
    return janelaDoFato(f.titulo.strip(), consulta)
  let especificas = frasesEspecificasDoTexto(trecho, consulta, 1)
  if especificas.len > 0:
    return janelaDoFato(especificas[0], consulta)
  if trecho.len <= 240: return trecho
  var fim = ajustarFimRuna(trecho, 237)
  let espaco = trecho.rfind(' ', 0, fim - 1)
  if espaco > 120: fim = espaco
  trecho[0 ..< fim].strip() & "..."

proc filtrarFontesCobertura*(fontes: seq[Fonte],
                             consulta: string): seq[Fonte] =
  ## Referencias do `prompt` com a mesma cobertura do ESCOPO:
  ## "Portal do Servidor" casa o termo "servidor" mas e servidor
  ## publico, nao HTTP em Nim - referencia de outro sentido tambem
  ## contamina (critico cego ciclo 15, rodada 1). Bundle/pesquisa
  ## seguem lenientes (filtrarFontesIrrelevantes): la a fonte e
  ## evidencia p/ auditor, nao parametrizacao do pedido.
  let termos = termosRelevancia(consulta)
  if termos.len == 0: return dedupeFontesDominio(fontes, consulta)
  for f in fontes:
    if f.relevanteParaEscopo(termos, consulta): result.add(f)
  # Pedido de 1 termo com letra e ambiguo ("Uno 94": carro ou jogo
  # de cartas): havendo Wikipedia do assunto, as referencias do
  # prompt sao so ela, igual ao ESCOPO -- exceto fonte que cita o
  # termo especifico com o assunto no titulo ("Fiat Uno 1994
  # ficha tecnica", vinda da busca complementar): ela e o fato
  # especifico que a Wikipedia generica nao traz. Jogo de cartas
  # sem o ano continua fora. Com 2+ termos, Bing especifico
  # continua bem-vindo ao lado da Wikipedia.
  if termosComLetra(termos) == 1:
    var soWiki: seq[Fonte] = @[]
    for f in result:
      if f.ehWikipedia: soWiki.add(f)
    if soWiki.len > 0:
      let cobertura = result
      result = soWiki
      let assunto = termos.filterIt(it.anyIt(it.isAlphaAscii))[0]
      for f in cobertura:
        if not f.ehWikipedia and f.mencionaEspecifico(consulta) and
           assunto in tokensRelevancia(f.titulo):
          result.add(f)
  # Mesmo dominio nao repete nas referencias (ciclo 54).
  result = dedupeFontesDominio(result, consulta)

proc escolherTituloWiki*(consulta: string,
                         candidatos: seq[(string, string)]): string =
  ## Titulo (com snippet) da busca Wikipedia mais coberto pela
  ## consulta; "" se nenhum cobre o minimo. A busca de texto
  ## completo acha artigo que so menciona o assunto ("servidor
  ## http nim" -> Python, "tenis corrida" -> Tenis de mesa):
  ## titulo sem o termo, ou cobertura de 1 termo so num pedido de
  ## 2+, e outro assunto, nao fonte do pedido. Entre os que
  ## cobrem, vence a maior cobertura ("bicicleta aro 29" prefere
  ## "Roda de bicicleta", snippet com aro, a "Bicicleta").
  let termos = termosRelevancia(consulta)
  if termos.len == 0:
    return if candidatos.len > 0: candidatos[0][0] else: ""
  # Cobertura e do assunto: generico ("plano") e numero ("40")
  # nao contam, e termo obrigatorio ("betta") tem que aparecer
  # no titulo/snippet -- "AquaRio" nao vence "Betta" (ciclo 54).
  let assunto = termosAssunto(termos)
  let minimo = if (if assunto.len > 0: assunto.len
                   else: termosComLetra(termos)) >= 2: 2 else: 1
  var melhorCobertura = 0
  for (titulo, snippet) in candidatos:
    let cand = Fonte(titulo: titulo, trecho: snippet)
    if not cand.casaObrigatorios(consulta): continue
    let a = cand.acertos(termos)
    let cobertura = if assunto.len > 0: a.assunto else: a.letras
    let tituloOk = if assunto.len > 0: a.tituloAssunto >= 1
                   else: a.titulo >= 1
    # Titulo com o termo obrigatorio ("Betta") cobre o assunto
    # mesmo com snippet de 1 termo so.
    let obrigatorioNoTitulo = termosObrigatorios(consulta).anyIt(
      it in tokensRelevancia(titulo))
    if tituloOk and (cobertura >= minimo or
                     (obrigatorioNoTitulo and cobertura >= 1)) and
       cobertura > melhorCobertura:
      melhorCobertura = cobertura
      result = titulo

proc prePreencherEscopo*(documento: string, fontes: seq[Fonte],
                         consulta = ""): string =
  ## Pre-preenche ESCOPO/CENA com um fato citado por fonte (trecho,
  ## titulo e URL), cada um na linha ignorada pelo avaliador. O
  ## placeholder do molde continua: confirmar o fato e reescrever
  ## sem o prefixo e o passo humano que faz a secao pontuar.
  ## Wikipedia/Wikidata primeiro e so ela: o Bing em ingles poe o
  ## jogo de cartas UNO antes do Fiat Uno da Wikipedia pt, e fato
  ## errado no ESCOPO contamina o pedido. Bing so entra no ESCOPO
  ## quando nao ha Wikipedia; as demais fontes seguem anexadas como
  ## referencia no fim do documento. Com consulta, so fonte do
  ## assunto entra (relevanteParaEscopo); nenhuma relevante, o
  ## ESCOPO fica como estava.
  ## Termo especifico na consulta ("Uno 94", "bicicleta aro 29"):
  ## fonte que menciona o termo (1994, aro 29/29 polegadas) vem
  ## primeiro, com a frase da mencao (fatoDoEscopo), mesmo sendo
  ## Bing ao lado da Wikipedia generica -- ela continua depois
  ## como contexto, ate 3 fatos no total. Nenhuma menciona: fato
  ## generico mantido, marcado referencia, com o limite registrado
  ## na linha seguinte; nada e inventado p/ preencher o ano/aro.
  let termos = termosRelevancia(consulta)
  var doAssunto: seq[Fonte] = @[]
  for f in fontes:
    if f.relevanteParaEscopo(termos, consulta): doAssunto.add(f)
  # Uma fonte por dominio no ESCOPO, a melhor dela (ciclo 54).
  doAssunto = dedupeFontesDominio(doAssunto, consulta)
  let especificos = termosEspecificos(consulta)
  var especificas: seq[Fonte] = @[]
  for f in doAssunto:
    if f.mencionaEspecifico(consulta): especificas.add(f)
  var escolhidas: seq[Fonte] = @[]
  if especificas.len > 0:
    # Ordem: Wikipedia com frase especifica, outra fonte com frase
    # especifica no trecho, e so depois quem cita o termo so no
    # titulo (anuncio "Bicicleta Aro 29..." com trecho generico
    # nao abre o ESCOPO). Wikipedia generica entra como contexto
    # reservando vaga: no maximo 2 especificas + ela, ou 3
    # especificas sem ela.
    var ordenadas: seq[Fonte] = @[]
    for f in especificas:
      if f.ehWikipedia and
         mencionaEspecificoTexto(f.trecho, consulta):
        ordenadas.add(f)
    for f in especificas:
      if not f.ehWikipedia and
         mencionaEspecificoTexto(f.trecho, consulta):
        ordenadas.add(f)
    # Titulo especifico com trecho generico so entra se nenhuma
    # fonte trouxer frase especifica (ficha tecnica sem ano no
    # trecho ainda vale; anuncio de loja ao lado de frase boa, nao).
    if ordenadas.len == 0:
      for f in especificas:
        if f notin ordenadas: ordenadas.add(f)
    var wikiGenerica: seq[Fonte] = @[]
    for f in doAssunto:
      if f.ehWikipedia and f notin ordenadas:
        wikiGenerica.add(f)
    let tetoEspecificas = if wikiGenerica.len > 0: 2 else: 3
    escolhidas = ordenadas[0 ..< min(tetoEspecificas, ordenadas.len)]
    if wikiGenerica.len > 0: escolhidas.add(wikiGenerica[0])
  else:
    # Wikipedia exclusiva so se cobre o assunto tao bem quanto a
    # melhor outra fonte: "lista de compras" achava artigo de
    # lista de paises por PPC (cobre lista+compra) e escondia as
    # fontes boas do assunto. Cobrindo menos, quem abre o ESCOPO
    # e a maior cobertura (teto 3 fatos).
    # Cobertura do assunto + titulo do assunto (sem o bonus de
    # Wikipedia): app de lista de compras (titulo cobre os 2
    # termos) vence artigo de lista de paises (titulo cobre 1).
    proc cobertura(f: Fonte): int =
      let a = f.acertos(termos)
      a.assunto * 10 + a.tituloAssunto * 5 + a.letras
    var melhorWiki, melhorOutra = -1
    for f in doAssunto:
      if f.ehWikipedia:
        melhorWiki = max(melhorWiki, f.cobertura)
      else:
        melhorOutra = max(melhorOutra, f.cobertura)
    if melhorWiki >= melhorOutra:
      for f in doAssunto:
        if f.ehWikipedia: escolhidas.add(f)
    if escolhidas.len == 0:
      var ordenadas = doAssunto
      ordenadas.sort(proc(a, b: Fonte): int =
        cmp(b.cobertura, a.cobertura))
      escolhidas = ordenadas[0 ..< min(3, ordenadas.len)]
  var fatos = ""
  for f in escolhidas:
    fatos.add(linhaReferencia(fatoDoEscopo(f, consulta) &
                              " [" & f.titulo & "] " & f.url))
  if especificos.len > 0 and escolhidas.len > 0 and
     not temFraseEspecifica(doAssunto, consulta):
    fatos.add(linhaReferencia(
      "Limite da pesquisa: nenhuma fonte citada traz frase com o " &
      "termo especifico '" & especificos[0] & "' de '" & consulta &
      "'; fato acima e generico, confirmar antes de virar requisito."))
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
  # Mesmo dominio nao repete na lista de referencias (ciclo 54).
  for linha in formatarMarkdown(consulta,
      dedupeFontesDominio(fontes, consulta)).splitLines():
    if linha.strip().len > 0:
      result.add(linhaReferencia(linha.strip()))

proc escolherFonteLeve*(fontes: seq[Fonte],
                        consulta: string): seq[Fonte] =
  ## A unica fonte do rigor leve: relevante p/ o ESCOPO, sem
  ## repetir dominio, a melhor pontuada. Vazia sem fonte do
  ## assunto (o leve sai so com as 5 partes, sem fato errado).
  let termos = termosRelevancia(consulta)
  var candidatas: seq[Fonte] = @[]
  for f in fontes:
    if f.relevanteParaEscopo(termos, consulta): candidatas.add(f)
  candidatas = dedupeFontesDominio(candidatas, consulta)
  if candidatas.len == 0: return @[]
  var melhor = candidatas[0]
  for f in candidatas[1 .. ^1]:
    if f.pontuarFonte(termos, consulta) >
       melhor.pontuarFonte(termos, consulta):
      melhor = f
  @[melhor]

proc comFontesReferenciaLeve*(documento, consulta: string,
                              fontes: seq[Fonte]): string =
  ## Rigor leve curto de verdade (ciclo 54): molde de 5 partes +
  ## no maximo 1 fato citado curto (1 linha com o prefixo
  ## ignorado pelo avaliador), sem secao ESCOPO nova e sem a
  ## lista completa de referencias -- antes o leve com pesquisa
  ## saia com 53 linhas, maior que o molde completo sem fonte.
  let escolhida = escolherFonteLeve(fontes, consulta)
  if escolhida.len == 0: return documento
  let f = escolhida[0]
  var fato = fatoDoEscopo(f, consulta)
  if fato.len > 180:
    var fim = ajustarFimRuna(fato, 177)
    let espaco = fato.rfind(' ', 0, fim - 1)
    if espaco > 90: fim = espaco
    fato = fato[0 ..< fim].strip() & "..."
  result = documento
  if not result.endsWith("\n"): result.add("\n")
  result.add(linhaReferencia(fato & " [" & f.titulo & "] " & f.url))

proc comFontesReferencia*(documento, consulta: string,
                          fontes: seq[Fonte],
                          leve = false): string =
  ## Composicao do prompt/refine --pesquisa: fato citado no ESCOPO
  ## + referencias no fim, tudo com o prefixo ignorado pelo
  ## avaliador (nota/metricas/placeholders nao mudam). Sem fonte,
  ## documento intacto. `leve=true` (rigor leve): so 1 fato curto,
  ## sem ESCOPO nem lista de referencias (ciclo 54).
  if fontes.len == 0: return documento
  if leve: return comFontesReferenciaLeve(documento, consulta, fontes)
  anexarFontesReferencia(
    prePreencherEscopo(documento, fontes, consulta), consulta, fontes)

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

proc aprofundar*(fontes: var seq[Fonte], consulta: string, maxPaginas = 3,
                 prazo = agoraMonotonico() + TetoPesquisaSegundos.float) =
  ## Le as primeiras paginas e anexa ao trecho as frases mais relevantes
  ## (palavras da consulta ou padrao de versao). Falha de pagina e ignorada:
  ## o snippet continua valendo como evidencia.
  let palavras = strutils.splitWhitespace(consulta.toLowerAscii())
  var lidas = 0
  for f in fontes.mitems:
    if lidas >= maxPaginas or restanteSegundos(prazo) <= 0.05: break
    var html: string
    try:
      html = baixar(f.url, prazo)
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


proc wikiUma(lang: string, termos: seq[string], prazo: float): seq[Fonte] =
  try:
    # Busca de texto completo, nao opensearch de titulo: "Uno 94" em
    # pt acha Fiat Uno; opensearch achava desambiguacao/jogo de cartas.
    let busca = baixar("https://" & lang &
                       ".wikipedia.org/w/api.php?action=query&list=search" &
                       "&srlimit=5&format=json&srsearch=" &
                       encodeUrl(termos.join(" ")), prazo)
    let achados = parseJson(busca){"query"}{"search"}
    if achados == nil or achados.kind != JArray or achados.len == 0:
      return @[]
    var candidatos: seq[(string, string)] = @[]
    for achado in achados:
      let t = achado{"title"}.getStr()
      if t.len > 0:
        candidatos.add((t, limparTexto(achado{"snippet"}.getStr())))
    # Titulo tem que ser do assunto e cobrir o pedido
    # (escolherTituloWiki): o 1o hit de texto completo pode ser
    # artigo que so menciona o termo.
    let titulo = escolherTituloWiki(termos.join(" "), candidatos)
    if titulo.len == 0: return @[]
    let url = "https://" & lang & ".wikipedia.org/wiki/" &
              encodeUrl(titulo.replace(" ", "_"))
    let extratoJson = baixar(
      "https://" & lang & ".wikipedia.org/w/api.php?action=query&prop=extracts" &
      "&explaintext=1&exintro=1&format=json&titles=" & encodeUrl(titulo), prazo)
    var trecho = ""
    for _, pagina in parseJson(extratoJson)["query"]["pages"]:
      trecho = pagina{"extract"}.getStr()
    if trecho.len > 700: trecho = trecho[0 ..< 700] & "..."
    # Versao estavel via Wikidata P348 (a mais recente por data P577).
    try:
      let props = baixar(
        "https://" & lang & ".wikipedia.org/w/api.php?action=query&prop=pageprops" &
        "&format=json&titles=" & encodeUrl(titulo), prazo)
      var entidade = ""
      for _, pagina in parseJson(props)["query"]["pages"]:
        entidade = pagina{"pageprops"}{"wikibase_item"}.getStr()
      if entidade.len > 0:
        let claims = baixar(
          "https://www.wikidata.org/w/api.php?action=wbgetclaims&property=P348" &
          "&format=json&entity=" & encodeUrl(entidade), prazo)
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

proc subconsultasWiki*(termos: seq[string]): seq[seq[string]] =
  ## Tentativas de busca Wikipedia, da completa p/ as parciais:
  ## "jogo cobrinha nim" nao acha nada na pt (0 hits, o termo da
  ## tecnologia contamina), mas "jogo cobrinha" acha "Serpente
  ## (jogo eletronico)". Parcial so com 2+ termos e cobertura
  ## titulo+snippet da subconsulta (escolherTituloWiki): artigo
  ## de outro assunto continua barrado. Teto de 5 tentativas.
  ## Parcial que descarta o termo obrigatorio nao entra: "plano
  ## aquario 40 litros betta" nao vira "plano aquario 40 litros"
  ## (era assim que o betta sumia e entrava aquario generico,
  ## ciclo 54); a parcial que tira o generico "plano" continua.
  if termos.len == 0: return @[]
  let obrigatorios = termosObrigatorios(termos.join(" "))
  proc mantemObrigatorios(sub: seq[string]): bool =
    let toks = tokensRelevancia(sub.join(" "))
    obrigatorios.len == 0 or obrigatorios.anyIt(it in toks)
  result = @[termos]
  var parciais: seq[seq[string]] = @[]
  if termos.len >= 3:
    parciais.add(termos[0 ..< termos.len - 1])
    parciais.add(termos[1 .. ^1])
  if termos.len >= 4:
    parciais.add(termos[0 ..< 2])
    parciais.add(termos[termos.len - 2 .. ^1])
  for sub in parciais:
    if sub.mantemObrigatorios: result.add(sub)

proc fonteWikipedia*(consulta: string,
                      prazo = agoraMonotonico() + TetoPesquisaSegundos.float): seq[Fonte] =
  ## Wikipedia pt + en (busca + extrato + versao estavel Wikidata).
  ## Pt primeiro, com o numero: tirar 2 digitos (regra antiga do
  ## ano "Uno 94") quebrava "bicicleta aro 29" (29 e tamanho, nao
  ## ano; sem ele a pt devolve "Bicicleta" generica). Quem barra
  ## artigo errado e a cobertura titulo+snippet, nao o numero.
  ## Vazia se nada cobrir o pedido ou se a consulta nao tem assunto.
  if not temAssuntoConsulta(consulta): return @[]
  var termos: seq[string] = @[]
  for palavra in strutils.splitWhitespace(limparConsulta(consulta)):
    if palavra.toLowerAscii() notin ["latest", "version", "release",
        "patch", "notes", "final", "score", "host", "cities", "stable"]:
      termos.add(palavra)
  # Pt primeiro, completa e depois parciais (subconsultasWiki);
  # en so se pt nao achou nada: "Uno 94" em en vira Green Day.
  # Termo principal = o mais longo da consulta (assunto provavel):
  # subconsulta parcial que o perde nao pode aceitar artigo de
  # outro assunto ("resumo livro dom" -> Dom Quixote, sem
  # "casmurro"; "jogo cobrinha" mantem "cobrinha" e acha Serpente).
  let principal = termoPrincipal(termosRelevancia(consulta))
  for lang in ["pt", "en"]:
    for sub in subconsultasWiki(termos):
      # Parcial perdendo 2+ termos perde o assunto: "plano
      # marketing loja roupas" -> "loja roupas" achava a marca
      # Taco. Perder 1 (nim, resumo) e o caso que a parcial resolve.
      if sub.len < termos.len - 1: continue
      if restanteSegundos(prazo) <= 0.05: return @[]
      let achada = wikiUma(lang, sub, prazo)
      if achada.len == 0: continue
      if principal.len > 0 and
         principal notin tokensRelevancia(
           achada[0].titulo & " " & achada[0].trecho) and
         not termosObrigatorios(consulta).anyIt(
           it in tokensRelevancia(achada[0].titulo)):
        continue
      # Termo obrigatorio ("betta") tambem tem que estar no
      # artigo: aquario generico nao substitui o assunto raro.
      if not achada[0].casaObrigatorios(consulta): continue
      return achada
    # Ultima tentativa: so o termo principal, titulo tendo que
    # conte-lo ("relogio pomodoro nim" -> "Tecnica pomodoro";
    # "cobrinha" sozinha nao aceita Trio Nordestino). Com termo
    # obrigatorio, o artigo tambem tem que menciona-lo.
    if principal.len >= 5 and restanteSegundos(prazo) > 0.05:
      let achada = wikiUma(lang, @[principal], prazo)
      if achada.len > 0 and
         principal in tokensRelevancia(achada[0].titulo) and
         achada[0].casaObrigatorios(consulta):
        return achada
  @[]

# --- Cache de fontes por consulta+nivel+mercado (TTL 6h) ---
# Bundle repetido nao deve buscar na rede nem mudar a audit_key a cada
# execucao: fontes iguais dentro do TTL, chave estavel, hit de verdade.

import std/sha1

const TtlFontesSegundos* = 6 * 60 * 60

proc dirCacheFontes*(): string =
  ## <base>/fontes; base em ambiente.nim (Windows:
  ## %LOCALAPPDATA%\corretor-cego; Linux/macOS:
  ## ~/.cache/corretor-cego; CORRETOR_CEGO_CACHE_DIR manda).
  dirCacheBase() / "fontes"

proc caminhoCacheFontes*(consulta, nivel, mercado: string, maximo: int,
                         dir = ""): string =
  let chave = $secureHash(consulta & "|" & nivel & "|" & mercado & "|" & $maximo)
  (if dir.len > 0: dir else: dirCacheFontes()) / (chave & ".json")

const MaxBytesCacheFontes* = 4_000_000
  ## Teto do arquivo de cache lido: fonte legitima e KBs (maximo
  ## de fontes x trecho curto); arquivo maior e corrompido/hostil
  ## e vira miss sem ler/parsear dezenas de MB a cada execucao.

proc gravarCacheFontes*(caminho: string, fontes: seq[Fonte],
                        agora = epochTime()) =
  ## Grava em temporario unico e renomeia (ambiente.nim): crash
  ## no meio nao deixa JSON truncado, duas CLI/web gravando o
  ## mesmo cache nao colidem no temporario, leitor concorrente
  ## ve o velho inteiro ou o novo inteiro, e falha (cache
  ## somente-leitura, destino e diretorio) nao deixa .tmp orfao
  ## nem destroi o cache anterior. Quem chama ja trata a falha
  ## como "segue sem cache".
  var arr = newJArray()
  for f in fontes:
    arr.add(%*{"titulo": f.titulo, "url": f.url, "trecho": f.trecho})
  gravarArquivoAtomico(caminho,
    $(%*{"gravado_em": agora, "fontes": arr}), "o cache de fontes")

proc lerCacheFontes*(caminho: string, agora = epochTime(),
                     ttl = TtlFontesSegundos.float): seq[Fonte] =
  ## Vazio (miss) se ausente, corrompido ou expirado: JSON invalido
  ## ou truncado, estrutura errada (fontes que nao e lista, item
  ## que nao e objeto, titulo/url vazios) e timestamp no futuro
  ## alem de 5 min de folga de relogio. Estrutura errada nao pode
  ## crashar (iterar JsonNode de outro tipo e AssertionDefect, nao
  ## CatchableError) nem bloquear a rede com fonte vazia.
  try:
    if not fileExists(caminho): return @[]
    if getFileSize(caminho) > MaxBytesCacheFontes: return @[]
    let j = parseJson(readFile(caminho))
    if j.kind != JObject: return @[]
    let gravado = j{"gravado_em"}
    if gravado == nil or gravado.kind notin {JFloat, JInt}: return @[]
    # Fronteira do TTL: idade == ttl ainda e hit; ttl + epsilon
    # e miss (idem -300 s de folga de relogio). Testado no limite.
    let idade = agora - gravado.getFloat()
    if idade > ttl or idade < -ToleranciaRelogioSegundos: return @[]
    let fontes = j{"fontes"}
    if fontes == nil or fontes.kind != JArray or fontes.len == 0 or
       fontes.len > 1000:
      return @[]
    for f in fontes:
      if f.kind != JObject: return @[]
      let titulo = f{"titulo"}
      let url = f{"url"}
      let trecho = f{"trecho"}
      if titulo == nil or titulo.kind != JString or
         titulo.getStr().strip().len == 0 or
         url == nil or url.kind != JString or
         url.getStr().strip().len == 0 or
         (trecho != nil and trecho.kind notin {JString, JNull}):
        return @[]
      result.add(Fonte(titulo: titulo.getStr(), url: url.getStr(),
                       trecho: if trecho == nil: ""
                               else: trecho.getStr()))
  except CatchableError:
    result = @[]

proc cacheComplementarVazio*(caminho: string, agora = epochTime(),
                             ttl = TtlFontesSegundos.float): bool =
  ## Cache negativo da busca complementar: arquivo valido (mesmo
  ## TTL e tolerancia de relogio do cache de fontes) com fontes=[]
  ## significa "complementar ja tentada nesta janela e nao achou
  ## o termo especifico" -- nao repetir a rede a cada execucao.
  ## Corrompido/expirado/futuro alem da tolerancia: false (tenta
  ## de novo). So a busca complementar grava vazio; o cache
  ## principal continua tratando vazio como miss.
  try:
    if not fileExists(caminho): return false
    if getFileSize(caminho) > MaxBytesCacheFontes: return false
    let j = parseJson(readFile(caminho))
    if j.kind != JObject: return false
    let gravado = j{"gravado_em"}
    if gravado == nil or gravado.kind notin {JFloat, JInt}:
      return false
    let idade = agora - gravado.getFloat()
    if idade > ttl or idade < -ToleranciaRelogioSegundos:
      return false
    let fontes = j{"fontes"}
    fontes != nil and fontes.kind == JArray and fontes.len == 0
  except CatchableError:
    false

proc fontesDoCacheSePermitido*(caminho: string,
                               usarCache: bool): seq[Fonte] =
  ## Decisao pura do --sem-cache-fontes: flag ligada ignora o cache
  ## mesmo populado (forca rede); desligada le o cache se valido.
  if usarCache: lerCacheFontes(caminho) else: @[]

proc buscarFontesBase(consulta: string, maximo: int, mercado: string,
                      profundo: bool, prazo: float): seq[Fonte] =
  ## Busca principal (comportamento dos ciclos anteriores): Bing,
  ## 1 tentativa no outro mercado se o filtro esvaziar, nivel
  ## profunda le paginas e soma Wikipedia. Tudo dentro do prazo.
  # Fonte sem termo do assunto nao vira referencia nem gasta o
  # aprofundar (ler pagina da lei da Indonesia p/ bicicleta).
  # Bing RSS as vezes devolve so lixo p/ consulta pt no mercado
  # en-US (lei da Indonesia, login Microsoft): se o filtro
  # esvaziar, tenta 1x o outro mercado antes de desistir. Vazio
  # no fim e vazio: quem chama avisa, lixo nao vira referencia.
  result = filtrarFontesIrrelevantes(
    pesquisar(consulta, maximo, mercado, prazo), consulta)
  if result.len == 0 and restanteSegundos(prazo) > 0.05:
    let alternativo = if mercado.toLowerAscii().startsWith("pt"):
                        "en-US" else: "pt-BR"
    try:
      result = filtrarFontesIrrelevantes(
        pesquisar(consulta, maximo, alternativo, prazo), consulta)
    except CatchableError:
      discard
  if filtrarFontesCobertura(result, consulta).len == 0 and
     restanteSegundos(prazo) > 0.05:
    # Bing esvaziou nos dois mercados (lixo p/ tema comum em pt)
    # ou so trouxe fonte fraca de 1 termo ("bot telegram nim" ->
    # auditoria de site com "bot"): DuckDuckGo lite como segunda
    # fonte, mesmo filtro de cobertura depois, sem duplicar URL.
    try:
      for f in filtrarFontesCobertura(
          pesquisarDdg(consulta, maximo, prazo), consulta):
        if f.url notin result.mapIt(it.url): result.add(f)
    except CatchableError:
      discard
  if profundo:
    aprofundar(result, consulta, prazo = prazo)
    if restanteSegundos(prazo) > 0.05:
      result.add(fonteWikipedia(consulta, prazo))

proc mercadoComplementar(consultaEsp, mercado: string): string =
  ## Consulta complementar em portugues ("ficha tecnica", "aro 29
  ## polegadas") busca no mercado pt-BR: no en-US o Bing devolve o
  ## jogo de cartas UNO e loja generica. Outra consulta mantem o
  ## mercado pedido.
  let toks = tokensRelevancia(consultaEsp)
  if "ficha" in toks or "polegada" in toks or "aro" in toks:
    "pt-BR"
  else:
    mercado

proc extratoCompletoWiki(f: Fonte, consulta: string,
                         prazo: float): seq[Fonte] =
  ## Texto completo do artigo ja achado (a introducao generica nao
  ## cita o ano/aro; o corpo cita: "Em 1994, a primazia do
  ## turbo...", "rodas de 29 polegadas..."). Devolve a mesma fonte
  ## com trecho so das frases especificas; vazio se o corpo tambem
  ## nao mencionar. Erro de rede sobe p/ quem chama registrar.
  let u = f.url.toLowerAscii()
  let posWiki = u.find(".wikipedia.org/wiki/")
  if posWiki < 0: return @[]
  let iniLang = u.rfind("://")
  if iniLang < 0: return @[]
  let lang = u[iniLang + 3 ..< posWiki]
  let titulo = decodeUrl(f.url[posWiki + 20 .. ^1]).replace("_", " ")
  if lang.len == 0 or titulo.len == 0: return @[]
  let json = baixar(
    "https://" & lang & ".wikipedia.org/w/api.php?action=query" &
    "&prop=extracts&explaintext=1&format=json&titles=" &
    encodeUrl(titulo), prazo)
  var extrato = ""
  for _, pagina in parseJson(json)["query"]["pages"]:
    extrato = pagina{"extract"}.getStr()
  let frases = frasesEspecificasDoTexto(extrato, consulta, 2)
  if frases.len == 0: return @[]
  @[Fonte(titulo: f.titulo, url: f.url, trecho: frases.join(" "))]

proc buscaComplementar(consulta: string, fontes: seq[Fonte],
                       maximo: int, mercado: string, profundo: bool,
                       usarCache: bool, prazo: float): seq[Fonte] =
  ## A 1 busca complementar do termo especifico, dentro do prazo
  ## que sobra do teto total: Bing com a consulta especifica
  ## (metade do restante, p/ nao comer o tempo da Wikipedia) +
  ## texto completo da Wikipedia ja achada (ou busca dela, se a
  ## principal nao trouxe). Cache proprio por consulta especifica
  ## (TTL 6h), inclusive negativo (nao achou = nao repete a rede
  ## na janela). Falha de rede nao vira cache negativo nem apaga
  ## a fonte generica: devolve o que achou, possivelmente vazio.
  let consultaEsp = consultaComplementar(consulta, fontes)
  if consultaEsp.len == 0 or restanteSegundos(prazo) <= 0.05:
    return @[]
  let mercadoC = mercadoComplementar(consultaEsp, mercado)
  let caminho = caminhoCacheFontes(consultaEsp, "complementar",
                                   mercadoC, maximo)
  if usarCache:
    let salvas = lerCacheFontes(caminho)
    if salvas.len > 0: return salvas
    if cacheComplementarVazio(caminho): return @[]
  let termos = termosRelevancia(consulta)
  var extras: seq[Fonte] = @[]
  var falhaRede = false
  let prazoBing = agoraMonotonico() + restanteSegundos(prazo) * 0.5
  try:
    var bing = filtrarFontesIrrelevantes(
      pesquisar(consultaEsp, maximo, mercadoC, prazoBing), consulta)
    bing = bing.filterIt(it.mencionaEspecifico(consulta) and
                         it.relevanteParaEscopo(termos, consulta))
    if profundo and bing.len > 0 and restanteSegundos(prazo) > 0.05:
      # Ler a pagina da ficha sem comer a metade da Wikipedia.
      let prazoPaginas = agoraMonotonico() + restanteSegundos(prazo) * 0.5
      aprofundar(bing, consultaEsp, prazo = prazoPaginas)
    extras.add(bing)
  except CatchableError:
    falhaRede = true
  if restanteSegundos(prazo) > 0.05:
    try:
      var wikiAchada: seq[Fonte] = @[]
      for f in fontes:
        if ".wikipedia.org/wiki/" in f.url.toLowerAscii():
          wikiAchada.add(f)
      if wikiAchada.len > 0:
        # Pt primeiro (frase no idioma do pedido); se o artigo nao
        # trouxer a frase, tenta o proximo dentro do prazo.
        var ordenadasWiki: seq[Fonte] = @[]
        for f in wikiAchada:
          if "://pt.wikipedia.org/" in f.url.toLowerAscii():
            ordenadasWiki.add(f)
        for f in wikiAchada:
          if f notin ordenadasWiki: ordenadasWiki.add(f)
        for f in ordenadasWiki:
          if restanteSegundos(prazo) <= 0.05: break
          let cheio = extratoCompletoWiki(f, consulta, prazo)
          if cheio.len > 0:
            extras.add(cheio)
            break
      else:
        for w in fonteWikipedia(consulta, prazo):
          if w.mencionaEspecifico(consulta):
            extras.add(w)
          elif restanteSegundos(prazo) > 0.05:
            let cheio = extratoCompletoWiki(w, consulta, prazo)
            if cheio.len > 0: extras.add(cheio)
            else: extras.add(w)  # generica, contexto se nao havia
    except CatchableError:
      falhaRede = true
  # Wikipedia primeiro, sem duplicar URL+trecho nem dominio,
  # teto de 3 novas especificas (+1 generica de contexto):
  # referencia nao incha nem repete o mesmo site (ciclo 54).
  var ordenadas: seq[Fonte] = @[]
  for f in extras:
    if f.ehWikipedia and f notin ordenadas: ordenadas.add(f)
  for f in extras:
    if not f.ehWikipedia and f notin ordenadas: ordenadas.add(f)
  ordenadas = dedupeFontesDominio(ordenadas, consulta)
  var especificas = 0
  for f in ordenadas:
    if f.mencionaEspecifico(consulta):
      if especificas >= 3: continue
      inc especificas
      result.add(f)
    elif f.ehWikipedia:
      result.add(f)
  try:
    if result.len > 0:
      gravarCacheFontes(caminho, result)
    elif not falhaRede:
      gravarCacheFontes(caminho, @[])  # cache negativo
  except CatchableError:
    discard

proc comBuscaComplementar(fontes: seq[Fonte], consulta: string,
                          maximo: int, mercado: string,
                          profundo, usarCache: bool,
                          prazo: float):
    tuple[fontes: seq[Fonte], mudou: bool] =
  ## Fontes + complementar quando nenhuma menciona o termo
  ## especifico. Extra de mesma URL (Wikipedia enriquecida) soma
  ## as frases especificas ao trecho; extra nova so entra citando
  ## o termo e sendo do assunto (generica da Wikipedia so como
  ## contexto quando nao havia nenhuma).
  result.fontes = fontes
  if not precisaBuscaComplementar(fontes, consulta): return
  let termos = termosRelevancia(consulta)
  var novas = 0
  for extra in buscaComplementar(consulta, fontes, maximo, mercado,
                                 profundo, usarCache, prazo):
    var achou = -1
    for i, f in result.fontes:
      if f.url == extra.url: achou = i
    if achou >= 0:
      if extra.mencionaEspecifico(consulta) and
         extra.trecho notin result.fontes[achou].trecho:
        result.fontes[achou].trecho =
          (if result.fontes[achou].trecho.len > 0:
             result.fontes[achou].trecho & " " else: "") & extra.trecho
        result.mudou = true
    elif novas < 3 and extra.relevanteParaEscopo(termos, consulta) and
         dominioFonte(extra.url) notin
           result.fontes.mapIt(dominioFonte(it.url)) and
         (extra.mencionaEspecifico(consulta) or
          (extra.ehWikipedia and
           not result.fontes.anyIt(it.ehWikipedia))):
      result.fontes.add(extra)
      inc novas
      result.mudou = true

proc obterFontes*(consulta: string, maximo = 5, mercado = "en-US",
                  profundo = false, usarCache = true,
                  timeoutSeg = TetoPesquisaSegundos.float): seq[Fonte] =
  ## Cache primeiro (TTL 6h); rede so no miss ou com usarCache=false.
  ## Toda a espera de rede (Bing, outro mercado, paginas, Wikipedia
  ## e a 1 busca complementar do termo especifico, quando nenhuma
  ## fonte menciona o ano/aro da consulta) divide o teto
  ## timeoutSeg: retry nao multiplica a espera alem dele. A
  ## complementar tem cache proprio (inclusive negativo) e tambem
  ## roda sobre fonte vinda do cache principal generica. Sem achar
  ## o termo, as fontes genericas voltam como estavam (quem monta
  ## o ESCOPO registra o limite). Consulta sem assunto e timeout
  ## fora de (0, 120]: ValueError antes de cache/rede.
  exigirAssunto(consulta)
  if timeoutSeg <= 0.0 or timeoutSeg > MaxTimeoutPesquisaSegundos.float:
    raise newException(ValueError,
      "--timeout-pesquisa deve ficar entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " segundos (padrao " &
      $TetoPesquisaSegundos & ")")
  let prazo = agoraMonotonico() + timeoutSeg
  let nivel = if profundo: "profunda" else: "rapida"
  let caminho = caminhoCacheFontes(consulta, nivel, mercado, maximo)
  let salvas = fontesDoCacheSePermitido(caminho, usarCache)
  if salvas.len > 0:
    let (completas, mudou) = comBuscaComplementar(
      salvas, consulta, maximo, mercado, profundo, usarCache, prazo)
    if mudou:
      try: gravarCacheFontes(caminho, completas)
      except CatchableError: discard
    return completas
  # Miss com arquivo presente (corrompido/expirado/vazio): NAO
  # apaga. Ler ja trata como miss e a gravacao renomeia por cima
  # quando a busca traz fonte; apagar aqui destruia o cache
  # expirado quando a rede falhava e, pior, podia apagar o cache
  # FRESCO que outra CLI/web acabou de gravar entre a nossa
  # leitura (miss) e o apagar (ciclo 27, provado sem rede).
  let base = buscarFontesBase(consulta, maximo, mercado, profundo,
                              prazo)
  let (completas, _) = comBuscaComplementar(
    base, consulta, maximo, mercado, profundo, usarCache, prazo)
  result = completas
  if result.len == 0 and restanteSegundos(prazo) <= 0.05:
    raise newException(IOError,
      "Tempo limite da pesquisa esgotado (teto de " &
      fmtSegundos(timeoutSeg) & " s) sem fonte do assunto para: " &
      consulta)
  if result.len > 0:
    try: gravarCacheFontes(caminho, result)
    except CatchableError: discard

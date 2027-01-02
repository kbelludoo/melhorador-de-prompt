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

proc semAcentoCaixa(s: string): string =
  ## semAcento preservando caixa ("Uno" continua "Uno").
  result = s
  for (de, para) in [("á", "a"), ("à", "a"), ("â", "a"), ("ã", "a"),
                     ("é", "e"), ("ê", "e"), ("í", "i"), ("ó", "o"),
                     ("ô", "o"), ("õ", "o"), ("ú", "u"), ("ç", "c"),
                     ("Á", "A"), ("À", "A"), ("Â", "A"), ("Ã", "A"),
                     ("É", "E"), ("Ê", "E"), ("Í", "I"), ("Ó", "O"),
                     ("Ô", "O"), ("Õ", "O"), ("Ú", "U"), ("Ç", "C")]:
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
    # Ciclo 82 (uso real): verbo de servico ficava na
    # consulta ("consertar geladeira vazamento",
    # "limpar sofa tecido mancha", "pintar parede
    # quarto tinta") enquanto comprar/vender/alugar/
    # instalar ja saiam -- inconsistencia que fazia o
    # verbo virar termo de cobertura e a fonte certa
    # (limpeza/pintura/conserto) nao casar. Verbo sai;
    # quem prova e o objeto (geladeira/sofa/parede).
    "conserte", "consertar", "limpe", "limpar",
    "pinte", "pintar", "reforme", "reformar",
    "troque", "trocar", "lave", "lavar",
    "cozinhe", "cozinhar", "aprenda", "aprender",
    "ensine", "ensinar", "reserve", "reservar",
    "agende", "agendar", "marque", "marcar",
    "cancele", "cancelar", "pague", "pagar",
    "envie", "enviar", "entregue", "entregar",
    "procure", "procurar", "pesquise", "pesquisar",
    "testar", "publique", "publicar",
    "poste", "postar", "gravar",
    "edite", "editar", "desenhe", "desenhar",
    "fotografe", "fotografar", "filmar",
    "cante", "cantar", "tocar",
    "jogue", "jogar", "assista", "assistir",
    "viaje", "viajar", "dirija", "dirigir",
    "treine", "treinar", "invista", "investir",
    "economize", "economizar",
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
      # Ciclo 74 (uso real): consulta com acento
      # ("natacao" com cedilha/til) voltava sem fonte
      # nos dois mercados; sem acento acha a Wikipedia
      # pt na hora. A consulta que vai p/ a rede sai
      # sem acento (caixa preservada: "Uno 94").
      result.add(semAcentoCaixa(limpa))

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
  # Ciclo 97 (uso real): "seguro" substantivo (seguro
  # de vida/auto/saude/residencial) caia da consulta
  # como adjetivo vago -- "seguro vida cobertura"
  # pesquisava "vida cobertura" e voltava sem fonte.
  # Seguro no inicio seguido de ramo de seguro fica;
  # adjetivo depois do substantivo ("sistema
  # seguro", "carro seguro") continua fora.
  const ramosSeguro = ["vida", "auto", "carro", "moto",
    "saude", "residencial", "viagem", "celular",
    "equipamento", "bike", "bicicleta", "casa",
    "apartamento", "empresa", "pet", "credito"]
  var filtradas: seq[string] = @[]
  for i, palavra in palavras:
    let limpa = semAcento(palavra.strip(
      chars = {'.', ',', ';', ':', '!', '?'}))
    let proxima = if i + 1 < palavras.len:
                    semAcento(palavras[i + 1].strip(
                      chars = {'.', ',', ';', ':', '!', '?'}))
                  else: ""
    if limpa in ["seguro", "seguros"] and i == 0 and
       proxima in ramosSeguro:
      filtradas.add(palavra)
    elif limpa notin vagos:
      filtradas.add(palavra)
  palavras = filtradas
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

proc prazoParcial*(prazo: float, agora = agoraMonotonico(),
                   restantes = 0, peso = 1): float =
  ## Fatia do prazo p/ uma tentativa (ciclo 161, estrutural):
  ## tentativa lenta nao come o teto inteiro e mata as
  ## seguintes (outro mercado, descoberta, DDG, Wikipedia) --
  ## "podcast tecnologia" gastava 44s e a descoberta nem
  ## rodava. Metade do que sobra, com minimo de 10s (ciclo
  ## 162): fatia de 5s morria no Bing lento e a descoberta
  ## de "podcast brasileiro historia" nao voltava no teto
  ## padrao, embora voltasse com teto maior. Sobra curta
  ## usa tudo, sem passar do prazo.
  ## Ciclo 165 (orcamento entre tentativas): sabendo quantas
  ## tentativas de busca ainda podem rodar (restantes >= 1,
  ## contando a atual), a fatia e a parte igual do que sobra
  ## -- metade/minimo-10 deixava a 2a descoberta com ~1s
  ## (45 -> 22,5 -> 11,25 -> 10 -> 1,25) e "podcast
  ## tecnologia" voltava vazio sem cache quando a forma com
  ## "de" nao resolvia e "melhores" nem tinha tempo de
  ## responder. Tentativa que volta rapido devolve a sobra
  ## p/ as seguintes; a ultima (DDG, so sem cobertura) usa
  ## tudo: achar o fato vale mais que aprofundar vazio.
  ## Ciclo 194: peso > 1 p/ tentativa lenta de verdade
  ## (DDG lite, Wikipedia busca+extrato) -- a fatia e
  ## peso/restantes da sobra, e quem chama desconta o
  ## peso das tentativas restantes.
  let sobra = restanteSegundos(prazo, agora)
  if restantes >= 1:
    agora + sobra * peso.float / restantes.float
  elif sobra <= 10.0: prazo
  else: agora + max(sobra * 0.5, 10.0)

proc fmtSegundos(x: float): string =
  formatFloat(x, ffDecimal, 3)

proc tetoWget*(sobra: float): int =
  ## Teto do retry wget (ciclo 202, estrutural): curl
  ## que falhou rapido (403/captcha) nao ganha a fatia
  ## inteira de novo no wget p/ a mesma URL -- 3s
  ## bastam p/ provar que o wget resolve onde o curl
  ## faltou, e a sobra fica p/ as proximas tentativas
  ## (DDG retry, Wikipedia) em vez de morrer no retry.
  min(int(sobra), 3)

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
  # a espera. Teto curto (ciclo 202, tetoWget): nunca passa
  # do prazo nem come a fatia das proximas tentativas.
  let sobraWget = tetoWget(restanteSegundos(prazo))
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
  # Ciclo 74: acento na consulta esvaziava o Bing RSS.
  let url = "https://www.bing.com/search?q=" &
            encodeUrl(semAcentoCaixa(consulta)) &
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

proc urlDdg*(consulta: string): string =
  ## URL do DDG lite (ciclo 193, estrutural): kl=br-pt
  ## fixa o locale pt-BR -- sem ele o lite devolvia
  ## espanhol p/ tema pt ("acordes ukelele
  ## principiantes") e a cobertura/idioma rejeitava;
  ## com ele, "origami tsuru papel" acha guia pt focado.
  "https://lite.duckduckgo.com/lite/?q=" &
    encodeUrl(semAcentoCaixa(consulta)) & "&kl=br-pt"

proc pesquisarDdg*(consulta: string, maximo = 5,
                   prazo = agoraMonotonico() +
                     TetoPesquisaSegundos.float): seq[Fonte] =
  exigirAssunto(consulta)
  parseDdgLite(baixar(urlDdg(consulta), prazo), maximo)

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
  ## Plural cai dos dois lados ("aros" casa "aro"), inclusive o
  ## irregular do portugues (ciclo 76, uso real): "padaria
  ## artesanal fermentacao natural" perdia a fonte certa porque
  ## o trecho dizia "paes artesanais" e "fermentacoes naturais"
  ## -- artesanai/fermentacoe/naturai nao casavam com o singular
  ## da consulta e a cobertura caia p/ 1 termo. Regras: -ais->-al
  ## (artesanais, reais, quais), -eis->-el (moveis, hoteis),
  ## -oes->-ao (fermentacoes, acoes), -ens->-em (viagens, itens)
  ## e -res/-zes->-r/-z (flores, vezes). Teto de tamanho evita
  ## colisao curta: "mais"/"pais"/"leis" ficam como estao (nao
  ## viram mal/pal/lel); paes/caes sao exatos.
  proc singular(t: string): string =
    if t == "paes": return "pao"
    if t == "caes": return "cao"
    if t.len >= 5 and t.endsWith("ais"):
      result = t[0 ..< t.len - 3] & "al"
    elif t.len >= 6 and t.endsWith("eis"):
      result = t[0 ..< t.len - 3] & "el"
    elif t.len >= 6 and t.endsWith("is"):
      # Ciclo 94: plural -il -> -is (perfis, barris,
      # civis, juvenis) nao casava com o singular.
      # Curto fica: mais/pais/tenis/lapis nao mudam.
      result = t[0 ..< t.len - 2] & "il"
    elif t.len >= 5 and t.endsWith("oes"):
      result = t[0 ..< t.len - 3] & "ao"
    elif t.len >= 5 and t.endsWith("ens"):
      result = t[0 ..< t.len - 3] & "em"
    elif t.len >= 5 and (t.endsWith("res") or t.endsWith("zes")):
      result = t[0 ..< t.len - 2]
    elif t.len > 3 and t.endsWith("s"):
      result = t[0 ..< t.len - 1]
    else:
      result = t
    # Ciclo 81 (uso real): profissao no feminino nao
    # casava com a fonte no masculino/generico --
    # "entregadora moto bau" so casava bau com anuncio
    # p/ entregador, "psicologa/medica/engenheira"
    # idem. Lista exata de profissoes -a -> -o dos dois
    # lados; palavra comum nao muda (casa != caso,
    # arquiteta != teto).
    const profissoes = ["psicologa", "advogada",
      "professora", "entregadora", "medica", "arquiteta",
      "engenheira", "fotografa", "maquiadora",
      "tatuadora", "decoradora", "costureira",
      "cozinheira", "enfermeira", "confeiteira",
      "veterinaria", "programadora"]
    if result in profissoes:
      result = result[0 ..< result.len - 1] & "o"
  var limpo = ""
  for c in semAcento(s):
    limpo.add(if c.isAlphaNumeric or c.ord >= 128: c else: ' ')
  for t in strutils.splitWhitespace(limpo):
    result.add(singular(t))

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
  "food",
  # Ciclo 65 (uso real): "loja virtual camiseta
  # personalizada" (leve) voltou sem fonte e a pesquisa
  # direta trouxe "Loja, Ecuador - Wikipedia" e turismo
  # em Loja provados so por "loja" -- nome de cidade e
  # formato de comercio, nao prova loja virtual de
  # camiseta, e fonte fraca bloqueia a retentativa no
  # outro mercado (igual "food", ciclo 64). Quem prova
  # e virtual/camiseta/personalizada. Sem outro termo
  # de assunto, o fallback por letras mantem "loja".
  "loja",
  # Ciclo 66 (uso real): "home office ergonomico
  # orcamento fechado" (autonomo) voltou sem fonte e a
  # pesquisa direta trouxe "Home | LinkedIn" (aluguel
  # em Melbourne) e "The Home Depot" provados so por
  # "home" -- casa em ingles, contexto igual "casa"
  # (ciclo 60), nao prova home office ergonomico, e
  # fonte fraca bloqueia a retentativa (igual loja/
  # food). Quem prova e office/ergonomico. Sem outro
  # termo de assunto, o fallback mantem "home".
  "home",
  # Ciclo 67 (uso real): "site para barbearia com
  # agendamento" e "pagina de vendas para ebook de
  # receitas" voltaram sem fonte; a pesquisa direta
  # trouxe "Google Sites" e definicao de dicionario
  # "SITE"/"Pagina" provados so por site/pagina --
  # formato web (igual aula/episodio), nao prova
  # barbearia/agendamento nem ebook/receita, e fonte
  # fraca bloqueia a retentativa. Quem prova e o
  # assunto depois do formato. Sem outro termo, o
  # fallback por letras mantem site/pagina.
  "site", "pagina",
  # Ciclo 68 (uso real): formato de conteudo provado
  # sozinho -- "unboxing tenis corrida" trouxe a
  # definicao "Unboxing - Wikipedia" como fato do
  # leve (sem tenis/corrida), "tutorial maquiagem
  # festa junina" trouxe TutorialsPoint de programacao
  # e "como fazer horta apartamento" trouxe a cidade
  # de Como (Italia), bloqueando a retentativa.
  # Formato/pergunta nao prova assunto (igual aula/
  # episodio/site); quem prova e tenis/maquiagem/
  # horta. Sem outro termo, fallback mantem o formato.
  "unboxing", "tutorial", "como",
  # Ciclo 69 (uso real): "agenda consultas clinica
  # odontologica" sem fonte, pesquisa trouxe dicionario
  # "AGENDA" provado so por agenda; "estoque pecas
  # oficina mecanica" (autonomo) trouxe outlet de
  # roupa "Estoque" provado por estoque+pecas (roupa),
  # sem oficina/mecanica. Agenda/estoque/peca sao
  # gestao generica, nao provam clinica nem oficina;
  # quem prova e consulta/clinica/odontologica e
  # oficina/mecanica. Sem outro termo, fallback mantem.
  "agenda", "estoque", "peca",
  # Ciclo 70 (uso real): tipo de estabelecimento/
  # formato provado sozinho -- "escola futebol
  # criancas" trouxe Escola de Governo, "fabrica
  # moveis planejados" trouxe Fabrica de piso dos
  # EUA, "clinica veterinaria banho tosa" trouxe
  # CLINICA de saude humana e "delivery pizza
  # artesanal" trouxe DoorDash de Reston provado por
  # delivery+pizza. Estabelecimento nao prova o ramo
  # (igual loja, ciclo 65); quem prova e futebol/
  # movei/veterinaria/pizza artesanal.
  "escola", "fabrica", "clinica", "delivery",
  # Ciclo 71 (uso real): idem estabelecimento --
  # "hotel fazenda familia piscina" trouxe Hotels.com,
  # "academia crossfit iniciantes" trouxe Academia.edu
  # (artigos), "farmacia manipulacao veterinaria"
  # trouxe definicao es de farmacia e "pet shop
  # delivery racao" trouxe Petco de Highland provado
  # por pet+shop, sem racao. Quem prova e fazenda/
  # piscina, crossfit, manipulacao/veterinaria, racao.
  "hotel", "academia", "farmacia", "pet", "shop",
  # Ciclo 72 (uso real): formato/ferramenta generica
  # -- "chatbot atendimento clinica" trouxe Chatbot
  # App em holandes provado so por chatbot,
  # "monitoramento cameras seguranca" trouxe definicao
  # de monitoramento provada por monitoramento+
  # seguranca (sem camera) e "editor video celular
  # android" trouxe Clipchamp web provado por editor+
  # video (sem celular/android). Quem prova e
  # atendimento, camera, celular/android. "servidor"
  # fica fora: e o assunto de "servidor http nim".
  "chatbot", "monitoramento", "seguranca", "editor",
  "video",
  # Ciclo 73 (uso real): "filme aventura familia"
  # sem fonte no padrao; pesquisa trouxe playlist
  # "Filmes Completos Dublados" provada so por filme,
  # bloqueando a fonte certa (TechTudo aventura em
  # familia). Filme e formato de midia (igual video/
  # episodio); quem prova e aventura/familia.
  "filme",
  # Ciclo 78 (uso real): "curso violao iniciante
  # online" no pt-BR trouxe "Cursos online gratuitos
  # com certificado" e escola virtual generica
  # provados por curso+online, sem violao/iniciante;
  # no en-US, dicionario de espanhol "Curso" provado
  # so por curso. Curso/treinamento e formato de
  # ensino (igual aula/escola); quem prova e violao/
  # iniciante. "online" fica: canal que, junto do
  # assunto, ainda ajuda (aula piano online, ciclo
  # 63). Sem outro termo, fallback mantem curso.
  "curso", "treinamento",
  # Ciclo 79 (uso real): "fotografia produto loja
  # virtual" trouxe como fato a definicao espanhola
  # "Fotografia (Wikipedia es)", sem produto/loja, e
  # "fotografo casamento ensaio" a definicao es de
  # fotografo, sem casamento/ensaio -- termo mais
  # longo virava principal e a Wikipedia casava o
  # titulo. Fotografia/foto/fotografo e midia/
  # profissao generica (igual video/filme/editor);
  # quem prova e produto/casamento/ensaio. Sem outro
  # termo, fallback mantem fotografia.
  "fotografia", "foto", "fotografo", "fotografa",
  # Ciclo 80 (uso real): "jardinagem poda arvore
  # quintal" trouxe como fato a definicao "Jardinagem
  # (Wikipedia pt)", sem poda/arvore/quintal, e
  # "musica casamento banda ao vivo" trouxe YouTube/
  # Spotify provados so por musica. Jardinagem e
  # servico/conceito generico e musica e midia (igual
  # filme/video/fotografia); quem prova e poda/
  # arvore e casamento/banda. Sem outro termo,
  # fallback mantem jardinagem/musica.
  "jardinagem", "musica",
  # Ciclo 83 (uso real): "uno 94 motor consumo"
  # trouxe a definicao de economia "Consumo
  # (Wikipedia pt)" e "gol g5 manutencao preco" a
  # desambiguacao "Manutencao (Wikipedia pt)", sem
  # uno/gol/motor -- palavra mais longa virava
  # principal e a Wikipedia casava o titulo.
  # Consumo/manutencao e conceito/servico generico
  # (igual energia/pagamento); quem prova e uno/
  # motor e gol. Sem outro termo, fallback mantem.
  "consumo", "manutencao",
  # Ciclo 84 (uso real): "maquina lavar roupa
  # frontal" trouxe a definicao de mecanica "Maquina
  # (Wikipedia pt)", sem roupa/frontal. Maquina e
  # conceito generico (igual energia/consumo); quem
  # prova e roupa/frontal. Sem outro termo, fallback
  # mantem maquina ("maquina de costura" costura
  # prova, "maquina fotografica" fotografica prova).
  "maquina",
  # Ciclo 85 (uso real): "banco dados sqlite backup"
  # trouxe login de banco financeiro provado so por
  # banco, "api rest autenticacao token" a definicao
  # de API e "app lista compras celular" loja de
  # apps provada so por app. Banco e estabelecimento
  # (igual loja/clinica), api/app e formato de
  # software (igual programa/aplicativo, ja generico;
  # app era o sinonimo que faltava). Quem prova e
  # dados/sqlite, rest/autenticacao, lista/compras.
  "banco", "api", "app",
  # Ciclo 86 (uso real): "faculdade medicina
  # vestibular nota" trouxe a home de uma faculdade
  # generica e "universidade federal inscricao
  # curso" a home da UFRJ provada por universidade+
  # federal, sem inscricao. Faculdade/universidade
  # e estabelecimento de ensino (igual escola/
  # academia); quem prova e medicina/vestibular e
  # inscricao. Sem outro termo, fallback mantem.
  "faculdade", "universidade",
  # Ciclo 87 (uso real): "biblioteca livro
  # emprestimo horario" trouxe a etimologia es
  # "Biblioteca (Wikipedia es)", sem livro/
  # emprestimo, e "teatro peca ingresso horario"
  # cartaz mexicano provado por teatro+horario, sem
  # peca/ingresso. Biblioteca/cinema/teatro/museu e
  # estabelecimento cultural (igual escola/hotel);
  # quem prova e livro/emprestimo, estreia/ingresso,
  # peca, exposicao. Horario sozinho nao prova.
  "biblioteca", "cinema", "teatro", "museu",
  "horario",
  # Ciclo 88 (uso real): "padaria pao frances
  # encomenda" trouxe diretorio de padarias de outra
  # cidade provado por padaria+horario, sem pao/
  # encomenda. Padaria/restaurante/mercado/oficina
  # e estabelecimento (igual loja/hotel/clinica);
  # quem prova e pao/encomenda, pizza, lista/
  # compras, freio/pastilha.
  "padaria", "restaurante", "mercado", "oficina",
  # Ciclo 89 (uso real): "salao beleza unha cabelo"
  # trouxe perfil de Instagram provado por salao+
  # beleza+unha+cabelo com fato de seguidores, sem
  # servico/preco. Salao/barbearia/otica/lavanderia
  # e estabelecimento (igual loja/clinica) e beleza
  # e conceito generico; quem prova e unha/cabelo,
  # corte/barba, lente/grau, edredom/entrega.
  "salao", "beleza", "barbearia", "otica",
  "lavanderia",
  # Ciclo 90 (uso real): estabelecimento de servico
  # -aria/-ora provado sozinho/sem fonte do ramo --
  # imobiliaria, construtora, transportadora,
  # vidracaria e marcenaria sem fonte do assunto
  # (casa/aluguel, lancamento/obra, mudanca/frete,
  # box/espelho, armario/planejado). Igual loja/
  # clinica/oficina: quem prova e o servico/produto,
  # nao o tipo de empresa.
  "imobiliaria", "construtora", "transportadora",
  "grafica", "serralheria", "vidracaria",
  "marcenaria", "funilaria",
  # Ciclo 91 (uso real): "fisioterapeuta joelho dor
  # exercicio" trouxe a definicao es de
  # fisioterapeuta, sem joelho/dor. Profissao de
  # saude e generica (igual fotografo); quem prova
  # e joelho/dor, canal/dente, exame/sangue,
  # ansiedade/sessao. Feminino ja cai no masculino
  # (ciclo 81: medica/psicologa/veterinaria).
  "fisioterapeuta", "dentista", "medico",
  "enfermeiro", "nutricionista", "psicologo",
  "fonoaudiologo", "terapeuta", "veterinario",
  # Ciclo 92 (uso real): "eletricista quadro
  # disjuntor fio" trouxe a definicao "Eletricista
  # (Wikipedia pt)", sem quadro/disjuntor; contador/
  # arquiteto/engenheiro/professor/mecanico sem
  # fonte do ramo. Profissao generica (igual saude,
  # ciclo 91); quem prova e quadro/disjuntor,
  # imposto/declaracao, planta/terreno, calculo/
  # viga, matematica/reforco, motor/embreagem.
  "eletricista", "advogado", "contador",
  "arquiteto", "engenheiro", "professor",
  "encanador", "mecanico", "pintor", "marceneiro",
  "programador", "tatuador", "manicure",
  "maquiador", "costureiro", "cozinheiro",
  # Ciclo 93 (uso real): "internet lenta roteador
  # sinal" trouxe a definicao en de Internet e
  # "bicicleta freio disco pastilha" a definicao es
  # de Bicicleta, sem o problema/peca; celular e
  # computador trouxeram categoria de loja provada
  # pelo aparelho. Aparelho/rede generico nao prova
  # o assunto; quem prova e lenta/roteador, freio/
  # pastilha, tela/quebrada, memoria/disco, aro,
  # Samsung/Galaxy. Bicicleta fica fora: em
  # "bicicleta aro 29" ela e o assunto e o aro e o
  # termo especifico (suite quebrou: Roda de
  # bicicleta e frase 29 pulgadas cairam).
  "internet", "celular", "computador",
  # Ciclo 95 (uso real): "pai filho escola tarefa"
  # trouxe dicionario de pai provado por pai+filho,
  # sem escola/tarefa, e "tio viagem praia casa"
  # hotel chamado Quinta do Tio provado por tio+
  # viagem. Pessoa/familia e contexto (igual
  # pessoa/casa); quem prova e escola/tarefa,
  # amamentacao/leite, aniversario/presente.
  "pai", "mae", "filho", "filha", "irmao", "irma",
  "avo", "tio", "tia", "primo", "prima",
  "namorado", "namorada", "esposa", "marido",
  "familia", "crianca", "bebe", "idoso", "idosa",
  "adolescente", "homem", "mulher",
  # Ciclo 96 (uso real): "praia areia mar onda"
  # trouxe a cidade de Praia (Cabo Verde), "floresta
  # arvore animal trilha" Floresta na Sicilia e
  # "deserto viagem areia duna" a definicao de
  # deserto, sem o assunto. Lugar e contexto (igual
  # casa/bairro); quem prova e areia/onda, arvore/
  # trilha, viagem/duna, piscina/cafe.
  "praia", "floresta", "deserto", "cidade",
  "bairro", "rua", "centro", "montanha", "rio",
  "mar", "campo", "sitio", "fazenda",
  # Ciclo 98 (uso real): "felicidade proposito
  # gratidao vida", "memoria cerebro esquecimento
  # exercicio" e "disciplina habito rotina acordar"
  # trouxeram definicao de Wikipedia do conceito
  # abstrato, sem o assunto pratico. Conceito
  # abstrato generico (igual energia/consumo); quem
  # prova e proposito/gratidao, esquecimento/
  # exercicio, habito/rotina.
  "felicidade", "memoria", "disciplina",
  # Ciclo 99 (uso real): "casamento festa vestido
  # buffet", "aniversario festa bolo decoracao" e
  # "halloween fantasia festa decoracao" trouxeram
  # definicao de Wikipedia do evento, sem vestido/
  # bolo/fantasia. Evento generico (igual filme/
  # episodio); quem prova e vestido/buffet, bolo/
  # decoracao, fantasia, ensaio, banda.
  "casamento", "festa", "aniversario", "halloween",
  "formatura", "batizado", "natal", "carnaval",
  "pascoa",
  # Ciclo 100 (uso real): "geografia mapa rio
  # montanha" e "quimica atomo molecula reacao"
  # trouxeram definicao da disciplina, sem mapa nem
  # atomo. Materia escolar generica (igual curso);
  # quem prova e mapa, atomo, fracao, gramatica,
  # fotossintese. Portugues/ingles ficam (idioma e
  # assunto: "ingles conversacao" fonte de ingles
  # serve).
  "geografia", "quimica", "matematica", "historia",
  "biologia", "fisica", "filosofia", "sociologia",
  "literatura", "redacao", "ciencias",
  # Ciclo 101 (uso real): "politica eleicao voto
  # candidato", "economia inflacao juros mercado",
  # "psicologia ansiedade terapia sessao", "marketing
  # anuncio cliente venda", "jornalismo noticia
  # entrevista pauta" trouxeram definicao da area.
  # Area de conhecimento generica (igual materia);
  # quem prova e eleicao/voto, inflacao/juros,
  # ansiedade/terapia, anuncio/cliente, entrevista.
  "politica", "economia", "direito", "medicina",
  "engenharia", "arquitetura", "arte", "religiao",
  "psicologia", "marketing", "administracao",
  "contabilidade", "jornalismo", "pedagogia",
  "enfermagem", "publicidade",
  # Ciclo 102 (uso real): esporte generico (igual
  # evento); quem prova e cesta/quadra, faixa/
  # tatame, luva/ringue, prancha/onda. Futebol fica
  # fora: "escola futebol criancas" so tem futebol
  # de assunto (ciclo 70) e genericizar reabre a
  # Escola de Governo. Tenis/corrida/xadrez ficam
  # (calcado, deslocamento e jogo sao assunto).
  "basquete", "volei", "judo", "boxe",
  "golfe", "natacao", "ciclismo", "surf", "skate",
  "escalada", "mergulho", "pesca",
  # Ciclo 103 (uso real): "cavalo sela fazenda
  # pasto", "formiga jardim veneno casa", "elefante
  # tromba africa manada" (banda mexicana Elefante),
  # "aranha teia veneno casa" (etimologia) trouxeram
  # definicao/homonimo do animal, sem sela/veneno/
  # tromba. Animal generico; quem prova e sela/
  # pasto, veneno, tromba/manada. Cachorro/gato/
  # peixe ficam fora: pet e assunto ("dieta
  # cachorro" ciclo 57, betta ciclo 54).
  "cavalo", "formiga", "elefante", "aranha",
  "borboleta", "leao", "tigre", "urso", "lobo",
  "cobra", "passaro", "galinha", "abelha",
  # Ciclo 104 (uso real): "planeta orbita telescopio
  # estrela" trouxe definicao espanhola de planeta;
  # "neve montanha frio esqui" definicao de neve.
  # Elemento/natureza generico; quem prova e
  # orbita/telescopio, esqui, represa/turbina,
  # extintor, drenagem, terremoto.
  "planeta", "agua", "fogo", "vento", "chuva",
  "neve", "terra", "oceano", "sol", "lua",
  "estrela",
  # Ciclo 105 (uso real): "estrada asfalto pedagio
  # viagem" trouxe Estrada, sobrenome de ator
  # mexicano. Lugar construido generico (igual
  # praia/cidade, ciclo 96); quem prova e asfalto/
  # pedagio, travessia/pedestre, voo/mala,
  # container/guindaste, fachada/andar.
  "estrada", "ponte", "aeroporto", "porto",
  "predio", "rodovia", "avenida", "praca",
  "parque", "estadio",
  # Ciclo 106 (uso real): "rosa flor jardim buquet"
  # trouxe Rosa, genero botanico espanhol, sem
  # jardim/buquet. Cor e adjetivo de contexto
  # (igual brasileiro, ciclo 62); quem prova e
  # vestido/tecido, parede/tinta, planta/vaso,
  # flor/buquet, cabelo/tinta.
  "vermelho", "azul", "verde", "amarelo", "preto",
  "branco", "rosa", "roxo", "laranja", "marrom",
  "cinza",
  # Ciclo 107 (uso real): "madrugada sono silencio
  # rua" trouxe Madrugada, banda norueguesa;
  # "domingo almoco familia casa" trouxe Domingo,
  # nome espanhol. Tempo e contexto (igual lugar);
  # quem prova e sono/silencio, almoco, cafe/pao,
  # churrasco, reuniao/equipe.
  "manha", "tarde", "noite", "madrugada",
  "segunda", "terca", "quarta", "quinta", "sexta",
  "sabado", "domingo", "feriado", "hoje",
  "amanha", "ontem",
  # Ciclo 108 (uso real): "primavera flor jardim
  # polen" trouxe Primavera, software de projetos;
  # "dezembro natal presente ceia" trouxe Dezembro,
  # o mes. Estacao/mes e contexto (igual tempo);
  # quem prova e flor/jardim, presente/ceia,
  # praia/sorvete, casaco/sopa.
  "verao", "inverno", "primavera", "outono",
  "janeiro", "fevereiro", "marco", "abril",
  "maio", "junho", "julho", "agosto", "setembro",
  "outubro", "novembro", "dezembro",
  # Ciclo 109 (uso real): "madeira mesa movel
  # verniz" trouxe Madeira, ilha turistica;
  # "cobre fio eletrico condutor" definicao do
  # elemento. Material e contexto (igual cor);
  # quem prova e mesa/movel, fio/condutor, anel/
  # quilate, portao/solda, janela/temperado.
  "ouro", "prata", "ferro", "madeira", "vidro",
  "plastico", "papel", "couro", "algodao", "la",
  "seda", "linho", "cobre", "aluminio", "aco",
  # Ciclo 110 (uso real): "medo susto panico fuga"
  # e "coragem desafio risco aventura" trouxeram
  # definicao de dicionario da emocao, sem panico/
  # fuga nem desafio/aventura. Emocao generica
  # (igual felicidade, ciclo 98); quem prova e
  # namoro/beijo, briga/discussao, riso/diversao,
  # choro/luto, meditacao/calma.
  "amor", "odio", "alegria", "tristeza", "medo",
  "coragem", "paz", "esperanca", "raiva",
  "saudade", "paixao",
  # Ciclo 111 (uso real): "pintura tela pincel
  # tinta" definicao espanhola; "bateria baqueta
  # caixa prato" Bateria polonesa (pilha); "flauta/
  # trompete" definicao do instrumento. Arte/
  # instrumento generico; quem prova e tela/pincel,
  # baqueta/prato, sopro/melodia, samba/tango.
  # Piano fica fora: "aula piano online" piano e
  # assunto (ciclo 62).
  "danca", "pintura", "escultura", "poesia",
  "bateria", "flauta", "trompete", "harpa",
  "guitarra", "violao", "saxofone",
  # Ciclo 112 (uso real): "hospital paciente medico
  # leito" trouxe definicao inglesa de hospital,
  # sem paciente/leito. Instituicao generica (igual
  # estabelecimento, ciclos 88-90); quem prova e
  # paciente/leito, missa/altar, carta/selo,
  # boletim/ocorrencia, juiz/audiencia.
  "hospital", "igreja", "shopping", "correio",
  "delegacia", "prefeitura", "camara", "tribunal",
  "cartorio",
  # Ciclo 113 (uso real): "salario pagamento mes
  # trabalho" definicao de salario; "condominio
  # taxa sindico assembleia" definicao de
  # condominio. Conceito financeiro generico;
  # quem prova e pagamento/trabalho, taxa/sindico,
  # contrato/fiador, radar/velocidade, cambio/
  # cotacao.
  "salario", "condominio", "multa",
  "dinheiro", "preco", "desconto", "promocao",
  "oferta",
  # Ciclo 114 (uso real): "telefone antigo
  # discagem pulso" trouxe app e definicao de
  # telefone, nada de discagem. Aparelho generico;
  # quem prova e discagem/pulso, degelo/borracha,
  # resistencia/temperatura.
  "telefone", "televisao", "geladeira", "fogao",
  "microondas", "ventilador", "chuveiro",
  "lampada", "relogio",
  # Ciclo 115 (uso real): "carro cambio
  # automatico tranco" trouxe anuncio de carros
  # a venda provado so por carro. Veiculo
  # generico; quem prova e cambio/tranco,
  # freio/pastilha, vela/ignicao.
  "carro", "onibus", "caminhao",
  "aviao", "trem", "navio", "barco", "trator",
  "helicoptero",
  # Ciclo 116 (uso real): "comida tempero panela
  # pressao" trouxe dicionario espanhol provado
  # so por comida. Refeicao generica; quem prova
  # e tempero/panela, receita/ingrediente.
  "comida", "bebida", "lanche", "sobremesa",
  "refeicao",
  # Ciclo 117 (uso real): "jogo tabuleiro dado
  # carta" trouxe portal de jogos online e
  # personagem chamado Jogo. Lazer generico;
  # quem prova e tabuleiro/dado/carta, pilha/
  # controle.
  "brinquedo", "brincadeira", "diversao",
  "lazer", "passatempo",
  # Ciclo 118 (uso real): "viagem mala aeroporto
  # embarque" trouxe agencia de pacotes provada
  # so por viagem. Turismo generico; quem prova
  # e mala/embarque, passaporte/visto.
  "viagem", "turismo", "passeio", "ferias",
  "excursao",
  # Ciclo 119 (uso real): "livro editora capitulo
  # pagina" trouxe loja de roupa chamada Livro.
  # Publicacao generica; quem prova e editora/
  # capitulo, manchete/redacao.
  "livro", "revista", "jornal", "caderno",
  "agenda", "diario", "album",
  # Ciclo 120 (uso real): "cachorro vacina
  # vermifugo racao" trouxe definicao de cao e
  # anuncio de cachorros. Animal domestico
  # generico; quem prova e vacina/vermifugo,
  # castracao/coleira.
  "gato",
  # Ciclo 121 (uso real): "planta poda adubo
  # vaso" trouxe restaurante e app chamados
  # Planta. Vegetal generico; quem prova e
  # poda/adubo, rega/drenagem.
  "planta", "flor", "arvore", "folha",
  "semente", "muda",
  # Ciclo 122 (uso real): "cabelo tintura raiz
  # descoloracao" trouxe loja e dicionario de
  # cabelo. Corpo generico; quem prova e
  # tintura/raiz, protetor/hidratacao.
  "cabelo", "pele", "rosto", "olho",
  # Ciclo 123 (uso real): "saude exame sangue
  # colesterol" trouxe dicionario e definicao
  # de saude. Conceito generico; quem prova e
  # exame/colesterol, sintoma/tratamento.
  "saude", "doenca",
  # Ciclo 124 (uso real): "movel madeira verniz
  # lixa" trouxe empresa e comando de programacao
  # chamados Movel. Mobiliario generico; quem
  # prova e verniz/lixa, dobradica/parafuso.
  "movel", "mesa", "cama", "sofa", "armario",
  # Ciclo 125 (uso real): "panela pressao fogao
  # receita" trouxe Panela, acucar rapadura em
  # ingles/espanhol. Utensilio generico; quem
  # prova e pressao/valvula, receita/tempo.
  "panela", "frigideira", "chaleira", "bule",
  "travessa", "assadeira",
  # Ciclo 126 (uso real): "camisa lavagem tecido
  # mancha" trouxe lojas de moda provadas so por
  # roupa. Vestuario generico; quem prova e
  # lavagem/mancha, tecido/tamanho.
  "camisa", "calca", "vestido",
  "sapato", "tenis", "casaco", "saia", "blusa",
  # Ciclo 127 (uso real): "jardim grama poda
  # adubo" trouxe prefeitura de Jardim-MS/CE
  # provada so por jardim. Espaco generico; quem
  # prova e grama/poda, adubo/rega.
  "jardim", "quintal", "varanda", "terraco",
  # Ciclo 128 (uso real): "emprego curriculo
  # entrevista vaga" trouxe portais de emprego
  # provados so por emprego/vaga. Trabalho
  # generico; quem prova e curriculo/entrevista.
  "emprego", "vaga",
  # Ciclo 129 (uso real): "escola aula prova
  # nota" trouxe calculadoras de nota provadas
  # por prova/nota. Ensino generico; quem prova
  # e materia/conteudo, turma/horario.
  "escola", "prova", "nota", "aluno", "turma",
  # Ciclo 130 (uso real): "desenho lapis papel
  # sombreamento" trouxe desenho animado provado
  # so por desenho/papel. Arte generica; quem
  # prova e lapis/sombreamento, traco/esboco.
  "desenho", "animacao", "cartum", "quadrinhos",
  # Ciclo 131 (uso real): "bolo chocolate forno
  # receita" trouxe Bolo, faca filipina e DJ.
  # Comida generica; quem prova e chocolate/
  # receita, massa/forno.
  "bolo", "pizza", "cafe", "carne", "peixe",
  "frango", "salada",
  # Ciclo 132 (uso real): "parede tinta massa
  # reboco" trouxe Parede, vila em Portugal;
  # "porta fechadura chave" loja Porta. Casa
  # generica; quem prova e tinta/reboco,
  # fechadura/dobradica.
  "parede", "porta", "janela", "telhado",
  "piso", "teto",
  # Ciclo 133 (uso real): "dinheiro banco conta
  # cartao" trouxe portal financeiro provado por
  # dinheiro/conta/cartao. Banco generico; quem
  # prova e tarifa/limite, fatura/vencimento.
  "conta", "cartao", "credito", "debito",
  # Ciclo 134 (uso real): "caminhada maratona pace
  # tenis" trouxe Corrida, tourada em ingles.
  # Exercicio generico; quem prova e maratona/
  # pace, treino/distancia.
  "caminhada", "treino", "academia",
  "exercicio",
  # Ciclo 135 (uso real): "rede servidor conexao
  # latencia" trouxe Rede, discurso em alemao.
  # Tecnologia generica; quem prova e servidor/
  # latencia, conexao/ping.
  "rede", "site", "pagina", "aplicativo",
  # Ciclo 136 (uso real): "casa quarto sala
  # cozinha" trouxe CASAS/CASA, siglas em ingles.
  # Moradia generica; quem prova e quarto/sala,
  # cozinha/banheiro.
  "casa", "quarto", "sala", "cozinha",
  "banheiro", "apartamento",
  # Ciclo 137 (uso real): "sono insonia
  # travesseiro quarto" trouxe Sonos, caixas de
  # som. Descanso generico; quem prova e
  # insonia/travesseiro, melatonina/rotina.
  "sono", "descanso", "cansaco", "fadiga",
  # Ciclo 138 (uso real): "luz lampada
  # interruptor" trouxe Luz, nome proprio; "som
  # caixa fone" trouxe SOM, escritorio. Sentido
  # generico; quem prova e lampada/tomada,
  # fone/volume.
  "luz", "som", "imagem", "foto", "video",
  "audio",
  # Ciclo 139 (uso real): "tempo relogio
  # calendario" trouxe Tempo, andamento musical;
  # "peso balanca quilo" Peso, moeda. Medida
  # generica; quem prova e relogio/calendario,
  # balanca/quilo.
  "tempo", "peso", "medida", "tamanho",
  "distancia", "altura",
  # Ciclo 140 (uso real): "cor tinta parede"
  # trouxe COR, acao/empresa; "forma circulo"
  # Forma, software. Conceito generico; quem
  # prova e tinta/pintura, circulo/triangulo.
  "cor", "forma", "numero", "letra",
  "palavra", "texto",
  # Ciclo 141 (uso real): "vida morte nascimento
  # historia" trouxe Vida, empresa/serie;
  # "natureza planta animal" Natureza, fundo.
  # Conceito generico; quem prova e nascimento/
  # historia, planta/animal.
  "vida", "natureza", "mundo", "povo",
  # Ciclo 142 (uso real): "dia noite semana mes"
  # trouxe Dia, navegador/agencia. Calendario
  # generico; quem prova e semana/mes, data/
  # feriado.
  "dia", "semana", "mes", "ano", "data",
  # Ciclo 143 (uso real): direcao e contexto,
  # igual cor/material: "norte" sozinho nao prova
  # assunto de bussola/mapa. Quem prova e
  # bussola/mapa, rota/destino.
  "norte", "sul", "leste", "oeste", "centro"]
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

proc termosCurtosEspecificadores*(consulta: string): seq[string] =
  ## Termo curto especificador (ciclo 205, estrutural):
  ## 3-4 letras fora do primeiro, assunto com 3+ termos
  ## -- "programacao nim servidor http" abria com fato
  ## de Python sem nim, "violao dedilhado mpb acordes"
  ## sem mpb e outro assunto. So no meio do assunto:
  ## primeiro curto nao entra ("pao fermentacao
  ## natural levain") nem ultimo ("jogo plataforma
  ## nim": plataforma de jogo sem nim e o contexto
  ## certo, ciclo 158; "jogo cobrinha nim" idem).
  let assunto = termosAssunto(termosRelevancia(consulta))
  if assunto.len >= 3:
    for t in assunto[1 ..< assunto.len - 1]:
      if t.len >= 3 and t.len <= 4 and t notin result:
        result.add(t)

proc casaAgenteVerbo(termo, token: string): bool =
  ## Agente -dor/-sor casa o verbo da mesma raiz (ciclo 156,
  ## morfologia estrutural): "conversor temperatura" perdia a
  ## fonte "Converter Temperatura / converta entre unidades"
  ## porque conversor != converter/converta e so temperatura
  ## casava. Idem calculadora/calcular, gerador/gerar. So no
  ## acerto de cobertura: token normalizado nao muda (generico
  ## "computador"/"editor" continua na lista como esta).
  ## "conversa" nao casa conversor: raiz -sor exige o t do
  ## verbo (converter/converta), nao qualquer prefixo.
  if termo == token: return true
  if termo.len < 7: return false
  if termo.endsWith("dora") or termo.endsWith("dor"):
    let raiz = if termo.endsWith("dora"):
                 termo[0 ..< termo.len - 4]
               else: termo[0 ..< termo.len - 3]
    if raiz.len >= 4 and token.startsWith(raiz):
      return token[raiz.len .. ^1] in
        ["", "r", "ndo", "m", "s", "mos", "ram", "va", "do"]
  if termo.endsWith("sora") or termo.endsWith("sor"):
    let raiz = if termo.endsWith("sora"):
                 termo[0 ..< termo.len - 4]
               else: termo[0 ..< termo.len - 3]
    if raiz.len >= 4 and token.startsWith(raiz & "t"):
      return token[raiz.len + 1 .. ^1] in
        ["er", "a", "e", "em", "o", "endo", "eu", "ido"]
  false

proc acertos(f: Fonte, termos: seq[string]):
    tuple[titulo, trecho, letras, assunto, tituloAssunto: int] =
  ## Termos distintos da consulta no titulo/trecho; `letras` conta
  ## so termo com letra (numero solto, ex. "29", nao prova
  ## assunto) e `assunto` exclui tambem o generico ("plano").
  let tit = tokensRelevancia(f.titulo)
  let tre = tokensRelevancia(f.trecho)
  for t in termos:
    let noTitulo = tit.anyIt(casaAgenteVerbo(t, it))
    let noTrecho = tre.anyIt(casaAgenteVerbo(t, it))
    if noTitulo: inc result.titulo
    if noTrecho: inc result.trecho
    if (noTitulo or noTrecho) and t.anyIt(it.isAlphaAscii):
      inc result.letras
      if t notin TermosGenericosAssunto:
        inc result.assunto
        if noTitulo: inc result.tituloAssunto

proc paresFraseConsulta*(f: Fonte, consulta: string): int =
  ## Pares consecutivos da consulta presentes como frase na
  ## fonte (preposicao opcional entre eles), ciclo 167
  ## estrutural: sentido composto mora na frase -- "mudanca
  ## de apartamento" e mudanca residencial; fonte que casa
  ## mudanca+plano+apartamento espalhados ("Mudanca de
  ## Acomodacao no Plano de Saude", enfermaria->apartamento)
  ## e outro sentido com os mesmos termos. Par com numero
  ## ou unidade apos numero nao conta ("marmita 1800
  ## calorias" nao exige frase).
  let seqConsulta = tokensRelevancia(limparConsulta(consulta))
  var pares: seq[(string, string)] = @[]
  for i in 0 ..< seqConsulta.len - 1:
    let a = seqConsulta[i]
    let b = seqConsulta[i + 1]
    if a.len < 2 or b.len < 2: continue
    if not a.anyIt(it.isAlphaAscii) or
       not b.anyIt(it.isAlphaAscii): continue
    if i > 0 and seqConsulta[i - 1].len > 0 and
       seqConsulta[i - 1].allIt(it.isDigit): continue
    if (a, b) notin pares: pares.add((a, b))
  if pares.len == 0: return 0
  const preps = ["de", "do", "da", "dos", "das", "para",
    "pra", "com", "em", "no", "na", "sobre", "a", "ao", "e",
    "the", "of", "for", "in", "on"]
  for texto in [f.titulo, f.trecho]:
    let toks = tokensRelevancia(texto)
    for (a, b) in pares:
      var achou = false
      for i in 0 ..< toks.len:
        if not casaAgenteVerbo(a, toks[i]): continue
        if i + 1 < toks.len and casaAgenteVerbo(b, toks[i + 1]):
          achou = true
        elif i + 2 < toks.len and toks[i + 1] in preps and
             casaAgenteVerbo(b, toks[i + 2]):
          achou = true
      if achou and result < pares.len:
        inc result
        # Par contado 1x mesmo aparecendo no titulo e trecho:
        # marca removendo da lista de pendentes via sentinela.
        pares[pares.find((a, b))] = ("", "")

proc casaObrigatorios(f: Fonte, consulta: string): bool =
  ## Sem termo obrigatorio, sempre casa; com ele ("betta"), a
  ## fonte tem que menciona-lo no titulo ou no trecho.
  let obrigatorios = termosObrigatorios(consulta)
  let toks = tokensRelevancia(f.titulo & " " & f.trecho)
  if obrigatorios.len > 0 and not obrigatorios.anyIt(it in toks):
    return false
  # Contexto final (ciclo 146, estrutural): ultimo termo com
  # letra de consulta com 3+ termos desambigua o sentido
  # ("mudanca de apartamento" nao e mudanca climatica,
  # "podcast brasileiro de historia" nao e definicao de
  # podcast, "alongamento 10 minutos" nao e asa). Fonte que
  # casa 2+ termos de assunto ja provou e dispensa; casando
  # menos, tem que mencionar o contexto final.
  let termos = termosRelevancia(consulta)
  let letras = termos.filterIt(it.anyIt(it.isAlphaAscii))
  if f.ehWikipedia and letras.len >= 3:
    let contexto = letras[^1]
    if contexto.len >= 4 and contexto notin toks and
       f.acertos(termos).assunto < 2:
      return false
  true

proc filtrarFontesIrrelevantes*(fontes: seq[Fonte],
                                consulta: string): seq[Fonte] =
  ## Fora fonte sem termo do assunto em titulo/trecho:
  ## "bicicleta aro 29" no Bing en-US devolveu 5/5 paginas da lei
  ## de dados da Indonesia, e "plano aquario 40 litros betta"
  ## trazia "Plano, Texas" casando so o generico "plano" + o
  ## numero 40 (ciclo 54). Sem consulta, nao filtra.
  let termos = termosRelevancia(consulta)
  if termos.len == 0: return fontes
  let assunto = termosAssunto(termos)
  for f in fontes:
    let a = f.acertos(termos)
    # Prova por coocorrencia (ciclo 145, estrutural): com 2+
    # termos de assunto, casar 1 so nao prova -- era assim que
    # cada assunto errado novo pedia mais uma palavra na lista
    # de genericos (565 termos no ciclo 143). Um casamento so
    # prova se for o termo principal no titulo, um termo longo
    # especifico no titulo, ou o termo obrigatorio da consulta.
    var prova = false
    if assunto.len == 0:
      prova = a.letras >= 1
    elif assunto.len == 1 or a.assunto >= 2:
      prova = a.assunto >= 1
    else:
      let tit = tokensRelevancia(f.titulo)
      let principal = block:
        var p = ""
        for t in assunto:
          if t.len > p.len: p = t
        p
      prova = principal in tit or
        termosObrigatorios(consulta).len > 0 or
        assunto.anyIt(it.len >= 6 and it in tit)
    if prova and f.casaObrigatorios(consulta):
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
  # Ciclo 205: termo curto especificador tem que estar
  # na fonte (nim/mpb), senao e outro assunto com os
  # termos longos certos. Wikipedia de contexto isenta
  # (FFF sem pla continua referencia generica).
  if consulta.len > 0 and not f.ehWikipedia:
    let fonteToks205 = tokensRelevancia(
      f.titulo & " " & f.trecho)
    if termosCurtosEspecificadores(consulta).anyIt(
        it notin fonteToks205):
      return false
  let a = f.acertos(termos)
  # Unidade depois de numero e quantidade, nao assunto (ciclo
  # 147, estrutural): "marmita 1800 calorias" tinha assunto
  # composto marmita+caloria e o artigo "Marmita" caia na regra
  # do titulo de 1 palavra; "8 itens 100 lanches" idem. O termo
  # logo apos um numero sai do assunto efetivo, sem lista nova.
  var assunto = termosAssunto(termos)
  var unidades: seq[string] = @[]
  if consulta.len > 0:
    let seqConsulta = tokensRelevancia(limparConsulta(consulta))
    for i in 1 ..< seqConsulta.len:
      if seqConsulta[i - 1].len > 0 and
         seqConsulta[i - 1].allIt(it.isDigit):
        unidades.add(seqConsulta[i])
    if unidades.len > 0:
      assunto = assunto.filterIt(it notin unidades)
  let principal = termoPrincipal(termos)
  # Sentido pelo titulo (ciclo 147, estrutural, sem lista nova):
  # os 4 sentidos errados restantes do teste grande.
  let tituloBruto = f.titulo
  let abreParen = tituloBruto.find('(')
  let tituloPrincipal = if abreParen >= 0:
                          tituloBruto[0 ..< abreParen]
                        else: tituloBruto
  let tituloPrincipalToks = tokensRelevancia(tituloPrincipal)
  let fonteToks = tokensRelevancia(f.titulo & " " & f.trecho)
  # Listagem de marketplace nao e fato (ciclo 183,
  # estrutural): "rede descanso varanda" abria ESCOPO com
  # Mercado Livre/Leroy ("Frete gratis... Compre ja...
  # ofertas") e "vela aromatica" com Etsy (shipping).
  # Marcadores de vitrine (2+) e consulta sem pedir
  # compra/preco/oferta; quem pede preco mantem.
  if consulta.len > 0:
    let vitrine = ["frete", "compre", "oferta",
      "parcelado", "shipping", "promocao", "cupom",
      "vendido", "off", "preco"]
    let pedeCompra = tokensRelevancia(consulta).anyIt(
      it in ["comprar", "compra", "preco", "oferta",
             "promocao", "loja", "vender", "venda"])
    # Plataforma de marketplace pelo host (ciclo 187,
    # estrutural, igual booking/airbnb): listagem Etsy
    # de "vela aromatica" so tinha 1 marcador de vitrine
    # (shipping) e abria o ESCOPO ao lado da fonte pt.
    # Quem pede compra/preco mantem a listagem.
    # Ciclo 215: rotulo da plataforma em qualquer
    # posicao do host -- lista.mercadolivre.com.br
    # escapava (primeiro rotulo "lista") e abria o
    # ESCOPO de "bicicleta freio hidraulico sangria"
    # com kits V-brake mais vendidos (regua 5).
    let rotulosVitrine = f.url.toLowerAscii()
      .replace("https://", "").replace("http://", "")
      .replace("www.", "").split('/')[0].split('.')
    let plataformaVitrine = rotulosVitrine.anyIt(it in
      ["etsy", "mercadolivre", "shopee", "ebay",
       "aliexpress", "amazon", "kabum", "pichau"])
    if (vitrine.filterIt(it in fonteToks).len >= 2 or
        plataformaVitrine) and not pedeCompra:
      return false
  # Hospedagem homonima (ciclo 180, estrutural): anuncio
  # de acomodacao com o nome do assunto -- "Castelo de
  # areia, Praia Grande (precos atualizados 2027)" do
  # Booking p/ "castelo de areia praia" e um apartamento,
  # nao fato de castelo. Marcadores de anuncio (2+) e
  # consulta sem pedir hospedagem; quem pede hotel/
  # pousada/apartamento mantem a fonte.
  if consulta.len > 0:
    let marcadores = ["acomodacao", "hospedagem",
      "quarto", "banheiro", "checkin", "diaria",
      "accommodation"]
    let pedidos = ["hotel", "hospedagem", "pousada",
      "apartamento", "reserva", "diaria",
      "quarto", "acomodacao"]
    # Ciclo 215: idem marketplace, rotulo em
    # qualquer posicao (secure.booking.com).
    let rotulosPlat = f.url.toLowerAscii()
      .replace("https://", "").replace("http://", "")
      .replace("www.", "").split('/')[0].split('.')
    let plataforma = rotulosPlat.anyIt(
      it in ["booking", "airbnb"])
    if (marcadores.filterIt(it in fonteToks).len >= 2 or
        plataforma) and
       not pedidos.anyIt(it in termos):
      return false
  # Dicionario/traducao nao prova consulta composta
  # (ciclo 181, estrutural): "corrida 5km iniciantes" sem
  # cache so trazia Merriam-Webster "CORRIDA Definition &
  # Meaning" (bullfight) e SpanishDictionary -- definicao
  # de 1 termo em outro idioma, nao fato do assunto.
  # Tipo da pagina pelo titulo/URL; quem pede definicao/
  # significado/traducao mantem a fonte.
  if consulta.len > 0 and termosComLetra(termos) >= 2:
    let tituloToksDic = tokensRelevancia(f.titulo)
    let urlDic = f.url.toLowerAscii()
    let ehDicionario = tituloToksDic.anyIt(it in
        ["definition", "meaning", "translation",
         "dicionario", "traducao", "significado"]) or
      "/dictionary/" in urlDic or "/translate/" in urlDic
    let pedeDefinicao = tokensRelevancia(consulta).anyIt(
      it in ["definicao", "significado", "traducao",
             "dicionario", "definition", "meaning"])
    if ehDicionario and not pedeDefinicao:
      return false
  # Pagina de desambiguacao nunca prova assunto (ciclo 149,
  # estrutural): ela so lista sentidos -- "Horta" (en,
  # disambiguation) entrava como fato p/ "horta apartamento".
  # Marcador e do tipo da pagina, nao do assunto.
  if f.ehWikipedia and ("disambiguation" in fonteToks or
     "desambiguacao" in fonteToks or
     ("pode" in fonteToks and "referir" in fonteToks and
      tituloPrincipalToks.filterIt(it.len >= 3).len <= 1)):
    return false
  # Principal com maiuscula na consulta e nome proprio
  # ("Salvador", "Iracema"): o contexto e formato, nao sentido.
  var principalProprio = false
  let palavrasConsulta = strutils.splitWhitespace(consulta)
  for i in 1 ..< palavrasConsulta.len:
    let p = palavrasConsulta[i]
    if p.len > 0 and p[0].isUpperAscii and
       tokensRelevancia(p) == @[principal]:
      principalProprio = true
  if palavrasConsulta.len >= 2 and
     palavrasConsulta[0].len > 0 and
     palavrasConsulta[0][0].isUpperAscii and
     tokensRelevancia(palavrasConsulta[0]) == @[principal] and
     palavrasConsulta[1].len > 0 and
     palavrasConsulta[1][0].isLowerAscii:
    principalProprio = true
  # Contexto ausente (ciclo 150, estrutural, sem lista nova):
  # fonte que casa 1 termo de assunto e nenhum outro termo
  # longo da consulta e sentido solto/definicao generica --
  # "Literatura infantil" p/ "bolo aniversario infantil",
  # "Jogo eletronico" p/ "jogo plataforma nim", "Curriculo"
  # (educacao) p/ "curriculo programador", receita grega
  # "Horta" p/ "horta apartamento", "Google Planilhas" p/
  # "planilha controle estoque", "Lasanha" sem frango.
  # Unidade apos numero nao e contexto ("marmita 1800
  # calorias" fica), termo curto idem ("xadrez nim" fica),
  # nome proprio e frase especifica provam sozinhos.
  if consulta.len > 0 and a.assunto == 1 and
     not principalProprio and
     not termosObrigatorios(consulta).anyIt(it in fonteToks) and
     not mencionaEspecificoTexto(f.trecho, consulta):
    let longos = termos.filterIt(it.len >= 4 and
      it.anyIt(it.isAlphaAscii) and it notin unidades)
    let presentes = longos.filterIt(it in fonteToks)
    # Assunto composto com o principal presente e o artigo
    # certo ("Tecnica pomodoro" p/ "relogio pomodoro nim");
    # reprova assunto unico sem contexto ou principal ausente
    # ("Jogo eletronico" sem plataforma, "Lista de generos"
    # sem terror).
    if longos.len >= 2 and presentes.len <= 1 and
       (assunto.len <= 1 or principal notin fonteToks):
      return false
  # Principal ausente (ciclo 151, estrutural): casando no
  # maximo 1 termo de assunto e sem o termo principal na
  # fonte, o fato e de outro assunto -- "Lista de generos
  # cinematograficos" p/ "lista filmes terror" casa lista e
  # filme, mas terror nao aparece. Obrigatorio ("betta") e
  # frase especifica provam sem o principal.
  # Principal so no fim do trecho aprofundado (ciclo 177,
  # estrutural): pagina lida traz navegacao/recomendacoes
  # -- "treino natacao iniciantes" abria com video de
  # treino em casa sem natacao no titulo/inicio, o termo
  # so aparecia depois no texto da pagina. Principal tem
  # que estar no titulo ou nos primeiros 240 caracteres
  # do trecho (o fato visivel), casando <=1 assunto.
  if consulta.len > 0 and principal.len >= 5 and
     principal notin fonteToks and a.assunto <= 1 and
     # Primeiro termo do assunto no titulo prova o
     # contexto (ciclo 190): "Terrario" p/ terrario
     # suculentas vidro, principal suculenta ausente.
     not (f.ehWikipedia and assunto.len >= 2 and
          assunto[0].len >= 4 and
          tituloPrincipalToks.filterIt(it.len >= 3).len <= 1 and
          assunto[0] in tituloPrincipalToks) and
     not termosObrigatorios(consulta).anyIt(it in fonteToks) and
     not mencionaEspecificoTexto(f.trecho, consulta):
    return false
  # Termo do meio ausente do inicio (ciclo 177, estrutural):
  # pagina aprofundada traz recomendacoes no fim do trecho
  # -- "treino natacao iniciantes" abria com video de
  # treino em casa p/ iniciantes, natacao so aparecia
  # depois no texto da pagina. Termo longo do meio da
  # consulta ausente do titulo/inicio (240 chars), com os
  # vizinhos presentes, e sentido trocado. Ausente no
  # fim (hamburguer, nim) ou no comeco (entregadora) nao
  # reprova: contexto final/comeco tem regra propria.
  if consulta.len > 0 and termos.len == 3 and
     # Artigo wiki de titulo 1 palavra = primeiro termo
     # e contexto, nao sentido trocado (ciclo 190).
     not (f.ehWikipedia and assunto.len >= 2 and
          tituloPrincipalToks.filterIt(it.len >= 3).len <= 1 and
          assunto[0] in tituloPrincipalToks) and
     not termosObrigatorios(consulta).anyIt(it in fonteToks) and
     not mencionaEspecificoTexto(f.trecho, consulta):
    let inicioToks = tokensRelevancia(f.titulo & " " &
      f.trecho[0 ..< min(240, f.trecho.len)])
    for i in 1 ..< termos.len - 1:
      if termos[i].len >= 5 and
         termos[i] notin inicioToks and
         termos[i - 1] in inicioToks and
         termos[i + 1] in inicioToks:
        return false
  # Entidade nomeada pelo titulo capitalizado composto
  # (ciclo 151, estrutural): 2+ palavras capitalizadas no
  # titulo da Wikipedia, com uma fora da consulta e outra
  # dentro, e nome proprio de uma entidade que a consulta
  # (em minusculas) nao pediu -- "Operacao Castelo de Areia"
  # (Policia Federal) p/ "castelo areia". Titulo em caixa de
  # frase ("Tecnica pomodoro", "Bolo de cenoura") tem 1
  # capitalizada; nome pedido ("Dom Casmurro") nao tem
  # palavra fora; frase especifica prova ("Fiat Uno" com
  # 1994 no trecho p/ "uno 94").
  if f.ehWikipedia and consulta.len > 0 and
     not mencionaEspecificoTexto(f.trecho, consulta):
    var capFora, capDentro = 0
    for p in strutils.splitWhitespace(tituloPrincipal):
      if p.len == 0 or not p.runeAt(0).isUpper: continue
      if p.anyIt(it.isAlphaAscii) and
         not p.anyIt(it.isLowerAscii): continue  # sigla
      let toksP = tokensRelevancia(p)
      if toksP.len != 1 or toksP[0].len < 3: continue
      if toksP[0] in ["wikipedia", "wikidata"]: continue
      if toksP[0] in termos: inc capDentro
      else: inc capFora
    # Entidade de 2 capitalizadas (ciclo 174, estrutural):
    # "Jornal Pequeno" p/ "horta apartamento pequeno" casa
    # so o principal (pequeno) e nenhum outro termo longo
    # -- nome proprio de jornal, nao horta. So com 3+
    # termos longos na consulta: "Tecnica Pomodoro" p/
    # "relogio pomodoro nim" e "Turismo no Japao" p/
    # "viagem Japao" tem 2 e ficam.
    let longosEnt = termos.filterIt(it.len >= 4 and
      it.anyIt(it.isAlphaAscii) and it notin unidades)
    let presentesEnt = longosEnt.filterIt(it in fonteToks)
    if capFora >= 1 and capDentro >= 1 and
       (capFora + capDentro >= 3 or
        (a.assunto <= 1 and longosEnt.len >= 3 and
         presentesEnt.len <= 1)):
      return false
  # Rota/entidade nomeada generico+preposicao+nome proprio
  # (ciclo 153, estrutural): assunto unico e o nome proprio
  # e o titulo da Wikipedia e "<generico da consulta> de/do
  # <Nome Proprio>" -- "Viagem do Japao" e a rota comercial
  # de 1550-1639, nao viagem p/ o Japao. "Bolo de cenoura"
  # fica: cenoura e minuscula no titulo, nao nome proprio.
  # "Turismo no Japao" fica: turismo nao esta na consulta.
  if f.ehWikipedia and consulta.len > 0 and assunto.len == 1:
    let palavrasT = strutils.splitWhitespace(tituloPrincipal)
    if palavrasT.len == 3:
      let toks0 = tokensRelevancia(palavrasT[0])
      let toks1 = tokensRelevancia(palavrasT[1])
      let toks2 = tokensRelevancia(palavrasT[2])
      if toks0.len == 1 and toks0[0] in termos and
         toks0[0] notin assunto and
         toks1.len == 1 and toks1[0] in ["de", "do", "da",
           "dos", "das", "a", "ao", "no", "na"] and
         toks2 == assunto and palavrasT[2].len > 0 and
         palavrasT[2].runeAt(0).isUpper:
        return false
  if f.ehWikipedia and principal.len >= 5:
    # Principal so no parenteses desambiguador nao e o assunto
    # do artigo: "Boa Viagem (Salvador)" p/ "viagem Salvador"
    # e bairro, nao viagem; "Salvador (Bahia)" prova normal.
    var parenToks: seq[string] = @[]
    if abreParen >= 0:
      let fecha = tituloBruto.find(')', abreParen)
      if fecha > abreParen:
        parenToks = tokensRelevancia(
          tituloBruto[abreParen + 1 ..< fecha])
    # Parenteses que cobre 2+ termos do assunto e subtitulo
    # descritivo, nao desambiguador: "Nim (linguagem de
    # programacao)" p/ "nim linguagem programacao" prova.
    let parenAssunto = assunto.filterIt(it in parenToks).len
    if principal in parenToks and
       principal notin tituloPrincipalToks and
       parenAssunto < 2:
      return false
    # Desambiguador de outro sentido: titulo principal de 1
    # palavra = o principal, parenteses com termo fora da
    # consulta e contexto da consulta ausente da fonte --
    # "Alongamento (asa)" p/ "alongamento 10 minutos" e
    # aerodinamica, nao exercicio. "Betta (peixe)" nao cai:
    # o principal la e aquario, nao betta.
    # Nome proprio (principalProprio, acima): o parenteses e
    # qualificacao de lugar ("Salvador (Bahia)"), nao sentido.
    if tituloPrincipalToks == @[principal] and abreParen >= 0 and
       not principalProprio:
      let fechaParen = tituloBruto.find(')', abreParen)
      if fechaParen > abreParen:
        let desamb = tokensRelevancia(
          tituloBruto[abreParen + 1 ..< fechaParen]).filterIt(
          it notin ["wikipedia", "wikidata", "pt", "es", "en"])
        let contextoAusente = termos.anyIt(
          it != principal and it.anyIt(it.isAlphaAscii) and
          it notin fonteToks)
        if desamb.len > 0 and
           not desamb.anyIt(it in termos) and contextoAusente:
          return false
  # Instancia especifica pelo nome proprio no titulo (ciclo
  # 148, estrutural, sem lista nova): titulo da Wikipedia com
  # palavra capitalizada fora da consulta (depois da 1a) e
  # artigo de uma instancia/lugar que a consulta nao pediu --
  # "Corrida Internacional de Sao Silvestre" p/ "corrida 5 km"
  # e uma prova especifica, "Energia solar em Portugal" p/
  # "energia solar" e o recorte de um pais. Nome proprio que
  # a consulta pediu prova normal ("Dom Casmurro", "Tecnica
  # Pomodoro", "Salvador (Bahia)"); a 1a palavra e o assunto
  # capitalizado ("Fiat Uno" p/ "uno 94", "Xadrez"). Frase
  # especifica no trecho tambem prova: e a instancia pedida.
  if f.ehWikipedia and consulta.len > 0 and assunto.len >= 1 and
     not mencionaEspecificoTexto(f.trecho, consulta):
    let palavrasTitulo = strutils.splitWhitespace(tituloPrincipal)
    for i in 1 ..< palavrasTitulo.len:
      let p = palavrasTitulo[i]
      if p.len == 0: continue
      let toksP = tokensRelevancia(p)
      # Sigla toda maiuscula ("PPC") e o sufixo do site
      # ("Servidor - Wikipedia, a enciclopedia livre") nao
      # sao nome proprio da instancia.
      let sigla = p.anyIt(it.isAlphaAscii) and
        not p.anyIt(it.isLowerAscii)
      if toksP.len == 1 and toksP[0].len >= 3 and
         toksP[0] notin termos and
         toksP[0] notin ["wikipedia", "wikidata"] and
         not sigla and p.runeAt(0).isUpper:
        return false
  # Termo curto no titulo rouba o sentido (ciclo 147): fonte
  # com o termo curto (<=3, sigla/nome ambiguo) no titulo e o
  # principal so no trecho e sobre o termo curto no outro
  # sentido -- "Jogo de tabuleiro nim" (nim = jogo chines)
  # p/ "xadrez nim" (nim = linguagem). Principal no titulo
  # continua provando normal. Ciclo 168: titulo tambem com
  # termo longo do assunto nao e roubo -- "Castelo do Rei"
  # p/ "castelo rei rainha principe" tem castelo no titulo
  # e principe/rainha no trecho; rei curto e legitimo.
  if assunto.len >= 2 and principal.len >= 5 and
     principal notin tokensRelevancia(f.titulo) and
     principal in tokensRelevancia(f.trecho) and
     assunto.anyIt(it.len <= 3 and
                   it in tokensRelevancia(f.titulo)) and
     not assunto.anyIt(it.len >= 5 and
                       it in tokensRelevancia(f.titulo)):
    return false
  # Titulo Wikipedia sem termo do assunto (ciclo 178,
  # estrutural): artigo sobre obra derivada/personagem que
  # so menciona o assunto no trecho -- "Capitu (filme)"
  # p/ "resumo livro dom casmurro". Frase composta no
  # titulo prova ("Editor de texto" p/ editor texto nim,
  # assunto so nim); obrigatorio/especifico tambem.
  if f.ehWikipedia and consulta.len > 0 and
     a.tituloAssunto == 0 and
     Fonte(titulo: f.titulo, trecho: "")
       .paresFraseConsulta(consulta) == 0 and
     not termosObrigatorios(consulta).anyIt(
       it in tokensRelevancia(f.titulo)) and
     not mencionaEspecificoTexto(f.trecho, consulta):
    return false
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
    # Titulo de 1 palavra so ("O Principe", "Servidor",
    # "Compras", "Podcast") e definicao/sentido solto: nao prova
    # o assunto composto do pedido (teste grande ciclo 145).
    # Titulo composto com o principal ("Tecnica Pomodoro",
    # "Dom Casmurro") continua provando.
    let tituloToks = tituloPrincipalToks.filterIt(it.len >= 3)
    # Titulo de 1 palavra prova quando o assunto efetivo e 1
    # termo so ("Marmita" p/ "marmita 1800 calorias", ciclo
    # 147) ou o resto do assunto e termo curto ambiguo
    # ("Xadrez" p/ "xadrez nim": o fato certo e o do
    # principal; nim sozinho traria o jogo chines).
    let restoCurto = assunto.allIt(it == principal or it.len <= 3)
    if principal.len >= 5 and principal in tituloToks and
       (tituloToks.len >= 2 or a.assunto >= 2 or
        assunto.len <= 1 or restoCurto):
      return true
    # Titulo de 1 palavra = primeiro termo do assunto e
    # outro termo do pedido no trecho (ciclo 190):
    # "Terrario" com vidro no trecho p/ terrario
    # suculentas vidro e o artigo de contexto certo.
    if tituloToks.len <= 1 and assunto.len >= 2 and
       assunto[0].len >= 4 and assunto[0] in tituloToks and
       a.letras >= 2:
      return true
  # Termo obrigatorio no titulo e o assunto, mesmo cobrindo 1
  # termo so: artigo "Betta" entra p/ "aquario 40 litros betta"
  # mesmo sem citar aquario/litros no trecho (ciclo 54).
  if consulta.len > 0 and a.assunto >= 1 and
     termosObrigatorios(consulta).anyIt(
       it in tokensRelevancia(f.titulo)):
    return true
  # Frase composta prova o ESCOPO (ciclo 172, estrutural):
  # termos genericos fora do assunto formam o sentido junto
  # -- "Editor de texto" p/ "editor texto nim" cobria 0 do
  # assunto (so "nim") e o ESCOPO voltava vazio mesmo com a
  # fonte certa. Frase da consulta + titulo do assunto.
  if consulta.len > 0 and a.letras >= 2 and a.titulo >= 1 and
     f.paresFraseConsulta(consulta) >= 1:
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

proc fonteEspanholUrl*(f: Fonte): bool =
  ## Idioma espanhol declarado na URL/titulo (ciclo 175,
  ## estrutural): host "es.", segmento "/es/" no caminho ou
  ## "(Wikipedia es)". Pedido em portugues com fato em
  ## espanhol de sentido certo ("lista de compras" ->
  ## pagina /es/, "Servidor" es) nao e fato errado, mas
  ## fonte em portugues do mesmo assunto abre o ESCOPO e
  ## a espanhola entra depois/fallback. Ingles nao
  ## penaliza: fonte tecnica focada em ingles e o fato
  ## certo ("servidor http nim" -> asynchttpserver).
  let url = f.url.toLowerAscii()
  let host = dominioFonte(url)
  if host.startsWith("es.") or "/es/" in url or
     "/es_" in url or "/es-" in url or
     url.endsWith("/es") or "(wikipedia es)" in
     f.titulo.toLowerAscii():
    return true
  # Sem marcador na URL (concepto.de, tumenusemanal):
  # stopwords exclusivas do espanhol no titulo/trecho
  # contra as exclusivas do portugues. Compartilhadas
  # (de, para, por, que, a) nao contam p/ nenhum lado.
  # "e"/"o" fora das exclusivas pt (ciclo 187): tambem
  # sao espanhol ("natural e incorporando", "nocivo o
  # sustancias") e empatavam a contagem da loja es de
  # vela (es=4, pt=2, 4 nao e > 2*2) mesmo havendo pt.
  const ptExclusivas = ["uma", "um", "em", "do",
    "da", "ao", "seu", "sua", "os", "as", "com",
    "tambem", "nao", "voce"]
  var es, pt = 0
  for t in tokensRelevancia(f.titulo & " " & f.trecho):
    # Ciclo 184: "vela aromatica artesanal" trazia loja
    # es sem marcador ("nuestra coleccion... hechas a
    # mano una por una por nosotros") -- pronomes es
    # exclusivos que faltavam na contagem.
    if t in ["la", "el", "los", "las", "una", "un", "es",
             "en", "y", "del", "al", "su", "con", "tiene",
             "nuestra", "nuestro", "nosotro", "tambien",
             "muy", "pero", "sin", "hasta"]:
      inc es
    elif t in ptExclusivas:
      inc pt
  es >= 4 and es > 2 * pt

proc penalidadeTipoPagina*(f: Fonte,
                           consulta: string): int
  ## Declarada aqui, definida apos metaDocumento/
  ## catalogoTudoPara/temPrecoMonetario/
  ## negaTermoConsulta: penalidade unica do tipo da
  ## pagina (ciclo 222).

proc pontuarFonte(f: Fonte, termos: seq[string],
                  consulta: string): int =
  ## Melhor fonte do dominio: cobertura do assunto, titulo do
  ## assunto, frase especifica no trecho e Wikipedia pesam;
  ## tamanho do trecho so desempata (teto p/ nao premiar verboso).
  ## Ciclo 222 (estrutural): a penalidade do tipo da pagina
  ## entra aqui tambem -- antes ela so valia na cobertura do
  ## ESCOPO, e o rigor leve (escolherFonteLeve) e o dedupe
  ## por dominio escolhiam a loja/meta que o ESCOPO ja
  ## rebaixava. Uma regra so, tres caminhos.
  let a = f.acertos(termos)
  result = a.assunto * 10 + a.tituloAssunto * 5 +
    min(f.trecho.len, 300) div 25
  if f.ehWikipedia: result += 8
  result -= f.penalidadeTipoPagina(consulta)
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
  var trechosVistos: seq[string] = @[]
  for f in fontes:
    # Fato sindicado (ciclo 182, estrutural): mesmo trecho
    # em dominios diferentes repetia 3x no ESCOPO ("manga
    # fruta vitaminas" -> gshow/saudevitalidade/receitas
    # com o mesmo texto). Inicio identico de 8+ tokens e
    # o mesmo fato; fica a primeira ocorrencia.
    let toksTrecho = tokensRelevancia(f.trecho)
    if toksTrecho.len >= 8:
      let chave = toksTrecho[0 ..< 8].join(" ")
      if chave in trechosVistos: continue
      trechosVistos.add(chave)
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

proc textoConvite*(texto: string): bool =
  ## Convite em 2a pessoa / interrogativo /
  ## exclamativo (ciclo 224, estrutural, regua 7):
  ## "Voce quer ampliar o seu leque de habilidades
  ## na pintura?" (aquarela), "Para voce desenhar
  ## ou mesmo escrever!" (caligrafia), "Quer saber
  ## mais? Se gostou da manobra..." (parapente,
  ## regua 6) -- convite ao leitor nao e fato do
  ## assunto. Pronome de 2a pessoa e pontuacao sao
  ## gramatica, nao lista de genericos do assunto.
  let toks = tokensRelevancia(texto)
  "voce" in toks or "voces" in toks or
    '?' in texto or '!' in texto

proc textoImperativo*(texto, consulta: string): bool =
  ## Convite imperativo sem voce/? (ciclo 227,
  ## estrutural, regua 8): "Aprenda tecnicas de
  ## manejo da colmeia Langstroth" (apicultura),
  ## "Calcule o novo tempo de exposicao"
  ## (fotografia), "Aprenda como usar soda
  ## caustica" (saboaria) e "Aprenda perspectiva
  ## com um ponto de fuga" (desenho) abriam o
  ## ESCOPO -- ordem ao leitor, nao fato do
  ## assunto. Sinal gramatical, sem lista de
  ## verbos: a frase comeca com forma de
  ## imperativo/subjuntivo (-a/-e, fora sufixo de
  ## substantivo -ia/-cao/-dade/-mento/-agem)
  ## seguida de complemento (artigo/como/mais/
  ## tudo/gerundio, ou nome + preposicao); frase
  ## declarativa comeca com artigo/preposicao ou
  ## nome + de/do/da ("A trama passa...",
  ## "Historia da tecelagem..."). "Vamos
  ## aprender"/"Que tal aprender" idem. Quem
  ## pede o verbo na consulta mantem a fonte.
  ## So a 1a frase do fato conta (ciclo 228):
  ## guia declarativo com "confira se os quadros
  ## servem" depois do fato nao penaliza, igual
  ## ao voce do ciclo 224. E imperativo
  ## encadeado e instrucao, nao convite: "Derreta
  ## a cera de soja, adicione a essencia e
  ## despeje no pote" (guia de vela, ciclo 207)
  ## e passo a passo -- 2+ clausulas imperativas
  ## na frase isentam; convite e imperativo unico
  ## com complemento.
  let toksConsulta = tokensRelevancia(consulta)
  const funcao = ["para", "como", "onde",
    "quando", "sobre", "entre", "desde", "antes",
    "depois", "ainda", "assim", "tambem",
    "apenas", "cada", "toda", "todo", "outra",
    "outro", "mesma", "mesmo", "primeira",
    "segunda", "terceira", "ultima"]
  const preps = ["de", "do", "da", "dos", "das",
    "para", "com", "em", "no", "na", "nos",
    "nas", "por", "ao", "aos"]
  proc infinitivo(t: string): bool =
    t.len >= 4 and (t.endsWith("ar") or
      t.endsWith("er") or t.endsWith("ir"))
  proc formaImperativa(v: string): bool =
    # Plural -am (ciclo 236, regua 9): "Aprendam a
    # centragem da argila" (ceramica) e "Descubram
    # a solda da alianca" (ourivesaria) abriam o
    # ESCOPO -- imperativo de voces sem o pronome.
    # Morfologia verbal, sem lista de verbos.
    v.len >= 4 and v notin toksConsulta and
      v notin funcao and
      (v.endsWith("a") or v.endsWith("e") or
       (v.len >= 6 and v.endsWith("am"))) and
      not ["ia", "cao", "dade", "mento", "agem",
           "eza", "ura", "ismo", "ista", "ice",
           "ude"].anyIt(v.endsWith(it))
  proc complemento(toks: seq[string],
                   ini: int): bool =
    if toks.len - ini < 2: return false
    let c = toks[ini + 1]
    if c in ["a", "o", "os", "as", "um", "uma",
             "como", "mais", "tudo", "agora",
             "ja"]:
      return true
    # Complemento de classe fechada (ciclo 236,
    # regua 9): possessivo/demonstrativo e o objeto
    # do convite -- "Transforme sua janela com
    # vitral", "Renove seu banheiro com mosaico",
    # "Guarde esta tecnica de cestaria", "Assine
    # nossa newsletter de trico" escapavam porque
    # o complemento nao era artigo. "Siga para
    # mais tinturaria natural" idem: para + mais/
    # artigo e destino do convite, nao sujeito
    # ("Massa para pao cresce" nao casa: para +
    # nome comum fica fora).
    if c in ["seu", "sua", "meu", "minha",
             "nosso", "nossa", "este", "esta",
             "esse", "essa", "isto", "isso",
             "aquele", "aquela"]:
      return true
    if c == "para" and toks.len - ini >= 3 and
       toks[ini + 2] in ["mais", "mai", "a", "o",
                         "as", "os", "um", "uma"]:
      # tokensRelevancia singulariza: mais -> mai.
      return true
    # Objeto direto do assunto (ciclo 236):
    # "Aprenda costura e modelagem" escapava
    # (nome + e, sem preposicao) e "Aprenda
    # ceramica hoje" idem. Nome da consulta logo
    # apos a forma e objeto, nao sujeito.
    if c in toksConsulta:
      return true
    # Imperativo + numero (ciclo 233, regua 8):
    # "Conheca 7 tecnicas de encaixe em
    # marcenaria" abria o ESCOPO -- lista
    # numerada de convite, complemento e a
    # quantidade.
    if c.len >= 1 and c.allIt(it.isDigit):
      return true
    if c.len >= 5 and (c.endsWith("ando") or
        c.endsWith("endo") or c.endsWith("indo")):
      return true
    # Nome + preposicao so com o assunto perto
    # (ciclo 236, regua 9): "Aprenda tecnicas de
    # manejo" (manejo na consulta) e convite, mas
    # o sujeito declarativo "Agulha fina de ponta
    # esferica atravessa a malha" (costura) e
    # "Lamina fina de aco carbono desliza no
    # couro" (navalha) eram penalizados como
    # imperativo invertido -- adjetivo + de +
    # nome fora da consulta e sujeito com verbo
    # depois, nao ordem. Nome + adjetivo +
    # preposicao + assunto idem ("Aprenda
    # tecnicas novas de manejo").
    if toks.len - ini >= 4 and c.len >= 4 and
       c notin funcao and c notin preps and
       toks[ini + 2] in preps and
       toks[ini + 3] in toksConsulta:
      return true
    toks.len - ini >= 5 and c.len >= 4 and
      c notin funcao and c notin preps and
      toks[ini + 3] in preps and
      toks[ini + 4] in toksConsulta
  let frases = dividirFrases(texto)
  if frases.len == 0: return false
  let frase = frases[0]
  let toks = tokensRelevancia(frase)
  if toks.len >= 2 and toks[0] == "vamos" and
     infinitivo(toks[1]):
    return true
  if toks.len >= 3 and toks[0] == "que" and
     toks[1] == "tal" and infinitivo(toks[2]):
    return true
  var ini = 0
  if toks.len > 0 and toks[0] == "nao": ini = 1
  if toks.len - ini < 3: return false
  if not formaImperativa(toks[ini]) or
     not complemento(toks, ini):
    return false
  # Imperativo encadeado = instrucao (ciclo 228):
  # outra clausula imperativa apos virgula ou
  # "e <imperativo>" na mesma frase isenta.
  var clausulas = 1
  for seg in frase.split({',', ';'})[1 .. ^1]:
    let st = tokensRelevancia(seg)
    var si = 0
    if st.len > 0 and st[0] == "e": si = 1
    if st.len - si >= 2 and
       formaImperativa(st[si]) and
       complemento(st, si):
      inc clausulas
  for i in ini + 2 ..< toks.len - 1:
    if toks[i] == "e" and
       formaImperativa(toks[i + 1]) and
       complemento(toks, i + 1):
      inc clausulas
      break
  clausulas < 2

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
  # Frase do assunto (ciclo 152, estrutural): sem termo
  # especifico, o fato era o comeco generico do trecho mesmo
  # quando uma frase depois citava o assunto composto --
  # "Lista de generos" citando terror, "Jogo eletronico"
  # citando plataforma, "Lasanha" citando frango. A frase
  # com mais termos longos distintos da consulta vence o
  # comeco se cobrir 2+ e mais que a 1a frase.
  # Ciclo 209: tambem fora da Wikipedia -- snippet de
  # busca comeca com gancho generico ("Que tal deixa-lo
  # ainda mais bonito... um assento?!" p/ banco madeira
  # jardim assento) e a frase do assunto vem depois.
  # Fora da Wikipedia exige cobrir ESTRITAMENTE mais
  # termos que a 1a frase (empate pelo principal segue
  # so wiki): cabecalho/navegacao repetindo os termos
  # nao rouba o comeco focado.
  if consulta.len > 0:
    let longos = termosRelevancia(consulta).filterIt(
      it.len >= 4 and it.anyIt(it.isAlphaAscii))
    if longos.len >= 2:
      # Principal pesa 2 (ciclo 173, estrutural): a definicao
      # generica cita os termos do titulo ("food truck e um
      # veiculo que vende comida", 2 pontos) e a frase do
      # contexto pedido cita so o principal ("servem
      # refeicoes especificas, como hamburguer", 1) -- o fato
      # abria com a definicao, sem o hamburguer do pedido.
      # Com peso, empatam e o desempate pelo principal
      # escolhe a frase do contexto.
      let principalFato = termoPrincipal(
        termosRelevancia(consulta))
      proc pontos(frase: string): int =
        let toks = tokensRelevancia(frase)
        result = longos.filterIt(it in toks).len
        # Ciclo 218: bonus do principal so levanta
        # frase fraca (1 termo) ate o empate; frase
        # ja com 2+ termos nao ganha -- "Astrofotografia
        # via lactea para iniciantes" (principal +
        # lactea, generica) roubava o fato da frase
        # com lente/regra dos 500 (lactea + lente) na
        # regua 5. Empate mantem a frase de contexto.
        if result < 2 and principalFato in longos and
           principalFato in toks:
          inc result
        # Especificador curto na frase (ciclo 210,
        # estrutural): "nim"/"mpb"/"sql" tem 3 letras e
        # ficava fora dos longos -- o fato abria com a
        # frase generica de servidor sem o nim do pedido
        # (Mummy p/ programacao nim servidor http), e a
        # frase que cita o especificador e a do assunto.
        for esp in termosCurtosEspecificadores(consulta):
          if esp in toks: result += 2
        # Frase convite (ciclo 224): pergunta/2a
        # pessoa nao rouba o fato da frase
        # declarativa do assunto na mesma fonte.
        # Imperativo idem (ciclo 227).
        if textoConvite(frase) or
           textoImperativo(frase, consulta):
          result -= 2
      let frases = dividirFrases(trecho)
      if frases.len >= 2:
        # Empate de pontos: vence a frase com o principal
        # ("lista+filme" no comeco, "filme+terror" depois).
        var melhor = ""
        var melhorPontos = pontos(frases[0])
        for frase in frases[1 .. ^1]:
          let p = pontos(frase)
          if p > melhorPontos or (f.ehWikipedia and
             p == melhorPontos and
             principalFato in tokensRelevancia(frase) and
             principalFato notin tokensRelevancia(frases[0]) and
             melhor.len == 0):
            melhorPontos = p
            melhor = frase
        if melhor.len > 0 and melhorPontos >= 2:
          if melhor.len <= 240: return melhor.strip()
          var fimM = ajustarFimRuna(melhor, 237)
          let espacoM = melhor.rfind(' ', 0, fimM - 1)
          if espacoM > 120: fimM = espacoM
          return melhor[0 ..< fimM].strip() & "..."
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
  # Espanhol fora havendo cobertura em portugues (ciclo
  # 179, estrutural): "lista de compras supermercado" sem
  # cache listava Canva /es_mx/ e Scribd es/ ao lado de
  # fontes pt do mesmo assunto. So-es continua fallback
  # (descoberta/retentativa tratam, ciclo 175).
  if result.anyIt(not it.fonteEspanholUrl):
    result = result.filterIt(not it.fonteEspanholUrl)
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
  var melhorPontos = (-1, -1, -1, -1)
  for (titulo, snippet) in candidatos:
    let cand = Fonte(titulo: titulo, trecho: snippet)
    if not cand.casaObrigatorios(consulta): continue
    let a = cand.acertos(termos)
    let cobertura = if assunto.len > 0: a.assunto else: a.letras
    # Ciclo 172 (estrutural): frase composta de 2+ termos
    # prova o assunto mesmo com os termos genericos fora
    # do assunto -- "Editor de texto" p/ "editor texto nim"
    # (assunto so "nim", artigo "Nim (jogo)" vencia sozinho
    # e o ESCOPO voltava vazio). Ranking por cobertura
    # total, frase, assunto e titulo, igual ao candidato.
    let fraseComposta = a.letras >= 2 and
      cand.paresFraseConsulta(consulta) >= 1
    let tituloOk = (if assunto.len > 0: a.tituloAssunto >= 1
                    else: a.titulo >= 1) or fraseComposta
    # Titulo com o termo obrigatorio ("Betta") cobre o assunto
    # mesmo com snippet de 1 termo so.
    let obrigatorioNoTitulo = termosObrigatorios(consulta).anyIt(
      it in tokensRelevancia(titulo))
    # Ciclo 195 (estrutural): titulo de 1 palavra = primeiro
    # termo do assunto aceita com cobertura 1 -- o ciclo 190
    # liberou esse artigo no ESCOPO/fonteWikipedia, mas o
    # escolherTituloWiki ainda exigia cobertura 2 e o artigo
    # certo ("Compostagem", "Aquaponia", "Terrario") nem era
    # buscado quando o snippet nao citava o 2o termo. Titulo
    # de outro assunto ("Dom Quixote") continua barrado.
    let tituloToks = tokensRelevancia(
      titulo.split('(')[0]).filterIt(it.len >= 3)
    let primeiroTermoTitulo = assunto.len >= 2 and
      assunto[0].len >= 4 and tituloToks.len <= 1 and
      assunto[0] in tituloToks
    let pontos = (a.letras, cand.paresFraseConsulta(consulta),
                  a.assunto, a.tituloAssunto)
    if tituloOk and (cobertura >= minimo or fraseComposta or
                     (obrigatorioNoTitulo and cobertura >= 1) or
                     (primeiroTermoTitulo and
                      cobertura >= 1)) and
       pontos > melhorPontos:
      melhorPontos = pontos
      result = titulo

proc metaDocumento*(f: Fonte, consulta: string): bool =
  ## Resumo de documento compartilhado (ciclo 219,
  ## estrutural): "O documento fornece informacoes
  ## sobre como iniciar apicultura..." e "O documento
  ## fornece instrucoes... emulsao para serigrafia"
  ## abriam o ESCOPO (regua 6; cerveja na regua 5) --
  ## o trecho fala DO documento, nao do assunto.
  ## Coocorrencia "documento <verbo de resumo>" no
  ## trecho; quem pede documento mantem a fonte.
  if "documento" in tokensRelevancia(consulta):
    return false
  let seq = tokensRelevancia(f.trecho)
  for i in 1 ..< seq.len:
    if seq[i - 1] == "documento" and seq[i] in
        ["fornece", "apresenta", "descreve",
         "explica", "aborda", "trata", "detalha"]:
      return true

proc metaPaginaDemonstrativo*(f: Fonte,
                              consulta: string): bool =
  ## Meta-pagina com demonstrativo (ciclo 223,
  ## estrutural, regua 7): "Este e um guia de reparo
  ## simples para restaurar rolamentos de skate",
  ## "preparou este guia util sobre turbina eolica",
  ## "os objetivos deste trabalho foram avaliar a
  ## alface em hidroponia" e "neste artigo vai poder
  ## ficar a conhecer a poda do bonsai" abriam o
  ## ESCOPO -- o trecho fala DA pagina, nao do
  ## assunto, igual ao meta-documento (ciclo 219).
  ## Demonstrativo (classe fechada) a ate 3 tokens de
  ## um tipo de documento; quem pede esse tipo
  ## (guia/video/trabalho na consulta) mantem.
  let toksConsulta = tokensRelevancia(consulta)
  let seq = tokensRelevancia(f.trecho)
  const demonstrativos = ["este", "esta", "estes",
    "estas", "neste", "nesta", "nestes", "nestas",
    "nesse", "nessa", "deste", "desta", "destes",
    "destas", "desse", "dessa"]
  const tipos = ["guia", "documento", "artigo",
    "texto", "video", "tutorial", "post",
    "trabalho", "pagina", "manual"]
  for i in 0 ..< seq.len:
    if seq[i] in demonstrativos:
      for j in i + 1 .. min(i + 3, seq.len - 1):
        if seq[j] in tipos and
           seq[j] notin toksConsulta:
          return true

proc fatoConvite*(f: Fonte, consulta: string): bool =
  ## O fato que abriria o ESCOPO e convite ao leitor
  ## (ciclo 224): penalidade na fonte, guia
  ## declarativo abre. Quem pede pergunta/quiz/
  ## voce mantem a fonte. So o fato escolhido conta:
  ## guia com "voce" numa frase depois do fato
  ## declarativo nao penaliza.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["voce", "voces", "pergunta", "quiz",
        "questionario"]):
    return false
  let fato = fatoDoEscopo(f, consulta)
  textoConvite(fato) or
    textoImperativo(fato, consulta)

proc fatoInstitucional*(f: Fonte,
                        consulta: string): bool =
  ## Pagina institucional (ciclo 225, estrutural,
  ## regua 7): "somos a Ferreiro Artesao, dedicada
  ## a criacao das mais finas facas e laminas"
  ## abria o ESCOPO de "ferreiro forja lamina
  ## tempera aco" -- apresentacao da empresa, nao
  ## fato do assunto. Copula de 1a pessoa do plural
  ## no fato escolhido; "nossos exemplares" de guia
  ## declarativo nao penaliza (possessivo sozinho e
  ## fraco). Quem pede empresa/sobre mantem.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["empresa", "somo", "sobre", "institucional"]):
    return false
  let seq = tokensRelevancia(
    fatoDoEscopo(f, consulta))
  # tokensRelevancia singulariza: somos -> somo.
  if "somo" in seq:
    return true
  # 1a pessoa do plural unica (ciclo 241, regua
  # 9): "Trabalhamos com funilaria de lata",
  # "Atendemos curtume de couro" e "Usamos
  # cookies para melhorar sua experiencia"
  # (yoga) abriam o ESCOPO sem o somos -- a
  # empresa/o site se apresenta. Forma -amos/
  # -emos/-imos e morfologia, sem lista de
  # verbos (nome em -mos singulariza e sai).
  # Encadeada e instrucao/receita, igual
  # imperativo encadeado (ciclo 228):
  # "Misturamos a farinha e assamos o bolo"
  # nao penaliza.
  var primeiraPlural = 0
  # Fato bruto, nao tokensRelevancia: ele
  # singulariza o -s final (trabalhamos ->
  # trabalhamo) e -imo de nome (maximo) viraria
  # falso verbo.
  for palavra in strutils.splitWhitespace(
      fatoDoEscopo(f, consulta)):
    let t = semAcento(palavra.strip(chars =
      {'.', ',', ';', ':', '!', '?', '"', '\'',
       '(', ')'}))
    if t.len >= 6 and t notin toksConsulta and
       (t.endsWith("amos") or t.endsWith("emos") or
        t.endsWith("imos")):
      inc primeiraPlural
  primeiraPlural == 1

proc paginaCurso*(f: Fonte, consulta: string): bool =
  ## Pagina de curso (ciclo 229, estrutural,
  ## regua 8): "Curso de Tear manual e tecelagem
  ## artesanal online gratis" com ementa e
  ## "Certificado: R$ 4,90" seguia abrindo o
  ## ESCOPO da tecelagem mesmo com o preco em
  ## peso 16 (ciclo 226) -- o titulo cobre o
  ## pedido inteiro. "O curso contempla a
  ## confeccao de um caderno... costura copta"
  ## abria o da encadernacao. Tipo da pagina,
  ## igual video/colecao: "curso" no titulo, no
  ## caminho da URL ou como sujeito do fato
  ## ("o curso contempla/oferece/aborda...").
  ## Quem pede curso/aula mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in ["curso", "aula"]):
    return false
  if "curso" in tokensRelevancia(f.titulo):
    return true
  if "/curso" in f.url.toLowerAscii():
    return true
  let seq = tokensRelevancia(
    fatoDoEscopo(f, consulta))
  for i in 1 ..< seq.len:
    if seq[i - 1] == "curso" and seq[i] in
        ["contempla", "oferece", "aborda",
         "inclui", "apresenta", "ensina",
         "mostra", "traz"]:
      return true

proc boilerplateNavegacao*(f: Fonte,
                           consulta: string): bool =
  ## Boilerplate de navegacao de loja (ciclo 230,
  ## estrutural, regua 8): "Grafico De Bordado
  ## Ponto Cruz. Pular para o conteudo. Quando os
  ## resultados de preenchimento automatico
  ## estiverem disponiveis, use as setas..."
  ## abria o ESCOPO do bordado -- link de salto e
  ## busca da loja, nao fato, igual boilerplate
  ## social (ciclo 170). Frase de interface:
  ## "(pular|saltar|ir) para o conteudo" ou
  ## "preenchimento automatico" no trecho.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["pular", "conteudo", "preenchimento"]):
    return false
  let seq = tokensRelevancia(f.trecho)
  for i in 0 ..< seq.len:
    if i + 3 < seq.len and seq[i] in
        ["pular", "saltar", "ir"] and
       seq[i + 1] == "para" and seq[i + 2] == "o" and
       seq[i + 3] == "conteudo":
      return true
    if i + 1 < seq.len and
       seq[i] == "preenchimento" and
       seq[i + 1] == "automatico":
      return true

proc boilerplateLojaLeitura*(f: Fonte,
                             consulta: string): bool =
  ## Boilerplate de loja/leitura (ciclo 240,
  ## estrutural, regua 9): "frete gratis para
  ## todo o Brasil" (sapataria) e "em estoque,
  ## envio em 24 horas" (selaria) abriam o
  ## ESCOPO sem preco monetario -- condicao de
  ## venda, nao fato, igual preco (ciclo 217)
  ## sem o simbolo. "Tempo de leitura: 6
  ## minutos" e breadcrumb "Inicio > Bebidas >
  ## Kombucha" idem: interface da pagina, igual
  ## boilerplate de navegacao (ciclo 230).
  ## Frase de interface de classe fechada no
  ## trecho; quem pede frete/estoque/envio/
  ## leitura mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["frete", "estoque", "envio", "leitura"]):
    return false
  if f.trecho.count('>') >= 2:
    return true
  let seq = tokensRelevancia(f.trecho)
  for i in 0 ..< seq.len:
    if i + 1 < seq.len and
       ((seq[i] == "frete" and
         # tokensRelevancia singulariza:
         # gratis -> gratil.
         seq[i + 1] in ["gratis", "gratil",
                        "gratuito"]) or
        (seq[i] == "em" and
         seq[i + 1] == "estoque") or
        (seq[i] == "envio" and
         seq[i + 1] == "imediato")):
      return true
    if i + 2 < seq.len and seq[i] == "tempo" and
       seq[i + 1] == "de" and
       seq[i + 2] == "leitura":
      return true
    if i + 3 < seq.len and seq[i] == "envio" and
       seq[i + 1] == "em" and
       seq[i + 2].len >= 1 and
       seq[i + 2].allIt(it.isDigit) and
       seq[i + 3] in ["hora", "dia"]:
      return true

proc metaTerceiraPessoa*(f: Fonte,
                         consulta: string): bool =
  ## Meta em 3a pessoa (ciclo 231, estrutural,
  ## regua 8): "Ele explica como conhecer os
  ## dedos da mao direita e as cordas do violao,
  ## e ensina exercicios de dedilhado" abria o
  ## ESCOPO do violao e "Ele aborda a escolha de
  ## fibras..." o da tecelagem -- resumo sobre o
  ## autor/pagina, nao fato, igual meta-documento
  ## (ciclo 219) com pronome no lugar do tipo.
  ## Coocorrencia "ele/ela <verbo de resumo>" no
  ## fato escolhido; "Ela usa de 2 a 5 linhas"
  ## (overloque) e fato e nao penaliza.
  let seq = tokensRelevancia(
    fatoDoEscopo(f, consulta))
  for i in 1 ..< seq.len:
    if seq[i - 1] in ["ele", "ela"] and seq[i] in
        ["explica", "ensina", "aborda",
         "apresenta", "mostra", "descreve",
         "detalha", "traz"]:
      return true

proc metaPrimeiraPessoa*(f: Fonte,
                         consulta: string): bool =
  ## Meta em 1a pessoa / do autor (ciclo 237,
  ## estrutural, regua 9): "Mostro a maturacao
  ## do queijo na queijaria", "Ensino a
  ## defumacao da linguica" e "Explico a torra
  ## do grao de cafe" abriam o ESCOPO -- o autor
  ## se apresenta, nao e fato, igual meta em 3a
  ## pessoa (ciclo 231) sem o pronome. Forma de
  ## 1a pessoa do singular (-o) abrindo a frase
  ## com artigo/como/assunto logo depois e
  ## morfologia, sem lista de verbos: sujeito
  ## nome em -o leva adjetivo/preposicao depois
  ## ("Torno eletrico de ceramica gira",
  ## "Ensino medio de qualidade"), nao artigo.
  ## "O autor explica a tipografia" idem: autor
  ## como sujeito + forma verbal -a/-e. Quem
  ## pede autor ou o verbo mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  let frases = dividirFrases(
    fatoDoEscopo(f, consulta))
  if frases.len == 0: return false
  let toks = tokensRelevancia(frases[0])
  if toks.len < 3: return false
  var ini = 0
  if toks[0] in ["hoje", "agora", "aqui"]:
    ini = 1
  if toks.len - ini >= 3:
    let v = toks[ini]
    let c = toks[ini + 1]
    if v.len >= 5 and v.endsWith("o") and
       v notin toksConsulta and
       (c in ["a", "o", "os", "as", "um", "uma",
              "como"] or c in toksConsulta):
      return true
  if "autor" in toksConsulta or
     "autora" in toksConsulta:
    return false
  var posAutor = -1
  if toks[0] in ["autor", "autora"]:
    posAutor = 0
  elif toks.len >= 3 and
       toks[0] in ["o", "a"] and
       toks[1] in ["autor", "autora"]:
    posAutor = 1
  if posAutor >= 0 and toks.len > posAutor + 1:
    let v = toks[posAutor + 1]
    if v.len >= 4 and v notin toksConsulta and
       (v.endsWith("a") or v.endsWith("e")) and
       v notin ["de", "do", "da", "em", "no",
                "na", "com", "para"]:
      return true

proc fatoInfinitivo*(f: Fonte,
                     consulta: string): bool =
  ## Ementa/objetivo em infinitivo (ciclo 232,
  ## estrutural, regua 8): "Tracar, cortar e
  ## ajustar um rabo de andorinha simples para
  ## unir os cantos de uma caixa" abria o ESCOPO
  ## da marcenaria -- lista de objetivos de
  ## aprendizagem, nao fato. A 1a frase comeca
  ## com infinitivo (-ar/-er/-ir) seguido de
  ## outro infinitivo, artigo, "como" ou termo
  ## da consulta ("Aprender tecelagem...").
  ## Quem pede o verbo mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  let frases = dividirFrases(
    fatoDoEscopo(f, consulta))
  if frases.len == 0: return false
  let toks = tokensRelevancia(frases[0])
  if toks.len < 2: return false
  let v = toks[0]
  if v.len < 5 or v in toksConsulta:
    return false
  if not (v.endsWith("ar") or v.endsWith("er") or
          v.endsWith("ir")):
    return false
  let c = toks[1]
  c in ["a", "como", "o", "os", "as", "um",
        "uma"] or c in toksConsulta or
    (c.len >= 4 and (c.endsWith("ar") or
      c.endsWith("er") or c.endsWith("ir")))

proc fatoEmenta*(f: Fonte, consulta: string): bool =
  ## Ementa em gerundio / modulo numerado (ciclo
  ## 238, estrutural, regua 9): "Aquecendo a cana
  ## no forno, coletando o vidro soprado e
  ## moldando a peca" (vidro) e "Desmontando o
  ## relogio, limpando a engrenagem e revisando
  ## o calibre" (relojoaria) abriam o ESCOPO --
  ## lista de objetivos em gerundio, igual ementa
  ## em infinitivo (ciclo 232) noutra forma
  ## verbal. Frase abre em gerundio e encadeia
  ## 2+ gerundios; gerundio unico de guia
  ## ("Aquecendo a cana, o vidro amolece") e fato
  ## e nao penaliza. "Modulo 1: telescopio e
  ## montagem. Modulo 2: alinhamento" (astronomia)
  ## idem: unidade curricular numerada abrindo o
  ## fato. Quem pede modulo/aula mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  let fato = fatoDoEscopo(f, consulta)
  let frases = dividirFrases(fato)
  if frases.len == 0: return false
  let toks = tokensRelevancia(frases[0])
  if toks.len >= 3:
    proc gerundio(t: string): bool =
      t.len >= 6 and (t.endsWith("ando") or
        t.endsWith("endo") or t.endsWith("indo"))
    if gerundio(toks[0]) and toks[0] notin toksConsulta:
      var gerundios = 0
      for t in tokensRelevancia(fato):
        if gerundio(t): inc gerundios
      if gerundios >= 2:
        return true
    if toks[0] in ["modulo", "unidade", "aula",
                   "licao", "capitulo"] and
       toks[0] notin toksConsulta and
       toks[1].len >= 1 and
       toks[1].allIt(it.isDigit):
      return true

proc fatoVideo*(f: Fonte, consulta: string): bool =
  ## Fato que menciona o video (ciclo 234,
  ## estrutural, regua 8): curso caiu e o ESCOPO
  ## da encadernacao abriu com "No video de hoje
  ## mostro detalhadamente como fazer a costura
  ## copta" -- apresentacao da midia, nao fato,
  ## igual meta-pagina tipo video (ciclo 223)
  ## sem demonstrativo. "video" no fato
  ## escolhido; quem pede video/gravar/camera
  ## mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["video", "gravar", "camera", "filmar"]):
    return false
  "video" in tokensRelevancia(
    fatoDoEscopo(f, consulta))

proc tituloCaixaAlta*(f: Fonte,
                      consulta: string): bool =
  ## Titulo de produto em caixa alta (ciclo 239,
  ## estrutural, regua 9): "KIT ESCALADA CORDA
  ## MOSQUETAO CADEIRINHA COMPLETO" e "DRONE FPV
  ## BATERIA HELICE PROFISSIONAL NOVO" abriam o
  ## ESCOPO -- anuncio de marketplace gritando as
  ## palavras-chave, sem preco, sem /produto/ e
  ## sem dominio no titulo. Sinal tipografico:
  ## titulo longo quase todo em maiusculas e
  ## vitrine, nao fato; guia assina em caixa
  ## normal e sigla solta (NIM, FPV) nao chega
  ## ao limiar. Quem pede termo em caixa alta
  ## na consulta mantem a fonte.
  for palavra in strutils.splitWhitespace(consulta):
    let limpa = palavra.strip(chars = {'.', ',',
      ';', ':', '!', '?', '"', '\'', '(', ')'})
    if limpa.len >= 4 and
       limpa == limpa.toUpperAscii() and
       limpa.anyIt(it.isAlphaAscii):
      return false
  if tokensRelevancia(f.titulo).len < 4:
    return false
  var maiusculas, minusculas = 0
  for c in semAcentoCaixa(f.titulo):
    if c in 'A' .. 'Z': inc maiusculas
    elif c in 'a' .. 'z': inc minusculas
  maiusculas >= 20 and
    maiusculas * 5 >= (maiusculas + minusculas) * 4

proc fatoPerguntaTransacao*(f: Fonte,
                            consulta: string): bool =
  ## Pergunta indireta / transacao / evento
  ## (ciclo 242, estrutural, regua 9): "Quer
  ## fazer papel marmorizado com tinta na agua"
  ## sem "?" nem voce, "Alguem sabe por que meu
  ## croche enrola" (forum), "Vendo impressora
  ## de resina, retirar no local", "Vaga para
  ## robotica com arduino" e "Inscricoes abertas
  ## para macrame no sabado" abriam o ESCOPO --
  ## convite/pergunta/anuncio, nao fato. Sinais
  ## gramaticais e de tipo da pagina: quer +
  ## infinitivo abrindo a frase, sujeito
  ## indefinido alguem + forma verbal, verbo de
  ## transacao em 1a pessoa abrindo, vaga para
  ## <assunto> e inscricoes abertas. Quem pede
  ## pergunta/vaga/venda mantem a fonte.
  let toksConsulta = tokensRelevancia(consulta)
  if toksConsulta.anyIt(it in
       ["pergunta", "quiz", "vaga", "inscricao",
        "vender", "comprar", "alugar", "vendo",
        "compro", "alugo"]):
    return false
  let fato = fatoDoEscopo(f, consulta)
  let frases = dividirFrases(fato)
  if frases.len == 0: return false
  let toks = tokensRelevancia(frases[0])
  if toks.len >= 3:
    let segundo = toks[1]
    if toks[0] == "quer" and segundo.len >= 4 and
       (segundo.endsWith("ar") or
        segundo.endsWith("er") or
        segundo.endsWith("ir")):
      return true
    if toks[0] == "alguem" and segundo.len >= 3 and
       (segundo.endsWith("a") or
        segundo.endsWith("e")):
      return true
    if toks[0] in ["vendo", "compro", "alugo",
                   "troco"]:
      return true
  let seq = tokensRelevancia(fato)
  for i in 0 ..< seq.len:
    if i + 2 < seq.len and seq[i] == "vaga" and
       seq[i + 1] == "para" and
       seq[i + 2] in toksConsulta:
      return true
    if i + 1 < seq.len and
       seq[i] == "inscricao" and
       seq[i + 1] == "aberta":
      return true

proc catalogoTudoPara*(f: Fonte, consulta: string): bool =
  ## Catalogo de loja (ciclo 221, estrutural):
  ## "Tudo para tornearia de madeira: tornos de
  ## bancada, placas e mordentes, formoes e goivas"
  ## abria o ESCOPO de "tornearia madeira torno
  ## formao" (regua 6) -- vitrine de categoria, nao
  ## fato. Coocorrencia "tudo para <termo da
  ## consulta>" no titulo/trecho; "tudo para
  ## iniciantes" de guia nao penaliza.
  let toksConsulta = tokensRelevancia(consulta)
  let seq = tokensRelevancia(f.titulo & " " & f.trecho)
  for i in 2 ..< seq.len:
    if seq[i - 2] == "tudo" and seq[i - 1] == "para" and
       seq[i] in toksConsulta:
      return true

proc temPrecoMonetario*(f: Fonte): bool =
  ## Preco monetario no titulo/trecho (ciclo 217,
  ## estrutural): "Kit Sangria ... R$ 629,00
  ## R$ 566,10 ou 20x de R$ 31,45 Sem juros" de loja
  ## abria o ESCOPO de "bicicleta freio hidraulico
  ## sangria" (regua 5 pos-216) -- os marcadores de
  ## vitrine por palavra nao viam o padrao monetario.
  ## Simbolo seguido de numero e o tipo da pagina.
  let bruto = (f.titulo & " " & f.trecho).toLowerAscii()
  for simbolo in ["r$", "us$", "€", "£"]:
    var pos = bruto.find(simbolo)
    while pos >= 0:
      var i = pos + simbolo.len
      while i < bruto.len and bruto[i] == ' ': inc i
      if i < bruto.len and bruto[i].isDigit:
        return true
      pos = bruto.find(simbolo, pos + 1)

proc negaTermoConsulta*(f: Fonte, consulta: string): bool =
  ## Negacao do termo pedido (ciclo 214, estrutural):
  ## "Aquario plantado sem CO2" abria o ESCOPO de
  ## "aquario plantado co2 iluminacao" (regua 5) -- a
  ## fonte trata a ausencia do especificador, nao o
  ## pedido. Coocorrencia "sem <termo da consulta>"
  ## no titulo/trecho; quem pede "sem" mantem a
  ## fonte. "sem cadastro" nao nega: cadastro nao e
  ## termo da consulta.
  let toksConsulta = tokensRelevancia(consulta)
  if "sem" in toksConsulta: return false
  let seqFonte = tokensRelevancia(f.titulo & " " & f.trecho)
  for i in 1 ..< seqFonte.len:
    if seqFonte[i - 1] == "sem" and
       seqFonte[i] in toksConsulta:
      return true

proc penalidadeTipoPagina*(f: Fonte,
                           consulta: string): int =
  ## Penalidade unica do tipo da pagina (ciclo 222,
  ## estrutural): boilerplate social, espanhol, ideias,
  ## sigla homonima, titulo-dominio, colecao, video,
  ## negacao, preco, meta-documento e catalogo. Antes
  ## ela vivia so na cobertura do ESCOPO
  ## (prePreencherEscopo) e o rigor leve/dedupe por
  ## dominio (pontuarFonte) escolhiam a vitrine/meta
  ## que o ESCOPO ja rebaixava. Pesos: 8 leve,
  ## meta/vitrine 32 (ciclo 243, regua 9: com 24
  ## o convite do hidromel com titulo-palavra-
  ## chave inteiro -- tituloAssunto 20 + principal
  ## 5 + pares da frase no titulo 8 -- ainda
  ## vencia o guia declarativo de titulo curto
  ## cobrindo os mesmos 4 termos no trecho; no
  ## ciclo 235, 16 ja perdia p/ cobertura maior
  ## na apicultura. Fato declarativo focado abre
  ## mesmo com titulo curto).
  # Boilerplate social (ciclo 170, estrutural): trecho de
  # navegacao de rede social ("157 Followers, 50
  # Following", "202 subscribers Subscribe") nao e fato
  # do assunto -- marcador do tipo da pagina, igual
  # desambiguacao. Penalidade na cobertura: fonte focada
  # abre o ESCOPO, social entra depois. Marcador pedido
  # na consulta ("ganhar seguidores") nao penaliza.
  let toksTrecho = tokensRelevancia(f.trecho)
  let toksConsulta = tokensRelevancia(consulta)
  if ["followers", "following", "subscribers",
      "subscribe", "seguidores", "inscritos"].anyIt(
        it in toksTrecho and it notin toksConsulta):
    result += 8
  # Espanhol declarado na URL (ciclo 175): portugues
  # focado abre o ESCOPO, espanhol depois/fallback.
  if f.fonteEspanholUrl:
    result += 8
  # Pagina de ideias de plataforma (ciclo 176,
  # estrutural): "Encontre e salve ideias sobre site
  # de barbearia no Pinterest" e colecao de imagens,
  # nao fato do assunto -- marcador da plataforma no
  # titulo/trecho, igual boilerplate social. Pedido
  # que cita a plataforma nao penaliza.
  if "pinterest" in tokensRelevancia(
       f.titulo & " " & f.trecho) and
     "pinterest" notin toksConsulta:
    result += 8
  # Sigla homonima (ciclo 206, estrutural): termo
  # curto especificador so em caixa alta na fonte
  # ("Network Installation Manager (NIM)" do AIX p/
  # programacao nim) e sigla de outro assunto, nao
  # a linguagem/nome do pedido em minuscula.
  # Penalidade: fonte certa abre o ESCOPO. Peso
  # meta (ciclo 235): sentido errado nao e leve;
  # com 8 o AIX vencia o dedupe da fonte certa
  # penalizada como convite ("create a basic
  # http server in nim").
  for esp in termosCurtosEspecificadores(consulta):
    let bruto = f.titulo & " " & f.trecho
    # Ciclo 212: minuscula tem que ser palavra
    # inteira -- "nimhttp" (comando do AIX) contem
    # "nim" como substring e escapava da penalidade,
    # abrindo o ESCOPO com clientes NIM do AIX na
    # regua 4 espacada.
    var temMinuscula = false
    for palavra in strutils.splitWhitespace(bruto):
      if palavra.strip(chars = {'(', ')', '[', ']',
          '"', '\'', ',', '.', ':', ';', '!', '?'}) ==
         esp:
        temMinuscula = true
    if esp.toUpperAscii() in bruto and
       not temMinuscula:
      result += 32
  # Titulo com o dominio da propria URL (ciclo 207,
  # estrutural): pagina de produto de loja assina o
  # titulo com o host ("Vela Aromatica Cera De Soja
  # - Gardenia - ashowpresente.com.br" p/ vela
  # aromatica cera soja, fato de venda abrindo o
  # ESCOPO). Guia/artigo nao assina com o dominio.
  # Penalidade: fonte focada abre, vitrine depois.
  let dominio = dominioFonte(f.url)
  if dominio.len >= 5 and "." in dominio and
     dominio in f.titulo.toLowerAscii() and
     dominio notin consulta.toLowerAscii():
    result += 8
  # Caminho de colecao/produto na URL (ciclo 211,
  # estrutural): /collections/ e /produto/ e pagina
  # de vitrine da loja, nao fato -- "rede descanso
  # varanda algodao" abria com colecao de loja
  # (disconnecthome/collections/rede-de-descanso).
  # Tipo da pagina pelo caminho, igual dicionario.
  # Penalidade: guia abre, vitrine entra depois.
  let urlBaixa = f.url.toLowerAscii()
  if "/collections/" in urlBaixa or
     "/produto/" in urlBaixa or
     "/product/" in urlBaixa:
    result += 8
  # Descricao de video (ciclo 213, estrutural):
  # host de video abre o ESCOPO com "Nesse video
  # vamos falar sobre o GRAFIATO" / "Neste video
  # mostro..." (pintura grafiato, fotografia
  # retrato na regua 4) -- apresentacao, nao fato.
  # Guia em texto abre; video entra depois. Quem
  # pede video mantem a ordem.
  if dominio in ["youtube.com", "youtu.be",
                 "vimeo.com"] and
     "video" notin toksConsulta:
    result += 8
  # Negacao do termo pedido (ciclo 214):
  # penalidade na cobertura, guia abre e a
  # fonte da ausencia entra depois.
  if f.negaTermoConsulta(consulta):
    result += 8
  # Preco monetario (ciclo 217): vitrine pelo
  # padrao R$+numero; guia abre, loja depois.
  # Quem pede preco/compra mantem a ordem.
  # Peso 16 (ciclo 226, regua 7): ementa de curso
  # de tecelagem com "Certificado: R$ 4,90" e
  # titulo cobrindo o pedido inteiro vencia o
  # guia com 8, igual meta/catalogo.
  if f.temPrecoMonetario and
     not toksConsulta.anyIt(it in
       ["preco", "comprar", "compra", "custa",
        "custo", "valor", "loja"]):
    result += 32
  # Meta-documento (ciclo 219) e meta-pagina com
  # demonstrativo (ciclo 223): resumo que fala da
  # pagina nao abre; guia abre. Peso unico:
  # titulo do resumo cobre o pedido inteiro
  # (tituloAssunto*5) e 8 nao vencia o guia.
  if f.metaDocumento(consulta) or
     f.metaPaginaDemonstrativo(consulta):
    result += 32
  # Fato convite (ciclo 224): mesmo peso do
  # meta-documento, titulo cobre o pedido.
  if f.fatoConvite(consulta):
    result += 32
  # Fato institucional (ciclo 225): mesmo peso
  # do meta-documento, titulo cobre o pedido.
  if f.fatoInstitucional(consulta):
    result += 32
  # Catalogo tudo-para (ciclo 221): mesmo peso
  # do meta-documento, titulo cobre o pedido.
  if f.catalogoTudoPara(consulta):
    result += 32
  # Pagina de curso (ciclo 229): mesmo peso do
  # meta-documento, titulo cobre o pedido.
  if f.paginaCurso(consulta):
    result += 32
  # Boilerplate de navegacao (ciclo 230), meta
  # 3a pessoa (ciclo 231) e ementa em infinitivo
  # (ciclo 232): mesmo peso do meta-documento.
  if f.boilerplateNavegacao(consulta):
    result += 32
  if f.metaTerceiraPessoa(consulta):
    result += 32
  # Meta em 1a pessoa / do autor (ciclo 237):
  # mesmo peso do meta-documento.
  if f.metaPrimeiraPessoa(consulta):
    result += 32
  if f.fatoInfinitivo(consulta):
    result += 32
  # Fato que menciona o video (ciclo 234):
  # mesmo peso do meta-documento.
  if f.fatoVideo(consulta):
    result += 32
  # Ementa em gerundio / modulo numerado (ciclo
  # 238): mesmo peso do meta-documento.
  if f.fatoEmenta(consulta):
    result += 32
  # Titulo de produto em caixa alta (ciclo 239):
  # mesmo peso de vitrine do preco monetario.
  if f.tituloCaixaAlta(consulta):
    result += 32
  # Boilerplate de loja/leitura (ciclo 240):
  # mesmo peso de vitrine do preco monetario.
  if f.boilerplateLojaLeitura(consulta):
    result += 32
  # Pergunta indireta / transacao / evento
  # (ciclo 242): mesmo peso do meta-documento.
  if f.fatoPerguntaTransacao(consulta):
    result += 32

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
  # Espanhol fora do ESCOPO havendo pt (ciclo 185): a
  # regra do ciclo 179 valia p/ referencias, mas o fato
  # do ESCOPO ainda listava loja es ("vela aromatica"
  # -> shunyartesania) ao lado da fonte pt. So-es fica.
  if doAssunto.anyIt(not it.fonteEspanholUrl):
    doAssunto = doAssunto.filterIt(
      not it.fonteEspanholUrl)
  let especificos = termosEspecificos(consulta)
  var especificas: seq[Fonte] = @[]
  for f in doAssunto:
    # Ciclo 214: mencionar negando ("sem CO2") nao e
    # trazer o especifico; sozinha ela ainda entra
    # pelo ramo de cobertura como fallback.
    if f.mencionaEspecifico(consulta) and
       not f.negaTermoConsulta(consulta):
      especificas.add(f)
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
    # Principal no titulo pesa mais (ciclo 154, estrutural):
    # "lista filmes terror" empatava a Wikipedia "Lista de
    # generos" (terror so citado depois no trecho longo) com
    # a lista de filmes de terror (terror no titulo) e a
    # exclusividade escondia a fonte certa. Titulo com o
    # principal e o assunto declarado da fonte; trecho longo
    # citando depois e mencao, nao assunto.
    let principalCobertura = termoPrincipal(termos)
    proc cobertura(f: Fonte): int =
      let a = f.acertos(termos)
      result = a.assunto * 10 + a.tituloAssunto * 5 + a.letras
      # Wikipedia de titulo de 1 palavra em assunto composto
      # e definicao generica ("Castelo" p/ castelo areia,
      # "Servidor" p/ servidor http nim): sem o bonus de
      # principal, fonte focada que cobre o pedido abre o
      # ESCOPO e a generica entra depois como contexto
      # (ciclo 166, estrutural, sem lista de genericos).
      let titulo1Wiki = f.ehWikipedia and
        termosAssunto(termos).len >= 2 and
        tokensRelevancia(f.titulo.split('(')[0]).filterIt(
          it.len >= 3).len <= 1
      if principalCobertura.len >= 5 and not titulo1Wiki and
         principalCobertura in tokensRelevancia(f.titulo):
        result += 5
      # Trecho curto focado (ciclo 158, estrutural): cobrindo
      # 2+ termos do assunto num trecho curto, a fonte e
      # sobre o assunto; a Wikipedia generica cobre os mesmos
      # termos espalhados num trecho longo ("jogo plataforma
      # nim": Jogo eletronico cita plataformas depois, a
      # plataforma de jogos cita jogo+plataforma na frase
      # curta) e empatava, escondendo a focada pela
      # exclusividade. Trecho longo nao perde ponto: so nao
      # ganha o foco.
      if a.assunto >= 2 and not titulo1Wiki and
         f.trecho.len > 0 and f.trecho.len <= 220:
        result += 3
      # Frase da consulta (ciclo 167, estrutural): par
      # consecutivo presente como frase e o sentido composto
      # declarado -- "mudanca de apartamento" abre o ESCOPO,
      # plano de saude com os termos espalhados entra depois.
      result += min(f.paresFraseConsulta(consulta), 2) * 4
      # Tipo da pagina (ciclo 222): penalidade unica,
      # mesma do rigor leve e do dedupe por dominio.
      result -= f.penalidadeTipoPagina(consulta)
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

proc coberturaCompletaWiki*(f: Fonte, consulta: string): bool =
  ## Candidato Wikipedia que encerra a busca (ciclo 172,
  ## estrutural): cobre todos os termos com letra, ou cobre
  ## o assunto com a frase da consulta ("mudanca de
  ## apartamento"). Assunto completo sem frase e sem os
  ## demais termos nao encerra: "editor texto nim" tem
  ## assunto so "nim" (editor/texto genericos) e o artigo
  ## "Nim (jogo)" encerrava a busca antes da parcial
  ## "editor texto" achar "Editor de texto".
  let termos = termosRelevancia(consulta)
  # Candidato reprovado no ESCOPO nao encerra (ciclo 174):
  # "Operacao Castelo de Areia" cobre castelo+areia mas e
  # entidade rejeitada; encerrar nela escondia as demais
  # subconsultas/linguas.
  if not f.relevanteParaEscopo(termos, consulta): return false
  let a = f.acertos(termos)
  if a.letras >= termosComLetra(termos): return true
  let assunto = termosAssunto(termos)
  assunto.len > 0 and a.assunto >= assunto.len and
    f.paresFraseConsulta(consulta) >= 1

proc melhorCandidatoWiki*(candidatos: seq[Fonte],
                          consulta: string): seq[Fonte] =
  ## Melhor candidato Wikipedia entre subconsultas (ciclo
  ## 172): cobertura total de termos primeiro, depois a
  ## frase da consulta, assunto e titulo. "Editor de texto"
  ## (editor+texto, frase) vence "Nim (jogo)" (so nim) p/
  ## "editor texto nim"; empate fica com o primeiro (pt
  ## antes de en, completa antes de parcial).
  let termos = termosRelevancia(consulta)
  var melhor: Fonte
  var melhorPontos = (-1, -1, -1, -1)
  for f in candidatos:
    let a = f.acertos(termos)
    let pontos = (a.letras, f.paresFraseConsulta(consulta),
                  a.assunto, a.tituloAssunto)
    if pontos > melhorPontos:
      melhorPontos = pontos
      melhor = f
  if melhorPontos[0] >= 0: @[melhor] else: @[]

proc tituloPrimeiroTermoAssunto*(f: Fonte,
                                 consulta: string): bool =
  ## Titulo Wikipedia com o primeiro termo do assunto
  ## (ciclo 190, estrutural): "Terrario" p/ "terrario
  ## suculentas vidro" -- o principal por tamanho e
  ## suculenta e o artigo do assunto era descartado na
  ## busca Wikipedia por nao citar o principal, mesmo
  ## sendo o artigo certo de contexto. Primeiro termo
  ## e o cabecalho do pedido; artigo de outro assunto
  ## ("Dom Quixote" p/ resumo livro dom casmurro, titulo
  ## sem o primeiro termo) continua barrado.
  let assunto = termosAssunto(termosRelevancia(consulta))
  let tituloToks = tokensRelevancia(
    f.titulo.split('(')[0]).filterIt(it.len >= 3)
  assunto.len >= 2 and assunto[0].len >= 4 and
    tituloToks.len <= 1 and assunto[0] in tituloToks

proc termosWikiFinal*(consulta: string): seq[string] =
  ## Ultima tentativa Wikipedia (ciclo 216,
  ## estrutural): principal (mais longo) E primeiro
  ## termo do assunto, quando diferentes. "orquidea
  ## floracao rega substrato" (regua 5) voltava vazio
  ## ate na profunda: o principal por tamanho e
  ## substrato (contexto) e a tentativa final so
  ## buscava substrato; o artigo do cabecalho do
  ## pedido (Orquidea) nunca era tentado sozinho.
  ## Mesmo criterio do ciclo 190 no titulo.
  let termos = termosRelevancia(consulta)
  let principal = termoPrincipal(termos)
  if principal.len >= 5: result.add(principal)
  let assunto = termosAssunto(termos)
  if assunto.len >= 2 and assunto[0].len >= 5 and
     assunto[0] notin result:
    result.add(assunto[0])
  # Ciclo 220: demais termos do assunto tambem,
  # na ordem do pedido -- "eletronica arduino
  # sensor temperatura" (regua 6) voltava vazio:
  # principal e primeiro sao eletronica (contexto
  # generico) e o artigo do especificador do meio
  # (Arduino) nunca era tentado sozinho. Teto de
  # 4 termos; prazo continua mandando na chamada.
  for t in assunto:
    if result.len >= 4: break
    if t.len >= 5 and t notin result:
      result.add(t)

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
  # Ciclo 172: candidato com cobertura incompleta nao
  # encerra -- guarda e segue as subconsultas/linguas,
  # ficando com o melhor (melhorCandidatoWiki). Completo
  # retorna na hora, sem custo extra. Prazo estourado
  # devolve o melhor ja achado, nao vazio.
  var candidatos: seq[Fonte] = @[]
  for lang in ["pt", "en"]:
    for sub in subconsultasWiki(termos):
      # Parcial perdendo 2+ termos perde o assunto: "plano
      # marketing loja roupas" -> "loja roupas" achava a marca
      # Taco. Perder 1 (nim, resumo) e o caso que a parcial resolve.
      if sub.len < termos.len - 1: continue
      if restanteSegundos(prazo) <= 0.05:
        return melhorCandidatoWiki(candidatos, consulta)
      let achada = wikiUma(lang, sub, prazo)
      if achada.len == 0: continue
      if principal.len > 0 and
         principal notin tokensRelevancia(
           achada[0].titulo & " " & achada[0].trecho) and
         not termosObrigatorios(consulta).anyIt(
           it in tokensRelevancia(achada[0].titulo)) and
         # Frase composta dos demais termos tambem prova
         # (ciclo 172): "Editor de texto" sem o "nim"
         # principal; "Dom Quixote" sem frase de
         # "livro dom" continua barrado.
         not (achada[0].acertos(
                termosRelevancia(consulta)).letras >= 2 and
              achada[0].paresFraseConsulta(consulta) >= 1) and
         # Primeiro termo do assunto no titulo tambem
         # prova o artigo (ciclo 190): "Terrario" sem
         # suculenta no trecho e contexto do pedido.
         not tituloPrimeiroTermoAssunto(achada[0], consulta):
        continue
      # Termo obrigatorio ("betta") tambem tem que estar no
      # artigo: aquario generico nao substitui o assunto raro.
      if not achada[0].casaObrigatorios(consulta): continue
      if achada[0].url notin candidatos.mapIt(it.url):
        candidatos.add(achada[0])
      if coberturaCompletaWiki(achada[0], consulta):
        return achada
    # Ultima tentativa: so o termo principal, titulo tendo que
    # conte-lo ("relogio pomodoro nim" -> "Tecnica pomodoro";
    # "cobrinha" sozinha nao aceita Trio Nordestino). Com termo
    # obrigatorio, o artigo tambem tem que menciona-lo.
    # Ciclo 216: tambem o primeiro termo do assunto
    # (termosWikiFinal), titulo tendo que conte-lo.
    for termoFinal in termosWikiFinal(consulta):
      if restanteSegundos(prazo) <= 0.05: break
      let achada = wikiUma(lang, @[termoFinal], prazo)
      if achada.len > 0 and
         termoFinal in tokensRelevancia(achada[0].titulo) and
         achada[0].casaObrigatorios(consulta):
        if achada[0].url notin candidatos.mapIt(it.url):
          candidatos.add(achada[0])
        if coberturaCompletaWiki(achada[0], consulta):
          return achada
  melhorCandidatoWiki(candidatos, consulta)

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
                        agora = epochTime(),
                        coberturaVazia = false) =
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
    $(%*{"gravado_em": agora, "fontes": arr,
         "cobertura_vazia": coberturaVazia}), "o cache de fontes")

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

proc cacheMarcadoCoberturaVazia*(caminho: string,
    agora = epochTime(), ttl = TtlFontesSegundos.float): bool =
  ## Marcador do ciclo 155: busca completa ja feita nesta
  ## janela e nenhuma fonte cobriu o assunto. Sem o marcador,
  ## cache velho com cobertura vazia (gravado antes de uma
  ## regra apertar) bloqueava a rede pelo TTL inteiro e o
  ## pedido saia vazio mesmo havendo fonte boa no outro
  ## mercado ("aquario agua salgada", "marmita vegana").
  ## Marcador vale 1h, nao o TTL inteiro (ciclo 157): busca
  ## vazia tambem e variancia do buscador ("aquario agua
  ## salgada" achou fonte certa numa hora e nao na outra) e
  ## regra nova pode cobrir o que ontem nao cobria; 1h evita
  ## repetir rede a cada execucao sem travar o pedido 6h.
  try:
    if not fileExists(caminho): return false
    if getFileSize(caminho) > MaxBytesCacheFontes: return false
    let j = parseJson(readFile(caminho))
    if j.kind != JObject: return false
    let gravado = j{"gravado_em"}
    if gravado == nil or gravado.kind notin {JFloat, JInt}:
      return false
    let idade = agora - gravado.getFloat()
    if idade > min(ttl, 3600.0) or
       idade < -ToleranciaRelogioSegundos:
      return false
    let marcador = j{"cobertura_vazia"}
    marcador != nil and marcador.kind == JBool and
      marcador.getBool()
  except CatchableError:
    false

proc precisaDescoberta*(fontes: seq[Fonte],
                        consulta: string): bool
  # Definida abaixo, com as consultas de descoberta.

proc cacheServeConsulta*(fontes: seq[Fonte], consulta: string,
                         marcadoVazio: bool): bool =
  ## Decisao pura do hit: cache serve se alguma fonte cobre
  ## o assunto hoje, ou se a busca completa desta janela ja
  ## provou que nenhuma cobre (marcador) -- nao repetir a
  ## rede a cada execucao. Cache velho sem marcador e sem
  ## cobertura e miss: refaz 1x e regrava marcado.
  ## Ciclo 171: cobertura parcial/sem frase/quantidade
  ## tambem e miss sem marcador -- cache velho com generico
  ## parcial ("Servidor" es, "Food truck" definicao)
  ## bloqueava a descoberta nova pelo TTL de 6h. Busca
  ## completa que continua parcial regrava com marcador
  ## (vale 1h) e nao repete a rede a cada execucao.
  fontes.len > 0 and (marcadoVazio or
    not precisaDescoberta(fontes, consulta))

proc escolherFontesRedeOuCache*(novas, salvas: seq[Fonte],
                                consulta: string): seq[Fonte] =
  ## Fallback do cache parcial (ciclo 171): rede refeita por
  ## cobertura incompleta que volta sem cobertura nenhuma
  ## nao apaga o fato fraco que o cache ja tinha (variancia
  ## do buscador: "servidor http nim" perdeu o generico e
  ## voltou vazio). Rede com cobertura vence o cache.
  if filtrarFontesCobertura(novas, consulta).len == 0 and
     filtrarFontesCobertura(salvas, consulta).len > 0:
    salvas
  else:
    novas

proc fontesDoCacheSePermitido*(caminho: string,
                               usarCache: bool): seq[Fonte] =
  ## Decisao pura do --sem-cache-fontes: flag ligada ignora o cache
  ## mesmo populado (forca rede); desligada le o cache se valido.
  if usarCache: lerCacheFontes(caminho) else: @[]

proc precisaRetentarOutroMercado*(fontes: seq[Fonte],
                                  consulta: string): bool =
  ## Decisao pura da retentativa (ciclo 75): retenta no
  ## outro mercado se nenhuma fonte cobre o assunto --
  ## lista vazia ou so fonte fraca de 1 termo. Fonte
  ## com cobertura nao gasta a segunda busca. Cobertura
  ## so em espanhol tambem retenta (ciclo 175): pagina es
  ## de sentido certo bloqueava o mercado pt-BR.
  let cobertura = filtrarFontesCobertura(fontes, consulta)
  cobertura.len == 0 or
    cobertura.allIt(it.fonteEspanholUrl)

proc precisaDescoberta*(fontes: seq[Fonte],
                        consulta: string): bool =
  ## Decisao pura da descoberta (ciclo 166, estrutural):
  ## cobertura vazia ou incompleta -- nenhuma fonte cobre
  ## todos os termos de assunto. Definicao generica parcial
  ## ("Servidor" cobre servidor+http, falta nim; "Food
  ## truck" falta tacos) bloqueava a descoberta e abria o
  ## ESCOPO sozinha; a forma natural/"melhores" acha a fonte
  ## focada que cobre o pedido inteiro. Unidade apos numero
  ## nao e assunto ("marmita 1800 calorias" completa com
  ## marmita), igual ao relevanteParaEscopo.
  let cobertura = filtrarFontesCobertura(fontes, consulta)
  if cobertura.len == 0: return true
  # Cobertura so em espanhol descobre (ciclo 175): a forma
  # natural/"melhores" em pt-BR acha a fonte em portugues.
  if cobertura.allIt(it.fonteEspanholUrl): return true
  # Termo especifico (ano/aro) sem mencao NAO descobre aqui:
  # ele ja tem a busca complementar propria (ficha tecnica,
  # cache negativo) e invalidar o cache generico quebrava o
  # fluxo sem rede do Uno 94/bicicleta aro 29.
  let termos = termosRelevancia(consulta)
  var assunto = termosAssunto(termos)
  let seqConsulta = tokensRelevancia(limparConsulta(consulta))
  var unidades: seq[string] = @[]
  for i in 1 ..< seqConsulta.len:
    if seqConsulta[i - 1].len > 0 and
       seqConsulta[i - 1].allIt(it.isDigit):
      unidades.add(seqConsulta[i])
  if unidades.len > 0:
    assunto = assunto.filterIt(it notin unidades)
  # Quantidade e contexto do pedido (ciclo 169): assunto
  # unico e nenhuma fonte menciona numero+unidade ("5 km",
  # "10 minutos", "1800 calorias") -- fonte generica de 1
  # termo nao prova o pedido com medida; descoberta acha a
  # focada que menciona a quantidade.
  if assunto.len == 1:
    var quantidades: seq[(string, string)] = @[]
    for i in 0 ..< seqConsulta.len - 1:
      if seqConsulta[i].len > 0 and
         seqConsulta[i].allIt(it.isDigit) and
         seqConsulta[i + 1].len >= 2 and
         seqConsulta[i + 1].anyIt(it.isAlphaAscii):
        quantidades.add((seqConsulta[i], seqConsulta[i + 1]))
    if quantidades.len > 0 and not cobertura.anyIt(
        block:
          let toksF = tokensRelevancia(it.titulo & " " & it.trecho)
          quantidades.anyIt(
            contemFrase(toksF, @[it[0], it[1]]) or
            (it[0] & it[1]) in toksF)):
      return true
  if assunto.len >= 2 and
     not cobertura.anyIt(it.acertos(termos).assunto >=
                         assunto.len):
    return true
  # Ciclo 167: cobertura completa mas sem a frase da
  # consulta tambem descobre -- termos espalhados podem ser
  # outro sentido ("plano mudanca apartamento" -> plano de
  # saude) e a descoberta acha a fonte com a frase. Sem par
  # elegivel (so numero/unidade), nao exige frase: a propria
  # consulta como texto so tem par quando ha par elegivel.
  let temParElegivel = paresFraseConsulta(
    Fonte(titulo: limparConsulta(consulta), trecho: ""),
    consulta) >= 1
  # Titulo cobrindo 2+ termos de assunto ja declara o
  # sentido ("Betta em aquario de 40 litros" p/ plano
  # aquario betta): frase com o formato generico ("plano
  # aquario") nao e exigida e o cache focado serve.
  temParElegivel and
    not cobertura.anyIt(it.paresFraseConsulta(consulta) >= 1) and
    (assunto.len <= 1 or
     not cobertura.anyIt(it.acertos(termos).tituloAssunto >= 2))

proc consultaDescoberta*(consulta: string): string =
  ## Consulta de descoberta (ciclo 159, estrutural): assunto
  ## composto que o buscador responde com plataforma/definicao
  ## generica ("podcast tecnologia" -> Apple Podcasts, YouTube,
  ## definicao de Tecnologia) acha lista do assunto com
  ## "melhores <consulta>" em pt-BR. So consulta de busca: a
  ## fonte ainda tem que cobrir a consulta original. Vazia p/
  ## 1 termo ou quando "melhores" ja esta no pedido.
  let termos = termosRelevancia(consulta)
  if termos.len < 2 or "melhor" in termos: return ""
  "melhores " & limparConsulta(consulta)

proc consultaDescobertaDe*(consulta: string): string =
  ## Segunda descoberta (ciclo 163, estrutural): forma natural
  ## com "de" e singular -- a consulta limpa perde a
  ## preposicao e o Bing nao acha "conversor moedas" nem
  ## "curriculo entregador", mas acha "conversor de moeda" e
  ## "curriculo de entregador". So consulta de busca, fonte
  ## filtrada pela consulta original; vazia p/ 1 termo.
  let termos = termosRelevancia(consulta)
  if termos.len < 2: return ""
  termos[0] & " de " & termos[1 .. ^1].join(" ")

proc consultaDescobertaSub*(consulta: string): string =
  ## Terceira descoberta (ciclo 168, estrutural): consulta
  ## longa (4+ termos) que o buscador responde com marca/
  ## cidade/livro de 1 termo ("castelo rei rainha principe"
  ## -> Castelo Alimentos, municipio Castelo, O Principe)
  ## acha fonte focada na subconsulta dos 3 primeiros termos
  ## ("castelo rei rainha" -> Castelo do Rei, com principe
  ## no trecho). Termo obrigatorio fora da subconsulta
  ## cancela ("aquario 40 litros betta" nao perde o betta).
  ## So consulta de busca: fonte filtrada pela original.
  let termos = termosRelevancia(consulta)
  if termos.len < 4: return ""
  let sub = termos[0 .. 2]
  if termosObrigatorios(consulta).anyIt(it notin sub):
    return ""
  sub.join(" ")

proc consultaDescobertaGuia*(consulta: string): string =
  ## Quarta descoberta (ciclo 186, estrutural): forma de
  ## intencao "como fazer <consulta>" -- pedido que o
  ## buscador responde com dicionario/marketplace/
  ## hospedagem (rejeitados na cobertura, ESCOPO vazio
  ## sem cache: "corrida 5km iniciantes") acha guia
  ## focado em pt-BR na forma de intencao (5 fontes
  ## focadas na sonda). So consulta de busca: a fonte
  ## ainda tem que cobrir a consulta original. Vazia p/
  ## 1 termo ou quando a intencao ja esta no pedido.
  let termos = termosRelevancia(consulta)
  if termos.len < 2 or
     termos.anyIt(it in ["como", "guia", "dica"]):
    return ""
  "como fazer " & limparConsulta(consulta)

proc ordemDescobertas*(consulta: string): seq[string] =
  ## Ordem das descobertas (ciclo 191, estrutural): a
  ## forma guia ("como fazer <consulta>") primeiro, a
  ## forma natural com "de" depois. Na regua 3 sem cache
  ## a guia era a que achava fonte focada (terrario,
  ## ukulele na profunda), mas rodava depois do "de":
  ## cada descoberta lenta consome a fatia dela e a guia
  ## chegava sem prazo, com o ESCOPO vazio na rapida.
  ## "De" continua p/ quem a guia nao resolve
  ## (conversor de moeda) e a subconsulta depois.
  ## Ciclo 203: "melhores" fora das descobertas Bing
  ## -- o RSS pt-BR virou lixo e cada descoberta lenta
  ## come uma fatia; lista do assunto quem acha hoje e
  ## o DDG guia/retry brasil, que rodam antes/depois.
  ## Menos tentativas, fatias maiores p/ quem resolve.
  ## So consulta de busca: a fonte ainda tem que
  ## cobrir a consulta original.
  [consultaDescobertaGuia(consulta),
   consultaDescobertaDe(consulta),
   consultaDescobertaSub(consulta)].filterIt(it.len > 0)

proc janelaDescoberta*(maximo: int): int =
  ## Janela alargada da descoberta (ciclo 186,
  ## estrutural): a descoberta so roda com cobertura
  ## vazia/incompleta, quando os primeiros `maximo`
  ## resultados ja eram lixo do outro sentido
  ## (dicionario, marketplace, hospedagem) -- a fonte
  ## focada pode estar alem da janela padrao de 5.
  ## Mesma requisicao, mais itens p/ filtrar pela
  ## cobertura original; teto de 30 nao incha a lista
  ## (quem chama limita as adicoes a `maximo`).
  min(max(maximo * 3, 15), 30)

proc consultaDdgDescoberta*(consulta: string): string =
  ## Consulta do DDG de ultimo recurso (ciclo 188,
  ## estrutural): forma guia quando existe -- o DDG lite
  ## responde a intencao em pt ("como fazer corrida
  ## 5km iniciantes") melhor que a consulta crua que o
  ## Bing ja respondeu com dicionario/spam. Sem forma
  ## guia (1 termo, intencao ja no pedido), a original.
  let guia = consultaDescobertaGuia(consulta)
  if guia.len > 0: guia else: consulta

proc coberturaSoEspanhol*(fontes: seq[Fonte],
                          consulta: string): bool =
  ## Cobertura so em espanhol (ciclo 197, estrutural):
  ## existe fonte do assunto, mas nenhuma em pt -- o
  ## ESCOPO abria com fato em espanhol ("Aprende los
  ## acordes..." p/ ukulele na regua 3) porque DDG
  ## retry e Wikipedia so chamavam com cobertura
  ## vazia. So-es conta como vazia p/ buscar pt; o
  ## espanhol continua fallback se nada pt vier
  ## (ciclo 175), nao e apagado.
  let cobertura = filtrarFontesCobertura(fontes, consulta)
  cobertura.len > 0 and
    cobertura.allIt(it.fonteEspanholUrl)

proc precisaWikiFallback*(fontes: seq[Fonte],
                          consulta: string,
                          profundo: bool): bool =
  ## Wikipedia como ultimo recurso (ciclo 188,
  ## estrutural): cobertura vazia apos mercados,
  ## descobertas e DDG tambem no nivel rapido -- antes
  ## so a profunda lia Wikipedia e o ESCOPO voltava
  ## vazio sem cache quando o Bing variava p/ lixo
  ## (dicionario/spam p/ "corrida 5km iniciantes").
  ## Profunda ja soma Wikipedia sempre; com cobertura,
  ## nao gasta a rede. O artigo ainda passa pela
  ## cobertura original antes de entrar.
  ## Ciclo 197: cobertura so-es tambem chama (busca pt).
  not profundo and
    (filtrarFontesCobertura(fontes, consulta).len == 0 or
     coberturaSoEspanhol(fontes, consulta))

proc precisaWikiFinal*(fontes: seq[Fonte],
                       consulta: string,
                       profundo: bool,
                       wikiJaSemResultado: bool): bool =
  ## Wikipedia do fim nao repete a do comeco (ciclo 208,
  ## estrutural): tema vazio/lento (desenho lapis sombra
  ## 45s, rede descanso 46s) chamava a mesma
  ## fonteWikipedia 2x -- cedo (ciclo 200) e no fim --
  ## e a segunda, identica, so queimava a sobra quando
  ## a primeira ja respondeu sem artigo do assunto.
  ## Timeout/erro na primeira nao marca: ai a do fim
  ## continua rede de seguranca com a sobra maior.
  precisaWikiFallback(fontes, consulta, profundo) and
    not wikiJaSemResultado

proc precisaDdg*(fontes: seq[Fonte],
                 consulta: string): bool =
  ## DDG guia logo apos os mercados (ciclo 193,
  ## estrutural): cobertura vazia depois do Bing nos
  ## dois mercados. Antes ele rodava depois das 3
  ## descobertas Bing pt-BR, que devolvem lixo p/ tema
  ## pt (gov.br, QQQ, moto Fazer p/ "como fazer
  ## ukulele...") e consumiam as fatias; o DDG chegava
  ## com 1/3 da sobra e morria no timeout, ESCOPO vazio
  ## nos vazios da regua 3. Com fatia justa
  ## (tentativasBusca) ele nao come o prazo das
  ## descobertas nem da Wikipedia, que seguem depois
  ## se a cobertura continuar vazia/incompleta.
  ## Ciclo 197: cobertura so-es tambem chama o DDG
  ## (retry forma original busca a fonte pt).
  ## Ciclo 199: toda vez que precisa descoberta --
  ## cobertura incompleta/sem frase tambem. O Bing
  ## trazia fonte generica de outro sentido cobrindo
  ## o assunto ("Veeam Backup" p/ backup fotos nuvem
  ## familia, sem fotos/familia) e o DDG guia, que
  ## acha a focada, nem rodava; so as descobertas
  ## Bing lixo rodavam. Cobertura completa com frase
  ## continua sem gastar o DDG.
  precisaDescoberta(fontes, consulta)

proc consultaDdgRetry*(consulta: string): string =
  ## Segunda forma DDG (ciclo 196, estrutural): consulta
  ## original limpa, quando a forma guia falhou/voltou
  ## vazia e as descobertas Bing nao resolveram -- o
  ## lite e intermitente (timeout/captcha sob volume) e
  ## uma segunda forma diferente tem chance nova sem
  ## repetir a mesma requisicao. Vazia quando a guia
  ## ja era a original (1 termo/intencao no pedido).
  ## Ciclo 198: sufixo de locale "brasil" -- o kl=br-pt
  ## sozinho devolvia espanhol p/ ukulele; com o sufixo
  ## o topo volta pt. So consulta de busca: a fonte
  ## ainda tem que cobrir a consulta original.
  let original = limparConsulta(consulta)
  if original == consultaDdgDescoberta(consulta): ""
  elif "brasil" in termosRelevancia(consulta): original
  else: original & " brasil"

proc tentativasBusca*(nDescobertas: int): int =
  ## Fatias do teto (ciclo 192, estrutural): Bing, outro
  ## mercado, descobertas, DDG e Wikipedia fallback com
  ## peso 2 -- ela faz busca + extrato (+ pageprops/
  ## Wikidata) e com peso 1 herdava so a fatia igual das
  ## buscas simples (~6s no teto de 45s), morrendo no
  ## meio e voltando vazia p/ os vazios da regua 3
  ## (terrario com teto 90s: DDG falhou e a Wikipedia
  ## nao entregou). Peso 2 reserva ~2/8 do teto p/ ela
  ## sem tirar a fatia de ninguem: tentativa que volta
  ## rapido devolve a sobra p/ as seguintes.
  ## Ciclo 194: DDG tambem peso 2 -- lite lento morria
  ## na fatia simples (~5s) p/ compostagem/aquaponia
  ## mesmo sendo quem acha a fonte focada em pt.
  ## Ciclo 204: outro mercado Bing fora -- DDG guia
  ## primeiro + Wikipedia + descobertas ja cobrem o
  ## pt, e a fatia do mercado alternativo era lixo
  ## lento. Sobra 1 Bing no mercado pedido.
  1 + nDescobertas + 2 + 2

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
  # Ciclo 161: cada tentativa com fatia do prazo; timeout da
  # 1a nao mata as seguintes. Sem rede nenhuma, o erro sobe
  # no fim (aviso "pesquisa nao respondeu", nao "nenhuma
  # fonte"): falha de rede nao e assunto sem fonte.
  var erroRede = ""
  # Ciclo 165: tentativas de busca que ainda podem rodar
  # (Bing, outro mercado, descobertas, DDG) dividem o teto
  # em partes iguais; ver prazoParcial.
  # Ciclo 191: guia antes do "de" (ordemDescobertas).
  let descobertas = ordemDescobertas(consulta)
  # + DDG + Wikipedia fallback peso 2 (ciclos 188/192).
  var tentativas = tentativasBusca(descobertas.len)
  # Ciclo 201: DDG guia primeiro, com a fatia fresca
  # peso 2 -- os mercados Bing lentos/lixo comiam
  # ~10s antes dele e os vazios da regua 4 estouravam
  # o teto (39-45s) sem a fonte focada que o DDG tem.
  # Bing depois, so se ainda precisar descoberta.
  try:
    var adicionadasDdg = 0
    for f in filtrarFontesCobertura(
        pesquisarDdg(consultaDdgDescoberta(consulta),
                     janelaDescoberta(maximo),
                     prazoParcial(prazo,
                                  restantes = tentativas,
                                  peso = 2)),
        consulta):
      if adicionadasDdg >= maximo: break
      if f.url notin result.mapIt(it.url):
        result.add(f)
        inc adicionadasDdg
  except CatchableError as e:
    erroRede = e.msg
  tentativas -= 2
  if precisaDescoberta(result, consulta) and
     restanteSegundos(prazo) > 0.05:
    try:
      for f in filtrarFontesIrrelevantes(
          pesquisar(consulta, maximo, mercado,
                    prazoParcial(prazo,
                                 restantes = tentativas)),
          consulta):
        if f.url notin result.mapIt(it.url): result.add(f)
    except CatchableError as e:
      if erroRede.len == 0: erroRede = e.msg
  dec tentativas
  # Ciclo 204: outro mercado Bing fora (tentativasBusca).
  # Ciclo 208: wiki cedo que respondeu sem resultado
  # nao repete no fim (precisaWikiFinal).
  var wikiJaSemResultado = false
  if precisaWikiFallback(result, consulta, profundo) and
     restanteSegundos(prazo) > 0.05:
    # Ciclo 200: Wikipedia logo apos o DDG guia, antes
    # das descobertas Bing -- tema enciclopedico
    # (impressao 3d, sabonete) esperava 3 descobertas
    # lixo + retry p/ chegar na Wikipedia que resolve,
    # 34-41s na regua 3. Fatia peso 2; descoberta
    # focada ainda roda depois se a cobertura seguir
    # incompleta, e o fallback do fim continua rede
    # de seguranca. Profunda mantem a Wikipedia no fim.
    try:
      let antesWiki = result.len
      for f in filtrarFontesCobertura(
          fonteWikipedia(consulta,
                         prazoParcial(prazo,
                                      restantes = tentativas,
                                      peso = 2)),
          consulta):
        if f.url notin result.mapIt(it.url): result.add(f)
      if result.len == antesWiki:
        wikiJaSemResultado = true
    except CatchableError as e:
      if erroRede.len == 0: erroRede = e.msg
  tentativas -= 2
  if precisaDescoberta(result, consulta) and
     restanteSegundos(prazo) > 0.05:
    # Ciclo 159/160: descoberta "melhores <consulta>" pt-BR
    # antes do DDG -- o DDG lite lento comia o prazo inteiro
    # ("podcast tecnologia" 44s) e a descoberta nem rodava.
    # Revertido no ciclo 193 com fatia justa (precisaDdg):
    # o Bing pt-BR virou lixo p/ tema pt e o DDG e quem
    # acha a fonte focada.
    # Ciclo 164: forma natural com "de" antes de "melhores"
    # -- ela e a 4a tentativa e morria no prazo ("conversor
    # moedas", "curriculo entregador" seguiam vazios mesmo
    # com a descoberta certa existindo). "Melhores" continua
    # depois p/ quem a forma natural nao resolve (podcast).
    # Ciclo 191: guia antes do "de" (ordemDescobertas).
    for descoberta in descobertas:
      if not precisaDescoberta(result, consulta) or
         restanteSegundos(prazo) <= 0.05:
        dec tentativas
        continue
      try:
        # Janela alargada (ciclo 186): filtra mais itens
        # pela cobertura, adiciona no maximo `maximo`.
        var adicionadas = 0
        for f in filtrarFontesCobertura(
            pesquisar(descoberta, janelaDescoberta(maximo),
                      "pt-BR",
                      prazoParcial(prazo, restantes = tentativas)),
            consulta):
          if adicionadas >= maximo: break
          if f.url notin result.mapIt(it.url):
            result.add(f)
            inc adicionadas
      except CatchableError as e:
        if erroRede.len == 0: erroRede = e.msg
      dec tentativas
  if precisaDdg(result, consulta) and
     consultaDdgRetry(consulta).len > 0 and
     restanteSegundos(prazo) > 0.05:
    # Ciclo 196: segunda forma DDG (original) antes da
    # Wikipedia, com 1/3 da sobra -- os outros 2/3 sao
    # da Wikipedia peso 2 (profunda aprofunda depois).
    # Ciclo 208: wiki ja sem resultado nao guarda os
    # 2/3 -- a sobra inteira e do retry, ultima chance.
    try:
      var adicionadasRetry = 0
      for f in filtrarFontesCobertura(
          pesquisarDdg(consultaDdgRetry(consulta),
                       janelaDescoberta(maximo),
                       prazoParcial(prazo, restantes =
                         if wikiJaSemResultado: 1
                         else: 3)),
          consulta):
        if adicionadasRetry >= maximo: break
        if f.url notin result.mapIt(it.url):
          result.add(f)
          inc adicionadasRetry
    except CatchableError as e:
      if erroRede.len == 0: erroRede = e.msg
  if profundo:
    aprofundar(result, consulta, prazo = prazoParcial(prazo))
    if restanteSegundos(prazo) > 0.05:
      result.add(fonteWikipedia(consulta, prazo))
  elif precisaWikiFinal(result, consulta, profundo,
                        wikiJaSemResultado) and
       restanteSegundos(prazo) > 0.05:
    try:
      for f in filtrarFontesCobertura(
          fonteWikipedia(consulta, prazo), consulta):
        if f.url notin result.mapIt(it.url): result.add(f)
    except CatchableError as e:
      if erroRede.len == 0: erroRede = e.msg
  if result.len == 0 and erroRede.len > 0:
    raise newException(IOError, erroRede)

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
  # Ciclo 155: cache velho sem cobertura e sem marcador e
  # miss (regra apertou depois de gravar); marcado, serve
  # sem repetir a rede nesta janela.
  if cacheServeConsulta(salvas, consulta,
       usarCache and cacheMarcadoCoberturaVazia(caminho)):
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
  var base: seq[Fonte] = @[]
  try:
    base = buscarFontesBase(consulta, maximo, mercado, profundo,
                            prazo)
  except CatchableError:
    if filtrarFontesCobertura(salvas, consulta).len == 0:
      raise
    base = salvas
  let (completas, _) = comBuscaComplementar(
    base, consulta, maximo, mercado, profundo, usarCache, prazo)
  result = escolherFontesRedeOuCache(completas, salvas, consulta)
  if result.len == 0 and restanteSegundos(prazo) <= 0.05:
    raise newException(IOError,
      "Tempo limite da pesquisa esgotado (teto de " &
      fmtSegundos(timeoutSeg) & " s) sem fonte do assunto para: " &
      consulta)
  if result.len > 0:
    try: gravarCacheFontes(caminho, result,
           coberturaVazia =
             precisaDescoberta(result, consulta))
    except CatchableError: discard

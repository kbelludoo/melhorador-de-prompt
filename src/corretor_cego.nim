## corretor-cego — CLI unica do Protocolo Corretor Cego.
##
## Comandos (contrato em protocolo/PROTOCOLO-CEGO.md, secao 6):
##   prompt "<pedido>" [--out arquivo] [--pesquisa ["<consulta>"]]
##          [--nivel rapida|profunda] [--rigor leve|padrao|autonomo]
##          gera o template; com --pesquisa, anexa fontes do
##          assunto como referencia (nao requisito)
##   melhorar "<pedido curto>" [--nivel rapida|profunda] [--out arquivo]
##          [--mercado en-US] [--max 5] [--sem-cache-fontes]
##          [--timeout-pesquisa N] [--rigor leve|padrao|autonomo]
##          um passo so: molde + pesquisa do assunto (fatos citados
##          no ESCOPO) + dicas de metrica + nota e o que falta preencher
##   check <arquivo> [--json] [--min N] [--pesquisa ["<consulta>"]]
##          [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
##          pontua um prompt (0-100), exit 1 se reprovar (nota <
##          min, grave > 0 ou criterio central nao medido: ALVO
##          sem metrica ancorada ou VERIFICACAO sem como medir);
##          graves e pior item em destaque; com --pesquisa,
##          mostra fontes do assunto sem mudar a nota
##   refine <arquivo|-> [--out arquivo] [--json]
##          [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
##          [--sem-cache-fontes]  refina pedido existente; com
##          --pesquisa, anexa fontes como referencia (nao requisito)
##   bundle --pedido X --evidencia Y --rodada N [--out Z] [--gate pass|fail]
##          [--cache-db arquivo] [--json-stats]
##   record --pedido X --evidencia Y --rodada N --veredito "..."
##          [--cache-db arquivo] [--rodadas arquivo]
##   next [--rodadas arquivo]            imprime o numero da proxima rodada
##   status [--rodadas arquivo]          exit 0 se a ultima rodada aprovou
##
## A CLI e deterministica e offline (zero dependencias, sem LLM): quem
## preenche o refinamento e o agente/humano seguindo o protocolo; a CLI
## gera o molde, pontua, monta o pacote cego e registra os vereditos.

import std/[os, strutils, json, strformat, unicode]
import ../avaliador/avaliar_prompt
import ../avaliador/montar_pacote_cego
import ../avaliador/pesquisa
import ../avaliador/melhorar  # molde/dicas/melhorar: fonte unica CLI+web
import ../avaliador/ambiente  # console/argumentos UTF-8 no Windows

const Versao = "0.4.0"

proc ajuda() =
  echo """corretor-cego """ & Versao & """ — Protocolo Corretor Cego

Uso:
  corretor-cego prompt "<pedido curto>" [--out pedido-refinado.md]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--rigor leve|padrao|autonomo]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego melhorar "<pedido curto>" [--nivel rapida|profunda]
                       [--rigor leve|padrao|autonomo]
                       [--out pedido-refinado.md] [--mercado en-US] [--max 5]
                       [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego check <arquivo|-> [--json] [--min 80] [--explain]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego refine <arquivo|-> [--out pedido-refinado.md] [--json]
                       [--pesquisa ["<consulta>"]] [--nivel rapida|profunda]
                       [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego bundle --pedido X --evidencia Y --rodada N [--out pacote.md]
                       [--gate pass|fail] [--cache-db vereditos.jsonl] [--json-stats]
                       [--max-evidencia 4096 | --evidencia-max 4096]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego record --pedido X --evidencia Y --rodada N --veredito "..."
                       [--cache-db vereditos.jsonl] [--rodadas trabalho/rodadas.md] [--audit-key CHAVE]
                       [--max-evidencia 4096 | --evidencia-max 4096]
                       [--pesquisa "<consulta>"] [--nivel rapida|profunda] [--sem-cache-fontes] [--timeout-pesquisa 45]
  corretor-cego pesquisa "<consulta>" [--max 5] [--json] [--nivel rapida|profunda] [--mercado en-US] [--out fontes.md] [--timeout-pesquisa 45]
  corretor-cego next [--rodadas trabalho/rodadas.md]
  corretor-cego status [--rodadas trabalho/rodadas.md]
  corretor-cego --help | --version

Melhorar: um passo so para pedido curto -- gera o molde, pesquisa
o assunto (fato citado no ESCOPO como referencia a confirmar, nao
requisito), sugere metrica para cada termo vago (sugestao, nao
requisito) e imprime no fim a nota do molde ainda sem preencher e
o que falta preencher (placeholders e secoes sem conteudo). Nada e
inventado: o que nenhuma fonte disser continua placeholder. Sem
rede ou sem fonte do assunto, entrega o molde com aviso, exit 0.
Com --out, o arquivo guarda so o molde; nota e pendencias vao para
o terminal. --mercado/--max do melhorar sao os mesmos da pesquisa
(mercado da busca e teto de fontes, padrao en-US e 5). A nota
mostra as penalidades fora dos componentes (placeholders,
conflitos, tamanho): componentes - penalidades = nota.

Rigor (prompt/melhorar, padrao = molde completo de sempre):
--rigor leve gera molde curto p/ pedido simples e reversivel
(VISAO, ALVO com numero, VERIFICACAO, PRONTO QUANDO e CORTE/
NAO-OBJETIVOS em 1 linha; com pesquisa, no maximo 1 fato citado
curto, sem ESCOPO nem lista de referencias); --rigor autonomo
gera o molde completo + ORCAMENTO (teto de rodadas padrao 3,
teto de custo/tempo a preencher, parada no teto ou apos 2
rodadas sem
melhorar o pior item reportando nao-pronto, prioridade em
conflito e corte explicitos). Leve/autonomo levam marcador
"RIGOR: ..." na 1a linha: o check avalia o leve so pelas 5
partes dele (sem punir secao do molde completo ausente) e
cobra ORCAMENTO completo do autonomo; sem marcador, o check
e o de sempre. --rigor invalido e erro exit 1, sem molde.

Pesquisa: --timeout-pesquisa e o teto TOTAL de espera de rede em
segundos (1 a 120, padrao 45; todas as tentativas dividem o teto;
parede do processo <= teto + 1 s de partida/parse/cache). Consulta
vazia ou so stopwords nao busca: prompt/check/refine seguem com
aviso, pesquisa/bundle/record dao erro. Sem rede: prompt entrega
o molde e check/refine mantem nota/exit, com aviso. Pedido com
termo especifico (Uno 94, bicicleta aro 29): o fato do ESCOPO
prefere a frase que cita o termo (1994, 29 polegadas); se
nenhuma fonte trouxer a frase, 1 busca complementar especifica
(ex.: "Fiat Uno 1994 ficha tecnica") divide o mesmo teto e usa
cache proprio; sem achar, o fato generico fica marcado como
referencia com o limite registrado, sem inventar. Numero de
quantidade ("12 pessoas", "5000 reais", "300g", "60kg") nao e
termo especifico: nao dispara busca complementar nem aviso de
limite, e a consulta mantem a quantidade do fim do pedido
(teto de 10 termos do assunto depois da limpeza). Verbo
imperativo do pedido ("escolha", "abra", "compre") sai da
consulta e palavra generica de dinheiro/formato ("investimento",
"orcamento", "preco"), possessivo ("meu") e unidade de medida
("kg", "ano", "litro") nao provam assunto: artigo de definicao
generica nao entra como fato do ESCOPO nem nas referencias.

Opcao desconhecida (typo tipo --outt), argumento a mais e numero
fora da faixa (--min 0..100, --max >= 1) sao erro exit 1 com a
opcao nomeada, nunca ignorados em silencio. Pedido vazio, so
espacos ou fora de UTF-8 no prompt/melhorar tambem e erro exit 1.
--out grava de forma atomica (temporario + rename): pasta
somente-leitura ou --out que e diretorio e erro exit 1 nomeando
o --out, sem destruir o arquivo anterior. Duas CLI/web ao mesmo
tempo no mesmo cache de fontes nao corrompem o cache, e dois
record na mesma chave gravam um veredito so (trava entre
processos; --rodadas invalido falha antes de gravar o veredito).

Check: graves em destaque no topo e linha "pior item: <secao>
(<detalhe>)" apos a nota (a nota nao e so a media); --json traz
pior_item {nome, detalhe}, graves e criterio_central_medido.
Criterio central nao medido (ALVO (P1) sem metrica ancorada ou
VERIFICACAO sem como medir: comando/criterio executavel) reprova
com exit 1 mesmo com nota >= --min e 0 graves, nomeando o que
falta. Status com graves > 0 no veredito destaca e sai 1, mesmo
se o veredito disser APROVADA.

Codigos de saida: 0 ok/aprovado, 1 erro ou reprovado, 2 Gate 0 falhou,
3 veredito ja existia no cache local (bundle nao precisa re-auditar),
141 a saida nao chegou inteira (pipe fechado pelo consumidor, ex.:
`| head`; o trabalho ja gravado em arquivo nao e desfeito)."""

type Opcoes = object
  pos: seq[string]
  pares: seq[(string, string)]
  flags: seq[string]

proc parseOpcoes(args: seq[string]): Opcoes =
  var i = 0
  while i < args.len:
    let a = args[i]
    if a.startsWith("--"):
      let corpo = a[2 .. ^1]
      let eq = corpo.find('=')
      if eq >= 0:
        result.pares.add((corpo[0 ..< eq], corpo[eq + 1 .. ^1]))
      elif corpo in ["json", "json-stats", "help", "explain", "profundo", "sem-cache-fontes"]:
        result.flags.add(corpo)
      elif corpo == "pesquisa" and
           (i + 1 >= args.len or args[i + 1].startsWith("--")):
        # --pesquisa sem valor (prompt): a consulta e o proprio pedido.
        # Com valor (bundle/record/prompt): consulta explicita.
        result.flags.add(corpo)
      else:
        if i + 1 >= args.len:
          raise newException(ValueError, "Faltou valor para --" &
            corpo & " (ou opcao desconhecida; veja: " &
            "corretor-cego --help)")
        result.pares.add((corpo, args[i + 1]))
        inc i
    else:
      result.pos.add(a)
    inc i

proc opt(o: Opcoes; nome: string; padrao = ""): string =
  for (k, v) in o.pares:
    if k == nome: return v
  return padrao

proc validarComando(comando: string; o: Opcoes) =
  ## Opcao desconhecida (typo tipo --outt/--gatee) e argumento
  ## posicional a mais sao erro claro exit 1, nunca ignorados em
  ## silencio: ignorar --gatee pass pulava o Gate 0 e --outt x.md
  ## saia 0 sem gravar arquivo nenhum. A lista e a do --help de
  ## cada comando (--mercado/--max tambem valem em bundle/record,
  ## onde a pesquisa os usa; --profundo e o alias antigo de
  ## --nivel profunda). Flag booleana com valor (--json=1) cai
  ## aqui tambem: nao e par conhecido do comando.
  let pesquisaPares = @["pesquisa", "nivel", "mercado", "max",
                        "timeout-pesquisa"]
  let pesquisaFlags = @["sem-cache-fontes", "profundo"]
  var pares: seq[string]
  var flags: seq[string]
  var maxPos = high(int)  # prompt/melhorar/pesquisa juntam o texto
  case comando
  of "prompt":
    pares = @["out", "rigor"] & pesquisaPares
    flags = @["pesquisa"] & pesquisaFlags
  of "melhorar":
    pares = @["out", "nivel", "mercado", "max", "timeout-pesquisa",
              "rigor"]
    flags = pesquisaFlags
  of "check":
    pares = @["min"] & pesquisaPares
    flags = @["json", "explain", "pesquisa"] & pesquisaFlags
    maxPos = 1
  of "refine", "refinar":
    pares = @["out"] & pesquisaPares
    flags = @["json", "pesquisa"] & pesquisaFlags
    maxPos = 1
  of "bundle":
    pares = @["pedido", "evidencia", "rodada", "out", "gate",
              "cache-db", "max-evidencia", "evidencia-max"] &
            pesquisaPares
    flags = @["json-stats"] & pesquisaFlags
    maxPos = 0
  of "record":
    # --max-evidencia/--evidencia-max valem aqui tambem: a chave
    # do record tem que ser a do bundle com o mesmo limite.
    pares = @["pedido", "evidencia", "rodada", "veredito",
              "cache-db", "rodadas", "audit-key",
              "max-evidencia", "evidencia-max"] & pesquisaPares
    flags = pesquisaFlags
    maxPos = 0
  of "pesquisa":
    pares = @["max", "nivel", "mercado", "out", "timeout-pesquisa"]
    flags = @["json"] & pesquisaFlags
    maxPos = high(int)
  of "next", "status":
    pares = @["rodadas"]
    maxPos = 0
  else:
    return
  for (k, _) in o.pares:
    if k notin pares:
      raise newException(ValueError, "opcao desconhecida para '" &
        comando & "': --" & k & " (veja: corretor-cego --help)")
  for f in o.flags:
    if f notin flags:
      raise newException(ValueError, "opcao desconhecida para '" &
        comando & "': --" & f & " (veja: corretor-cego --help)")
  if o.pos.len > maxPos:
    raise newException(ValueError, "argumento a mais para '" &
      comando & "': '" & o.pos[maxPos] &
      "' (veja: corretor-cego --help)")

proc inteiroOpcao(o: Opcoes; nome, padrao: string;
                  minimo, maximo: int): int =
  ## Numero de opcao com mensagem clara e faixa: antes --min abc
  ## saia "invalid integer: abc" e --min 101/-5 era aceito calado.
  ## maximo < 0 = sem teto (so o minimo vale).
  let faixa = if maximo < 0: ">= " & $minimo
              else: "entre " & $minimo & " e " & $maximo
  let bruto = o.opt(nome, padrao)
  try:
    result = parseInt(bruto)
  except ValueError:
    raise newException(ValueError, "--" & nome &
      " deve ser um inteiro " & faixa &
      "; recebido: '" & bruto & "'")
  if result < minimo or (maximo >= 0 and result > maximo):
    raise newException(ValueError, "--" & nome &
      " deve ficar " & faixa & "; recebido: " & $result)

proc rigorOpcao(o: Opcoes): string =
  ## --rigor leve|padrao|autonomo (padrao: padrao, molde de
  ## sempre). Invalido: ValueError nomeando a opcao, antes de
  ## qualquer rede/molde -- quem chama sai exit 1.
  validarRigor(o.opt("rigor", "padrao"))

proc imprimirAvaliacao(res: AvaliacaoResult) =
  # Graves em destaque no topo e pior item logo apos a nota
  # (ciclo 52): a media nao pode esconder falha grave nem o
  # ponto mais fraco do pedido.
  echo "Arquivo: ", res.arquivo
  if res.rigor != "padrao":
    echo "Rigor: ", res.rigor,
         (if res.rigor == "leve":
            " (avaliado pelas 5 partes do molde leve)"
          else: " (molde completo + ORCAMENTO cobrado)")
  if res.graves.len > 0:
    echo "GRAVES (", res.graves.len, ") — reprova mesmo com nota alta:"
    for g in res.graves: echo "  [GRAVE] ", g
  echo "Nota: ", resumoNota(res)
  echo "pior item: ", res.piorItemNome, " (", res.piorItemDetalhe, ")"
  if not res.criterioCentralMedido:
    echo "criterio central nao medido: ",
         res.criterioCentralFalta.join("; ")
  echo "Metricas ancoradas: ", res.ancoradas,
       " | Termos vagos: ",
       (if res.termosVagos.len == 0: "nenhum" else: res.termosVagos.join(", "))
  echo "Cache higiene: ", res.cacheAviso
  for m in res.medios: echo "  [MEDIO] ", m
  for mn in res.menores: echo "  [MENOR] ", mn


proc fontesDasOpcoes(o: Opcoes, consulta: string): seq[Fonte]
proc validarOpcoesPesquisa(o: Opcoes):
  tuple[profundo: bool, timeoutSeg: float]

proc cmdPrompt(o: Opcoes): int =
  if o.pos.len == 0:
    escreverErro("Erro: informe o pedido. Uso: corretor-cego prompt \"<pedido>\" [--out arquivo] [--pesquisa]")
    return 1
  let pedido = o.pos.join(" ")
  if pedido.strip().len == 0 or validateUtf8(pedido) != -1:
    # Igual ao melhorar/refine: pedido vazio, so espacos ou fora
    # de UTF-8 e erro exit 1, nao molde com VISAO vazia exit 0.
    escreverErro("Erro: Informe um pedido curto em UTF-8.")
    return 1
  var rigor: string
  try:
    rigor = rigorOpcao(o)
  except ValueError as e:
    escreverErro("Erro: " & e.msg)
    return 1
  var texto = templateRefinado(pedido, rigor)
  # Pedido curto ("faca um Uno 94"): --pesquisa procura o assunto e
  # anexa as fontes como referencia p/ parametrizar metricas, sem o
  # usuario explicar o que ja existe informacao. Sem valor, a
  # consulta e o proprio pedido; com valor, e a consulta dada.
  let querPesquisa = "pesquisa" in o.flags or o.opt("pesquisa").len > 0
  if querPesquisa:
    let consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
                   else: limparConsulta(pedido)
    escreverErro("Consulta de pesquisa: " & consulta)
    var profundoPrompt = false
    try:
      profundoPrompt = validarOpcoesPesquisa(o).profundo
    except ValueError as e:
      escreverErro("Erro: " & e.msg)
      return 1
    if not temAssuntoConsulta(consulta):
      # Consulta vazia/so stopwords: nao busca lixo, molde segue.
      escreverErro("Aviso: consulta de pesquisa sem assunto " &
        "(vazia ou so stopwords): '" & consulta.strip() &
        "'; molde gerado sem referencias (use " &
        "--pesquisa \"<assunto>\")")
    else:
      try:
        let fontes = filtrarFontesCobertura(fontesDasOpcoes(o, consulta),
                                            consulta)
        if fontes.len == 0:
          # Sem fonte do assunto, o molde sai sem referencia e com
          # aviso: melhor que fato errado ou perder o pedido.
          escreverErro("Aviso: nenhuma fonte do assunto para: " &
            consulta & " (molde gerado sem referencias; tente " &
            (if profundoPrompt: "--pesquisa \"<consulta>\" ou --mercado pt-BR)"
             else: "--nivel profunda, que le Wikipedia/Wikidata, " &
                   "ou --mercado pt-BR)"))
        else:
          texto = comFontesReferencia(texto, consulta, fontes,
                                      leve = rigor == "leve")
          if rigor == "leve" and
              "# Referencia a confirmar" notin texto:
            # Fonte achada mas nenhuma serve de fato do leve:
            # aviso honesto em 1 linha, molde segue curto.
            escreverErro("Aviso: nenhuma fonte do assunto para: " &
              consulta & "; molde leve gerado sem fato citado")
      except ValueError as e:
        # --nivel/--max/--timeout-pesquisa invalido continua erro.
        escreverErro("Erro: " & e.msg)
        return 1
      except CatchableError as e:
        # Sem rede/fonte inacessivel: aviso e molde entregue,
        # igual check/refine (antes o prompt perdia o molde).
        escreverErro("Aviso: pesquisa nao respondeu (" & e.msg &
          "); molde gerado sem referencias")
  let dicas = formatarDicas(dicasTermosVagos(pedido),
                            leve = rigor == "leve")
  let outPath = o.opt("out")
  if outPath.len > 0:
    gravarArquivoAtomico(outPath, texto, "--out")
    # Pontua o texto gravado, sem reler o arquivo: outra CLI pode
    # trocar o --out entre gravar e reler, e a nota sairia do
    # arquivo alheio.
    let res = evaluateText(texto, outPath)
    echo "Template gerado: ", outPath
    echo "Preencha os trechos <...> e rode: corretor-cego check ", outPath
    escreverErro("Nota do molde ainda sem preencher: " & $res.nota &
                     "/100 (sobe conforme as secoes ganham conteudo e metricas)")
    if dicas.len > 0:
      if rigor == "leve": stdout.write(dicas) else: echo dicas
  elif rigor == "leve":
    # Saida total do leve <= 20 linhas (ciclo 56 r2): molde sem
    # brancos + dicas em 1 linha, sem linha vazia do echo.
    stdout.write(texto)
    if dicas.len > 0: stdout.write(dicas)
  else:
    echo texto
    if dicas.len > 0: echo dicas
  return 0

proc querPesquisa(o: Opcoes): bool =
  "pesquisa" in o.flags or o.opt("pesquisa").len > 0

proc buscarFontesAssunto(o: Opcoes, consulta: string):
    tuple[fontes: seq[Fonte], aviso: string] =
  ## Opcoes da CLI -> nucleo compartilhado (melhorar.nim, mesmo da
  ## web). --nivel/--timeout-pesquisa/--max invalido: erro antes
  ## de olhar o assunto, como sempre.
  let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
  melhorar.buscarFontesAssunto(consulta, profundo,
    o.opt("mercado", "en-US"), o.opt("max", "5"),
    usarCache = "sem-cache-fontes" notin o.flags,
    timeoutSeg = timeoutSeg)

proc cmdMelhorar(o: Opcoes): int =
  ## Um passo so p/ pedido curto: molde + pesquisa do assunto
  ## (fatos citados no ESCOPO como referencia) + dicas de metrica
  ## dos termos vagos + nota do molde e o que falta preencher.
  ## Nao inventa requisito: fato e referencia ignorada pelo
  ## avaliador, metrica e sugestao, placeholder e pergunta.
  ## Sem rede/sem fonte: molde com aviso, exit 0. --nivel/
  ## --timeout-pesquisa/--rigor invalido: erro exit 1, sem molde.
  if o.pos.len == 0:
    escreverErro("Erro: informe o pedido. Uso: corretor-cego melhorar \"<pedido curto>\" [--nivel rapida|profunda] [--rigor leve|padrao|autonomo] [--out arquivo] [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa N]")
    return 1
  let pedido = o.pos.join(" ")
  var rigor: string
  try:
    rigor = rigorOpcao(o)
  except ValueError as e:
    escreverErro("Erro: " & e.msg)
    return 1
  # Assunto sem verbo nem adjetivo vago ("faca um Uno 94 rapido"
  # pesquisa "Uno 94"; "rapido" vira dica de metrica, nao busca).
  # Nucleo compartilhado com a web (melhorar.nim).
  escreverErro("Consulta de pesquisa: " &
                   consultaDoPedidoCurto(pedido))
  var r: ResultadoMelhorar
  try:
    let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
    r = melhorarPedido(pedido, profundo, o.opt("mercado", "en-US"),
                       o.opt("max", "5"),
                       usarCache = "sem-cache-fontes" notin o.flags,
                       timeoutSeg = timeoutSeg, rigor = rigor)
  except ValueError as e:
    escreverErro("Erro: " & e.msg)
    return 1
  let texto = r.molde
  let fontes = r.fontes
  let aviso = r.aviso
  let dicas = formatarDicas(r.dicas, leve = r.rigor == "leve")
  let res = r.avaliacao
  # Fonte unica: a lista e a contagem sao as do avaliador
  # (listarPlaceholders), iguais as do check --json do molde.
  let faltam = res.placeholdersLista
  if r.rigor == "leve":
    # Resumo do leve em no maximo 4 linhas (ciclo 56 r2): sem
    # repetir os placeholders que ja estao no molde, p/ a saida
    # total (consulta + molde + fato + dicas + aviso + resumo)
    # caber no teto de 20 linhas. Nota e conta iguais as de
    # sempre; fato continua referencia, sem inflar.
    var resumoLeve = "# Resumo do melhorar (nao faz parte do " &
      "molde) | # Rigor: leve (molde curto; o check avalia as " &
      "5 partes do leve)\n"
    if fontes.len > 0:
      resumoLeve.add("# Pesquisa: 1 fato citado curto do " &
        "assunto como referencia a confirmar (sem lista de " &
        "referencias; nao e requisito)\n")
    if aviso.len > 0:
      resumoLeve.add("# " & aviso & "\n")
    resumoLeve.add("# Nota do molde ainda sem preencher: " &
      resumoNota(res) & " (sobe conforme voce preenche e poe " &
      "metricas) | Falta preencher: " & $faltam.len &
      " placeholder(s) <...>")
    # Ciclo 58: secoes ONDE o placeholder esta, nao as secoes
    # sem conteudo minimo (outra lista; citava VISAO preenchida
    # e omitia ENTREGAS/AMBIENTE/ORCAMENTO no padrao/autonomo).
    if res.secoesComPlaceholder.len > 0:
      resumoLeve.add(" nas secoes: " &
                     res.secoesComPlaceholder.join(", "))
    resumoLeve.add("\n# Proximo passo: preencha os <...> e " &
      "rode: corretor-cego check <arquivo> (meta: nota >= 80, " &
      "0 graves)\n")
    let outLeve = o.opt("out")
    if outLeve.len > 0:
      gravarArquivoAtomico(outLeve, texto, "--out")
      echo "Template gerado: ", outLeve
    else:
      stdout.write(texto)
    if dicas.len > 0: stdout.write(dicas)
    stdout.write(resumoLeve)
    return 0
  var resumo = "\n# Resumo do melhorar (nao faz parte do molde)\n"
  if r.rigor != "padrao":
    resumo.add("# Rigor: " & r.rigor &
      (if r.rigor == "leve":
         " (molde curto; o check avalia as 5 partes do leve)\n"
       else:
         " (molde completo + ORCAMENTO com teto e parada)\n"))
  if fontes.len > 0:
    if r.rigor == "leve":
      resumo.add("# Pesquisa: 1 fato citado curto do assunto " &
        "como referencia a confirmar (sem lista de referencias; " &
        "nao e requisito)\n")
    else:
      # Contagem honesta (ciclo 55): fontes.len e a lista de
      # referencias; no ESCOPO entram no maximo 3 fatos. Antes o
      # resumo dizia "6 fonte(s) citadas no ESCOPO" com 3 fatos.
      resumo.add("# Pesquisa: " & $fontes.len &
        " fonte(s) do assunto nas referencias, com fato citado no " &
        "ESCOPO como referencia a confirmar (nao sao requisitos; " &
        "confirme e reescreva sem o prefixo para virar requisito)\n")
  elif aviso.len > 0:
    resumo.add("# " & aviso & "\n")
  resumo.add("# Nota do molde ainda sem preencher: " &
    resumoNota(res) &
    " (sobe conforme voce preenche e poe metricas)\n")
  resumo.add("# Falta preencher: " & $faltam.len &
    " placeholder(s) <...>")
  if res.secoesComPlaceholder.len > 0:
    resumo.add(" nas secoes: " &
               res.secoesComPlaceholder.join(", "))
  resumo.add("\n")
  for trecho in faltam:
    resumo.add("#   - " & trecho & "\n")
  resumo.add("# Proximo passo: preencha os <...> e rode: " &
    "corretor-cego check <arquivo> (meta: nota >= 80, 0 graves)\n")
  let outPath = o.opt("out")
  if outPath.len > 0:
    gravarArquivoAtomico(outPath, texto, "--out")
    echo "Template gerado: ", outPath
    if dicas.len > 0: echo dicas
    echo resumo
  else:
    echo texto
    if dicas.len > 0: echo dicas
    echo resumo
  return 0

proc cmdCheck(o: Opcoes): int =
  if o.pos.len == 0 or (o.pos[0] != "-" and not fileExists(o.pos[0])):
    escreverErro("Erro: informe um arquivo existente ou - para stdin. Uso: corretor-cego check <arquivo|-> [--json] [--min N] [--explain] [--pesquisa]")
    return 1
  let minNota = inteiroOpcao(o, "min", "80", 0, 100)
  let texto = if o.pos[0] == "-": stdin.readAll()
              else: readFile(o.pos[0])
  let res = evaluateText(texto,
                         if o.pos[0] == "-": "<stdin>" else: o.pos[0])
  # --pesquisa: fontes do assunto ao lado da nota, sem mudar nota
  # nem exit. Sem valor, a consulta sai da VISAO do pedido.
  var consulta = ""
  var fontes: seq[Fonte] = @[]
  var aviso = ""
  if querPesquisa(o):
    consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
               else: consultaDoPedido(texto)
    try:
      (fontes, aviso) = buscarFontesAssunto(o, consulta)
    except ValueError as e:
      escreverErro("Erro: " & e.msg)
      return 1
  if "json" in o.flags:
    var j = report(res)
    if querPesquisa(o):
      # Campos novos, antigos intactos: fontes so com --pesquisa.
      j["consulta_pesquisa"] = %consulta
      j["fontes"] = fontesJson(consulta, fontes)["fontes"]
      if aviso.len > 0: j["aviso_pesquisa"] = %aviso
    echo $j
  else:
    imprimirAvaliacao(res)
  if "explain" in o.flags and "json" notin o.flags:
    let todas = if res.rigor == "leve":
                  @["VISAO", "ALVO (P1)", "VERIFICACAO",
                    "PRONTO QUANDO", "CORTE/NAO-OBJETIVOS"]
                else:
                  @["VISAO", "PRIORIDADES", "RESTRICOES (P0)",
                    "ALVO (P1)", "ESCOPO/CENA",
                    "INTERFACES/CONTROLES", "VERIFICACAO",
                    "PRONTO QUANDO", "FIXO x VARIAVEL"]
    echo "Secoes:"
    for nome in todas:
      echo "  ", (if nome in res.secoesSemConteudo: "[ ] " else: "[x] "), nome
    echo "Metricas: ", res.metricasCount, " numericas, ", res.ancoradas,
         " ancoradas | Placeholders: ", res.placeholdersNaoPreenchidos
    if res.metricasReconhecidas.len > 0:
      echo "Reconhecidas: ", res.metricasReconhecidas.join(", ")
    if res.termosVagos.len > 0:
      echo "Sugestoes de metrica por termo vago:"
      for t in res.termosVagos:
        echo "  - '", t, "' -> ", sugestaoMetrica(t)
  if querPesquisa(o) and "json" notin o.flags:
    if fontes.len > 0:
      echo "Fontes do assunto (referencia, nao mudam a nota):"
      echo formatarMarkdown(consulta, fontes)
    else:
      echo aviso
  # Gate (ciclo 52): nota >= min nao basta -- grave > 0 ou
  # criterio central nao medido (ALVO sem metrica ancorada ou
  # VERIFICACAO sem como medir) reprova com exit 1, com a falta
  # nomeada na saida humana e em criterio_central_falta no JSON.
  if res.nota < minNota or res.graves.len > 0 or
     not res.criterioCentralMedido:
    return 1
  return 0

proc cmdRefine(o: Opcoes): int =
  ## Refina pedido existente (mesmo refine() do avaliar_prompt).
  ## --pesquisa anexa fontes/fatos citados como referencia com o
  ## prefixo ignorado pelo avaliador: depois pontua igual ao
  ## refinado sem pesquisa. Sem fonte/sem rede: aviso no stderr
  ## (stdout e o documento) e exit normal (0, ou 2 com conflito).
  if o.pos.len == 0 or (o.pos[0] != "-" and not fileExists(o.pos[0])):
    escreverErro("Erro: informe um arquivo existente ou - para stdin. Uso: corretor-cego refine <arquivo|-> [--out arquivo] [--json] [--pesquisa]")
    return 1
  let texto = if o.pos[0] == "-": stdin.readAll()
              else: readFile(o.pos[0])
  var data: JsonNode
  try:
    data = refine(texto)
  except ValueError as e:
    escreverErro("Erro: " & e.msg)
    return 1
  var refinado = data["refinado"].getStr()
  if querPesquisa(o):
    let consulta = if o.opt("pesquisa").len > 0: o.opt("pesquisa")
                   else: consultaDoPedido(texto)
    var fontes: seq[Fonte] = @[]
    var aviso = ""
    if data["conflitos"].len > 0:
      aviso = "Aviso: pedido com conflito preservado intacto; " &
        "fontes nao anexadas (resolva o conflito e rode de novo)"
    elif "REFERENCIAS PESQUISADAS" in refinado:
      aviso = "Aviso: pedido ja tem referencias pesquisadas; " &
        "nao dupliquei"
    else:
      try:
        (fontes, aviso) = buscarFontesAssunto(o, consulta)
      except ValueError as e:
        escreverErro("Erro: " & e.msg)
        return 1
      if fontes.len > 0:
        refinado = comFontesReferencia(refinado, consulta, fontes)
        data["refinado"] = %refinado
        let depois = evaluateText(refinado)
        data["depois"] = report(depois)
        data["delta"] = %(depois.nota -
                           data["antes"]["nota"].getInt())
    data["consulta_pesquisa"] = %consulta
    data["fontes"] = fontesJson(consulta, fontes)["fontes"]
    if aviso.len > 0:
      data["aviso_pesquisa"] = %aviso
      if "json" notin o.flags: escreverErro(aviso)
  let outPath = o.opt("out")
  if outPath.len > 0:
    gravarArquivoAtomico(outPath, refinado, "--out")
  if "json" in o.flags:
    echo $data
  elif outPath.len > 0:
    echo "Pedido refinado: ", outPath, " | nota ",
         data["antes"]["nota"].getInt(), " -> ",
         data["depois"]["nota"].getInt(), " (delta ",
         data["delta"].getInt(), ")"
    if querPesquisa(o):
      echo "Fontes do assunto anexadas como referencia: ",
           data["fontes"].len
  else:
    echo refinado
  if "json" notin o.flags:  # no JSON, conflitos/pendencias ja vao dentro
    for item in data["conflitos"]:
      escreverErro("Conflito: " & item.getStr())
    for item in data["pendencias"]:
      escreverErro("Pendencia: " & item.getStr())
  return if data["conflitos"].len > 0: 2 else: 0

proc pacoteDasOpcoes(o: Opcoes): PacoteResult =
  # --evidencia-max e alias de --max-evidencia (padrao 4096); se os
  # dois vierem, --evidencia-max vence. Cortou: o pacote avisa os
  # bytes cortados e a audit_key muda (hash do que o critico ve).
  let nomeLimite = if o.opt("evidencia-max").len > 0: "evidencia-max"
                   else: "max-evidencia"
  montarPacote(o.opt("pedido"), o.opt("evidencia"),
               inteiroOpcao(o, "rodada", "0", 1, -1),
               inteiroOpcao(o, nomeLimite, "4096", 128, -1))

proc nivelProfundo(o: Opcoes): tuple[ok, profundo: bool] =
  ## --nivel rapida|profunda (padrao rapida); --profundo e alias antigo.
  let nivel = o.opt("nivel", if "profundo" in o.flags: "profunda" else: "rapida")
  case nivel.toLowerAscii()
  of "rapida", "rápida": (true, false)
  of "profunda": (true, true)
  else: (false, false)

proc validarOpcoesPesquisa(o: Opcoes):
    tuple[profundo: bool, timeoutSeg: float] =
  ## --nivel e --timeout-pesquisa validos ou ValueError (erro
  ## claro exit 1 em todos os comandos, mesmo com consulta vazia).
  let (nivelOk, profundo) = nivelProfundo(o)
  if not nivelOk:
    raise newException(ValueError, "--nivel deve ser rapida ou profunda")
  let bruto = o.opt("timeout-pesquisa", $TetoPesquisaSegundos)
  var timeoutSeg: int
  try:
    timeoutSeg = parseInt(bruto)
  except ValueError:
    raise newException(ValueError,
      "--timeout-pesquisa deve ser um numero de segundos entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " (padrao " &
      $TetoPesquisaSegundos & "); recebido: '" & bruto & "'")
  if timeoutSeg < 1 or timeoutSeg > MaxTimeoutPesquisaSegundos:
    raise newException(ValueError,
      "--timeout-pesquisa deve ficar entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " segundos (padrao " &
      $TetoPesquisaSegundos & "); recebido: " & $timeoutSeg)
  (profundo, timeoutSeg.float)

proc fontesDasOpcoes(o: Opcoes, consulta: string): seq[Fonte] =
  ## Fontes com cache TTL e teto total de espera; levanta
  ## ValueError se --nivel/--timeout-pesquisa/consulta invalidos.
  let (profundo, timeoutSeg) = validarOpcoesPesquisa(o)
  # --max 0/-3 antes gastava rede e saia "nenhum resultado".
  let maximo = inteiroOpcao(o, "max", "5", 1, -1)
  obterFontes(consulta, maximo, o.opt("mercado", "en-US"),
              profundo, usarCache = "sem-cache-fontes" notin o.flags,
              timeoutSeg = timeoutSeg)

proc cmdBundle(o: Opcoes): int =
  let gate = o.opt("gate", "pass").toLowerAscii()
  if gate notin ["pass", "fail"]:
    escreverErro("Erro: --gate deve ser 'pass' ou 'fail'")
    return 1
  if gate == "fail":
    escreverErro("GATE_FAIL: corrija falhas deterministicas antes de acionar o critico cego.")
    return 2
  let pacote = pacoteDasOpcoes(o)
  var documento = pacote.fullDoc
  var fontesMd = ""
  let consulta = o.opt("pesquisa")
  if consulta.len > 0:
    try:
      let fontes = fontesDasOpcoes(o, consulta)
      if fontes.len == 0:
        escreverErro("Erro: nenhum resultado para: " & consulta)
        return 1
      (documento, fontesMd) = anexarFontes(documento, consulta, fontes)
    except CatchableError as e:
      escreverErro("Erro: " & e.msg)
      return 1
  # Chave de cache inclui as fontes: fontes diferentes, auditoria nova.
  let chave = chaveComFontes(pacote.auditKey, fontesMd)
  let cacheDb = o.opt("cache-db", "trabalho" / "cache-vereditos.jsonl")
  let salvo = buscarVeredito(cacheDb, chave)
  if salvo.len > 0:
    if "json-stats" in o.flags:
      echo $(%*{"local_cache_hit": true, "veredito_cache": salvo,
                "audit_key": chave, "prefix_sha1": pacote.prefixSha1,
                "prefix_bytes": pacote.prefixBytes, "total_bytes": pacote.totalBytes,
                "evidencia_bytes": pacote.evidenciaBytes,
                "evidencia_cortados": pacote.evidenciaCortados,
                "evidencia_max": pacote.evidenciaMax,
                "recado_linhas_removidas": pacote.recadoLinhasRemovidas,
                "recado_trechos_removidos": pacote.recadoTrechosRemovidos})
    else:
      echo "CACHE_LOCAL_HIT: ", salvo
    return 3
  let outPath = o.opt("out")
  if outPath.len > 0:
    gravarArquivoAtomico(outPath, documento, "--out")
  if "json-stats" in o.flags:
    echo $(%*{"local_cache_hit": false, "audit_key": chave,
              "prefix_sha1": pacote.prefixSha1,
              "prefix_bytes": pacote.prefixBytes,
              "prefix_tokens_est": pacote.prefixTokensEst,
              "cache_eligible": pacote.cacheEligible,
              "total_bytes": pacote.totalBytes,
              "total_tokens_est": pacote.totalTokensEst,
              "evidencia_bytes": pacote.evidenciaBytes,
              "evidencia_cortados": pacote.evidenciaCortados,
              "evidencia_max": pacote.evidenciaMax,
              "recado_linhas_removidas": pacote.recadoLinhasRemovidas,
              "recado_trechos_removidos": pacote.recadoTrechosRemovidos})
  elif outPath.len > 0:
    echo &"Pacote cego gerado: {outPath} | audit_key={chave} | prefix_bytes={pacote.prefixBytes} (~{pacote.prefixTokensEst} tokens, cache_eligible={pacote.cacheEligible}) | total_bytes={pacote.totalBytes}"
    if pacote.recadoLinhasRemovidas > 0 or
       pacote.recadoTrechosRemovidos > 0:
      escreverErro(&"Aviso: {pacote.recadoLinhasRemovidas} linha(s) de recado/defesa do autor removidas e {pacote.recadoTrechosRemovidos} trecho(s) de defesa excisados (fato numerico preservado); o critico ve so evidencia factual.")
    if pacote.evidenciaCortados > 0:
      escreverErro(&"Aviso: evidencia truncada: cortados {pacote.evidenciaCortados} de {pacote.evidenciaBytes} bytes (limite {pacote.evidenciaMax}); aumente --max-evidencia/--evidencia-max para incluir o fim.")
  else:
    echo documento
  return 0

proc cmdPesquisa(o: Opcoes): int =
  if o.pos.len == 0:
    escreverErro("Erro: informe a consulta. Uso: corretor-cego pesquisa \"<consulta>\" [--max N] [--json] [--out arquivo]")
    return 1
  let consulta = o.pos.join(" ")
  if not temAssuntoConsulta(consulta):
    escreverErro("Erro: consulta de pesquisa sem assunto (vazia " &
      "ou so stopwords): '" & consulta.strip() &
      "'. Informe o assunto, ex.: corretor-cego pesquisa " &
      "\"bicicleta aro 29\"")
    return 1
  var fontes: seq[Fonte]
  try:
    fontes = fontesDasOpcoes(o, consulta)
  except CatchableError as e:
    escreverErro("Erro: " & e.msg)
    return 1
  if fontes.len == 0:
    escreverErro("Erro: nenhum resultado para: " & consulta)
    return 1
  let texto = if "json" in o.flags: $fontesJson(consulta, fontes)
              else: formatarMarkdown(consulta, fontes)
  let outPath = o.opt("out")
  if outPath.len > 0:
    gravarArquivoAtomico(outPath, texto, "--out")
    echo "Fontes salvas: ", outPath, " (", fontes.len, " resultados)"
  else:
    echo texto
  return 0

proc cmdRecord(o: Opcoes): int =
  let veredito = o.opt("veredito")
  if veredito.strip().len == 0:
    escreverErro("Erro: --veredito nao pode ser vazio")
    return 1
  let pacote = pacoteDasOpcoes(o)
  let cacheDb = o.opt("cache-db", "trabalho" / "cache-vereditos.jsonl")
  # --audit-key: chave efetiva impressa pelo bundle (inclui fontes de
  # pesquisa quando houve --pesquisa); sem ela, chave do pacote puro.
  var chave = o.opt("audit-key", pacote.auditKey)
  if o.opt("audit-key").len == 0 and o.opt("pesquisa").len > 0:
    # Deriva a mesma chave do bundle: fontes (cache TTL) entram no hash.
    try:
      let fontes = fontesDasOpcoes(o, o.opt("pesquisa"))
      if fontes.len == 0:
        escreverErro("Erro: nenhum resultado para: " & o.opt("pesquisa"))
        return 1
      let (_, fontesMd) = anexarFontes(pacote.fullDoc, o.opt("pesquisa"), fontes)
      chave = chaveComFontes(pacote.auditKey, fontesMd)
    except CatchableError as e:
      escreverErro("Erro: " & e.msg)
      return 1
  elif o.opt("audit-key").len == 0:
    escreverErro("Aviso: sem --audit-key nem --pesquisa, gravando na chave do pacote puro. " &
      "Se o bundle usou --pesquisa, repita --pesquisa/--nivel aqui ou passe --audit-key.")
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  # Prepara/valida o --rodadas ANTES de gravar o veredito: antes,
  # --rodadas em pasta somente-leitura gravava o veredito, saia
  # exit 1 com "cannot open" cru e o usuario achava que nada
  # tinha sido gravado (o bundle seguinte dava cache hit).
  # Cabecalho e anotacao rodam sob trava: dois record ao mesmo
  # tempo nao truncam o cabecalho um do outro nem entrelacam a
  # linha da rodada.
  try:
    let trava = adquirirTravaArquivo(rodadas)
    try:
      if not fileExists(rodadas) or getFileSize(rodadas) == 0:
        writeFile(rodadas, "# Rodadas do critico cego\n\n| Rodada | Veredito | Chave |\n|---|---|---|\n")
      else:
        # Confere que da p/ anexar sem anexar nada ainda.
        let f = open(rodadas, fmAppend)
        f.close()
    finally:
      liberarTravaArquivo(trava)
  except CatchableError as e:
    escreverErro("Erro: nao consegui preparar --rodadas '" &
      rodadas & "' (veredito NAO gravado): " & e.msg)
    return 1
  var gravou: bool
  try:
    gravou = registrarVereditoChave(cacheDb, chave,
                                    pacote.prefixSha1, veredito)
  except CatchableError as e:
    escreverErro("Erro: nao consegui gravar --cache-db '" &
      cacheDb & "' (veredito NAO gravado): " & e.msg)
    return 1
  try:
    let trava = adquirirTravaArquivo(rodadas)
    try:
      let f = open(rodadas, fmAppend)
      defer: f.close()
      f.writeLine(&"| Rodada {o.opt(\"rodada\")} | {veredito} | {chave} |")
      f.flushFile()
    finally:
      liberarTravaArquivo(trava)
  except CatchableError as e:
    escreverErro("Erro: veredito gravado em --cache-db '" &
      cacheDb & "', mas nao consegui anotar a rodada em " &
      "--rodadas '" & rodadas & "': " & e.msg)
    return 1
  echo if gravou: "Veredito registrado: " & veredito
       else: "Veredito ja existia no cache; rodada anotada em " & rodadas
  return 0

proc linhasRodadas(rodadas: string): seq[string] =
  if fileExists(rodadas):
    for line in readFile(rodadas).splitLines():
      let idx = line.find("| Rodada ")
      if idx >= 0 and idx + 9 < line.len and line[idx + 9] in Digits:
        result.add(line)

proc cmdNext(o: Opcoes): int =
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  let proxima = linhasRodadas(rodadas).len + 1
  echo proxima
  escreverErro("Proxima rodada: " & $proxima &
    " — monte o pacote com: corretor-cego bundle --pedido <pedido> --evidencia <evidencia> --rodada " & $proxima)
  return 0

proc gravesDoVeredito(upper: string): int =
  ## Numero de graves do veredito: "graves=2", "graves: 2",
  ## "2 graves", "0 defeitos graves", "1 grave". Sem numero
  ## junto de GRAVE(S), -1 (desconhecido).
  result = -1
  var i = 0
  while true:
    let idx = upper.find("GRAVE", i)
    if idx < 0: break
    var j = idx + 5
    if j < upper.len and upper[j] == 'S': inc j
    while j < upper.len and upper[j] in {' ', '=', ':'}: inc j
    var n = 0
    var temDepois = false
    while j < upper.len and upper[j] in Digits:
      n = n * 10 + ord(upper[j]) - ord('0')
      temDepois = true
      inc j
    if temDepois: return n
    var k = idx - 1
    while k >= 0 and upper[k] == ' ': dec k
    # "0 defeitos graves": pula a palavra entre numero e graves.
    if k >= 7 and upper[k - 7 .. k] == "DEFEITOS":
      k -= 8
      while k >= 0 and upper[k] == ' ': dec k
    elif k >= 6 and upper[k - 6 .. k] == "DEFEITO":
      k -= 7
      while k >= 0 and upper[k] == ' ': dec k
    var m = 0
    var mult = 1
    var temAntes = false
    while k >= 0 and upper[k] in Digits:
      m += (ord(upper[k]) - ord('0')) * mult
      mult *= 10
      temAntes = true
      dec k
    if temAntes: return m
    i = idx + 5

proc cmdStatus(o: Opcoes): int =
  let rodadas = o.opt("rodadas", "trabalho" / "rodadas.md")
  let linhas = linhasRodadas(rodadas)
  if linhas.len == 0:
    echo "SEM RODADAS: nenhum veredito registrado em ", rodadas
    return 1
  let ultima = linhas[^1]
  let upper = ultima.toUpperAscii()
  let graves = gravesDoVeredito(upper)
  let reprovada = "REPROVADA" in upper or "REPROVADO" in upper
  # Graves > 0 no veredito nunca aprova (ciclo 52), mesmo se o
  # texto disser APROVADA: antes "APROVADA graves=2" saia exit 0.
  let aprovada = graves <= 0 and not reprovada and
    ("APROVADA" in upper or "APROVADO" in upper or graves == 0)
  echo ultima
  if graves > 0:
    echo "GRAVES: ", graves,
         " — veredito com falha grave nao aprova, mesmo dizendo APROVADA"
  echo if aprovada: "STATUS: APROVADA (0 graves, nada acima de menor)"
       else: "STATUS: NAO APROVADA — corrija e rode a proxima rodada"
  return if aprovada: 0 else: 1

when isMainModule:
  prepararConsoleUtf8()
  try:
    let args = argumentosUtf8(rejeitarUtf16Invalido = true)
    if args.len == 0 or args[0] in ["--help", "-h", "help"]:
      ajuda()
      sairCli(0)
    if args[0] in ["--version", "-v", "version"]:
      echo "corretor-cego ", Versao
      sairCli(0)
    let o = parseOpcoes(args[1 .. ^1])
    validarComando(args[0], o)
    if args[0] in ["prompt", "melhorar", "check", "refine",
                   "refinar", "bundle", "record", "pesquisa"] and
       (o.opt("nivel").len > 0 or
        o.opt("timeout-pesquisa").len > 0 or
        o.opt("max").len > 0):
      # Opcao de pesquisa presente com valor invalido e erro
      # mesmo sem --pesquisa: antes prompt/check --nivel invalido
      # saia 0 calado (critico cego do ciclo 25, rodada 1).
      discard validarOpcoesPesquisa(o)
      discard inteiroOpcao(o, "max", "5", 1, -1)
    let codigo = case args[0]
      of "prompt": cmdPrompt(o)
      of "melhorar": cmdMelhorar(o)
      of "check": cmdCheck(o)
      of "refine", "refinar": cmdRefine(o)
      of "bundle": cmdBundle(o)
      of "pesquisa": cmdPesquisa(o)
      of "record": cmdRecord(o)
      of "next": cmdNext(o)
      of "status": cmdStatus(o)
      else:
        escreverErro("Erro: comando desconhecido: " & args[0])
        ajuda()
        1
    sairCli(codigo)
  except CatchableError as e:
    escreverErro("Erro: " & e.msg)
    sairCli(1)

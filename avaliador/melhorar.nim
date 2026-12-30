## Nucleo do `melhorar` (pedido curto -> molde + pesquisa + dicas +
## nota), fonte unica da CLI (src/corretor_cego.nim) e da web local
## (avaliador/web.nim, rota POST /melhorar). Antes o molde e as
## dicas viviam so na CLI; a web so refinava texto colado.
##
## Nada e inventado: fato pesquisado e referencia a confirmar
## (prefixo ignorado pelo avaliador), metrica e sugestao e
## placeholder continua pergunta. Sem rede/sem fonte do assunto:
## molde com aviso, sem erro. Parametro invalido (timeout fora de
## 1..120, --max nao numerico quando ha assunto): ValueError.

import std/[strutils, json, unicode]
import avaliar_prompt, pesquisa

type
  DicaMetrica* = tuple[termo, sugestao: string]
  ResultadoMelhorar* = object
    pedido*: string
    consulta*: string
    rigor*: string        ## leve | padrao | autonomo (ciclo 53)
    molde*: string
    fontes*: seq[Fonte]
    aviso*: string        ## "" quando houve fonte do assunto
    dicas*: seq[DicaMetrica]
    avaliacao*: AvaliacaoResult

proc validarRigor*(rigor: string): string =
  ## Rigor proporcional ao risco (ciclo 53): leve p/ pedido
  ## simples e reversivel, padrao e o molde completo de sempre,
  ## autonomo p/ trabalho sem supervisao (teto e parada). Aceita
  ## caixa/acento ("Padrao", "autonomo" com acento); outro valor
  ## e ValueError nomeando a opcao -- nunca cai no padrao calado.
  result = semAcento(minusculas(rigor.strip()))
  if result notin ["leve", "padrao", "autonomo"]:
    raise newException(ValueError,
      "--rigor deve ser leve, padrao ou autonomo; recebido: '" &
      rigor & "'")

proc templatePadrao(pedido: string): string =
  ## Molde completo (mesmo texto que a CLI sempre gerou).
  result = "[VISAO] " & pedido & "\n" & """

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. <requisito mais importante>
2. <segundo requisito>
3. <desempenho / robustez>
4. <tamanho / ergonomia>

RESTRICOES (P0 - contratos inegociaveis)
- <o que nunca pode quebrar; sem excecao nao tratada, sem dependencia externa>
- <formato exato da entrega; nao alterar codigo fora do escopo>

ALVO (P1 - maquina e metricas numericas)
- Ambiente/maquina-alvo: <SO, hardware/runtime>
- Orcamento: media <= X ms | P99 <= Y ms | max <= Z ms | memoria <= M | tamanho <= S

ESCOPO / CENA
- <itens concretos, observaveis e testaveis do produto>

INTERFACES / CONTROLES
- <entradas, comandos, endpoints, teclas ou argumentos e seus efeitos>

VERIFICACAO
- Caixa-preta: <testes automatizados que exercitam cada entrada e conferem saida/efeito, com codigo de saida esperado>
- Critico cego: subagente/revisor NOVO a cada rodada vendo SO evidencias e referencias.
- Desempenho: medicao informando media, P99, maximo e tamanho final.

PRONTO QUANDO
- Todas as verificacoes passarem, 0 defeitos graves e nada acima de menor.
- Limite maximo de rodadas: <N> (se atingir o limite, parar e avisar que nao esta pronta).

ENTREGAS
- <artefatos finais, tamanho e relatorio com media, P99, maximo, custo, tempo, rodadas, limites conhecidos e o que foi descartado>

AMBIENTE
- <ferramentas locais disponiveis>; guardar scripts, logs e pacotes em trabalho/.

FIXO x VARIAVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura, prioridades, metodo de verificacao cega e criterio de parada.
- Variavel: objeto/produto, referencias, maquina-alvo e metas numericas.
"""

proc templateLeve(pedido: string): string =
  ## Molde curto p/ pedido simples e reversivel: so as 5 partes
  ## que decidem (visao, alvo com numero, verificacao, pronto,
  ## corte), sem linha em branco entre elas (ciclo 56 rodada 2:
  ## a saida total do leve, com consulta/dicas/aviso/resumo/fato,
  ## cabe no teto de 20 linhas). O marcador RIGOR na 1a linha
  ## diz ao check p/ avaliar por estas secoes, sem punir a
  ## ausencia das do molde completo (avaliar_prompt.nim); sem
  ## marcador, vale o padrao inteiro.
  result = "RIGOR: leve\n[VISAO] " & pedido & "\n" & """ALVO (P1 - com numero)
- <metrica com numero e unidade ou comparador; adjetivo nao vale como meta>
VERIFICACAO
- Caixa-preta: <comando ou teste que prova o ALVO, com codigo de saida esperado>
PRONTO QUANDO
- A verificacao passar, com 0 defeitos graves e nada acima de menor; se falhar, reportar nao-pronto em vez de repetir sem mudar nada.
CORTE / NAO-OBJETIVOS
- <o que fica fora deste pedido, em 1 linha>
"""

proc templateAutonomo(pedido: string): string =
  ## Molde completo + ORCAMENTO: trabalho autonomo (sem quem
  ## supervisione no meio) declara teto de rodadas (padrao 3),
  ## teto de custo/tempo, regra de parada, prioridade em
  ## conflito e corte antes de comecar -- senao "autonomo" vira
  ## gastar ate acabar a cota. Marcador na 1a linha: o check
  ## cobra o ORCAMENTO completo de quem se declara autonomo.
  let orcamento = """

ORCAMENTO (rigor autonomo - teto e parada)
- Teto de rodadas: 3 rodadas de correcao/critico (padrao; ajuste o numero antes de comecar, nao durante).
- Teto de custo/tempo: <custo maximo e tempo maximo, com numero e unidade>
- Regra de parada: parar ao atingir qualquer teto ou apos 2 rodadas seguidas sem melhorar o pior item; ao parar sem cumprir PRONTO QUANDO, reportar nao-pronto com o pior item e o que falta, sem gastar outra rodada.
- Prioridade em conflito: vale a ordem de PRIORIDADES; no empate, vence a opcao de menor custo e menor risco, e o corte abaixo nao volta sem decisao de quem pediu.
- Corte / nao-objetivos: <o que fica fora mesmo se sobrar orcamento, em itens concretos>
"""
  result = "RIGOR: autonomo\n\n" & templatePadrao(pedido).replace(
    "\nFIXO x VARIAVEL", orcamento & "\nFIXO x VARIAVEL")

proc templateRefinado*(pedido: string, rigor = "padrao"): string =
  ## Molde do pedido curto no rigor pedido. `padrao` (o default)
  ## e o molde de sempre, byte a byte, sem marcador; leve e
  ## autonomo levam o marcador RIGOR na 1a linha p/ o check.
  case validarRigor(rigor)
  of "leve": templateLeve(pedido)
  of "autonomo": templateAutonomo(pedido)
  else: templatePadrao(pedido)

proc dicasTermosVagos*(pedido: string): seq[DicaMetrica] =
  ## Uma dica de metrica por termo vago do pedido (lista unica do
  ## avaliador). Sugestao, nao requisito.
  for t in evaluateText(pedido).termosVagos:
    result.add((termo: t, sugestao: sugestaoMetrica(t)))

proc formatarDicas*(dicas: seq[DicaMetrica], leve = false): string =
  ## Secao de dicas separada do molde, formato da CLI. Vazia sem
  ## termo vago. No leve, todas as dicas numa linha so (sem
  ## cabecalho repetido nem branco), p/ a saida total caber em
  ## 20 linhas mesmo com varios termos vagos (ciclo 56 r2).
  if dicas.len == 0: return ""
  if leve:
    var partes: seq[string] = @[]
    for (termo, sugestao) in dicas:
      partes.add("'" & termo & "' -> " & sugestao)
    return "# Dicas: termos vagos (troque por metrica no ALVO): " &
      partes.join("; ") & "\n"
  result = "\n# Dicas: termos vagos detectados no pedido\n"
  result.add("# Troque cada termo por uma metrica no ALVO (P1):\n")
  for (termo, sugestao) in dicas:
    result.add("# - '" & termo & "' -> " & sugestao & "\n")

proc consultaDoPedidoCurto*(pedido: string): string =
  ## Assunto pesquisavel do pedido curto: sem verbo nem adjetivo
  ## vago ("faca um Uno 94 rapido" pesquisa "Uno 94"; "rapido"
  ## vira dica de metrica, nao busca).
  result = consultaDoPedido(pedido)
  if result.len == 0: result = limparConsulta(pedido)

proc buscarFontesAssunto*(consulta: string, profundo: bool,
                          mercado, maximo: string, usarCache: bool,
                          timeoutSeg: float):
    tuple[fontes: seq[Fonte], aviso: string] =
  ## Fontes relevantes do assunto (limpeza + cobertura) p/
  ## melhorar/check/refine. Sem fonte ou sem rede: aviso claro e
  ## lista vazia -- quem chama mantem molde/nota/exit normais.
  ## Timeout fora de 1..120 e --max invalido: ValueError, erro
  ## claro de quem chama, mesmo sem assunto (igual --nivel/
  ## --timeout-pesquisa na CLI). Cache TTL 6h e teto total de
  ## espera sao os de obterFontes (pesquisa.nim).
  if timeoutSeg < 1.0 or timeoutSeg > MaxTimeoutPesquisaSegundos.float:
    raise newException(ValueError,
      "--timeout-pesquisa deve ficar entre 1 e " &
      $MaxTimeoutPesquisaSegundos & " segundos (padrao " &
      $TetoPesquisaSegundos & ")")
  var maximoN: int
  try:
    maximoN = parseInt(maximo)
  except ValueError:
    raise newException(ValueError,
      "--max deve ser um inteiro >= 1; recebido: '" & maximo & "'")
  if maximoN < 1:
    # --max 0/-3 antes gastava rede e voltava "nenhuma fonte".
    raise newException(ValueError,
      "--max deve ser um inteiro >= 1; recebido: " & $maximoN)
  if not temAssuntoConsulta(consulta):
    return (@[], "Aviso: consulta de pesquisa sem assunto (vazia " &
      "ou so stopwords): '" & consulta.strip() &
      "'; seguindo sem fontes (use --pesquisa \"<assunto>\")")
  try:
    result.fontes = filtrarFontesCobertura(
      obterFontes(consulta, maximoN, mercado, profundo,
                  usarCache = usarCache, timeoutSeg = timeoutSeg),
      consulta)
  except ValueError:
    raise
  except CatchableError as e:
    return (@[], "Aviso: pesquisa nao respondeu (" & e.msg &
      "); seguindo sem fontes")
  if result.fontes.len == 0:
    # Uso real ciclo 31: "bolo cenoura" na rapida nao acha fonte,
    # mas a profunda traz a Wikipedia pt -- o aviso tem que apontar
    # o nivel que resolve, nao so o mercado.
    result.aviso = "Aviso: nenhuma fonte do assunto para: " & consulta &
      (if profundo: " (tente --pesquisa \"<consulta>\" ou --mercado pt-BR)"
       else: " (tente --nivel profunda, que le Wikipedia/Wikidata, " &
             "ou --mercado pt-BR)")

proc melhorarPedido*(pedido: string, profundo = false,
                     mercado = "en-US", maximo = "5",
                     usarCache = true,
                     timeoutSeg = TetoPesquisaSegundos.float,
                     pesquisar = true,
                     rigor = "padrao"): ResultadoMelhorar =
  ## Um passo so p/ pedido curto: molde + pesquisa do assunto
  ## (fatos citados no ESCOPO como referencia) + dicas de metrica
  ## dos termos vagos + nota do molde e o que falta preencher.
  ## `pesquisar=false` (parametro de teste da web) entrega o molde
  ## sem tocar cache nem rede, com aviso. Pedido vazio ou fora de
  ## UTF-8: ValueError.
  if pedido.strip().len == 0 or validateUtf8(pedido) != -1:
    raise newException(ValueError, "Informe um pedido curto em UTF-8.")
  # Rigor invalido e erro antes de qualquer rede (igual --nivel).
  result.rigor = validarRigor(rigor)
  result.pedido = pedido
  result.consulta = consultaDoPedidoCurto(pedido)
  if pesquisar:
    (result.fontes, result.aviso) = buscarFontesAssunto(
      result.consulta, profundo, mercado, maximo, usarCache,
      timeoutSeg)
  else:
    result.aviso = "Aviso: pesquisa desligada neste pedido; " &
      "molde gerado sem referencias"
  result.molde = templateRefinado(pedido, result.rigor)
  if result.rigor == "leve" and result.fontes.len > 0:
    # Leve curto de verdade (ciclo 54): no maximo 1 fonte/1 fato
    # citado curto, sem ESCOPO novo nem lista de referencias --
    # a lista completa tambem sai do resultado/JSON do leve.
    result.fontes = escolherFonteLeve(result.fontes, result.consulta)
    if result.fontes.len == 0 and result.aviso.len == 0:
      result.aviso = "Aviso: nenhuma fonte do assunto para: " &
        result.consulta & "; molde leve gerado sem fato citado"
  if result.fontes.len > 0:
    result.molde = comFontesReferencia(result.molde, result.consulta,
                                       result.fontes,
                                       leve = result.rigor == "leve")
  result.dicas = dicasTermosVagos(pedido)
  result.avaliacao = evaluateText(result.molde)

proc melhorarJson*(r: ResultadoMelhorar): JsonNode =
  ## JSON da web (e de quem quiser o melhorar estruturado): molde,
  ## fato citado dentro dele, fontes, dicas, nota com a conta,
  ## placeholders e secoes sem conteudo. `depois` e o report do
  ## avaliador, mesmo formato do /refinar.
  var dicas = newJArray()
  for (termo, sugestao) in r.dicas:
    dicas.add(%*{"termo": termo, "metrica_sugerida": sugestao})
  result = %*{
    "pedido": r.pedido,
    "rigor": r.rigor,
    "consulta_pesquisa": r.consulta,
    "molde": r.molde,
    "fontes": fontesJson(r.consulta, r.fontes)["fontes"],
    "dicas": dicas,
    "nota": r.avaliacao.nota,
    "resumo_nota": resumoNota(r.avaliacao),
    "placeholders_nao_preenchidos":
      r.avaliacao.placeholdersNaoPreenchidos,
    "placeholders_lista": r.avaliacao.placeholdersLista,
    "secoes_sem_conteudo": r.avaliacao.secoesSemConteudo,
    "secoes_com_placeholder": r.avaliacao.secoesComPlaceholder,
    "depois": report(r.avaliacao)}
  if r.aviso.len > 0:
    result["aviso_pesquisa"] = %r.aviso

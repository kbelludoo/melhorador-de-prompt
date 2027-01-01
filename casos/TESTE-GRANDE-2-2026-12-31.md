# Teste grande 2 — 32 assuntos novos (ciclo 149)

Metodo: `melhorar "<assunto>" --nivel profunda`, 32 assuntos
diferentes da regua 1, CLI do ciclo 148. Placar inicial:
23 com fato / 9 sem. Sentidos errados no ESCOPO:
Horta (pagina de desambiguacao en) p/ horta em apartamento;
Jogo eletronico p/ jogo de plataforma em nim; Viagem do
Japao (rota historica 1550-1639) p/ roteiro de viagem;
Literatura infantil p/ bolo de aniversario infantil; Lista
de generos cinematograficos p/ lista de filmes de terror;
Operacao Castelo de Areia (Policia Federal) p/ castelo de
areia; Curriculo (educacao) p/ curriculo de programador;
Food truck definicao p/ food truck de hamburguer.

Ciclo 149 (desambiguacao nao prova, sem lista nova): pagina
de desambiguacao (marcador do tipo da pagina) fora; Horta
trocou p/ receita grega "Horta" (sentido errado novo, proximo
ciclo: contexto ausente). Regua 2: 25 com fato (planilha
orcamento e corrida noturna voltaram com cache novo).
Regua 1 sem diff. Suites 7/7 exit 0, pesquisa 129 OK.

Ciclo 150 (contexto ausente, sem lista nova): fonte que casa
1 termo de assunto e nenhum outro termo longo da consulta,
com assunto unico ou principal ausente, e sentido solto --
saíram Literatura infantil, Curriculo-educacao, receita
grega Horta (regua 2: 22 com fato) e Google Planilhas,
Temporizador-cozinha (regua 1: 17 com fato). Excecoes:
nome proprio (Iracema, Salvador), unidade apos numero
(marmita calorias), termo curto (xadrez nim), obrigatorio
(betta), assunto composto com principal no titulo (Tecnica
pomodoro). Jogo eletronico ficou na regua real: o trecho
inteiro cita "plataforma" depois. Restam na regua 2:
Viagem do Japao, Operacao Castelo de Areia, Lista de
generos, Food truck definicao, Jogo eletronico.
Suites 7/7 exit 0, pesquisa 130 OK.

Ciclo 151 (principal ausente + entidade nomeada, sem lista
nova): casando <=1 assunto sem o principal na fonte, fora
(fixture Lista de generos sem terror); titulo Wikipedia
com 3+ capitalizadas, uma fora e outra dentro da consulta,
e entidade nao pedida -- Operacao Castelo de Areia saiu,
trocou p/ Castelo generico. Na regua real a Lista de
generos ficou: o trecho inteiro cita terror depois.
Regua 1 sem diff (17), regua 2: 22 com fato.
Suites 7/7 exit 0, pesquisa 131 OK.

Ciclo 152 (frase do assunto no fato, estrutural): fato do
ESCOPO da Wikipedia escolhe a frase com mais termos longos
da consulta (empate: a com o principal), nao o comeco
generico -- Lista de generos agora cita "Comedia de
terror", Servidor (es) cita a frase do HTTP. So Wikipedia:
snippet de busca trazia navegacao/cabecalho. Regua 1: 17,
regua 2: 22 com fato, so o fato mudou. Suites 7/7 exit 0,
pesquisa 132 OK.

Ciclo 153 (rota nomeada, sem lista nova): titulo Wikipedia
"<generico da consulta> de/do <Nome Proprio>" com assunto
unico e entidade/rota -- Viagem do Japao (1550-1639) saiu;
Bolo de cenoura (minuscula) e Turismo no Japao (generico
fora da consulta) ficam. Regua 1 sem diff (17), regua 2:
21 com fato. Restam sentidos genericos de sentido certo
(Food truck, Jogo eletronico, Lista de generos, Castelo,
Servidor es na regua 1) e vazios sem fonte boa no cache
(aquario agua salgada, servidor minecraft, podcast
tecnologia, conversor temperatura, marmita vegana).
Suites 7/7 exit 0, pesquisa 133 OK.

Ciclo 154 (principal no titulo, estrutural): cobertura do
ESCOPO valoriza o termo principal no titulo da fonte --
"lista filmes terror" empatava a Wikipedia "Lista de
generos" (terror so citado depois no trecho longo) com a
lista de filmes de terror (terror no titulo) e a
exclusividade da Wikipedia escondia a fonte certa; agora a
lista certa abre o ESCOPO e a Wikipedia entra depois.
Wikipedia com o principal no titulo continua exclusiva
(Castelo). Sem termo novo na lista de genericos.

Ciclo 155 (cache sem cobertura, estrutural): cache velho com
fontes que nao cobrem mais o assunto (regra apertou depois
de gravar) bloqueava a rede pelo TTL e o pedido saia vazio
mesmo havendo fonte boa no outro mercado (aquario agua
salgada e marmita vegana acham fonte certa em pt-BR sem
cache). Agora cache sem cobertura e sem marcador e miss:
refaz 1x (outro mercado/DDG/Wikipedia) e regrava com
marcador cobertura_vazia se continuar vazio, sem repetir a
rede a cada execucao na janela.

Ciclo 156 (agente-verbo, morfologia estrutural): termo
-dor/-sor casa o verbo da mesma raiz no acerto de cobertura
-- "conversor temperatura" perdia "Converter Temperatura /
converta entre unidades" (so temperatura casava) e
calculadora perdia calcular. Conversa nao casa conversor
(raiz -sor exige o t do verbo). Token normalizado nao muda,
generico computador/editor continua como esta.

Ciclo 157 (marcador curto): marcador cobertura_vazia vale
1h, nao o TTL de 6h -- busca vazia tambem e variancia do
buscador (aquario agua salgada achou fonte certa numa hora
e nao na outra) e regra nova pode cobrir o que nao cobria.
1h evita repetir rede a cada execucao sem travar 6h.

Ciclo 158 (trecho focado, estrutural): cobertura do ESCOPO
ganha foco quando a fonte cobre 2+ termos do assunto num
trecho curto -- "jogo plataforma nim" empatava Jogo
eletronico (plataformas citadas depois no trecho longo) com
a plataforma de jogos (jogo+plataforma na frase curta) e a
exclusividade escondia a focada; agora ela abre o ESCOPO.
Trecho longo nao perde ponto, so nao ganha o foco.

Ciclo 159 (descoberta, estrutural): cobertura ainda vazia
apos Bing nos dois mercados e DDG tenta "melhores
<consulta>" em pt-BR dentro do mesmo prazo, filtrando pela
consulta original -- "podcast tecnologia" so trazia
plataforma generica e definicao de Tecnologia; a descoberta
acha lista de podcasts de tecnologia. Assunto de 1 termo ou
ja com "melhores" nao descobre.

Ciclo 160 (ordem da descoberta): descoberta "melhores"
antes do DDG -- o DDG lite lento comia o prazo inteiro
(podcast tecnologia: 44s sem fonte) e a descoberta nem
rodava. Bing responde rapido; DDG segue ultimo recurso,
mesmo prazo total.

Ciclo 161 (fatia de prazo, estrutural): cada tentativa de
busca (mercado, outro mercado, descoberta, DDG, aprofundar)
recebe metade do prazo que sobra -- tentativa lenta nao
come o teto inteiro e mata as seguintes nem a Wikipedia.
Timeout da 1a tentativa vira lista vazia e segue p/ retry,
em vez de derrubar a pesquisa toda.

Regua 1 rerodada apos ciclo161 (cache + rede): 24/32 com
fato no ESCOPO (era 17 no ciclo 153). Sem fato: lista de
compras, podcast historia, conversor moedas, castelo
rei/rainha, curriculo entregador, site barbearia,
alongamento 10 min, mudanca apartamento. Lista de compras
e podcast historia voltam sem cache/com teto maior:
variancia e prazo, nao regra.

Ciclo 162 (fatia minima): fatia de prazo com minimo de 10s
por tentativa -- fatia de 5s morria no Bing lento e a
descoberta nao voltava no teto padrao.

Ciclo 163 (descoberta com de, estrutural): segunda
descoberta na forma natural com "de" e singular, so com
cobertura vazia -- Bing nao acha "conversor moedas" nem
"curriculo entregador", acha "conversor de moeda" e
"curriculo de entregador". Fonte filtrada pela consulta
original, mesmo prazo.

Ciclo 164 (ordem das descobertas): forma natural com "de"
antes de "melhores" -- ela era a 4a tentativa e morria no
prazo (conversor moedas e curriculo entregador seguiam
vazios mesmo com a descoberta certa existindo).

Ciclo 165 (orcamento justo entre tentativas, estrutural):
sabendo quantas tentativas de busca ainda podem rodar
(Bing, outro mercado, 2 descobertas, DDG), cada uma recebe
a parte igual do que sobra -- metade/minimo-10 deixava a
2a descoberta com ~1s no teto de 45 (22,5/11,25/10/1,25).
Ultima tentativa (DDG, so sem cobertura) usa tudo. Sonda
sem cache antes: podcast tecnologia com fato (27,7s),
alongamento voltou; lista compras, podcast historia,
castelo rei/rainha, site barbearia e mudanca apartamento
vazios. Depois, sem cache: podcast tecnologia 22s,
podcast historia 43s e site barbearia 19s com fato.
Suites 7/7 exit 0, pesquisa 142 OK.

Ciclo 166 (generico parcial nao bloqueia, estrutural):
descoberta tambem com cobertura incompleta (nenhuma fonte
cobre todos os termos de assunto) e Wikipedia de titulo
de 1 palavra sem bonus de principal/foco na cobertura do
ESCOPO -- fonte focada abre, generica entra depois.
Sonda sem cache: lista de compras voltou com fato;
mudanca apartamento trouxe sentido errado (plano de
saude, acomodacao enfermaria->apartamento); castelo
rei/rainha vazio; food truck tacos focado numa sonda e
generico noutra; servidor http nim generico es persiste
(descoberta nao achou focada); castelo areia vazio (so
Operacao Castelo de Areia, entidade rejeitada).
Suites 7/7 exit 0, pesquisa 143 OK.

Ciclo 167 (frase da consulta, estrutural): par consecutivo
da consulta presente como frase (preposicao opcional) e o
sentido composto -- cobertura completa sem frase descobre,
e a fonte com a frase ganha bonus na cobertura do ESCOPO.
"Plano mudanca apartamento" sem cache: fonte focada
"Mudanca de Apartamento Sem Estresse" abre o ESCOPO e o
plano de saude entra depois (antes abria sozinho).
Castelo rei/rainha/principe segue vazio sem cache.
Suites 7/7 exit 0, pesquisa 144 OK.

Ciclo 168 (subconsulta longa, estrutural): terceira
descoberta com os 3 primeiros termos em consulta de 4+
(obrigatorio fora cancela) e termo curto no titulo so
rouba sentido sem termo longo do assunto no titulo
("Castelo do Rei" nao e "Jogo nim"). Castelo rei/rainha/
principe sem cache voltou com fato focado (Castelo do
Rei, 27s). Suites 7/7 exit 0, pesquisa 145 OK.

Regua 1 rerodada apos ciclo168 (cache + rede, profunda):
32/32 com fato no ESCOPO (era 24/32 apos ciclo161).
Genericos/sentido fraco restantes: Servidor es, Food
truck definicao (cache), editor de texto definicao,
corrida dicionario (tourada), marmita Instagram, castelo
Libras/YouTube.

Ciclo 169 (quantidade sem mencao, estrutural): assunto
unico e nenhuma fonte menciona numero+unidade ("5 km",
"1800 calorias") ou termo especifico -- descoberta acha
a focada. Corrida 5 km sem cache: fato virou Corrida
Wikipedia pt (a pe), nao mais dicionario/tourada.
Suites 7/7 exit 0, pesquisa 146 OK.

Ciclo 170 (boilerplate social, estrutural): trecho de
navegacao social (followers/following/subscribers) perde
cobertura no ESCOPO, marcador pedido na consulta nao
penaliza. Marmita fitness barata sem cache: receita
focada abre, Instagram entra terceiro.
Suites 7/7 exit 0, pesquisa 147 OK.

Ciclo 171 (cache parcial e miss, estrutural): cache velho
com cobertura parcial/sem frase/quantidade nao bloqueia
a descoberta nova pelo TTL; busca completa que continua
parcial regrava com marcador (1h). Rede que volta sem
cobertura nao apaga o fato fraco do cache (fallback).
Titulo com 2+ termos de assunto declara o sentido e o
cache focado serve (aquario betta). Servidor http nim
segue generico es na sonda sem cache (21s), sem focada
no buscador. Suites 7/7 exit 0, pesquisa 148 OK.

Ciclo 172 (frase composta vence homonimo, estrutural):
"editor texto nim" tem assunto so "nim" (editor/texto
genericos) e a Wikipedia devolvia "Nim (jogo)", encerrando
a busca; ESCOPO vazio. Frase composta de 2+ termos prova
titulo, principal ausente e ESCOPO; candidato Wikipedia
com cobertura incompleta nao encerra -- guarda e segue
subconsultas/linguas, ficando com o melhor (cobertura
total, frase, assunto, titulo); completo retorna na hora.
Sonda sem cache: editor de texto em nim abre o ESCOPO com
"Editor de texto" (Wikipedia pt); servidor http nim focado
(asynchttpserver/httpbeast, nao mais Servidor es); castelo
de areia na praia focado (Escultura na areia); food truck
segue definicao (frase do hamburguer existe no trecho,
proximo ciclo). Assuntos novos: aquario plantado co2,
calistenia, bolo cenoura e violao fingerstyle com fato
focado (violao variou vazio sob load, voltou focado).
Suites 7/7 exit 0, pesquisa 149 OK.

Ciclo 173 (principal pesa no fato, estrutural): fato do
ESCOPO da Wikipedia pontua a frase do termo principal com
peso 2 -- a definicao "food truck e um veiculo..." (2
termos do titulo) empatava/vencia a frase do contexto
"servem refeicoes especificas, como hamburguer" (1 termo);
agora o fato cita o hamburguer do pedido. Amostra da
regua 1 sem cache (8 pedidos, profunda): 7/8 com fato
focado (food truck tacos/hamburguer, Uno 94, aquario
betta, xadrez nim, mudanca apartamento, podcast historia);
castelo rei/rainha/principe vazio nesta sonda (variancia/
prazo; focado em sondas anteriores). Suites 7/7 exit 0,
pesquisa 150 OK.

Ciclo 174 (entidade de 2 capitalizadas, estrutural):
"horta apartamento pequeno" abria o ESCOPO com "Jornal
Pequeno" (Wikipedia pt) -- entidade nomeada de 2 palavras
capitalizadas casando so o principal, sem outro termo
longo, em consulta de 3+ termos longos. "Tecnica
Pomodoro" e "Turismo no Japao" (2 termos longos) ficam.
Candidato Wikipedia reprovado no ESCOPO nao encerra a
busca (Operacao Castelo de Areia). Sonda sem cache: horta
focada (6 passos, cultivo vertical); castelo de areia
segue vazio -- sentido dominante no buscador e o filme
2017/operacao policial, focada de praia so com contexto
("na praia" focou no ciclo 172); vazio honesto, nao fato
errado. Assuntos novos focados: pao caseiro, ingles p/
viagem, meia-maratona. Suites 7/7 exit 0, pesquisa 151 OK
(1a rodada reprovou Pomodoro/Turismo, regra ajustada p/
3+ termos longos e rerodada verde).

Ciclo 175 (espanhol nao abre ESCOPO, estrutural): fonte
em espanhol declarada na URL (es., /es/, Wikipedia es) ou
pelo texto (stopwords exclusivas es contra pt) perde
cobertura no ESCOPO/leve e cobertura so em espanhol
dispara retentativa de mercado e descoberta pt-BR --
"lista de compras" so trazia pagina es de sentido certo
e bloqueava o mercado pt. Ingles nao penaliza (tecnico
focado). Sonda sem cache: servidor http nim focado em
ingles (asynchttpserver/httpbeast); lista de compras
segue es nas sondas (buscador nao devolveu pt focada no
prazo; penalidade/descoberta ativas, fato es e fallback
de sentido certo). Amostra regua 1 sem cache: conversor
moedas e marmita focados, corrida 5 km definicao.
Suites 7/7 exit 0, pesquisa 152 OK.

Ciclo 176 (pagina de ideias nao abre ESCOPO, estrutural):
"site barbearia" abria com "Encontre e salve ideias...
no Pinterest" (colecao de imagens); marcador da
plataforma no titulo/trecho perde cobertura, igual
boilerplate social, e a fonte focada (servicos/precos/
agendamento) abre o ESCOPO. Sonda sem cache confirma a
ordem. Curriculo entregador focado; lasanha de frango
definicao sem frango no fato; alongamento 10 minutos
vazio no teto padrao sob load, focado com teto 90s
(variancia/prazo, fontes focadas existem). Suites 7/7
exit 0, pesquisa 153 OK.

Ciclo 177 (termo do meio ausente do inicio, estrutural):
"treino natacao iniciantes" abria com video de treino em
casa p/ iniciantes -- natacao so aparecia depois no
texto aprofundado da pagina (recomendacoes). Consulta de
3 termos com o termo longo do meio ausente do
titulo/inicio (240 chars) e vizinhos presentes reprova;
ausente no comeco/fim nao (entregadora, hamburguer,
nim). Sonda sem cache: natacao vazio honesto em vez de
sentido errado (focada existe na pesquisa direta,
variancia/prazo no melhorar). Assuntos novos focados:
concurso publico, brigadeiro gourmet, nordeste, lasanha
frango. Suites 7/7 exit 0, pesquisa 154 OK (rodadas
intermediarias reprovaram entregadora e fixtures de 4
termos; regra restringida e rerodada verde).

Ciclo 178 (titulo wiki sem assunto nao prova, estrutural):
"resumo livro dom casmurro" abria com "Capitu (filme)" --
artigo de obra derivada que so menciona o assunto no
trecho, titulo sem nenhum termo do assunto. Frase
composta no titulo continua provando (Editor de texto).
Sonda sem cache: Dom Casmurro focado (Brasil Escola,
resumo/analise); cobrinha nim, musculacao em casa e
piano iniciantes focados. Suites 7/7 exit 0, pesquisa
155 OK.

Ciclos 179-185 (espanhol/marketplace, estrutural): espanhol
fora da cobertura/ESCOPO havendo pt, hospedagem homonima,
dicionario, fato sindicado e listagem marketplace fora.
Suites 7/7, pesquisa 162 OK.

Ciclo 186 (descoberta guia, estrutural): quarta descoberta
"como fazer <consulta>" e janela alargada (3x, piso 15,
teto 30) na descoberta/DDG filtrando pela consulta
original. Corrida 5km focada sem cache. Pesquisa 163 OK.

Ciclo 187 (espanhol e/o, marketplace host): "e"/"o" nao
contam portugues (tambem sao espanhol) e plataforma de
marketplace pelo host nao e fato sem pedir compra.
Pesquisa 164 OK.

Ciclo 188 (DDG guia + Wikipedia ultimo recurso): DDG na
forma guia e Wikipedia tambem no nivel rapido quando a
cobertura segue vazia, orcamento reservado. Sonda sem
cache: vela/castelo/corrida 3/3 focados, vela pt passo a
passo sem espanhol/Etsy. Pesquisa 165 OK.

Regua 3 (16 assuntos novos, sem cache, nivel rapido):
8/16 com fato no ESCOPO (impressao 3d, teclado, ceramica,
sabonete, kombucha, fotografia, backup, pintura), 8
vazios (terrario, origami, ukulele, compostagem, marmita
vegana, costura, aquaponia, drone), tempos 8-42s. Bing
degradado na janela (lixo es/en, DDG timeout); teto 90s
nao resolveu terrario. Quebras: categoria de varejo
(teclado) e backup empresarial parcial.

Ciclo 189 (varejo nao e fato): marcador preco na vitrine
e varejo pelo host (kabum/pichau) fora sem pedir preco.
Regra de principal ausente parcial foi testada e
revertida (quebrava entregadora, nao pegava backup).
Pesquisa 166 OK.

Ciclo 190 (wiki primeiro termo): artigo Wikipedia com o
primeiro termo do assunto no titulo nao e descartado
pelo principal ausente (Terrario sem suculenta).

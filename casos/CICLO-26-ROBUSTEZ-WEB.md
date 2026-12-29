# Ciclo 26 — Robustez da web local com entradas hostis (evidência caixa-preta)

Bateria hostil rodada contra a web local compilada (`bin/web`,
Nim 2.4.4, `--mm:orc -d:release`, só localhost, `pesquisa=0` ou
cache — nenhuma rede externa): POST gigante (65.537 B, 200 KB,
1 MB, 5 MB), corpo vazio/só espaços, UTF-8 inválido, NUL e
caracteres de controle, só emoji, método errado (PUT/DELETE/HEAD/
OPTIONS/método lixo), rota inexistente, barra a mais, maiúsculas,
`max`/`timeout`/`nivel`/`mercado`/`pesquisa` fora da faixa, vazios,
duplicados, desconhecidos e sem `=`, query com `%zz`/`%ff`/`&&&`,
sem Host, Host com porta errada, Origin de fora/`null`, `X-Prompt`
errado, Content-Length negativo/não numérico/maior que o corpo,
chunked e lixo não-HTTP. O servidor não morreu em nenhum caso e
respondeu `GET /` 200 no fim da bateria. Cinco defeitos reais
achados e corrigidos:

## Defeito 1 — `/otimizar` vazio/UTF-8 inválido virava 500 genérico

Antes: `POST /otimizar` com corpo vazio, só espaços ou `\xff\xfe`
respondia `500 {"erro":"Falha no processamento local."}` quando o
`avaliar_prompt` não estava ao lado do executável da web — a
validação do pedido só acontecia depois de chamar o subprocesso
(`/refinar` e `/melhorar` já davam 400 claro). Depois: a validação
vem primeiro e os três casos respondem
`400 {"erro":"Informe um pedido em UTF-8."}` com ou sem o binário
irmão; pedido válido sem o irmão segue 500, mas dizendo a causa:
`Falha no processamento local: avaliar_prompt nao encontrado ao
lado do executavel (...)`.

## Defeito 2 — corpo acima de 64 KB cortava a conexão sem resposta

Antes: `POST /refinar` com 65.537 B ou 200 KB enviados inteiros
(como o navegador faz) fechava a conexão sem nenhuma resposta
(reproduzido 3/3 em cada tamanho) — o cliente via só "falha de
rede", sem mensagem; o 413 do servidor só aparecia quando o corpo
ainda não tinha sido enviado. A página também travava os botões
acima de 65.536 bytes, sem alternativa na web. Depois: o limite útil do
corpo subiu para 1.000.000 de bytes (página avisa no mesmo limite
e sugere a CLI com arquivo para texto maior; 200 KB refina em
~122 ms, 1 MB responde 200), o servidor lê até 512 MB para o
handler responder `413 {"erro":"Pedido grande demais..."}` a
corpo entre 1 MB e 512 MB enviado inteiro (2 MB, 5 MB, 17 MB no teste e 70 MB na bateria
conferidos,
sem corte), e a página lê a resposta como texto antes de tentar
JSON, então um erro não-JSON vira mensagem `HTTP <status>: ...`
em vez de erro de parse. Limite que resta, declarado: acima do
teto de leitura de 512 MB o `asynchttpserver` rejeita antes do
handler (413 só com cabeçalho; enviado inteiro de uma vez, a
conexão pode cortar) — pela página não acontece, ela barra em
1 MB antes de enviar, e 512 MB já é 512× o limite útil de uma
ferramenta local de um usuário só.

## Defeito 3 — `mercado` fora do formato era aceito em silêncio

Antes: `mercado=--`, `mercado=a-` e `mercado=abcdefghij`
respondiam 200 e iam para a pesquisa como mercado. Depois: o
formato é 2 letras com região/escrita opcional de 2 a 4 letras
(`pt`, `pt-BR`, `zh-Hans` passam); o resto é
`400 {"erro":"mercado invalido (ex.: en-US, pt-BR); recebido: '--'"}`.

## Defeito 4 — parâmetro desconhecido/duplicado/sem `=` ignorado

Antes: `?turbo=1` respondia 200 (quem chamou acha que ligou algo),
`?max` sem `=` usava o padrão calado e `?max=5&max=0` ignorava o
segundo. Depois, os três são 400 nomeando o problema:
`parametro desconhecido: 'turbo' (validos: nivel, mercado, max,
timeout, pesquisa)`, `parametro malformado (esperado nome=valor):
'max'`, `parametro duplicado: 'max'`. Parte vazia (`&&`, `&` no
fim) segue tolerada.

## Defeito 5 — método errado e rota inexistente: 404 vazio

Antes: `PUT /refinar`, `GET /melhorar` e `POST /nada` respondiam
o mesmo 404 de corpo vazio, sem dizer o que corrigir. Depois:
rota conhecida com método errado é
`405 {"erro":"Metodo nao permitido nesta rota; use POST."}` com
cabeçalho `Allow`; rota desconhecida é
`404 {"erro":"Rota nao encontrada: /nada"}`. O 403 de segurança
local (Host/Origin/`X-Prompt`) também ganhou JSON, genérico sem
revelar qual checagem falhou: `{"erro":"Acesso negado: a web
local so aceita a propria origem."}` (antes corpo vazio).

## Não era defeito (conferido na bateria)

Sem Host, Host errado, Origin de fora/`null` e `X-Prompt` errado:
403. Lixo não-HTTP, método lixo e Content-Length
negativo/não numérico: 400 do próprio servidor HTTP. NUL/controle
no corpo: 200 com JSON escapado válido. `max` gigante/negativo/
decimal/com espaço, `nivel` vazio, `pesquisa=true`: 400 claro já
antes. Content-Length maior que o corpo com a conexão aberta: o
servidor espera o resto do corpo (comportamento HTTP normal; é
ferramenta local de um usuário só, e as outras requisições não
travam — o servidor é assíncrono).

## Testes (sem rede externa, só localhost)

Teste novo `HTTP robustez: hostil vira erro claro, servidor segue
vivo` em `avaliador/testar_refino.nim` cobrindo os 5 defeitos —
inclusive a web copiada para pasta isolada sem o `avaliar_prompt`
ao lado (400 do pedido inválido, 500 com a causa no válido), corpo
de 200 KB com 200, 2 MB enviado inteiro com 413 JSON e 413 só
com cabeçalho acima do teto de leitura — e
asserts de `optimize` rejeitando vazio/espaços/UTF-8 inválido em
`avaliador/testar_otimizacao.nim`. Suítes completas como a CI
(compilar as 14 ferramentas e rodar as 7 suítes; o `nimble test`
em si não rodou aqui porque ele tenta baixar a lista de pacotes e
este ambiente está sem rede para isso — os comandos executados são
exatamente os da tarefa `test` do nimble): avaliador exit 0,
cache 9/9, CLI 25/25, refino 10/10 (9 + 1 novo), otimização
exit 0, A/B 5/5, pesquisa 29/29, mais `--version` e `resumir_ab`
da CI. Refino n=100: média 2,04 ms, P99 2,41 ms, máximo 2,61 ms;
binário da web 1.086.824 bytes. Crítico cego: rodada 1 achou 1
grave (corpo acima de 1 MB ainda cortava sem resposta — corrigido
com teto de leitura de 512 MB e 413 JSON do handler) e a rodada 2
achou 1 grave (403 de corpo vazio — virou `{erro}` genérico) e 1
médio (commit ainda não feito).

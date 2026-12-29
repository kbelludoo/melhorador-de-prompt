# Ciclo 28 — Cache do vocabulário BPE sob corrupção/concorrência + SIGPIPE (evidência caixa-preta)

Martelada sem rede externa (curl/wget falsos em PATH, cache
semeado, processos paralelos, `head -c` fechando o pipe; Linux
amd64, Nim 2.4.4, `--mm:orc -d:release`): vocabulário
`o200k_base.tiktoken` truncado a 45%/90%/menos 1 linha, vazio,
binário, linha inválida no fim, base64 ruim, rank texto/
negativo/duplicado/fora da faixa, token duplicado, linha com
1 ou 3 campos, sem newline final, diretório e inexistente via
`CORRETOR_CEGO_O200K` e via cache gerenciado, download lixo de
1,5 MB, duas instâncias baixando ao mesmo tempo (curl falso
dormindo 2 s) no cache vazio e no cache ruim, `tokens`/
`--otimizar` e web `POST /otimizar` com vocabulário ruim, e
pipe quebrado em prompt/check/refine/melhorar/pesquisa/tokens
(saída de até 401 KB para `head -c 80`, stderr no mesmo pipe).
O que já estava certo, provado e sem mexer: download concorrente
no POSIX não corrompe o cache (temporário único + rename
atômico; as duas instâncias exit 0, cache byte a byte igual ao
oficial, nenhum `.tmp` sobrando) e contagem com vocabulário
válido idêntica à anterior (9 → 6 tokens no pedido medido).
Cinco defeitos reais achados e corrigidos:

## Defeito 1 — vocabulário truncado a 90% contava errado em silêncio

A validação antiga era só "pelo menos 100 mil ranks": arquivo
com 180.000 dos 199.998 ranks (truncamento em fronteira de
linha, ex.: download cortado que o curl não viu, disco cheio
na cópia manual) era aceito e a contagem saía errada sem
aviso, para sempre. Rank negativo, rank duplicado sobrescrevendo
token existente (`IQ== 999999` mudava o rank do `!`), token
duplicado e linha com 1 ou 3 campos também passavam calados;
base64 inválido e rank texto vazavam erro cru em inglês do
stdlib (`Invalid base64 format character`, `invalid integer:
abc`) sem nomear arquivo nem linha, e tudo saía como erro de
argumento do `tokens` (usage + exit 2). Depois: parse estrito
em `bpe.nim` — exatamente 199.998 ranks contíguos 0..199.997,
uma linha `<base64> <rank>` por token, sem duplicado de rank
nem de token; qualquer desvio é erro exit 1 nomeando arquivo,
linha e motivo (`tem 180000 ranks e o o200k_base tem 199998
(arquivo truncado ou de outro encoding)`, `linha 199999 repete
o rank 5`). Linha em branco continua tolerada (não muda rank
nenhum) e o total exato pega o truncamento. Na web,
`/otimizar` com vocabulário explícito ruim responde 500 com a
mesma mensagem clara no JSON `{erro}`.

## Defeito 2 — cache corrompido nunca se curava; download lixo envenenava

Cache gerenciado inválido (vazio, binário, truncado) era erro
para sempre até apagar o arquivo à mão — a mensagem nem dizia
isso. E o download só exigia "mais de 1 MB": curl falso
entregando 1,5 MB de lixo gravava o lixo no cache e todas as
execuções seguintes falhavam no mesmo arquivo envenenado.
Depois: cache gerenciado ruim se cura sozinho — baixa de novo,
valida o temporário com o parse estrito **antes** de renomear
por cima (download truncado/lixo tenta o próximo programa e
não instala nada, sem `.tmp` órfão) e só então substitui; se o
download falhar, o erro traz os dois fatos (cache inválido +
download falhou) e o arquivo ruim fica intacto. Provado:
cache envenenado de 1,5 MB e cache truncado a 90% voltam a
contar certo na execução seguinte com curl falso bom, e a web
`/otimizar` com cache truncado responde 200 já com o cache
curado byte a byte. Quem termina o download depois aproveita
o cache válido que a outra instância instalou em vez de
renomear por cima (fecha a janela remover+renomear do Windows
para esse caso).

## Defeito 3 — diretório/inexistente via `CORRETOR_CEGO_O200K` baixava à toa

Variável apontando para diretório: o código tratava como
"arquivo ausente", baixava os 3,6 MB inteiros e só então
falhava no rename (`destino e um diretorio`); sem rede, o erro
era de download, escondendo a causa. Variável apontando para
caminho inexistente criava as pastas e baixava para lá em
silêncio — um typo de caminho virava download e escrita fora
do cache. Cache sendo diretório tinha o mesmo download à toa,
e pasta do cache sendo arquivo vazava `Failed to create` cru.
Depois: arquivo explícito nunca é baixado por cima, criado ou
substituído — diretório/inexistente/corrompido é erro claro
nomeando a variável e o caminho, sem tocar na rede nem no
disco; cache-diretório erra antes de baixar, dizendo como
destravar; pasta do cache impossível nomeia a pasta e a
variável. Arquivo explícito válido continua sendo o caminho
offline de sempre.

## Defeito 4 — pipe quebrado: exit 0 truncado ou stack trace perdido

`corretor-cego refine grande.md | head -c 80` (401 KB de
saída) saía **exit 0** com a saída truncada — o `echo` do Nim
engole o EPIPE, então `set -o pipefail` não detectava nada.
Com stderr no mesmo pipe (`2>&1 | head`), a pendência no
stderr levantava `Broken pipe`, o catch tentava escrever
`Erro: Broken pipe` no mesmo pipe quebrado e o processo
morria exit 1 com stack trace perdido no pipe. Idem em
prompt (101 KB), avaliar_prompt, tokens `--otimizar` e
melhorar com a pesquisa demorando (o pipe fecha durante a
espera). Depois: escrever no stderr nunca levanta
(`escreverErro` em `ambiente.nim`, usado pela CLI, tokens e
avaliar_prompt) e, no fim, se stdout ou stderr marcaram erro
de escrita (`ferror` do stdio, após `fflush`), o código final
é **141** (128+SIGPIPE, convenção Unix; o `quit` do Nim limita
a 127, então a saída vai pelo `exit` do C), sem ruído nenhum.
O trabalho já gravado não é desfeito: `prompt --out` com pipe
quebrado grava o arquivo e sai 141, dizendo "a saída não
chegou inteira", não "nada foi feito". Saída pequena que cabe
no buffer do pipe antes de o consumidor fechar continua exit
normal (o kernel aceitou os bytes; nem o SIGPIPE de verdade
dispararia) — provado em check --json (1,4 KB, exit do check
preservado), pesquisa e `--help`. O código 141 está
documentado no `--help`.

## Defeito 5 — `tokens` com arquivo inexistente vazava stack trace

`tokens nao-existe.txt alt.txt` (ou alternativa inexistente,
ou pedido sendo diretório) morria com `unhandled exception:
cannot open` e stack trace do stdlib. Depois: erro claro
nomeando o arquivo (`nao consegui ler '...': cannot open:
...`), usage + exit 2 como os outros erros de entrada; e
`avaliar_prompt` ausente ao lado do `tokens` no caminho sem
alternativa vira o mesmo erro claro que o `--otimizar` já
dava, em vez de exceção crua do `startProcess`.

Limites que restam, declarados: duas instâncias no mesmo miss
ainda duplicam o download de 3,6 MB (temporário único, rename
atômico, último válido vence/aproveita o do outro; travar
prenderia uma CLI na espera de um download lento, mesmo limite
do cache de fontes do ciclo 27); o 141 é detectado no fim do
comando, não no instante em que o pipe fecha — um
`melhorar`/`prompt --pesquisa` termina a pesquisa antes de
sair 141 (o `--out` gravado vale); erro de escrita que não é
pipe (ex.: `/dev/full`) também vira 141, que continua sendo
"a saída não chegou inteira"; a validação exige o total exato
de ranks do o200k_base oficial, então um vocabulário futuro de
outro encoding não entra por esse caminho (é outro encoding,
não uma versão nova deste). Testes novos: bloco de
corrupção/autocura/concorrência na suíte de otimização (curl/
wget falsos em PATH, nos dois sistemas) e pipe quebrado na
suíte da CLI (refine de 400 KB, consumidor fecha após 80
bytes, exit 141; leitura inteira exit 0).

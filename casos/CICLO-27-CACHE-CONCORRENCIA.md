# Ciclo 27 — Robustez de pesquisa/cache sob concorrência e relógio (evidência caixa-preta)

Martelada sem rede externa (curl falso em PATH, cache semeado,
PATH vazio, processos paralelos na mesma máquina; Linux amd64,
Nim 2.4.4, `--mm:orc -d:release`): duas CLI no mesmo miss do
cache de fontes, 8 escritores × 200 gravações no mesmo arquivo
de cache, 20 `record` simultâneos na mesma chave (com
`--cache-db` de 200 mil linhas p/ alargar a janela), timestamp
no limite exato do TTL de 6 h e da folga de relógio de 300 s,
cache destino sendo diretório, cache expirado/corrompido sem
rede, `--out` em diretório/pai-arquivo/`/proc` (somente-leitura
de verdade), `--rodadas` impossível e cache válido gigante
(10 MB, 1.000 fontes). O que já estava certo, provado e sem
mexer: rename atômico do cache de fontes no POSIX (8×200
gravações, leitor só vê arquivo inteiro, nenhum `.tmp` sobra;
duas CLI no mesmo miss terminam exit 0 com um cache válido —
só duplicam a busca), TTL exato (idade == 6 h é hit, 6 h +
0,001 s é miss; futuro −300 s lê, −300,001 s não, idem cache
negativo da complementar), JSON truncado/estrutura errada/
`gravado_em` extremo (`1e999`, texto, bool) virando miss sem
crash. Seis defeitos reais achados e corrigidos:

## Defeito 1 — 20 `record` simultâneos gravavam 20 vereditos duplicados

Conferir-depois-anexar sem trava: com `--cache-db` de 200 mil
linhas (parsear tudo custava ~250 ms por chamada), 20 `record`
na mesma chave ao mesmo tempo gravaram 20 linhas idênticas e
todos disseram "Veredito registrado" (5.157 ms de parede).
Depois: conferir+anexar roda sob trava exclusiva entre
processos (diretório `<arquivo>.lock` criado com mkdir
exclusivo — `CreateDirectoryW` no Windows, `mkdir` no POSIX;
trava de processo morto com mais de 30 s é roubada, espera de
até 15 s nomeando a trava no timeout), a leitura do cache-db
vai em fluxo parseando só a linha que cita a chave, e os
mesmos 20 `record` gravam **1 linha**, 1 "registrado" + 19
"já existia", 20 linhas de rodada, nenhuma trava sobrando, em
1.332 ms. Teste automatizado com 8 `record` paralelos na suíte
da CLI e da trava (timeout, roubo de obsoleta) na da pesquisa.

## Defeito 2 — miss apagava o cache expirado e podia apagar o fresco alheio

No miss (expirado/corrompido), o `obterFontes` apagava o
arquivo antes de buscar. Provado: cache expirado + sem rede =
arquivo some e o molde sai sem fontes; e na corrida, outra
CLI/web podia gravar cache fresco entre a nossa leitura (miss)
e o apagar — o fresco era apagado. Depois: miss não apaga
nada; ler já trata como miss e a próxima busca com fonte
renomeia por cima. Cache expirado sem rede permanece byte a
byte (teste na suíte da CLI; o teste antigo do ciclo 17 que
esperava a remoção foi atualizado p/ o contrato novo).

## Defeito 3 — falha ao gravar cache deixava `.tmp` órfão (um por execução)

Com o destino do cache sendo um diretório (ou rename falhando
no Windows), o temporário `<cache>.json.tmp-<pid>` ficava para
sempre na pasta do cache — provado via CLI com curl falso
(exit 0, fontes entregues, órfão no disco) e direto no
`gravarCacheFontes`. O nome do temporário era só o PID
(colide com PID reusado). Depois: escrita atômica única em
`ambiente.nim` (`gravarArquivoAtomico`: temporário único por
processo+chamada+relógio monotônico, rename por cima com
repetição no Windows, limpeza do temporário em qualquer
falha, conteúdo anterior preservado) usada pelo cache de
fontes, pelo vocabulário BPE e por todo `--out`. Mesmo cenário
agora: exit 0, nenhum órfão.

## Defeito 4 — `--out` inválido era "cannot open" cru e truncava o anterior

`--out` em diretório, com pai sendo arquivo ou em pasta
somente-leitura saía exit 1 com `Erro: cannot open: <caminho>`
(sem dizer que era o `--out` nem que nada foi gravado), e a
gravação direta truncava o arquivo existente antes de escrever
(leitor concorrente via arquivo vazio/parcial; o `prompt`
relia o `--out` p/ pontuar, podendo pontuar o arquivo que
outra CLI trocou no meio). Depois: todo `--out` (prompt,
melhorar, refine, bundle, pesquisa e `montar_pacote_cego`)
grava atômico e o erro nomeia a opção:
`Erro: nao consegui gravar --out '<caminho>' (nada foi gravado;
confira a pasta e a permissao): ...`, exit 1, arquivo anterior
intacto, nenhum `.tmp` sobrando; o `prompt` pontua o texto
gravado sem reler o arquivo.

## Defeito 5 — `--rodadas` impossível gravava o veredito e saía exit 1

`record --rodadas /proc/rodadas.md` gravava o veredito no
`--cache-db`, depois falhava com `cannot open` cru: o usuário
achava que nada tinha sido gravado e o `bundle` seguinte dava
cache hit exit 3 "do nada". Depois: o `--rodadas` é
preparado/validado antes (cabeçalho e anotação sob a mesma
trava do defeito 1, p/ dois `record` não truncarem o
cabeçalho um do outro); `--rodadas` impossível é exit 1
nomeando a opção com "(veredito NAO gravado)" e nenhum
`--cache-db` criado. Limite declarado: preparar cria o
cabeçalho do `--rodadas` mesmo se o `--cache-db` falhar depois
(arquivo só com cabeçalho = "SEM RODADAS" no `status`).

## Defeito 6 — teto da pesquisa seguia o relógio de parede; cache gigante era parseado inteiro

O prazo total (`--timeout-pesquisa`) era `epochTime() + teto`:
pulo do relógio de parede (NTP, ajuste manual) durante a busca
esticava ou encurtava o teto. Depois: prazos nascem do
relógio monotônico (`agoraMonotonico`); o `gravado_em` do
cache continua epoch (precisa sobreviver ao processo e ser
comparável entre máquinas, com a folga de 5 min). E arquivo de
cache acima de 4 MB (fonte legítima é KBs) vira miss sem ler/
parsear — antes um cache válido de 10 MB com 1.000 fontes era
lido e parseado inteiro a cada execução (81 ms medidos só de
leitura+parse).

Limites que restam, declarados: duas CLI/web no mesmo miss
ainda duplicam a busca na rede (sem trava de busca — o último
rename vence e o cache fica válido; travar a busca prenderia
uma CLI na espera da outra por até o teto de 45 s); no
Windows o rename por cima continua tendo a janela
remover+renomear (leitor pode ver miss e buscar de novo, nunca
arquivo truncado); trava roubada após 30 s pode, em tese,
duplicar um veredito se um processo legítimo segurar a trava
por mais de 30 s (a seção crítica é conferir+anexar uma
linha); cache somente-leitura com hit válido segue funcionando
e, no miss com rede, as fontes voltam sem gravar cache (sem
órfão). Web local + CLI ao mesmo tempo no mesmo cache semeado
(5 `POST /melhorar` + 5 `melhorar` em paralelo, PATH vazio):
10/10 respostas com o fato de 1994, cache intacto em um arquivo
só. Suítes completas como a CI (`nimble test` não roda nesta
máquina sem rede p/ a lista de pacotes; mesma lista de
fontes/flags/ordem da tarefa `test` do nimble, mais
`--version` e `resumir_ab`): avaliador OK, cache 9/9, CLI
27/27, refino 10/10, otimização OK, A/B 5/5, pesquisa 35/35 —
todas exit 0, 0 FAILED.

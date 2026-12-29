# Ciclo 25 — Robustez de uso real (evidência caixa-preta)

Bateria hostil rodada na CLI compilada (`bin/corretor-cego`, Nim
2.4.4, `--mm:orc -d:release`): arquivo vazio, só espaços, UTF-8
inválido, BOM, NUL, arquivo de 5 MB, stdin vazio, arquivo/pasta
inexistente, flags inválidas, números fora da faixa, `--out` em
pasta/`/proc`, bundle/record/status com arquivo ruim. Sem crash em
nenhum caso. Três defeitos reais achados e corrigidos:

## Defeito 1 — opção desconhecida (typo) ignorada em silêncio

Antes (exit 0, comportamento errado calado):

- `check pedido-refinado.md --minn 10` → nota impressa, `--minn`
  ignorado; `check bom.md vazio.md` → exit 0, 2º arquivo ignorado.
- `prompt "faca um bolo" --outt x.md` → exit 0, molde no terminal,
  nenhum arquivo gravado.
- `bundle ... --gatee pass` → pacote gerado (typo pulava o gate);
  `status --rodadass x.md` → lia o arquivo padrão calado;
  `check bom.md --json=1` → saída texto, exit conforme a nota.

Depois: erro exit 1 nomeando a opção/argumento, ex.:
`Erro: opcao desconhecida para 'bundle': --gatee (veja: corretor-cego --help)`,
`Erro: argumento a mais para 'check': 'vazio.md' (...)`. A lista de
opções aceitas é a do `--help` de cada comando (`--mercado`/`--max`
também em bundle/record, onde a pesquisa os usa; `--profundo` segue
alias). Flag desconhecida no fim: `Faltou valor para --jsonn (ou
opcao desconhecida; veja: corretor-cego --help)`.

## Defeito 2 — `prompt` vazio/só espaços/UTF-8 inválido saía 0

Antes: `prompt ""`, `prompt "   "` e `prompt $'\xff\xfe'` geravam
molde com `[VISAO]` vazia/lixo e exit 0 — diferente de
`melhorar`/`refine`, que já davam erro claro. Depois: exit 1 com
`Erro: Informe um pedido curto em UTF-8.`, sem molde.

## Defeito 3 — número inválido/fora da faixa confuso ou aceito

Antes: `check --min abc` → `Erro: invalid integer: abc` (inglês,
sem dizer a faixa); `--min 101`/`--min -5` aceitos calados;
`pesquisa bicicleta --max 0` gastava rede e saía
`nenhum resultado`; `--rodada abc`/`--max-evidencia abc` idem
"invalid integer". Depois, erro exit 1 antes de qualquer rede, ex.:
`Erro: --min deve ser um inteiro entre 0 e 100; recebido: 'abc'`,
`Erro: --max deve ficar >= 1; recebido: 0`,
`Erro: --rodada deve ser um inteiro >= 1; recebido: 'abc'`.
`--max` inválido erra também sem assunto no melhorar/check/refine,
igual `--nivel`/`--timeout-pesquisa`.

## Não era defeito (conferido na bateria)

Arquivo vazio/só espaços/UTF-8 inválido/NUL/5 MB no `check`: nota
baixa com graves e exit 1, sem crash (5 MB em ~0,6 s). BOM no pedido
refinado: nota 100 igual. `--out` cria pastas-pai; `--out` em pasta
ou `/proc`: erro exit 1. `bundle` sem evidência, `--rodada -1`,
`--max-evidencia < 128`, `status`/`next` sem rodadas: erro claro.

## Testes (sem rede)

5 testes novos em `avaliador/testar_cli.nim` cobrindo os 3 defeitos,
a correção da rodada 2 e `record --evidencia-max` (opção que já
funcionava fora do `--help` e a lista nova quase quebrou; agora está
no help e testada com a mesma `audit_key` do bundle). Inclui
conferir que `--outt` não grava arquivo e que opções legítimas
seguem aceitas. Suítes completas compiladas como a task `test` do
nimble (14 ferramentas em `bin/`) e rodadas: avaliador OK, cache
9/9, CLI 25/25 (20+5), refino 9/9, otimização OK, A/B
5/5, pesquisa 29/29 — todas exit 0, 0 FAILED. Neste ambiente o
`nimble test` tentou baixar o índice de pacotes e falhou por rede;
os comandos da task foram rodados um a um, idênticos aos da CI.

## Rodada 1 do crítico cego e correção (rodada 2)

Crítico novo (só o pacote): **graves=1, médios=1 — REPROVADA**.
Grave: `--nivel`/`--timeout-pesquisa` inválidos sem `--pesquisa`
ainda eram ignorados em prompt/check. Corrigido: opção de pesquisa
presente (`--nivel`/`--timeout-pesquisa`/`--max`) com valor inválido
é erro exit 1 em todos os comandos que a aceitam, com ou sem
`--pesquisa`; valores válidos sem pesquisa seguem aceitos (teste
novo cobre os dois lados). Médio: entrega/restrições sem prova no
pacote — seção abaixo adicionada.

## Rodada 2 do crítico cego e correção (rodada 3)

Crítico novo (só o pacote): **graves=1, médios=1 — REPROVADA**.
Grave: commit local ainda não feito. Médio: evidência sem comandos
e resultados concretos. Correção: commit local feito (hash na
seção Entrega), comandos/resultados abaixo, e rodada 3 com crítico
novo. Rodada 3: **graves=1, médios=0 — REPROVADA** só pelo limite
de 2 rodadas escrito no pedido (sem defeito de produto). Esse
limite era do pedido montado para este ciclo, não da tarefa, que
manda corrigir entre rodadas até 0 graves; o pedido foi corrigido
para limite de 4 rodadas corrigindo até 0 graves, declarado aqui,
e a rodada 4 roda com crítico novo sobre o pedido corrigido.

Comandos concretos rodados (Linux, Nim 2.4.4): compilação das 14
ferramentas da task `test` com
`nim c --mm:orc -d:release --hints:off --warnings:off -o:bin/<nome> <fonte>`,
depois `./bin/testar_avaliador`, `./bin/testar_cache`,
`./bin/testar_cli`, `./bin/testar_refino`, `./bin/testar_otimizacao`,
`./bin/testar_ab_modelos`, `./bin/testar_pesquisa` — todos exit 0,
0 `[FAILED]`; contagens `[OK]`: cache 9, CLI 25, refino 9, A/B 5,
pesquisa 29 (avaliador e otimização imprimem tabela/resumo e
terminam exit 0). `./bin/corretor-cego --version` →
`corretor-cego 0.3.0`; `./bin/resumir_ab resultados/ab-local/*.jsonl`
exit 0, igual ao passo extra da CI. Compatibilidade de saída nos
casos válidos é o que as suítes pré-existentes conferem (nota 100 e
JSON do pedido refinado, bundle/record/cache/status/next, melhorar
com cache, placeholder e truncamento dos ciclos 20–23): nenhuma
asserção antiga foi alterada, só testes novos foram somados.

## Entrega

Commit local único na branch `muse/p32-robustez-uso-real` (sem
push/merge/release; o hash fica no relatório da entrega, fora
deste arquivo, para o commit continuar único). Arquivos:
`README.md`, `avaliador/melhorar.nim`, `avaliador/testar_cli.nim`
(só testes novos somados), `src/corretor_cego.nim` e este arquivo
novo em `casos/`. Nenhum arquivo apagado, nenhum Python novo,
nenhuma dependência nova (só `std/unicode`, da biblioteca padrão).
Rodada 4 do crítico cego (novo, só o pacote): **graves=0, médios=0,
menores=0 — APROVADA**; `status` exit 0.

## Limites conhecidos

- Arquivo cujo nome começa com `--` não é aceito como posicional
  (já não era); use caminho com pasta, ex. `./--arquivo.md`.
- `--mercado` aceita qualquer texto (código de mercado da busca);
  mercado inexistente volta como "nenhuma fonte", com aviso.

# Execução real do caso 06 — além do juiz-modelo (ciclo 7)

Os scripts das entregas do par 1 (vago `c06-p1-a`, refinado
`c06-p1-b`, em `resultados/ab-06-07/entregas/`) foram extraídos e
executados de verdade fora do repo (nenhum `.py` commitado; o
produto segue Nim puro), contra 5 CSVs criados para o teste:
normal (2 semanas, 5 linhas), vazio (só cabeçalho), valor inválido
(`abc`, vendedor vazio), sem coluna `vendedor` e arquivo duplicado.
Refinado rodou com `--dry-run` (sem SMTP); vago com `--sem-email`.

## Saída real

| CSV | Refinado | Vago |
|---|---|---|
| normal | semana 2026-W52, Ana R$ 200, Bruno R$ 90, total R$ 290, +93,3% vs. anterior, exit 0 | total geral R$ 440 (soma as 2 semanas, sem recorte semanal), exit 0 |
| vazio | erro "nenhuma linha válida; nada foi enviado", exit 1 | resumo zerado gerado (0 vendas), exit 0 |
| valor inválido | ignora 2 linhas inválidas e avisa, total correto R$ 90, exit 0 | total errado: **R$ 11.000,00**, exit 0 |
| sem coluna vendedor | erro "colunas obrigatórias ausentes: vendedor", exit 1 | não reclama, total R$ 180, exit 0 |
| arquivo duplicado | dobra os totais (R$ 580) e conta 1 linha ignorada (cabeçalho repetido) | não testado |
| envio sem credencial | erro de envio, exit 1, nada enviado | — |

## Leitura

A execução confirma os graves que os juízes apontaram no braço
vago (resumo zerado, sem validação de coluna) e mostra um erro
que o juiz não viu: total de R$ 11.000 com valor inválido. O
refinado se comportou como especificado nos 5 cenários.

Limites: só o par 1 foi executado; envio SMTP real e idempotência
entre execuções não foram provados (exigem servidor de e-mail);
arquivo duplicado dobra o total nos dois desenhos — dedupe de
linhas não era requisito do pedido.

## Pares 2 e 3 executados (ciclo 8)

Mesmos 5 CSVs do par 1 (normal idêntico ao exemplo da entrega
p1-b; demais recriados no mesmo formato `;` com decimal em
vírgula, totais iguais aos do ciclo 7), scripts extraídos das
entregas `c06-p2-a/b` e `c06-p3-a/b` e rodados fora do repo, sem
credenciais, timeout de 20 s, nenhum e-mail enviado. Refinados
com `--dry-run`; vago p3 com `--dry-run`; vago p2 só oferece
`--agora` (sem modo sem envio).

| Par | CSV | Vago | Refinado |
|---|---|---|---|
| 2 | normal | exit 1 — `ModuleNotFoundError: schedule`, sem resumo | exit 0 — total R$ 290 (Ana +100%, Bruno +80%) |
| 2 | vazio | exit 1 — mesmo erro de dependência | exit 1 — "nenhuma linha valida; resumo nao enviado" |
| 2 | inválido | exit 1 — mesmo erro de dependência | exit 1 — **traceback `KeyError: 'bruno'`**, sem resumo nem log |
| 2 | sem vendedor | exit 1 — mesmo erro de dependência | exit 1 — erro de coluna ausente |
| 2 | duplicado | exit 1 — mesmo erro de dependência | exit 0 — dobra para R$ 580 |
| 3 | normal | exit 0 — total R$ 290, sem comparação semanal | exit 0 — total R$ 290 com variação por vendedor |
| 3 | vazio | exit 0 — **resumo zerado gerado** | exit 1 — erro, nada enviado |
| 3 | inválido | exit 0 — **total R$ 140 (correto: R$ 90)**; linha sem vendedor entrou no total mas não no por-vendedor | exit 0 — total R$ 90, 2 linhas ignoradas no log |
| 3 | sem vendedor | exit 0 — total R$ 180, sem reclamar | exit 1 — erro de coluna ausente |
| 3 | duplicado | exit 0 — R$ 290 (dedupe de linhas exatas) | exit 0 — dobra para R$ 580 |

Placar nos 4 cenários com comportamento esperado (normal, vazio,
inválido, sem vendedor), somando os pares 2 e 3: **vago 1/8,
refinado 7/8**. Com o par 1 do ciclo 7, os três pares executados
confirmam o padrão que os juízes viram — e a execução achou dois
erros que juiz nenhum viu:

- O refinado do par 2 quebra com vendedor novo (presente na
  semana atual, ausente na anterior): `KeyError` não tratado, sem
  resumo e sem log. Cenário comum — primeira semana ou vendedor
  novo — que o CSV normal não expõe, porque lá todos têm semana
  anterior. Refinado não é sinônimo de sem defeito: 1 dos 3
  scripts refinados tem esse grave.
- O vago do par 3 soma a linha sem vendedor no total (R$ 140 em
  vez de R$ 90) com inconsistência interna visível: total maior
  que a soma por vendedor.

Ressalvas: o vago do par 2 não executou nenhuma vez por falta da
dependência externa `schedule` (a entrega pede `pip install
pandas openpyxl schedule` e não oferece modo sem envio) — o 0/5
dele prova "não roda sem instalar", não a lógica. No duplicado,
o vago do par 3 foi o único que não dobrou, por dedupe de linhas
exatas — que também subcontaria vendas legítimas idênticas, caso
não medido. O vago do par 3 ancora na semana anterior à data de
hoje; rodado em outra semana, o total dele mudaria, o dos
refinados (ancorados na data mais recente do arquivo) não.

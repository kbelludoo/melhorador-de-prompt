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

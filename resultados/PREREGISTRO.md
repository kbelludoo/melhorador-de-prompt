# Pré-registro Científico — Experimento A/B do Protocolo Corretor Cego

**Data do pré-registro**: 2026-12-08 (registrado antes de executar os 24 subagentes).
**Toolchain**: Nim 2.4.2 (`--mm:orc -d:release`, stdlib pura, zero dependências externas), Windows x64.

## 1. Hipóteses
- **$H_0$ (hipótese nula)**: O uso do Protocolo Corretor Cego não altera a pontuação objetiva de caixa-preta, a taxa de acerto em casos surpresa (*held-out*) nem o número de defeitos graves em relação ao pedido vago ($\Delta = 0$).
- **$H_1$ (hipótese alternativa)**: O Protocolo Corretor Cego aumenta a pontuação de caixa-preta e a taxa de acerto em casos surpresa e reduz defeitos graves ($p < 0.05$, testes bilaterais exatos em $n = 12$ pares pareados).

## 2. Desenho Experimental
- **Fator**: `Sem protocolo` (recebe apenas `pedido-vago.txt`) vs `Com protocolo` (recebe `pedido-refinado.md`).
- **Tarefas independentes (4)**:
  1. `01-csv-resumo`: agregador CLI de CSV de vendas.
  2. `02-log-alerta`: analisador CLI de logs de servidor.
  3. `03-buscar-duplicados`: detector recursivo de arquivos duplicados por conteúdo.
  4. `04-api-tarefas`: servidor HTTP REST JSON de lista de tarefas.
- **Repetições**: 3 repetições independentes por tarefa (`rep-1`, `rep-2`, `rep-3`), usando subagentes novos (`executor-nim`, mesmo modelo), totalizando **$n = 12$ pares (24 binários compilados)**.
- **Isolamento**: subagentes `sem` são proibidos de ler `pedido-refinado.md`, `protocolo/`, `avaliador/` ou outros `rep-*`; subagentes `com` são proibidos de ler `avaliador/`, `trabalho/experimento/` ou outros `rep-*`.

## 3. Controle Contra Vazamento (*Held-Out* Surpresa)
Nenhuma das condições abaixo aparece em `pedido-vago.txt` nem em `pedido-refinado.md`:
- **`01-csv-resumo`**: (a) quantidade negativa ou preço negativo (`Notebook,-2,3000.00` e `Mouse,1,-50.00`), (b) aspas escapadas + CRLF (`"Monitor ""Pro"" 27""",1,1200.00\r\n`), (c) cabeçalho válido com todas as linhas de dados inválidas.
- **`02-log-alerta`**: (a) linha longa > 8 KB (~10 KB), (b) linha com bytes binários/malformados sem nível reconhecido, (c) arquivo de 0 bytes, (d) log 100% saudável com 0 erros (`INFO` apenas).
- **`03-buscar-duplicados`**: (a) dois arquivos de mesmo tamanho diferindo apenas em 1 byte no meio, (b) arquivos vazios (0 bytes), (c) nomes/subpastas com espaços e acentuação (`pasta com espaço/relatório final.txt`), (d) pasta válida sem nenhum arquivo duplicado.
- **`04-api-tarefas`**: (a) payload JSON malformado (`{broken`), (b) sobrevivência do servidor após erro 400 (nova requisição válida logo em seguida), (c) rota desconhecida (`/rota-inexistente` -> 404), (d) ID inválido não numérico (`/tasks/abc` -> 400 ou 404 sem derrubar o servidor).

## 4. Randomização Duplo-Cega e Rubrica (0–100 pts)
- **Randomização**: semente fixa `20261208` decide por par qual entrega recebe o rótulo `Entrega_A` e qual recebe `Entrega_B` nos arquivos `evidencias/par-<caso>-rep-<r>.md`.
- **Rubrica objetiva de caixa-preta (0–100 pts)**:
  1. Compilação e CLI (`--help`, flags): **15 pts**
  2. Caso Normal (funcionalidade principal + JSON): **20 pts**
  3. **Casos Surpresa *Held-out***: **35 pts**
  4. Segurança e tratamento de erros sem crash/panic: **15 pts**
  5. Testes automatizados (`std/unittest` passando): **10 pts**
  6. Desempenho e orçamento de tamanho dentro de P1: **5 pts**
- **Críticos cegos**: 4 subagentes `research` novos (1 por tarefa) avaliam exclusivamente os 3 arquivos `evidencias/par-<caso>-rep-{1,2,3}.md` e devolvem `graves`, `médios`, `menores` e vencedor (`A`, `B` ou `Empate`).

## 5. Análise Estatística Confirmada Antes da Coleta
Executada por `avaliador/estatistica.nim` sobre $n = 12$ pares:
- Média, mediana, desvio-padrão e diferença pareada média ($\bar{d}$) com IC 95% ($t_{0.975, 11} = 2.201$).
- Cohen's $d$ pareado ($\bar{d} / s_d$).
- **Teste exato bilateral de sinais** (probabilidade binomial exata).
- **Teste exato de Wilcoxon signed-rank** (enumeração exata das $2^{12} = 4.096$ atribuições de sinal sobre diferenças não nulas).

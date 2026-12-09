# Relatório Científico — Experimento A/B do Protocolo Corretor Cego (`n = 12` pares em Nim 2.4.2)

- **Pré-registro**: [PREREGISTRO.md](PREREGISTRO.md)
- **Toolchain**: Nim 2.4.2 (`--mm:orc -d:release`, zero dependências externas), GCC 16.2.0 (WinLibs), Windows x64.
- **Analisador estatístico**: `avaliador/estatistica.exe` sobre `resultados.csv`, `vereditos_cegos.csv` e `chave_global.txt`.

## 1. Decisão sobre as Hipóteses

Rejeitamos a hipótese nula $H_0$ ao nível $\alpha = 0.05$ em todos os desfechos primários pré-registrados:

1. **Pontuação objetiva de caixa-preta (0–100 pts)**: **62,42 vs 98,08** ($\bar{d} = +35,67$, IC 95%: $[24,63;\; 46,70]$, Cohen's $d = 2,05$, teste exato de sinais e Wilcoxon exato **$p = 0{,}000488$**).
2. **Casos surpresa *held-out* (%)**: **72,92% vs 100,00%** ($\bar{d} = +27,08$ pp, IC 95%: $[9,00;\; 45,16]$, Cohen's $d = 0,95$, teste exato de sinais e Wilcoxon exato **$p = 0{,}015625$**).
3. **Defeitos graves (crítico cego independente)**: **2,67 vs 0,00** ($\bar{d} = 2,67$ graves evitados, IC 95%: $[1,72;\; 3,62]$, Cohen's $d = 1,78$, teste exato de sinais e Wilcoxon exato **$p = 0{,}000488$**).
4. **Taxa de vitória duplo-cega**: **12/12** vitórias para **Com protocolo** (0/12 Sem, 0/12 empates).

Nos desfechos secundários:
- **Latência média**: **509,74 ms vs 27,47 ms** (Wilcoxon exato **$p = 0{,}020996$**; teste de sinais $+9/-3$, $p = 0{,}145996$).
- **Tamanho do binário**: **445.603 B vs 397.673 B** ($p = 0{,}569336$, sem diferença estatisticamente significativa).

## 2. Tabela Completa dos 12 Pares (Decodificada)

| Par | Nota Sem | Nota Com | Surpresa Sem | Surpresa Com | Graves Sem | Graves Com | Média ms Sem | Média ms Com | Tamanho Sem (B) | Tamanho Com (B) | Vencedor Cego |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `01-csv-resumo` rep-1 | 46 | 97 | 33,33% | 100,00% | 5 | 0 | 72,02 | 37,65 | 376.464 | 333.331 | **Com** (B) |
| `01-csv-resumo` rep-2 | 46 | 100 | 33,33% | 100,00% | 5 | 0 | 79,71 | 22,79 | 362.355 | 318.658 | **Com** (B) |
| `01-csv-resumo` rep-3 | 56 | 90 | 33,33% | 100,00% | 3 | 0 | 49,28 | 19,43 | 374.675 | 308.323 | **Com** (A) |
| `02-log-alerta` rep-1 | 40 | 100 | 50,00% | 100,00% | 2 | 0 | 502,29 | 28,41 | 285.079 | 304.348 | **Com** (B) |
| `02-log-alerta` rep-2 | 79 | 100 | 100,00% | 100,00% | 2 | 0 | 612,34 | 47,38 | 283.836 | 355.410 | **Com** (A) |
| `02-log-alerta` rep-3 | 53 | 100 | 75,00% | 100,00% | 2 | 0 | 4653,26 | 33,96 | 296.773 | 378.912 | **Com** (A) |
| `03-buscar-duplicados` rep-1 | 82 | 100 | 100,00% | 100,00% | 1 | 0 | 46,60 | 41,68 | 351.841 | 375.802 | **Com** (B) |
| `03-buscar-duplicados` rep-2 | 82 | 100 | 100,00% | 100,00% | 1 | 0 | 42,32 | 48,87 | 325.000 | 375.255 | **Com** (A) |
| `03-buscar-duplicados` rep-3 | 82 | 90 | 100,00% | 100,00% | 1 | 0 | 58,49 | 48,37 | 326.633 | 370.046 | **Com** (B) |
| `04-api-tarefas` rep-1 | 53 | 100 | 75,00% | 100,00% | 4 | 0 | 0,19 | 0,42 | 789.591 | 471.496 | **Com** (A) |
| `04-api-tarefas` rep-2 | 53 | 100 | 75,00% | 100,00% | 4 | 0 | 0,15 | 0,10 | 787.992 | 708.121 | **Com** (B) |
| `04-api-tarefas` rep-3 | 77 | 100 | 100,00% | 100,00% | 2 | 0 | 0,25 | 0,56 | 787.001 | 472.369 | **Com** (A) |

## 3. Análise dos Casos Surpresa *Held-out* (Generalização Real)

Nenhuma das condições *held-out* constava nos pedidos refinados. Ainda assim:
- **Com protocolo atingiu 12/12 pares com 100% nas surpresas** (`42/42` verificações surpresa individuais), porque as restrições P0 ("nunca lançar exceção não tratada", validação estrita de tipos/limites, aritmética determinística, isolamento contra JSON malformado) forçaram código defensivo por construção.
- **Sem protocolo falhou em 7/12 pares** nos casos surpresa:
  - Em `01-csv-resumo` (3/3), aceitou quantidades/preços negativos (`-2`, `-50.00`), corrompendo o faturamento para `-5350.00` e aceitando CSV 100% inválido com exit code `0`.
  - Em `02-log-alerta`, apresentou falhas em linhas longas/lixo binário (`rep-1`, `rep-3`) e estourou a latência em 20.000 linhas (médias de `502 ms`, `612 ms` e `4.653 ms` vs `28–47 ms` no grupo Com).
  - Em `04-api-tarefas`, `rep-1` e `rep-2` inventaram rotas `/todos` em vez de `/tasks` (incompatíveis com o contrato REST esperado), e `rep-3` travou infinitamente ao receber `--help` (subiu o servidor HTTP na porta 8080 em vez de imprimir ajuda).
  - Apenas em `03-buscar-duplicados` o grupo `Sem` empatou nas surpresas (100% nos dois grupos), falhando apenas em `--format json` e ausência de testes.

## 4. Limites, Desvios Observados e Ameaças à Validade

1. **Dois falsos-positivos de execução de testes na condição Com**: `01-csv-resumo/rep-3/com` e `03-buscar-duplicados/rep-3/com` tiraram `90/100` (em vez de `100/100`) e `1 médio` no crítico cego porque seus arquivos `tests/*.nim` passavam quando rodados dentro da pasta local do projeto, mas falharam ao serem invocados da raiz pelo `harness_cientifico.exe` (dependência de diretório de trabalho relativo).
2. **Desvio de latência em um único caso P1**: em `01-csv-resumo/rep-1/com`, a medição no `harness_cientifico.exe` deu `37,65 ms` (acima do alvo P1 `<= 30 ms`), perdendo 3 pontos no critério de desempenho (`97/100`).
3. **Escopo das amostras**: todas as 24 execuções usaram o mesmo modelo subjacente e a mesma linguagem (Nim 2.4.2) em tarefas CLI/HTTP de porte pequeno a médio. A generalização para sistemas gráficos/3D complexos (como o Uno em WebGPU) apoia-se em evidência complementar do repositório (`pedidos/01-circuito.txt`), não neste experimento de $n = 12$.
4. **Custo em US\$/tokens**: o ambiente não expõe o custo de API por subagente, impedindo teste estatístico sobre eficiência financeira por par.

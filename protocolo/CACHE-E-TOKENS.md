# Cache de Prompt e Economia de Tokens no Corretor Cego

Como fazer o Protocolo Corretor Cego cair sempre no **Prompt Caching / KV-cache** (Anthropic, Gemini e OpenAI) e cortar o custo de rodadas repetidas sem perder o isolamento do crítico cego.

## 1. Os 4 princípios operacionais

1. **Prefixo estrito `FIXO → VARIÁVEL`**:
   - **Bloco 1 (fixo global)**: instruções do crítico, escala de severidade e formato de resposta.
   - **Bloco 2 (fixo do projeto)**: o pedido refinado (`VISÃO`, `P0`, `P1`, `VERIFICAÇÃO`) e referências fixas — nunca editado entre rodadas.
   - **Delimitador**: `--- INICIO DO BLOCO VARIAVEL (NAO CACHEADO) ---`
   - **Bloco 3 (variável, sempre no final)**: `Rodada: N` e evidências compactadas (`<= 4.096` bytes).
   - **Regra de ouro**: nunca coloque data/hora ou `"Rodada N"` no início do prompt — isso invalida o cache inteiro a partir do byte 1.
2. **Cache entre críticos cegos novos**:
   - Mesmo criando um subagente crítico **novo** a cada rodada (garantindo isolamento sem `src/` nem histórico), se os Blocos 1 e 2 forem idênticos byte a byte, as rodadas 2+ aproveitam o cache gravado na Rodada 1.
3. **Portão determinístico (Gate 0)**:
   - Rode compilação, testes unitários (`std/unittest`), exit codes e orçamento P1 localmente **antes** de chamar um crítico cego. Se falhar, `--gate fail` bloqueia a geração (exit code `2`) com custo zero de LLM.
4. **Higiene da sessão e compactação**:
   - Mantenha regras globais enxutas (<= 4,5 KB), não edite regras/MCPs no meio de uma conversa longa e use `avaliador/montar_pacote_cego.exe` para montar o pacote determinístico.

## 2. Ferramenta em Nim (`avaliador/montar_pacote_cego.nim`)

```powershell
nim c --mm:orc -d:release -o:avaliador/montar_pacote_cego.exe avaliador/montar_pacote_cego.nim
.\avaliador\montar_pacote_cego.exe --pedido casos/01-csv-resumo/pedido-refinado.md --evidencia trabalho/ab-01/evidencias/Entrega_X.md --rodada 2 --prev pacote_r1.md --out pacote_r2.md --json-stats
```

- Remove BOM UTF-8 e normaliza quebras de linha (`\r\n` → `\n`) no Bloco 1 e Bloco 2 para evitar quebra silenciosa de cache entre editores Windows/Linux.
- Trunca evidências excedentes (`--max-evidencia 4096`) preservando o prefixo intacto.
- Com `--gate fail`, retorna código `2` e não gera o arquivo `--out`.

## 3. Números medidos (disco/SO) e projeção analítica de economia (`medir_cache.exe`)

- **Binário**: `avaliador/montar_pacote_cego.exe` = **372.754 bytes** (`364,0 KB`), zero dependências externas.
- **Desempenho local (N = 30 execuções, Windows x64, Nim 2.4.2)**: média = **7,56 ms** | P99 = **9,90 ms** | máximo = **9,90 ms**.
- **Invariância de prefixo (pedido `casos/01-csv-resumo/pedido-refinado.md`)**:
  - **Modo Ingênuo (`Rodada N - timestamp` no topo)**: **7 bytes** de prefixo comum (0% elegível a cache).
  - **Modo Cache-First**: **7.062 bytes** fixos (~**1.766 tokens** `>= 1024`, SHA-1 `a77f21f4ab31c0d2f4f66c99e056f14e80f693b7`); **7.070 bytes** comuns R1→R2 e R2→R3 (**70,24%** do pacote total em cache).

Ciclo simulado de **5 rodadas** (2 falhas bloqueadas no Gate 0 + 3 rodadas válidas enviadas ao crítico):

| Cenário (tokens de entrada estimados `ceil(bytes/4)`) | Chamadas ao Crítico | Tokens Brutos | Equiv. Anthropic (`1.25×` write / `0.10×` read) | Equiv. Gemini/OpenAI (`1.00×` write / `0.25×` read) |
|---|---:|---:|---:|---:|
| **Ingênuo (sem Gate 0, sem cache, log bruto ~11,6 KB)** | 5 | 23.935 | 23.935,0 | 23.935,0 |
| **Cache-First (Gate 0 + compactação <= 4 KB + cache)** | 3 (2 bloqueadas) | 7.551 | **4.813,7 (-79,9%)** | **4.902,0 (-79,5%)** |
| **Ganho isolado só do Prompt Cache (3 vs 3 rodadas válidas)** | 3 vs 3 | 7.551 | **4.813,7 (-36,3%)** | **4.902,0 (-35,1%)** |

## 4. Integração com MBVM-DB (3 Níveis de Cache)

O motor binário `D:\projetos\mbvm-db\mbvm.exe` complementa o Prompt Caching atuando em **3 níveis distintos**, sem quebrar a cegueira do auditor:

| Nível | Onde atua | Ferramenta | Ganho medido |
|---|---|---|---|
| **Nível 0 (0 tokens)** | Antes de chamar o crítico | `Gate 0` + `montar_pacote_cego --cache-db` | Rejeita falhas locais (`exit=2`) ou devolve veredito repetido (`exit=3`, **10,38 ms**) com **0 tokens** |
| **Nível 1 (Executor)** | Ao corrigir código entre rodadas | `mbvm build` + `mbvm slice-budget` | Reduz `9` fontes brutos (`101.353 B` / `~25.339` tok) para fatia de **`220 B` (`~55` tok) = -99,8%** em **7,81 ms** (média 30×) |
| **Nível 2 (Crítico Cego)** | Prompt Caching na API | `montar_pacote_cego.exe` (`FIXO → VARIÁVEL`) | Mantém `7.062 B` (`~1.766` tok) em cache (**70,24%** por rodada; **-36,3%** / **-35,1%** isolado) |

> **Regra de isolamento**: `mbvm.exe` e `.mbvm8k2` são de uso **exclusivo do Executor**. **Nunca** envie `.mbvm8k2` nem trechos de `src/` para o **Crítico Cego**, que deve ver apenas evidências de caixa-preta.

Relatório completo em [mbvm-integracao.md](../resultados/mbvm-integracao.md).

## 5. Limites conhecidos
- Tamanhos em bytes, SHA-1, prefixo comum, Gate 0 e tempos de execução são **medidos diretamente** em disco/SO; os equivalentes de tokens e descontos são **projeções analíticas** com heurística `ceil(bytes/4)` sobre tabelas públicas (sem chamada real a endpoints pagos para ler `cached_tokens` / `cache_read_input_tokens`).
- Na auditoria do crítico cego (Rodada 2, `0 graves, 0 médios, 3 menores`), o crítico observou que o truncamento por byte não valida explicitamente fronteira de caractere multi-byte UTF-8 e que a tabela foca apenas tokens de entrada.

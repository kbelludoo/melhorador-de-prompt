# Registro de Rodadas — Protocolo Corretor Cego (`avaliador/` + A/B `01-csv-resumo` + Experimento `n = 12`)

- **Toolchain**: Nim 2.4.2 (`--mm:orc -d:release`, zero dependências externas), GCC 16.2.0 (WinLibs UCRT), Windows x64.
- **Limite máximo declarado de rodadas (piloto A/B)**: 2 rodadas.

## 1. Régua Estática (`avaliador/testar_avaliador.exe`)

| Caso | Nota | Estrutura (/40) | Verif. (/35) | Anti-Vag (/25) | Métricas | Graves | Médios | Menores | Status |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `01-csv-resumo (vago)` | 25 | 0 | 0 | 25 | 0 | 3 | 2 | 1 | OK |
| `02-log-alerta (vago)` | 20 | 0 | 0 | 20 | 0 | 3 | 3 | 1 | OK |
| `03-buscar-duplicados (vago)` | 15 | 0 | 0 | 15 | 0 | 3 | 3 | 1 | OK |
| `04-api-tarefas (vago)` | 15 | 0 | 0 | 15 | 0 | 3 | 3 | 1 | OK |
| `05-pagina-status (vago)` | 20 | 0 | 0 | 20 | 0 | 3 | 3 | 1 | OK |
| `pedidos/01-circuito.txt` | 96 | 36 | 35 | 25 | 12 | 0 | 1 | 0 | OK |
| `01-csv-resumo (refinado)` | 100 | 40 | 35 | 25 | 9 | 0 | 0 | 0 | OK |
| `02-log-alerta (refinado)` | 100 | 40 | 35 | 25 | 11 | 0 | 0 | 0 | OK |
| `03-buscar-duplicados (refinado)` | 100 | 40 | 35 | 25 | 6 | 0 | 0 | 0 | OK |
| `04-api-tarefas (refinado)` | 100 | 40 | 35 | 25 | 7 | 0 | 0 | 0 | OK |

## 2. Piloto A/B (`trabalho/ab-01/`, `01-csv-resumo`)

- **Rodada 0**: corrigido truncamento de pipe no Windows em `avaliador/rodar_ab.nim`.
- **Rodada 1 (Crítico Cego)**: `Entrega_X (com-protocolo)` = **0 graves, 0 médios, 4 menores** (aprovada; 340.729 B, 14/14 testes, média 31,22 ms, P99/máx 32,65 ms) vs `Entrega_Y (sem-protocolo)` = **3 graves, 3 médios, 2 menores** (reprovada; 362.792 B, 0 testes, média 35,72 ms, P99/máx 46,96 ms).

## 3. Experimento Científico Pré-Registrado (`trabalho/experimento/`, `n = 12` pares, 24 binários)

- **Pré-registro**: `trabalho/experimento/PREREGISTRO.md`.
- **Rodada 0 (Ajustes do harness `harness_cientifico.nim`)**: adicionada detecção justa `--port`/`--port=`/`8080` para a API e timeout de 3 s em `--help` (pois `04-api-tarefas/rep-3/sem` travava em loop infinito ignorando `--help`).
- **Rodada 1 (4 Críticos Cegos em paralelo)**:
  - **Vitórias cegas**: **12/12** para **Com protocolo** (`0/12` Sem, `0/12` empates).
  - **Pontuação caixa-preta (0–100)**: Sem média **62,42** vs Com média **98,08** (Wilcoxon exato **$p = 0{,}000488$**, Cohen's $d = 2,05$).
  - **Casos surpresa *held-out* (%)**: Sem média **72,92%** vs Com média **100,00%** (Wilcoxon exato **$p = 0{,}015625$**, Cohen's $d = 0,95$).
  - **Defeitos graves (crítico cego)**: Sem média **2,67** vs Com média **0,00** (Wilcoxon exato **$p = 0{,}000488$**, Cohen's $d = 1,78$).
  - **Latência média (ms)**: Sem média **509,74 ms** vs Com média **27,47 ms** (Wilcoxon exato **$p = 0{,}020996$**).
  - **Tamanho (bytes)**: Sem média **445.603 B** vs Com média **397.673 B** ($p = 0{,}569336$).
- **Relatório completo**: `trabalho/experimento/RELATORIO-CIENTIFICO.md`.

## 4. Sistema Cache-First do Protocolo Corretor Cego (`avaliador/montar_pacote_cego.nim`)

- **Rodada 1 (Crítico Cego `Critico Cego Cache First`)**: `graves=0 | medios=2 | menores=3` -> **REPROVADA** (médios: falta de explicitação das premissas de tokenização analítica vs medição direta, e falta de asserção explícita de `<= 4096` bytes, `--gate pass` e `< 1024` tokens em `testar_cache.nim`).
- **Correções aplicadas**: adicionada seção de metodologia/premissas e detalhamento das 5 rodadas em `medir_cache.nim`; adicionadas asserção explícita do bloco variável `<= 4096` bytes e Teste 6 (`--gate pass` e `cache_eligible=false`) em `testar_cache.nim`.
- **Rodada 2 (Crítico Cego `Critico Cego Cache Rodada 2`)**: `graves=0 | medios=0 | menores=3` -> **APROVADA** (`testar_cache.exe` 6/6 `[OK]`, `montar_pacote_cego.exe` = 372.754 bytes, média 7,56 ms, P99/máx 9,90 ms, prefixo fixo 7.062 bytes / ~1.766 tokens, **70,24%** em cache, economia projetada de **-79,9%** / **-79,5%** combinada e **-36,3%** / **-35,1%** isolada do Prompt Cache).

## 5. Auto-Melhoria Controlada (`v1` → `v2`)

- **Plano e relatório**: `trabalho/auto-melhoria/PLANO.md` e `trabalho/auto-melhoria/RELATORIO.md`.
- **Resultados**: `testar_avaliador.exe` **11/11 OK** (incluindo `05-pagina-status/pedido-refinado.md` com `100/100`), `testar_cache.exe` **9/9 `[OK]`** (novo Teste 9 de truncamento UTF-8 seguro), e execução real `v2_csv` **5/5 `[OK]`** rodando direto da raiz do repositório (`exit=0`, `369.640` bytes).

## 6. Limites e Descartados

- **Descartado**: protótipo inicial em Go + PowerShell (substituído por 100% Nim 2.4.2).
- **Limites**: ver `trabalho/experimento/RELATORIO-CIENTIFICO.md` (2 testes em `rep-3/com` falharam ao rodar fora do CWD local; 1 caso `01-csv-resumo/rep-1/com` ficou em `37,65 ms` vs alvo `30 ms`; mesmo modelo em todas as repetições; custo em US\$ não exposto).

## 7. Teste completo e ampliação da anti-vagueza (`avaliar_prompt.nim`) — 2026-12-08

- **Pedido**: "faca tudo que conseguir" (vago) → refinado no template em `trabalho/teste-e2e/pedido-r1.md`.
- **Escopo executado**: instalação do toolchain (Nim 2.4.2 + gcc 16.2.0 sem admin, 315,6 MB), Gate 0 real (9/9 fontes `--mm:orc -d:release`, exit=0), revalidação das 2 suítes (20/20, exit=0), ampliação do caçador de termos vagos (11 → 51 termos + 12 frases de hedge), mudança restrita a `avaliar_prompt.nim`.
- **Resultados**: `testar_avaliador` 11/11 (218,63 ms), `testar_cache` 9/9 (297,87 ms), refinados 100/100 estáveis, pedido de inchaço nota 15 → 5 com termos 3 → 8, CAIXA ALTA acentuada detectada, `--json` e exit codes OK.
- **Latência real `avaliar_prompt`** (n=30): **média 8,34 ms | P99 8,88 ms | máx 28,49 ms** (orçamento P1 <= 50 ms).
- **Rodada 1 (Crítico Cego novo, pacote 8.777 B, prefixo cacheável 5.095 B)**: `graves=0 | medios=0 | menores=1` → **APROVADA** (menor: evidência não trazia a latência real do `avaliar_prompt` — corrigida aqui com n=30).
- **Nível 0 dogfood**: veredito gravado em `trabalho/teste-e2e/vereditos.jsonl` (exit=0); re-execução da mesma chave: `local_cache_hit=true`, `cache_hit_pct=100,0`, exit=3, veredito recuperado sem custo de auditoria.
- **Observação de processo**: 2 subagentes "general" + 1 "explore" instanciados como críticos cegos; os 2 primeiros retornaram sem texto (falha de canal), o terceiro (`explore`) entregou o veredito. Pacote e evidências intactos em `trabalho/teste-e2e/`.

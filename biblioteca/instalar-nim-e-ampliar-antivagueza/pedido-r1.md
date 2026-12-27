[VISÃO] Ferramentas do `avaliador/` em Nim 2.4.2 (`--mm:orc`) compilam do zero numa máquina sem compilador e o caçador de termos vagos do `avaliar_prompt` cobre vocabulário de vagueza real (robusto, escalável, hedges), sem quebrar a regressão de 20/20 checks.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Regressão verde: `testar_avaliador` 11/11 e `testar_cache` 9/9 com exit=0
2. Casos refinados da suíte continuam 100/100 (nenhum termo novo pode aparecê-los)
3. Cobertura de termos vagos ampliada (adjetivos + frases de hedge)
4. Zero dependências externas além de std/ do Nim

RESTRIÇÕES (P0 — contratos inegociáveis)
- NUNCA editar os arquivos de `casos/` ou `pedidos/` (benchmark fixo)
- NUNCA adicionar termos que ocorram nos casos refinados ("adequado", "util", "limpo/limpa" — falso positivo documentado)
- Mudança restrita a `avaliador/avaliar_prompt.nim` (lista de termos + frases); nenhum outro arquivo de código
- Compilação obrigatória: `nim c --mm:orc -d:release`, exit=0 para todas as fontes
- Sem dependências externas (std/ apenas); UTF-8 com acentos preservado

ALVO (P1 — máquina e métricas numéricas)
- Ambiente: Windows 11, PowerShell, Nim 2.4.2 + MinGW-w64 (gcc 16.2.0) instalados em `D:\projetos\tools\`
- Orçamento: suítes completas <= 1500 ms | `avaliar_prompt` por arquivo <= 50 ms | pacote do crítico <= 4 KB de evidência

ESCOPO / CENA
- Nim 2.4.2 e gcc instalados sem admin (zip oficial + winlibs), nim --version imprime 2.4.2
- 9/9 fontes `.nim` de `avaliador/` compilam com exit=0
- As duas suítes passam 20/20 checks com binários recompilados
- Pedido de teste com inchaço cai de nota e lista >= 8 termos vagos detectados
- Nota de pedidos refinados inalterada (100/100)

INTERFACES / CONTROLES
- `avaliar_prompt.exe <arquivo> [--json]`: nota 0–100, defeitos grave/médio/menor, higiene de cache
- `testar_avaliador.exe` / `testar_cache.exe`: exit 0 = verde, 1 = falha
- `montar_pacote_cego --pedido --evidencia --rodada --gate --out --json-stats`: monta pacote FIXO → VARIÁVEL

VERIFICAÇÃO
- Caixa-preta: compilar 9 fontes (exit=0 cada); rodar as 2 suítes (exit=0, 20/20); rodar `avaliar_prompt` no pedido de inchaço antes/depois (nota 15→5, termos 3→8) e em 1 caso refinado (100/100 estável)
- Crítico cego: subagente NOVO vendo SÓ o pacote de evidências e referências — nunca `avaliador/*.nim` nem justificativas
- Desempenho: tempos reais medidos com Measure-Command por suíte e por arquivo

PRONTO QUANDO
- Todas as verificações passarem, 0 defeitos críticos/graves e no máximo defeitos menores.
- Limite máximo de rodadas: 2 (se atingir, parar e avisar que não está pronta).

ENTREGAS
- Binários recompilados em `avaliador/*.exe` (~340 KB cada), pacote do crítico em `trabalho/teste-e2e/`, relatório com média, P99, máximo, tamanho, tempo, tentativas/rodadas, limites conhecidos e descartes.

AMBIENTE
- Windows 11 + PowerShell; Nim 2.4.2 e gcc 16.2.0 em `D:\projetos\tools\`; registros em `trabalho/teste-e2e/`

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura do template, prioridades, método de verificação caixa-preta, crítico cego novo por rodada, critério de parada
- Variável: objeto (ferramenta Nim alterada), lista de termos adicionados, versões de compilador instaladas, métricas numéricas de cada rodada

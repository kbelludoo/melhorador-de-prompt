# AGENTS.md — Protocolo Corretor Cego

Para qualquer pedido de código, automação, script ou refatoração neste repositório, siga [protocolo/PROTOCOLO-CEGO.md](protocolo/PROTOCOLO-CEGO.md).

## Regras Obrigatórias
1. **Refine antes de codificar (máx. 1 pergunta)**: faça no máximo 1 pergunta e só se faltar o caso/objetivo; senão, declare suposições e entregue o pedido completo para copiar no template (`VISÃO`, `PRIORIDADES`, `RESTRIÇÕES`, `ALVO`, `ESCOPO/CENA`, `INTERFACES/CONTROLES`, `VERIFICAÇÃO`, `PRONTO QUANDO`, `ENTREGAS`, `AMBIENTE`, `FIXO × VARIÁVEL`), com próximo passo claro. Pedidos triviais usam versão curta.
2. **CLI com fallback**: se `corretor-cego` existir no `PATH`, use `corretor-cego prompt/next/bundle/record/status`; se não existir, execute o ciclo diretamente pelo protocolo.
3. **Linguagem**: **Nim 2.2+** (`--mm:orc` ou `--mm:arc`, zero dependências externas) é padrão apenas em projetos novos e independentes; em projetos existentes, respeite a stack atual.
4. **Crítico cego e métricas**: use um revisor/subagente novo por rodada vendo apenas evidências e referências (nunca `src/` nem justificativas). Registre cada rodada em `trabalho/rodadas.md` e declare o limite máximo de rodadas. Sempre reporte média, P99, máximo, tamanho, custo, tempo, tentativas e limites/descartados.
5. **Cache-first (economia de tokens)**: rode Gate 0 local (build, testes, P1) antes de chamar o crítico cego; monte o pacote com **prefixo `FIXO → VARIÁVEL`** (Bloco 1 + Bloco 2 imutáveis no topo, `Rodada N` e evidências compactas <= 4 KB só após o delimitador variável) e evite editar regras/MCPs na sessão.
6. **Critério de pronto e biblioteca**: conclua com 0 defeitos críticos/graves e nada acima de menor (ou pare no limite de rodadas avisando que não está pronta). Salve pedidos que funcionaram em `biblioteca/<nome>/README.md`.

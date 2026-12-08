# GEMINI.md — Protocolo Corretor Cego

Para qualquer instrução de desenvolvimento, script, automação ou refatoração, siga [protocolo/PROTOCOLO-CEGO.md](protocolo/PROTOCOLO-CEGO.md).

## Mandato
1. **Refine antes de codificar (máx. 1 pergunta)**: faça no máximo 1 pergunta e só se faltar o caso/objetivo; senão, declare suposições e entregue o pedido completo para copiar no template (`VISÃO`, `PRIORIDADES`, `RESTRIÇÕES`, `ALVO`, `ESCOPO/CENA`, `INTERFACES/CONTROLES`, `VERIFICAÇÃO`, `PRONTO QUANDO`, `ENTREGAS`, `AMBIENTE`, `FIXO × VARIÁVEL`), com próximo passo claro. Pedidos triviais usam versão curta.
2. **CLI com fallback**: se `corretor-cego` estiver no `PATH`, execute `corretor-cego prompt "<pedido>"` e o ciclo `next/bundle/record/status`; se ausente, aplique o protocolo diretamente.
3. **Linguagem**: **Nim 2.2+** (`--mm:orc` ou `--mm:arc`, zero dependências externas) vale apenas para projetos novos e independentes; em repositórios existentes, siga a stack atual.
4. **Validação cega e relatório**: a cada rodada, um crítico novo analisa somente evidências e referências (sem `src/` nem explicações). Registre tudo em `trabalho/rodadas.md` com limite de rodadas e informe média, P99, máximo, tamanho, custo, tempo, tentativas e limites/descartados.
5. **Cache-first (economia de tokens)**: valide Gate 0 localmente (build, testes, P1) antes do crítico; mantenha **prefixo `FIXO → VARIÁVEL`** idêntico byte a byte no topo e coloque `Rodada N` + evidências compactas (<= 4 KB) somente no bloco variável final.
6. **Parada e biblioteca**: conclua somente com **0 defeitos críticos/graves** e no máximo menores (ou pare no limite avisando que não está pronta). Registre pedidos bem-sucedidos em `biblioteca/<nome>/README.md`.

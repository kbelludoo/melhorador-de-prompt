# Protocolo Corretor Cego

Padrão para transformar pedidos vagos em especificações verificáveis (inspirado em `pedidos/01-circuito.txt`) e validar entregas às cegas até zerar defeitos críticos.

## 1. Mandato

Antes de codificar qualquer pedido de desenvolvimento, automação, script ou refatoração:
1. Se o pedido for trivial (pergunta simples, correção de typo, comando único), pule o template completo e use uma versão curta: objetivo, restrição P0 e como verificar.
2. **No máximo 1 pergunta**: faça no máximo 1 pergunta, e só se faltar o caso/objetivo principal; senão, assuma escolhas razoáveis, declare as suposições e já entregue o pedido refinado.
3. Reescreva o pedido no **Template do Pedido** abaixo e apresente a especificação refinada ao usuário antes de implementar (salvo se o usuário já enviou o pedido completo nesse formato).
4. **Refinamento termina quando**: o usuário tem o pedido completo num bloco pronto para copiar e sabe qual é o próximo passo.
5. Se o binário `corretor-cego` existir no `PATH`, execute `corretor-cego prompt "<pedido>"` para gerar/validar os requisitos; se não existir, o próprio agente faz o refinamento usando este protocolo.

## 2. Template do Pedido

```markdown
[VISÃO] Uma frase concreta e sensorial do que será entregue e para quem.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. <requisito mais importante>
2. <segundo requisito>
3. <desempenho / robustez>
4. <tamanho / ergonomia>

RESTRIÇÕES (P0 — contratos inegociáveis)
- <o que nunca pode quebrar; determinismo e segurança>
- <dependências proibidas ou permitidas>
- <formato exato da entrega; sem alterar código fora do escopo>

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: <SO, hardware/runtime, resolução/concorrência>
- Orçamento: média <= X ms | P99 <= Y ms | máx <= Z ms | memória <= M | tamanho <= S

ESCOPO / CENA
- <itens concretos, observáveis e testáveis do produto>

INTERFACES / CONTROLES
- <entradas, comandos, endpoints, teclas ou argumentos e seus efeitos>

VERIFICAÇÃO
- Caixa-preta: <testes automatizados que exercitam cada entrada e conferem saída/efeito; em suites `tests/*.nim`, resolver caminhos via `currentSourcePath().parentDir()` ou `getAppDir()` para funcionar de qualquer diretório de trabalho>
- Crítico cego: subagente/revisor NOVO a cada rodada vendo SÓ evidências e referências.
- Desempenho: medição em tempo real informando média, P99, máximo e tamanho final.

PRONTO QUANDO
- Todas as verificações passarem, 0 defeitos críticos/graves e no máximo defeitos menores.
- Limite máximo de rodadas: <N> (se atingir o limite, parar e avisar que não está pronta).

ENTREGAS
- <artefatos finais, tamanho em bytes/KB e relatório com média, P99, máximo, custo, tempo, tentativas/rodadas, limites conhecidos e o que foi descartado>

AMBIENTE
- <ferramentas locais disponíveis>; guardar scripts, logs e pacotes de revisão em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: <estrutura, prioridades, método de verificação cega e critério de parada>
- Variável: <objeto/produto, referências visuais ou funcionais, máquina-alvo e metas numéricas>
```

## 3. Verificação Cega

- **Isolamento**: a cada rodada, crie um revisor ou subagente **novo** (sem histórico das rodadas anteriores). Ele recebe **somente** as evidências de caixa-preta (saídas, renders, logs, capturas, resultados de testes) e as referências. **Nunca** passe código-fonte (`src/`), raciocínio ou justificativas do autor.
- **Escala de severidade**:
  - **Crítico / Grave**: qualquer pessoa nota em 1 segundo que viola um contrato P0, não parece a referência ou não cumpre a visão.
  - **Médio**: percebe-se olhando ou testando com atenção.
  - **Menor**: só aparece na comparação detalhada lado a lado.
- **Ciclo**: o crítico devolve os defeitos concretos em ordem de prioridade. Corrija e repita com um novo crítico até restarem **0 críticos/graves** e nada acima de **menor**.
- **Registro obrigatório**: anote cada rodada em `trabalho/rodadas.md` (`Rodada N | Defeitos encontrados | Correções aplicadas | Severidade restante`).
- **Critério de parada**: declare o limite máximo de rodadas no início; se atingido sem zerar críticos/graves, encerre e informe honestamente que a tarefa não está pronta.

## 4. Cache de Prompt e Economia de Tokens

Todo envio ao crítico cego deve preservar o **KV-cache / Prompt Caching por prefixo exato**:
1. **Prefixo estrito `FIXO → VARIÁVEL`**: monte o pacote sempre em 3 blocos nessa ordem:
   - **Bloco 1 (fixo global)**: regras do papel do crítico, escala de severidade e formato da resposta.
   - **Bloco 2 (fixo do projeto)**: o pedido refinado (`VISÃO`, `P0`, `P1`, `VERIFICAÇÃO`) e referências fixas. **Não edite entre rodadas.**
   - Delimitador obrigatório: `--- INICIO DO BLOCO VARIAVEL (NAO CACHEADO) ---`
   - **Bloco 3 (variável, sempre no fim)**: número da rodada, logs e evidências da rodada atual. **Proibido** colocar data/hora ou `"Rodada N"` antes do delimitador.
2. **Cache entre críticos cegos novos**: como os Blocos 1 e 2 são idênticos byte a byte em todas as rodadas, um crítico cego **novo** na Rodada 2+ aproveita o cache criado na Rodada 1 sem contaminar o isolamento.
3. **Portão determinístico (Gate 0) e Nível 0**: antes de chamar um crítico cego (LLM), valide compilação, testes automatizados, exit codes e orçamento P1 localmente (`--gate fail` bloqueia com **custo zero**), e cheque `--cache-db` para não re-auditar par `(pedido, evidência)` idêntico.
4. **Executor com `mbvm slice-budget`**: quando `mbvm.exe` estiver disponível (ex.: `D:\projetos\mbvm-db\mbvm.exe`), o **Executor** usa `mbvm build` + `mbvm slice-budget` em vez de ler arquivos brutos inteiros. **Nunca** envie `.mbvm8k2` nem `src/` ao **Crítico Cego**.
5. **Evidências compactas e sessão estável**: limite evidências (~4 KB max por rodada), não edite regras globais nem alterne MCPs no meio da sessão, use modelo menor para validações mecânicas e use `/compact` em sessões longas. Use `avaliador/montar_pacote_cego.exe` quando disponível.

## 5. Medição, Limites e Biblioteca

- Nunca relate desempenho ou tamanho com adjetivos ("rápido", "leve", "pequeno").
- Informe sempre números medidos após a última edição: **média**, **P99**, **máximo**, **tamanho final**, **custo**, **tempo**, **tentativas/rodadas**, **limites conhecidos** e **o que foi descartado**.
- **Biblioteca**: todo pedido que funcionou deve ser salvo em `biblioteca/<nome>/README.md` usando o molde de 3 partes (`biblioteca/MODELO.md`: ferramenta, pedido inteiro + `FIXO × VARIÁVEL`, o que saiu).

## 6. Integração com a CLI (`corretor-cego`)

Quando `corretor-cego` estiver instalado no `PATH`:
- `corretor-cego prompt "<pedido>"` — refina o pedido inicial.
- `corretor-cego check <arquivo> [--pesquisa]` — pontua o pedido; com `--pesquisa`, mostra fontes do assunto sem mudar a nota.
- `corretor-cego refine <arquivo> [--pesquisa] [--out arquivo]` — refina pedido existente; com `--pesquisa`, anexa fontes como referência (não requisito).
- Pesquisa (`--pesquisa`/`pesquisa`): `--timeout-pesquisa <segundos>` é o teto total de espera de rede (1 a 120, padrão 45, dividido por todas as tentativas), com margem declarada de parede ≤ teto + 1 s para partida do processo/curl, parse, cache e impressão (medido: teto 3 s → 3.019 ms, teto 2 s → 2.024 ms); consulta vazia/só stopwords não busca; sem rede, `prompt` entrega o molde e `check`/`refine` mantêm nota/exit com aviso, `pesquisa`/`bundle`/`record` dão erro claro exit 1 sem gravar nada, e `status` é offline; cache de fontes corrompido vira miss e regrava, com tolerância de relógio de 5 min para `gravado_em` no futuro (+299 s aceito, +301 s miss); sem `--pesquisa`, o JSON de `check`/`refine` é o antigo, e `consulta_pesquisa`/`fontes`/`aviso_pesquisa` só aparecem com `--pesquisa`.
- `corretor-cego next` — inicia a rodada de melhoria.
- `corretor-cego bundle` — gera o pacote isolado de evidências sem `src/`.
- `corretor-cego record` — registra o veredito do auditor independente.
- `corretor-cego status` — confirma se a condição de parada (0 críticos) foi atingida.

Quando a CLI não estiver instalada, execute o mesmo ciclo manualmente seguindo as seções 2, 3, 4 e 5 e registrando em `trabalho/rodadas.md`.

## 7. Linguagem Padrão

- **Projetos novos e independentes**: use **Nim 2.2+** (`--mm:orc` ou `--mm:arc`, zero dependências externas), salvo pedido explícito do usuário por outra stack (ex.: WebGPU no navegador).
- **Projetos já existentes**: respeite a linguagem, o runtime e os padrões atuais do repositório.

## 8. Mini-Exemplo

Pedido vago: *"quero um jogo de corrida"* -> convertido antes de codificar:
- **VISÃO**: Jogo de corrida 3D no navegador com um Fiat Uno Mille EP 1996 azul-claro e escada de alumínio no teto, em circuito fechado de asfalto.
- **PRIORIDADES**: 1. Qualidade visual; 2. Fidelidade às fotos do carro; 3. FPS estável; 4. Tamanho da entrega.
- **RESTRIÇÕES (P0)**: WebGPU puro em um único `index.html` offline, zero bibliotecas 3D/física, zero assets externos, zero alocação por quadro.
- **ALVO (P1)**: 2560x1440 a 120 Hz; GPU média <= 11 ms, máx <= 16,7 ms durante volta de 60 s.
- **VERIFICAÇÃO / PRONTO QUANDO**: testes de controles + volta roteirizada + crítico visual cego (máx. 10 rodadas) com 0 graves.
- **FIXO × VARIÁVEL**: fixa a estrutura de prioridades, verificação cega e parada; variam o carro/cena, as referências, a máquina-alvo e o orçamento.

Para o exemplo completo e o estudo de caso, veja `pedidos/01-circuito.txt` e `biblioteca/uno-com-escada/README.md`.

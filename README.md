# Melhorador de Prompt — Protocolo Corretor Cego

**[Teste com três modelos locais e 72 respostas](resultados/ab-local/README.md)** — O consumo total caiu 10,66%. O placar estrito permaneceu em 6/36, mas uma resposta perdeu conteúdo correto após a otimização. O relatório inclui os prompts, respostas, custos e comandos de reprodução.

## Novidades 0.3.0

- **Pesquisa na internet:** `corretor-cego pesquisa "<consulta>" [--nivel rapida|profunda]` busca fontes reais sem chave; `bundle --pesquisa` anexa as fontes ao pacote do crítico e `prompt "<pedido>" --pesquisa` pré-preenche o ESCOPO com fato citado, como referência a confirmar (não requisito). Fontes ficam em **cache por 6 horas** (`--sem-cache-fontes` força rede): repetir o bundle com pesquisa caiu de ~11,4 s para ~5 ms no teste medido.
- **Termos vagos:** `prompt`, `check --explain` e `check --json` (`sugestoes_termos_vagos`) apontam palavra vaga (rápido, seguro, barato...) e sugerem a métrica concreta de cada uma, com uma lista única no avaliador. Sugestão é comentário: não infla a nota.
- **Placares medidos, sem exagero:** pesquisa profunda 9,83 contra 5,83 sem pesquisa (6 perguntas, juiz cego); A/B fora de Nim (planilha e roteiro de vídeo, n=3 pares cada) refinado venceu **6/6**; na execução real dos scripts, **7/8 contra 1/8** nos cenários — incluindo 1 defeito grave num script refinado, registrado nos relatórios em `casos/`.

## Otimizar tokens

Use **Otimizar tokens** para encurtar um pedido existente. **Refinar pedido** acrescenta critérios e pode aumentar o texto. Os dois modos mantêm o arquivo de entrada intacto.

No PowerShell, na raiz do projeto, compile os programas (tudo em Nim, zero dependências).

```powershell
nim c --mm:orc -d:release avaliador/avaliar_prompt.nim
nim c --mm:orc -d:release avaliador/tokens.nim
nim c --mm:orc -d:release avaliador/web.nim
./avaliador/tokens.exe casos/01-csv-resumo/pedido-refinado.md --otimizar
./avaliador/web.exe 18768
```

Abra [a interface local](http://127.0.0.1:18768/). O tokenizador pode baixar o vocabulário no primeiro uso. O texto fica local. A CLI devolve em JSON o texto em `refinado`, as notas e as contagens. A economia considera só o texto do pedido. Para usar o resultado em outro modelo, envie apenas o campo `refinado`.

Consulte [regras, resultados e limites](biblioteca/otimizacao-semantica/README.md). O [índice do estudo original](estudo-de-caso/README.md) reúne os experimentos anteriores.

## Pesquisar fontes na internet

```powershell
./bin/corretor-cego pesquisa "Nim programming language latest version" --max 5
./bin/corretor-cego pesquisa "consulta" --json --out fontes.json
./bin/corretor-cego bundle --pedido pedido.md --evidencia evidencia.txt --rodada 1 --pesquisa "consulta"
./bin/corretor-cego prompt "faca um Uno 94" --pesquisa --nivel profunda
```

Busca fontes reais sem chave de API (Bing RSS, via curl/wget do sistema) e devolve título, URL e trecho numerados, para citar como evidência no pedido ou no pacote do crítico cego. Fonte é evidência citada, não verdade: confira a URL antes de afirmar. Sem rede, o comando falha com erro claro e exit 1.

Pedido curto não precisa explicar o que já existe informação: `prompt "faca um Uno 94" --pesquisa` procura o assunto (sem valor, a consulta é o próprio pedido; `--pesquisa "consulta"` sobrescreve), pré-preenche o ESCOPO/CENA com um fato citado por fonte e anexa as fontes ao molde como **referência, não requisito** — as linhas `# Referencia a confirmar (nao e requisito)` são ignoradas pelo avaliador (molde pontua igual com e sem pesquisa: 37 = 37 no pedido medido), então número de fonte só vira requisito depois de confirmado e reescrito sem o prefixo, citando a URL; o que nenhuma fonte disser continua pergunta. As dicas de métrica dos termos vagos vêm junto. Fontes ficam em cache por 6 horas; `--sem-cache-fontes` força rede.

Parâmetros: `--nivel rapida|profunda` (profunda lê as páginas e soma Wikipedia/Wikidata, incluindo versão estável com data), `--mercado en-US|pt-BR`, `--max N`, `--json`, `--out arquivo`.

**Medição A/B (6 perguntas factuais, juiz cego 0–10):** só com snippet do Bing, respostas com pesquisa tiraram 6,00 contra 6,17 sem pesquisa (empate técnico). Com `--nivel profunda` (páginas lidas + Wikipedia/Wikidata), **9,83 contra 5,83** — a pesquisa vence onde a memória do modelo está desatualizada. Citações inventadas: 0.

**A/B fora de CLI Nim (casos 06/07, n=3 pares cada, juiz cego):** pedido refinado venceu 6/6 pares — automação de planilha 5,67 → 9,13 e roteiro de vídeo 6,77 → 9,43, graves 0 contra 6 e 1. Execução real do script do caso 06 confirmou os graves do braço vago e achou total errado de R$ 11.000 com valor inválido. Detalhes em [casos/AB-06-07-RESULTADO.md](casos/AB-06-07-RESULTADO.md) e [casos/AB-06-EXECUCAO.md](casos/AB-06-EXECUCAO.md).

## Experimente o refinador local

Na raiz do projeto, com Nim 2.4.2 e um compilador C, rode no PowerShell

```powershell
nim c --mm:orc -d:release avaliador/avaliar_prompt.nim
nim c --mm:orc -d:release avaliador/web.nim
./avaliador/avaliar_prompt.exe casos/01-csv-resumo/pedido-vago.txt --refinar --json
./avaliador/web.exe
```

Abra [127.0.0.1:18768](http://127.0.0.1:18768/), carregue o exemplo e clique em **Refinar pedido**. Encerre com Ctrl+C. Para outra porta, use `./avaliador/web.exe 18769`. O servidor aceita até 65.536 bytes por pedido e processa o texto em memória. Recompile o servidor depois de editar o HTML incorporado.

Sem `--json`, o refinador imprime o pedido e envia avisos para stderr. Sem `--refinar`, a CLI mantém a avaliação tradicional. O modo de refinamento preserva o texto original, acrescenta instruções de verificação e aponta termos que precisam de critérios. O código de saída 2 indica conflito e mantém o pedido intacto. O código 1 indica erro de entrada. Uma nota maior mede a estrutura segundo as regras do avaliador. Confira se o resultado atende à intenção antes de usá-lo.

Consulte o [guia com exemplos, integrações, testes e limites](biblioteca/refinador-local/README.md).

## Instalar a CLI e rodar os testes

Linux/macOS: `sh install.sh` instala `corretor-cego` em `~/.local/bin`. Windows (PowerShell): `./install.ps1` instala em `%USERPROFILE%\bin`. Os dois só precisam de Nim e um compilador C, sem dependências.

Para rodar as suítes (avaliador, cache e CLI) em qualquer sistema: `nimble test`. A CI roda o mesmo em Linux e Windows a cada push/PR.

**Um sistema completo em Nim 2.4.2 (`--mm:orc`, zero dependências externas) para transformar pedidos vagos em especificações verificáveis, auditar entregas às cegas e economizar tokens com arquitetura cache-first.**

---

## Por que este projeto existe

Em testes controlados, o mesmo modelo de IA que gera **erros silenciosos** com um pedido vago entrega **0 defeitos graves** quando recebe um pedido estruturado com prioridades, restrições negativas (`P0`), orçamento numérico (`P1`), verificação de caixa-preta e crítico cego independente.

> **Conclusão experimental ($n = 12$ pares, 24 binários em Nim 2.4.2):**  
> - **Pontuação objetiva (0–100):** `62,42` → **`98,08`** ($p = 0{,}000488$, Cohen's $d = 2{,}05$)  
> - **Casos surpresa (*held-out* fora do prompt):** `72,92%` → **`100,00%`** ($p = 0{,}015625$)  
> - **Defeitos graves (crítico cego):** `2,67` → **`0,00`** ($p = 0{,}000488$, **12/12 vitórias**)

---

## Como funciona o Protocolo (`v2`)

1. **Refine antes de codificar (máx. 1 pergunta):** converte pedidos vagos no template padrão ([PROTOCOLO-CEGO.md](protocolo/PROTOCOLO-CEGO.md)): `VISÃO`, `PRIORIDADES`, `RESTRIÇÕES (P0)`, `ALVO (P1)`, `ESCOPO`, `INTERFACES`, `VERIFICAÇÃO` (com testes independentes de diretório de trabalho), `PRONTO QUANDO`, `ENTREGAS`, `AMBIENTE` e `FIXO × VARIÁVEL`.
2. **Gate 0 determinístico:** compilação, testes automatizados (`std/unittest`), códigos de saída e orçamento P1 rodam localmente **antes** de chamar qualquer crítico de IA.
3. **Crítico cego isolado:** um revisor/subagente **novo** a cada rodada vê apenas evidências de caixa-preta (nunca código-fonte `src/` nem justificativas) e classifica defeitos em `grave`, `médio` e `menor` até zerar graves e médios.
4. **Cache-First em 3 níveis ([CACHE-E-TOKENS.md](protocolo/CACHE-E-TOKENS.md)):**
   - **Nível 0 (0 tokens):** Gate 0 (`exit=2`) + cache local de vereditos por hash (`--cache-db`, `exit=3` em `10,38 ms`).
   - **Nível 1 (Executor):** integração opcional com `mbvm slice-budget` reduzindo o contexto de código em **-99,8%** (`101.353 B` → `220 B` em `7,81 ms`).
   - **Nível 2 (Crítico Cego):** prefixo imutável `FIXO → VARIÁVEL` com truncamento UTF-8 seguro (`<= 4 KB`), mantendo **70,24%** em KV-cache entre rodadas (**-79,9%** / **-79,5%** de economia projetada no ciclo completo).

---

## Ferramentas em Nim (`avaliador/`)

Todas compilam com `nim c --mm:orc -d:release` sem dependências externas:

| Ferramenta | O que faz |
|---|---|
| [`avaliar_prompt.nim`](avaliador/avaliar_prompt.nim) | Avaliador estático de prompts (0–100 pts), caça a termos vagos, regra anti-inchaço (`> 12 KB`) e higiene de cache |
| [`testar_avaliador.nim`](avaliador/testar_avaliador.nim) | Sete pares, circuito e dois casos de pontuação artificial (17 testes) |
| [`corretor_cego.nim`](src/corretor_cego.nim) | CLI para criar, avaliar e auditar pedidos |
| [`montar_pacote_cego.nim`](avaliador/montar_pacote_cego.nim) | Monta pacotes `FIXO → VARIÁVEL` com normalização CRLF/LF, truncamento UTF-8 seguro, `--gate` e `--cache-db` |
| [`testar_cache.nim`](avaliador/testar_cache.nim) | Suíte de testes de invariância de prefixo, Gate 0, Nível 0, UTF-8 e `mbvm.exe` (**9/9 OK**) |
| [`medir_cache.nim`](avaliador/medir_cache.nim) e [`medir_mbvm_cache.nim`](avaliador/medir_mbvm_cache.nim) | Benchmarks de economia de tokens e integração com `mbvm-db` |
| [`harness_cientifico.nim`](avaliador/harness_cientifico.nim) e [`estatistica.nim`](avaliador/estatistica.nim) | Harness duplo-cego e análise estatística exata (teste de sinais, Wilcoxon exato, IC 95%, Cohen's $d$) |

### Como compilar e rodar

```powershell
nim c --mm:orc -d:release -o:avaliador/avaliar_prompt.exe avaliador/avaliar_prompt.nim
nim c --mm:orc -d:release -o:avaliador/testar_avaliador.exe avaliador/testar_avaliador.nim
.\avaliador\testar_avaliador.exe

nim c --mm:orc -d:release -o:avaliador/montar_pacote_cego.exe avaliador/montar_pacote_cego.nim
nim c --mm:orc -d:release -o:avaliador/testar_cache.exe avaliador/testar_cache.nim
.\avaliador\testar_cache.exe
```

---

## Estrutura do Repositório

- [`protocolo/`](protocolo/): especificação canônica ([`PROTOCOLO-CEGO.md`](protocolo/PROTOCOLO-CEGO.md)), tese ([`O-PROMPT-VALE-MAIS.md`](protocolo/O-PROMPT-VALE-MAIS.md)), guia de cache ([`CACHE-E-TOKENS.md`](protocolo/CACHE-E-TOKENS.md)) e regra pronta para Cursor ([`cursor-user-rules.txt`](protocolo/cursor-user-rules.txt)).
- [`casos/`](casos/) contém sete pares de pedidos vagos e refinados, incluindo automação em Python e roteiro de vídeo.
- [`biblioteca/`](biblioteca/): molde reutilizável ([`MODELO.md`](biblioteca/MODELO.md)) e estudo de caso [`uno-com-escada`](biblioteca/uno-com-escada/README.md).
- [`AGENTS.md`](AGENTS.md), [`GEMINI.md`](GEMINI.md) e [`.cursor/rules/protocolo-cego.mdc`](.cursor/rules/protocolo-cego.mdc): regras ativas para Antigravity, OpenCode e Cursor.

---

## Origem e Estudo de Caso (`uno-com-escada`)

O molde original deste protocolo nasceu do experimento [Uno com escada](https://github.com/viktorkav/uno-com-escada) (ViktorKav), no qual o mesmo pedido em [`pedidos/`](pedidos/) foi entregue a três modelos (Fable 5.2, Opus 5.5 e GPT-6.2 Astra) e também implementado em Nim ([`nim/`](nim/)). As pastas [`fable/`](fable/), [`opus/`](opus/), [`astra/`](astra/) e [`nim/`](nim/) foram preservadas intactas como referência histórica do estudo de caso.

---

## Licença

Consulte [`LICENSE.md`](LICENSE.md).

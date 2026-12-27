# Melhorador de Prompt — Protocolo Corretor Cego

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

**Um sistema completo em Nim 2.4.2 (`--mm:orc`, zero dependências externas) para transformar pedidos vagos em especificações verificáveis, auditar entregas às cegas e economizar tokens com arquitetura cache-first.**

---

## Comece em 2 minutos

Requer Nim >= 2.2. Instale a CLI `corretor-cego` (Linux/macOS: `sh install.sh`; Windows: `.\install.ps1`; ou `nimble install` neste repositório) e use:

```bash
corretor-cego prompt "faz um app de tarefas" --out pedido-refinado.md  # gera o molde
# preencha os trechos <...> (ou peca ao seu agente, seguindo o protocolo)
corretor-cego check pedido-refinado.md        # nota 0-100; exit 1 se reprovar
corretor-cego bundle --pedido pedido-refinado.md --evidencia evidencias.md --rodada 1 --out pacote.md
corretor-cego record --pedido pedido-refinado.md --evidencia evidencias.md --rodada 1 --veredito "graves=0 medios=0 menores=1 APROVADA"
corretor-cego status                          # exit 0 quando a ultima rodada aprovou
corretor-cego next                            # numero da proxima rodada
```

A CLI é determinística e offline (zero dependências, sem LLM): ela gera o molde, pontua, monta o pacote cego cacheável e registra os vereditos. Quem preenche o refinamento é você ou o seu agente seguindo o [protocolo](protocolo/PROTOCOLO-CEGO.md) — copie o [`AGENTS.md`](AGENTS.md) ou a regra do Cursor para o seu projeto e o agente passa a refinar antes de codar.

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
| [`src/corretor_cego.nim`](src/corretor_cego.nim) | **CLI única `corretor-cego`** (`prompt`/`check`/`bundle`/`record`/`next`/`status`), reusando o avaliador e o montador abaixo |
| [`avaliar_prompt.nim`](avaliador/avaliar_prompt.nim) | Avaliador estático de prompts (0–100 pts) **anti-gaming**: seção só pontua com conteúdo próprio (sem placeholder de molde), métrica só conta ancorada em ALVO/VERIFICAÇÃO/PRONTO ou com comparador, texto repetitivo penaliza; mais caça a termos vagos, regra anti-inchaço (`> 12 KB`) e higiene de cache |
| [`testar_avaliador.nim`](avaliador/testar_avaliador.nim) | Suíte de regressão nos 5 casos vagos vs refinados + `pedidos/01-circuito.txt` + 2 armadilhas anti-gaming (seções vazias com números soltos e molde não preenchido, ambas < 50) (**17/17 OK**) |
| [`montar_pacote_cego.nim`](avaliador/montar_pacote_cego.nim) | Monta pacotes `FIXO → VARIÁVEL` com normalização CRLF/LF, truncamento UTF-8 seguro, `--gate` e `--cache-db` |
| [`testar_cache.nim`](avaliador/testar_cache.nim) | Suíte de testes de invariância de prefixo, Gate 0, Nível 0, UTF-8 e `mbvm.exe` (**9/9 OK**) |
| [`testar_cli.nim`](avaliador/testar_cli.nim) | Suíte de caixa-preta da CLI: ciclo `prompt → check → bundle → record → status → next`, Gate 0 e cache (**5/5 OK**) |
| [`medir_cache.nim`](avaliador/medir_cache.nim) e [`medir_mbvm_cache.nim`](avaliador/medir_mbvm_cache.nim) | Benchmarks de economia de tokens e integração com `mbvm-db` |
| [`harness_cientifico.nim`](avaliador/harness_cientifico.nim) e [`estatistica.nim`](avaliador/estatistica.nim) | Harness duplo-cego e análise estatística exata (teste de sinais, Wilcoxon exato, IC 95%, Cohen's $d$) |

### Como compilar e rodar os testes

Um comando, Linux e Windows (CI roda os dois a cada push/PR):

```bash
nimble test   # compila as ferramentas em bin/ e roda as 3 suítes
```

Ou compile uma ferramenta só: `nim c --mm:orc -d:release -o:bin/corretor-cego src/corretor_cego.nim`.

---

## Estrutura do Repositório

- [`protocolo/`](protocolo/): especificação canônica ([`PROTOCOLO-CEGO.md`](protocolo/PROTOCOLO-CEGO.md)), tese ([`O-PROMPT-VALE-MAIS.md`](protocolo/O-PROMPT-VALE-MAIS.md)), guia de cache ([`CACHE-E-TOKENS.md`](protocolo/CACHE-E-TOKENS.md)) e regra pronta para Cursor ([`cursor-user-rules.txt`](protocolo/cursor-user-rules.txt)).
- [`casos/`](casos/): suíte fixa de benchmark com 7 casos (`01-csv-resumo` a `07-roteiro-video-produto`, incluindo automação em Python e roteiro de vídeo sem código), cada um com `pedido-vago.txt` e `pedido-refinado.md` (`100/100`).
- [`biblioteca/`](biblioteca/): molde reutilizável ([`MODELO.md`](biblioteca/MODELO.md)) e estudo de caso [`uno-com-escada`](biblioteca/uno-com-escada/README.md).
- [`AGENTS.md`](AGENTS.md), [`GEMINI.md`](GEMINI.md) e [`.cursor/rules/protocolo-cego.mdc`](.cursor/rules/protocolo-cego.mdc): regras ativas para Antigravity, OpenCode e Cursor.

---

## Origem e Estudo de Caso (`uno-com-escada`)

O molde original deste protocolo nasceu do experimento [Uno com escada](https://github.com/viktorkav/uno-com-escada) (ViktorKav), no qual o mesmo pedido em [`pedidos/`](pedidos/) foi entregue a três modelos (Fable 5.2, Opus 5.5 e GPT-6.2 Astra) e também implementado em Nim ([`nim/`](nim/)). As pastas [`fable/`](fable/), [`opus/`](opus/), [`astra/`](astra/) e [`nim/`](nim/) foram preservadas intactas como referência histórica do estudo de caso — o índice em [`estudo-de-caso/`](estudo-de-caso/README.md) explica o que é cada uma e separa o estudo do produto (protocolo + CLI em `protocolo/`, `src/` e `avaliador/`).

---

## Licença

Consulte [`LICENSE.md`](LICENSE.md).

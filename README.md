# Melhorador de Prompt — Protocolo Corretor Cego

**[Teste com três modelos locais e 72 respostas](resultados/ab-local/README.md)** — O consumo total caiu 10,66%. O placar estrito permaneceu em 6/36, mas uma resposta perdeu conteúdo correto após a otimização. O relatório inclui os prompts, respostas, custos e comandos de reprodução.

## Novidades 0.3.0

- **Pesquisa na internet:** `corretor-cego pesquisa "<consulta>" [--nivel rapida|profunda]` busca fontes reais sem chave; `bundle --pesquisa` anexa as fontes ao pacote do crítico e `prompt "<pedido>" --pesquisa` pré-preenche o ESCOPO com fato citado, como referência a confirmar (não requisito). Fontes ficam em **cache por 6 horas** (`--sem-cache-fontes` força rede): repetir o bundle com pesquisa caiu de ~11,4 s para ~5 ms no teste medido.
- **Um passo só:** `corretor-cego melhorar "faca um Uno 94 rapido"` gera o molde, pesquisa o assunto, põe fato citado no ESCOPO, sugere a métrica do termo vago e imprime no fim a nota do molde e o que falta preencher; sem rede, molde com aviso e exit 0. O mesmo melhorar está na **web local** (botão **Melhorar pedido curto**, rota `POST /melhorar`): mesmo núcleo da CLI, teto de tempo e cache de fontes, nível rápida/profunda e caixa para desligar a pesquisa; sem rede, molde com aviso na tela.
- **Termos vagos:** `prompt`, `check --explain` e `check --json` (`sugestoes_termos_vagos`) apontam palavra vaga (rápido, seguro, barato...) e sugerem a métrica concreta de cada uma, com uma lista única no avaliador. Sugestão é comentário: não infla a nota.
- **Check mais rápido, mesma saída:** o perfil mostrou `unicode.toLower` com 56% do tempo de avaliar um pedido (181 chamadas, ~27 mil caracteres rebaixados para um pedido de 2,9 KB). A troca por uma versão rápida com o mesmo resultado (equivalência provada no BMP inteiro, astral amostrado e UTF-8 inválido) derrubou a avaliação de 1.228 µs para 520 µs (−58%) e o `check` de parede de 2,92 ms para 2,16 ms de média (n=50, Linux/Nim 2.4.4), com stdout/stderr/exit e arquivo do bundle idênticos byte a byte nos 5 casos medidos (check, check --json, bundle, bundle com pesquisa do cache, prompt molde).
- **Placares medidos, sem exagero:** pesquisa profunda 9,83 contra 5,83 sem pesquisa (6 perguntas, juiz cego); A/B fora de Nim (planilha e roteiro de vídeo, n=3 pares cada) refinado venceu **6/6**; na execução real dos scripts, **7/8 contra 1/8** nos cenários — incluindo 1 defeito grave num script refinado, registrado nos relatórios em `casos/`.
- **Robustez de uso real:** opção desconhecida com typo (`--outt`, `--gatee pass`, `--rodadass`) e argumento a mais (`check bom.md outro.md`) agora são erro exit 1 nomeando a opção, nunca ignorados em silêncio — antes `--outt x.md` saía 0 sem gravar nada e `--gatee` pulava o gate. `prompt ""`/só espaços/fora de UTF-8 é erro exit 1 igual ao `melhorar`, e número inválido/fora da faixa (`--min abc`/`101`/`-5`, `--max 0`, `--rodada abc`) erra claro antes de qualquer rede, sem "invalid integer" em inglês. Evidência e limites em [casos/CICLO-25-ROBUSTEZ-USO-REAL.md](casos/CICLO-25-ROBUSTEZ-USO-REAL.md).
- **Robustez da web local:** bateria hostil contra a web (corpo gigante, UTF-8 inválido, método errado, rota inexistente, parâmetro fora da faixa) achou e corrigiu: `/otimizar` vazio/fora de UTF-8 é 400 claro (antes 500 genérico sem o binário irmão ao lado, e o 500 agora diz a causa); corpo até 1 MB refina na web (antes acima de 64 KB a conexão cortava sem resposta e a página travava os botões); `mercado=--`/`a-` e parâmetro desconhecido, duplicado ou sem `=` no `/melhorar` são 400 nomeando o problema, nunca ignorados; método errado em rota conhecida é 405 com `Allow` e rota desconhecida é 404, os dois com JSON de erro (antes 404 vazio para tudo). Evidência e limites em [casos/CICLO-26-ROBUSTEZ-WEB.md](casos/CICLO-26-ROBUSTEZ-WEB.md).
- **Cache e concorrência:** duas CLI/web ao mesmo tempo não corrompem o cache de fontes (escrita atômica com temporário único, sem `.tmp` órfão quando a gravação falha) e miss não apaga mais o cache expirado (nem o fresco que outra CLI acabou de gravar); 20 `record` simultâneos na mesma chave gravam um veredito só (trava entre processos, antes eram 20 duplicados) e `--rodadas` impossível falha antes de gravar o veredito; `--out` em pasta somente-leitura/diretório é erro exit 1 nomeando o `--out`, sem truncar o arquivo anterior; o teto `--timeout-pesquisa` segue o relógio monotônico (pulo do relógio do sistema não estica a espera) e o limite do TTL é exato (6 h é hit, 6 h + epsilon é miss). Evidência e limites em [casos/CICLO-27-CACHE-CONCORRENCIA.md](casos/CICLO-27-CACHE-CONCORRENCIA.md).
- **Vocabulário BPE e pipe quebrado:** o vocabulário do contador de tokens só é aceito inteiro e exato (199.998 ranks do o200k_base): truncado mesmo a 90%, linha inválida ou rank duplicado é erro claro nomeando arquivo e linha, nunca contagem errada em silêncio; cache corrompido se cura baixando de novo (o download é validado antes de substituir, lixo não envenena o cache) e `CORRETOR_CEGO_O200K` apontando para diretório/inexistente erra sem baixar nem criar pasta. Saída para pipe fechado pelo consumidor (`| head`) sai com código **141** sem stack trace (antes exit 0 truncado ou exit 1 com erro perdido no pipe), sem desfazer arquivo já gravado com `--out`. Evidência e limites em [casos/CICLO-28-BPE-SIGPIPE.md](casos/CICLO-28-BPE-SIGPIPE.md). O ciclo 29 estendeu o 141 aos demais binários (`montar_pacote_cego`, `resumir_ab`, `ab_modelos`, `estatistica`, harness/medidores e a web, que não serve mais às cegas se o pipe da URL nasceu fechado), incluindo stderr fechado sozinho, que antes saía com o código normal e a mensagem engolida. Evidência em [casos/CICLO-29-SIGPIPE-RESTANTE.md](casos/CICLO-29-SIGPIPE-RESTANTE.md).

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

Abra [a interface local](http://127.0.0.1:18768/). O tokenizador pode baixar o vocabulário no primeiro uso. Refinar/otimizar ficam locais; o **Melhorar pedido curto** pesquisa o assunto na internet (consulta sai para Bing/DuckDuckGo/Wikipedia, cache de 6 h) salvo se você desligar a caixa "pesquisar o assunto". A CLI devolve em JSON o texto em `refinado`, as notas e as contagens. A economia considera só o texto do pedido. Para usar o resultado em outro modelo, envie apenas o campo `refinado` (no melhorar, o campo `molde`).

Consulte [regras, resultados e limites](biblioteca/otimizacao-semantica/README.md). O [índice do estudo original](estudo-de-caso/README.md) reúne os experimentos anteriores.

## Pesquisar fontes na internet

```powershell
./bin/corretor-cego pesquisa "Nim programming language latest version" --max 5
./bin/corretor-cego pesquisa "consulta" --json --out fontes.json
./bin/corretor-cego bundle --pedido pedido.md --evidencia evidencia.txt --rodada 1 --pesquisa "consulta"
./bin/corretor-cego prompt "faca um Uno 94" --pesquisa --nivel profunda
./bin/corretor-cego melhorar "faca um Uno 94 rapido"
./bin/corretor-cego check pedido.md --pesquisa --nivel profunda
./bin/corretor-cego refine pedido.md --pesquisa --out pedido-refinado.md
```

Busca fontes reais sem chave de API (Bing RSS, com DuckDuckGo lite de segunda fonte quando o Bing nao cobre o assunto, via curl/wget do sistema) e devolve título, URL e trecho numerados, para citar como evidência no pedido ou no pacote do crítico cego. Fonte é evidência citada, não verdade: confira a URL antes de afirmar. Sem rede, `pesquisa`/`bundle`/`record` falham com erro claro e exit 1; `prompt` entrega o molde com aviso e `check`/`refine` mantêm nota e código de saída. A espera total tem teto: `--timeout-pesquisa <segundos>` (1 a 120, padrão 45) é dividido por todas as tentativas (curl→wget, outro mercado, páginas do nível profunda, Wikipedia), então retry não multiplica a espera — com teto de 3 s e fonte travada, a pesquisa profunda parou em 3.019 ms medidos. O teto limita a espera de rede; o tempo de parede do processo soma partida do CLI/curl, parse, gravar cache e imprimir, com margem declarada de **parede ≤ teto + 1 s** (medido: 3.019 ms = 3.000 + 19 ms e 2.024 ms = 2.000 + 24 ms com teto de 2 s). Consulta vazia ou só stopwords ("faca um", "de a o") não busca lixo: aviso no `prompt`/`check`/`refine`, erro claro nos demais. Cache de fontes corrompido (JSON inválido/truncado, estrutura errada, timestamp no futuro além da tolerância) vira miss sem crash e é regravado quando a busca traz fonte; `gravado_em` até **5 min no futuro** é aceito como folga de relógio entre máquinas (fronteira testada: +299 s lê, +301 s é miss).

No `bundle`, a evidência tem limite de 4096 bytes (`--max-evidencia <bytes>` ou o alias `--evidencia-max <bytes>`). Se cortar, o pacote avisa explicitamente quantos bytes ficaram de fora (`evidencia truncada: cortados X de Y bytes (limite Z)`), o `--json-stats` traz `evidencia_bytes`/`evidencia_cortados`/`evidencia_max` e o terminal repete o aviso — limite no fim da evidência não some em silêncio. Efeito na `audit_key`: ela é o hash do prefixo + evidência como mostrada (marcador incluído); evidência que cabe mantém a chave de sempre, evidência cortada muda a chave uma vez em relação ao marcador antigo (cache miss único, pois o crítico vê texto diferente) e mudar o limite também muda a chave. Placeholder de uma palavra minúscula solta (`<valor>`, `<arquivo>` sem crases) conta como pendência no `melhorar`/`check`/`check --json`; tag HTML comum (`<br>`, `<div>`), comparador (`<=`) e `<arquivo>` entre crases não contam.

Pedido curto não precisa explicar o que já existe informação: `prompt "faca um Uno 94" --pesquisa` procura o assunto (sem valor, a consulta é o próprio pedido; `--pesquisa "consulta"` sobrescreve), pré-preenche o ESCOPO/CENA com um fato citado por fonte e anexa as fontes ao molde como **referência, não requisito** — as linhas `# Referencia a confirmar (nao e requisito)` são ignoradas pelo avaliador (molde pontua igual com e sem pesquisa: 29 = 29 no pedido medido), então número de fonte só vira requisito depois de confirmado e reescrito sem o prefixo, citando a URL; o que nenhuma fonte disser continua pergunta. As dicas de métrica dos termos vagos vêm junto. Fonte só entra no ESCOPO/referências casando termo do assunto: número sozinho e termo genérico ("plano" em "Plano, Texas" para "aquário 40 litros pra betta") não contam como cobertura, o termo raro depois de número+unidade ("betta") não cai da consulta nem das parciais da Wikipedia, e o mesmo domínio não repete (fica a melhor fonte dele). Fontes ficam em cache por 6 horas; `--sem-cache-fontes` força rede.

Rigor proporcional ao risco (`prompt`/`melhorar --rigor leve|padrao|autonomo`, padrão `padrao` = molde completo de sempre, byte a byte): `leve` gera molde curto para pedido simples e reversível (`VISAO`, `ALVO` com número no lugar do adjetivo, `VERIFICACAO`, `PRONTO QUANDO`, `CORTE/NAO-OBJETIVOS` em 1 linha; com pesquisa, no máximo 1 fato citado curto em 1 linha, sem seção ESCOPO nem lista completa de referências; a saída total do leve — consulta, molde sem linhas em branco, fato, dicas em 1 linha, aviso e resumo enxuto — cabe em 20 linhas) e o marcador `RIGOR: leve` na 1ª linha faz o `check` avaliar só por essas 5 partes; `autonomo` gera o molde completo + `ORCAMENTO` (teto de rodadas padrão 3, teto de custo/tempo a preencher, parada no teto ou após 2 rodadas sem melhorar o pior item reportando não-pronto, prioridade em conflito e corte explícitos), cobrado pelo `check` como grave se incompleto. Sem marcador, o `check` é o de sempre; `--rigor` inválido é erro exit 1 sem molde.

Um passo só para pedido curto: `melhorar "<pedido curto>" [--nivel rapida|profunda] [--rigor leve|padrao|autonomo] [--out arquivo] [--mercado en-US] [--max 5] [--sem-cache-fontes] [--timeout-pesquisa N]` gera o molde, pesquisa o assunto (o adjetivo vago sai da consulta e vira dica: "faca um Uno 94 rapido" pesquisa "Uno 94" e sugere a métrica do "rapido"), pré-preenche o ESCOPO com fatos citados como referência, anexa as dicas de métrica dos termos vagos e imprime no fim um resumo com a nota do molde ainda sem preencher — componentes e penalidades explícitas, cuja conta fecha (componentes − penalidades = nota) — e o que falta preencher (quantidade e lista dos placeholders `<...>`, na mesma contagem do avaliador/`check`, e seções sem conteúdo). `--mercado`/`--max` são os da pesquisa (mercado da busca e teto de fontes). Nada é inventado: fato é referência a confirmar, métrica é sugestão e placeholder continua pergunta — a nota do molde com pesquisa é a mesma sem pesquisa. Sem rede ou sem fonte do assunto, entrega o molde com aviso e exit 0; `--nivel`/`--timeout-pesquisa` inválido é erro exit 1. Com `--out`, o arquivo guarda só o molde pesquisado e nota/pendências vão para o terminal. Uso real medido (`melhorar "faca um Uno 94 rapido" --sem-cache-fontes`, nível rápida): 4.794 ms, 1 fonte citada com o fato de 1994 no ESCOPO (Wikipedia pt), dica de métrica do "rapido", nota do molde 24/100 (Estrutura 4 + Verificabilidade 15 + Anti-vagueza 20 − penalidade de placeholders 15) e 13 placeholders listados, iguais aos 13 do `check --json`; repetindo com cache, 6 ms e saída idêntica.

Pedido com termo específico ganha fato específico no ESCOPO: em "Uno 94" e "bicicleta aro 29", o fato citado prefere a frase que menciona o termo (1994; aro 29/29 polegadas), inclusive depois do corte de 240 caracteres — antes saía a definição genérica da Wikipedia (Uno lançado em 1983; roda sem tamanho). Se nenhuma fonte trouxer a frase, roda **1 busca complementar** com consulta específica ("Fiat Uno 1994 ficha tecnica", com a marca vinda do título da Wikipedia já achada; "bicicleta aro 29 polegadas") mais o texto completo do artigo da Wikipedia, dividindo o mesmo `--timeout-pesquisa` e com cache próprio de 6h (inclusive negativo: não achou, não repete a rede na janela). Sem achar, o fato genérico fica marcado como referência com o limite registrado no ESCOPO, sem inventar ano/aro. Uso real medido (`prompt --pesquisa --nivel profunda --sem-cache-fontes`, teto 45 s): Uno 94 em 5.898 ms com ESCOPO "Em 1994, a primazia do turbo..." (Wikipedia pt) e bicicleta aro 29 em 15.114 ms com "As rodas de 29 polegadas, que se ajustam ao regular de roda das populares 700C (diâmetro ISO-622 mm)..." (Wikipedia pt); repetindo com cache, 5 ms e 13 ms.

Pedido que já existe também pesquisa: `check pedido.md --pesquisa` mostra as fontes do assunto ao lado da nota, sem mudar nota nem código de saída (`--json` ganha `consulta_pesquisa` e `fontes`), e `refine pedido.md --pesquisa --out pedido-refinado.md` refina o pedido e anexa as fontes como referência ignorada pelo avaliador (nota, métricas e placeholders iguais aos do refinado sem pesquisa). Nos dois, sem valor a consulta sai da VISÃO do pedido; `--pesquisa "consulta"` sobrescreve. Sem fonte do assunto ou sem rede, sai aviso claro e o comando segue normal.

Parâmetros: `--nivel rapida|profunda` (profunda lê as páginas e soma Wikipedia/Wikidata, incluindo versão estável com data), `--mercado en-US|pt-BR`, `--max N`, `--json`, `--out arquivo`, `--timeout-pesquisa <segundos>` (teto total de espera, 1 a 120, padrão 45).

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

Abra [127.0.0.1:18768](http://127.0.0.1:18768/), carregue o exemplo e clique em **Refinar pedido** — ou carregue o **Exemplo curto** ("faça um Uno 94 rápido") e clique em **Melhorar pedido curto**: a tela mostra o molde com o fato citado no ESCOPO, as fontes, a dica de métrica do termo vago, a nota do molde ainda sem preencher e os placeholders que faltam (nível rápida/profunda no seletor; desmarque "pesquisar o assunto" para gerar só o molde, sem rede). Encerre com Ctrl+C. Para outra porta, use `./avaliador/web.exe 18769`. O servidor aceita até 65.536 bytes por pedido, escuta só em 127.0.0.1 e exige Host/Origin locais e o cabeçalho `X-Prompt: 1` nos POSTs. Durante a pesquisa ele espera até o teto (45 s padrão; com cache é milissegundo) — é ferramenta local de um usuário só. Recompile o servidor depois de editar o HTML incorporado.

Sem `--json`, o refinador imprime o pedido e envia avisos para stderr. Sem `--refinar`, a CLI mantém a avaliação tradicional. O modo de refinamento preserva o texto original, acrescenta instruções de verificação e aponta termos que precisam de critérios. O código de saída 2 indica conflito e mantém o pedido intacto. O código 1 indica erro de entrada. Uma nota maior mede a estrutura segundo as regras do avaliador. Confira se o resultado atende à intenção antes de usá-lo.

Consulte o [guia com exemplos, integrações, testes e limites](biblioteca/refinador-local/README.md).

## Instalar a CLI e rodar os testes

Linux/macOS: `sh install.sh` instala `corretor-cego` em `~/.local/bin`. Windows (PowerShell): `./install.ps1` instala o executável único `%USERPROFILE%\bin\corretor-cego.exe`, sempre com o mesmo nome e caminho (atualiza no lugar, sem v2/v3; se a compilação falhar, o script para com erro em vez de rodar um exe velho). Os dois só precisam de Nim e um compilador C, sem dependências.

No Windows, o `corretor-cego.exe` é um arquivo só (só usa DLLs do próprio Windows), lê os argumentos e imprime no console em UTF-8 (acento no pedido e na tela), guarda o cache em `%LOCALAPPDATA%\corretor-cego` (fontes em `fontes\`) e usa o `curl.exe` que já vem no Windows 10+ para a pesquisa; sem curl/rede, o `melhorar` entrega o molde com aviso claro e exit 0. Para gerar o exe a partir do Linux (cross-compile com mingw-w64, mesmas flags do projeto):

```sh
nim c --mm:orc -d:release --hints:off --warnings:off --os:windows --cpu:amd64 \
  --gcc.exe:x86_64-w64-mingw32-gcc --gcc.linkerexe:x86_64-w64-mingw32-gcc \
  -o:bin/corretor-cego.exe src/corretor_cego.nim
```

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

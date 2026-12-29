# Changelog

## 0.3.0

- Pesquisa na internet em Nim puro: `corretor-cego pesquisa "<consulta>" [--max N] [--nivel rapida|profunda] [--json] [--out arquivo]` busca fontes reais (Bing RSS, sem chave, via curl/wget do sistema) e devolve Markdown numerado com título, URL e trecho, ou JSON. Nível profunda lê as páginas e soma Wikipedia/Wikidata. Parser testado sem rede; busca real fora da CI.
- `bundle --pesquisa "<consulta>"` anexa as fontes como evidência no pacote cego, inclusive Wikipedia/Wikidata no nível profunda; a chave de cache do bundle inclui as fontes (fontes diferentes não dão cache hit falso) e `record --pesquisa` deriva a chave sem precisar de `--audit-key`.
- Cache de fontes por consulta+nível+mercado+max com TTL de 6h (`--sem-cache-fontes` força rede): repetir bundle com pesquisa profunda caiu de ~11,4 s para ~5 ms no teste medido.
- `prompt "<pedido curto>" --pesquisa` procura o assunto, pré-preenche ESCOPO/CENA com um fato citado por fonte e anexa as fontes ao molde em linhas `# Referencia a confirmar (nao e requisito)`, que o avaliador ignora (molde pontua igual com e sem pesquisa: 37 = 37, métricas ancoradas 1 = 1, placeholders 9 = 9 no pedido medido; confirmar o fato e reescrever sem o prefixo é o que faz a seção pontuar).
- Termos vagos unificados: lista única no avaliador (seguro/barato/fácil/confiável/rápida/otimizada agora pontuam, com plurais); `prompt`, `check --explain` e `check --json` (`sugestoes_termos_vagos`) sugerem a mesma métrica por termo. `refine` anexa as sugestões como comentários `# Sugestao (nao e requisito)`, sem inflar a nota.
- Medições registradas: pesquisa profunda 9,83 vs 5,83 sem pesquisa (6 perguntas, juiz cego); A/B dos casos 06/07 (n=3 pares cada, juiz cego) refinado 6/6 — 9,13 vs 5,67 e 9,43 vs 6,77, graves 0 contra 6 e 1; execução real dos scripts 7/8 vs 1/8, com 1 defeito grave refinado registrado; roteiros do caso 07 nos 3 pares: critérios plenos vago 8/24, refinado 20/24. Desenho pré-registrado em `casos/AB-06-07-DESENHO.md`; relatórios em `casos/AB-06-07-RESULTADO.md`, `casos/AB-06-EXECUCAO.md`, `casos/AB-07-EXECUCAO.md` e `casos/TRES-HORAS-2026-12-28.md`. Smoke test next/status com 2 rodadas e teste de `--sem-cache-fontes` sem rede incluídos nas suítes.

## 0.2.0

- Tudo em Nim: tokens/BPE o200k_base próprio, testes, A/B de modelos e resumo migrados do Python; zero arquivos `.py` e CI sem Python.
- `check` aceita stdin (`check -`) e `--explain` (seções com/sem conteúdo, métricas, placeholders).
- Avaliador reconhece mais unidades de métrica ancorada: tokens, arquivos, testes, casos, chamadas, itens, requisições, minutos, horas, defeitos, pontos, usuários.
- `status` aceita veredito APROVADO; `refine` não duplica seção existente; sinais de qualidade para pedido concreto sem template.

## 0.1.0

- CLI `corretor-cego` (prompt/check/bundle/record/next/status), avaliador anti-gaming, instaladores e CI Ubuntu/Windows.

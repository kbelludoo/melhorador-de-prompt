# Changelog

## Unreleased

- `prompt "<pedido>" --pesquisa` pre-preenche ESCOPO/CENA com um fato citado por fonte (trecho, titulo e URL) em linhas `# Referencia a confirmar (nao e requisito)`, que o avaliador ignora: molde com e sem pesquisa pontua igual (37 = 37, metricas ancoradas 1 = 1, placeholders 9 = 9 no pedido curto medido). Confirmar o fato e reescrever sem o prefixo e o que faz a secao pontuar.
- `prompt "<pedido curto>" --pesquisa [--nivel rapida|profunda]` procura o assunto e anexa as fontes ao molde como referencia (nao requisito), junto das dicas de metrica dos termos vagos; sem valor, a consulta e o proprio pedido. Reusa cache de fontes TTL 6h.

- Medicao dos roteiros do caso 07 nos 3 pares (criterios plenos: vago 8/24, refinado 20/24; cena do preco apertada nos 3 refinados) e relatorio consolidado das 3 horas em `casos/TRES-HORAS-2026-12-28.md`.

- A/B executado dos casos 06/07 (n=3 pares por caso, juiz cego): refinado 9,13 vs vago 5,67 (planilha) e 9,43 vs 6,77 (video), graves 0 contra 6 e 1; resultado e limites em `casos/AB-06-07-RESULTADO.md`, entregas em `resultados/ab-06-07/`.
- `refine` anexa sugestoes de metrica como comentarios `# Sugestao (nao e requisito)` no molde refinado; comentario nao conta como metrica ancorada (sem inflar a nota).

- `check --json` inclui `sugestoes_termos_vagos` (termo + metrica sugerida) sem remover campos; desenho do A/B executado dos casos 06/07 registrado em `casos/AB-06-07-DESENHO.md` (parte deterministica medida, parte com modelo pre-registrada).

- Termos vagos unificados: lista unica no avaliador (seguro/barato/facil/confiavel/rapida/otimizada agora pontuam); prompt e check --explain sugerem a mesma metrica por termo.

- `prompt "<pedido vago>"` aponta termos vagos detectados (rápido, robusto, seguro...) e sugere métrica concreta por termo, sem alterar o molde. Smoke test next/status com 2 rodadas e teste de `--sem-cache-fontes` sem rede.

- Chave de cache do `bundle` agora inclui as fontes de pesquisa (fontes diferentes nao dao cache hit falso); `record --audit-key` grava o veredito na chave efetiva impressa pelo bundle. `bundle --pesquisa --nivel profunda` tambem anexa Wikipedia/Wikidata, igual ao comando `pesquisa`.
- Versao 0.3.0 (pesquisa na internet do P7).

## 0.3.0

- Pesquisa na internet em Nim puro: `corretor-cego pesquisa "<consulta>" [--max N] [--json] [--out arquivo]` busca fontes reais (Bing RSS, sem chave, via curl/wget do sistema) e devolve Markdown numerado com título, URL e trecho, ou JSON. `bundle --pesquisa "<consulta>"` anexa as fontes como evidência adicional no pacote cego. Parser testado sem rede; busca real fora da CI.

## 0.2.0

- Tudo em Nim: tokens/BPE o200k_base próprio, testes, A/B de modelos e resumo migrados do Python; zero arquivos `.py` e CI sem Python.
- `check` aceita stdin (`check -`) e `--explain` (seções com/sem conteúdo, métricas, placeholders).
- Avaliador reconhece mais unidades de métrica ancorada: tokens, arquivos, testes, casos, chamadas, itens, requisições, minutos, horas, defeitos, pontos, usuários.
- `status` aceita veredito APROVADO; `refine` não duplica seção existente; sinais de qualidade para pedido concreto sem template.

## 0.1.0

- CLI `corretor-cego` (prompt/check/bundle/record/next/status), avaliador anti-gaming, instaladores e CI Ubuntu/Windows.

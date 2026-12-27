# Changelog

## 0.2.0

- Tudo em Nim: tokens/BPE o200k_base próprio, testes, A/B de modelos e resumo migrados do Python; zero arquivos `.py` e CI sem Python.
- `check` aceita stdin (`check -`) e `--explain` (seções com/sem conteúdo, métricas, placeholders).
- Avaliador reconhece mais unidades de métrica ancorada: tokens, arquivos, testes, casos, chamadas, itens, requisições, minutos, horas, defeitos, pontos, usuários.
- `status` aceita veredito APROVADO; `refine` não duplica seção existente; sinais de qualidade para pedido concreto sem template.

## 0.1.0

- CLI `corretor-cego` (prompt/check/bundle/record/next/status), avaliador anti-gaming, instaladores e CI Ubuntu/Windows.

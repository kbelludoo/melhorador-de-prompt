## Refinador local · 27/12/2026

Rodada | Defeitos encontrados | Correções aplicadas | Severidade restante
---|---|---|---
1 | Contrato de saída incompleto na evidência e acentuação ilegível | Ajuda, testes adicionais de erro, leitura UTF-8 | 1 médio e 1 menor no parecer inicial
2 | Nenhum | Nova verificação de caixa-preta | 0 graves, 0 médios, 0 menores

Limite de duas rodadas, duas tentativas de revisão. Tempo de trabalho aproximado de 10 minutos. Testes locais sem API paga. Custo das revisões em dinheiro indisponível. Descartada estimativa por bytes para a comparação de tokens. Os números medem um pedido curto, sem inferir qualidade semântica nem economia geral.

- Nim 2.4.2 release ORC, 11/11 avaliação, 9/9 cache. Cinco refinados 100/100.
- "Faça algo robusto." 20 -> 55, original preservado, pendência para definir robusto. Cinco 10 ms entre crases em exemplo descartado e 30 repetições em linha Exemplo descartado mantêm 20/100 e 0 métricas. 10 ms 10ms 10 MS 10 ms 10 ms -> 1.
- Usar SQLite; não usar SQLite. / Tempo >= 100ms e Tempo <= 50 ms em linhas separadas -> exit 2 sem alterações. Limites iguais ou nomes diferentes aceitos. CRLF, emoji, idempotência e entrada vazia OK.
- HTTP 200 JSON idêntico à CLI, vazio 400, origem externa 403. Edge 390 e 1280 px gerou texto, bloqueou copiar conflito, sem rolagem horizontal.
- CLI n100 média 7,10 ms P99 8,45 máx 10,86 tamanho 426265 bytes web 716904. o200k_base CSV vago 16 -> 100 tokens, economia -84. Comandos refinar.md em .cursor/commands .opencode/commands .agent/workflows, sem teste interno dos editores.
- --help exit 0 "Uso: avaliar_prompt <arquivo UTF-8> [--refinar] [--json]
- 0 sucesso | 1 erro de entrada | 2 conflito em --refinar (original preservado)"
- Teste de caixa-preta: --refinar --json pedido normal exit 0 JSON parseado, arquivo inexistente exit 1, UTF8 inválido exit 1, pedido só espaços exit 1. Entrada "Não excluir arquivos.\r\nPreserve os acentos 🐍." presente sem alterações no campo refinado, assert de igualdade de substring passou. CLI e web compiladas com Nim stdlib. Tokenização separada tiktoken 0.14.0.

SHA-256 dos executáveis locais (fora do Git)

- CLI `406035D8F26F8FC591D5B2114E8E2E19EE06920B6C0EAC718D10B866027C5764`
- Web `6C9A4608964CFFF7BB0635F88351815703854FF027CE0A4D190A6C483DD8E192`

# Ciclo 29 — SIGPIPE nos demais binários

O ciclo 28 deu saída 141 (128+SIGPIPE) à CLI principal, ao
`avaliar_prompt` e ao `tokens` quando o consumidor fecha o pipe
(`| head -c 80`). Os outros binários com `isMainModule` que
imprimem — `montar_pacote_cego`, `resumir_ab`, `ab_modelos`,
`estatistica`, `harness_cientifico`, `medir_cache`,
`medir_mbvm_cache`, `rodar_ab` e a `web` — ainda usavam
`quit()`/`stderr.writeLine` direto.

## Defeito provado antes (binários do HEAD anterior)

| Caso | Antes | Depois |
|---|---|---|
| `montar_pacote_cego` pacote de 757.734 B `\| head -c 80` | exit 0 truncado | exit 141, stderr vazio |
| `montar_pacote_cego --gate fail 2>&-` (stderr fechado) | exit 1 (stack trace perdido) | exit 141 |
| `resumir_ab` sem args `2>&-` | exit 1 (idem) | exit 141 |
| `ab_modelos` sem args `2>&-` | exit 1 (idem) | exit 141 |
| `estatistica` sem arquivos `2>&-` | exit 1 (idem) | exit 141 |
| `montar_pacote_cego --help >&-` | exit 0 truncado | exit 141 |
| `web` porta inválida `2>&-` / URL com stdout fechado | exit 1 / servia às cegas | exit 141 / exit 141 sem servir |

Furo extra achado na prova: stderr quebrado **sozinho** não
marcava o indicador de erro do stdio (o `writeLine` do Nim
levanta `IOError` sem passar por ele), então mesmo com
`escreverErro` a mensagem sumia e o código saía normal.
`ambiente.nim` agora registra a falha de escrita no stderr e o
código final vira 141 igual ao stdout quebrado — vale também
para a CLI principal, `avaliar_prompt` e `tokens`.

## Correção

- Todos os mains acima: `stderr.writeLine` → `escreverErro`
  (nunca levanta), `quit(N)` → `sairCli(N)` e `sairCli(0)` no
  fim do caminho de sucesso (antes caíam no fim do programa
  com exit 0 implícito, sem conferir o pipe).
- Saída normal e códigos 0/1/2/3 preservados sem pipe
  quebrado (conferidos: `--help` 0, `--gate fail` 2, opção
  desconhecida 1, `resumir_ab`/`ab_modelos` sem args 2, pacote
  inteiro para consumidor que lê tudo 0 com os mesmos bytes).
- `web`: porta inválida usa `escreverErro`+`sairCli(1)`; se o
  pipe da URL já nasceu fechado, sai 141 em vez de servir às
  cegas. Servindo normal, nada muda.
- `ab_modelos` não sai no meio do `run` de propósito: o
  `finally` que encerra o servidor precisa rodar; o 141 é
  detectado no fim, como nos demais.

## Teste automatizado

Novo teste na suíte da CLI (`testar_cli.nim`, padrão do ciclo
28): pacote > 300 KB do `montar_pacote_cego` e `--refinar`
grande do `avaliar_prompt` com o consumidor fechando após
80 bytes saem 141; consumidor que lê tudo mantém 0; `--gate
fail` mantém 2; fora do Windows, stderr fechado (`2>&-`) do
`montar_pacote_cego --gate fail` e do `resumir_ab` sem args
sai 141 (antes 1) e o uso normal do `resumir_ab` mantém 2.

## Limites

- O 141 continua detectado no fim do comando (o trabalho já
  feito, ex. `--out` gravado, não é desfeito).
- Saída pequena que já coube no buffer do pipe antes de o
  consumidor fechar não é erro: o consumidor recebeu tudo o
  que o kernel aceitou; exit normal, como no ciclo 28.
- Exceção não tratada pré-existente (ex. `resumir_ab` com
  arquivo inexistente) continua stack trace exit 1 — fora do
  escopo deste ciclo, que é só o pipe quebrado.

## Rodada 2 (crítico pediu os 4 binários + exit 3)

Provado em teste automatizado (`testar_cli`, ciclo 29) e manual:
harness_cientifico normal 0, stdout fechado 141; medir_cache,
medir_mbvm_cache e rodar_ab normais 1 (arquivo esperado ausente),
stderr fechado 141 nos três. Caso normal exit 3 preservado:
bundle repetido após record APROVADA sai 3 com CACHE_LOCAL_HIT.
Os 4 binários entraram na compilação da tarefa `test` do nimble.
Suítes: CLI, avaliador, cache, refino, otimização, A/B e pesquisa
(35 OK) verdes.

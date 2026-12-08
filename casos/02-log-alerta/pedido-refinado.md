# Pedido Refinado — Analisador de Logs de Servidor (Nim)

[VISÃO] Uma ferramenta de linha de comando compilada em Nim que lê um arquivo de log de servidor, classifica eventos por severidade e imprime um resumo determinístico de erros no terminal ou em JSON.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Exatidão da contagem de níveis e agrupamento das mensagens de erro
2. Contratos de CLI e códigos de saída previsíveis
3. Baixo uso de memória e velocidade de leitura no alvo P1
4. Binário compacto e código organizado

RESTRIÇÕES (P0 — contratos inegociáveis)
- Escrito em **Nim 2.2+** (`--mm:orc`, `-d:release`), usando **apenas a biblioteca padrão** (`std/*`): zero dependências externas e zero pacotes do Nimble.
- Entregue como código-fonte compilável em único binário `app.exe` (`nim c --mm:orc -d:release -o:app.exe ...`).
- Nunca lançar exceção não tratada nem stack trace para o usuário por erro de arquivo, formato ou CLI; retornar código de saída `1` com mensagem clara em `stderr`.
- Nunca alterar o arquivo de log analisado (somente leitura) e ordenar empates alfabeticamente para saída 100% determinística.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Windows x64, compilado com Nim 2.4.2 (`--mm:orc`, `-d:release`).
- Orçamento de desempenho e tamanho:
  - Analisar um arquivo de log de **20.000 linhas** em **média <= 50 ms**, **P99 <= 90 ms** e **máximo <= 140 ms**.
  - Tamanho do binário `app.exe` compilado com `-d:release`: **<= 500 KB**.

ESCOPO / CENA
- Leitura linha a linha de arquivo de log em texto contendo carimbo e nível de severidade (`INFO`, `WARN`, `ERROR`, `FATAL`), por exemplo: `2026-12-08T10:15:00Z ERROR Conexao recusada no banco`.
- Contagem agregada:
  - total de linhas lidas;
  - quantidade por nível (`INFO`, `WARN`, `ERROR`, `FATAL`);
  - taxa de erro em percentual: `(ERROR + FATAL) / total_linhas_com_nivel * 100` (formatada com 2 casas decimais, `0.00%` quando aplicável);
  - ranking das mensagens de `ERROR` e `FATAL` mais frequentes (top 5, ordenado por frequência decrescente e, em empate, alfabeticamente).

INTERFACES / CONTROLES
- CLI:
  - Aceita arquivo via flag `--input <caminho>` **ou** argumento posicional `<caminho>`.
  - Flag opcional `--format texto|json` (padrão `texto`; valor inválido retorna exit code `1` em `stderr`).
  - Flag `--help` (ou `-h`): imprime instruções de uso e exemplos e sai com código `0`.
- Códigos de saída:
  - `0`: análise concluída no arquivo existente (ou `--help`).
  - `1`: ausência de argumento de entrada, flag desconhecida ou arquivo inexistente/ilegível.

VERIFICAÇÃO
- Caixa-preta e testes automatizados (`std/unittest` em `tests/test_log_alerta.nim`):
  1. Contagem de níveis `INFO`, `WARN`, `ERROR`, `FATAL`, cálculo da taxa de erro e top mensagens.
  2. Saída em `--format json` válida contendo contagens, taxa e ranking.
  3. Arquivo inexistente e flag inválida retornam exit code `1` com mensagem limpa em `stderr`.
- Crítico cego: subagente novo a cada rodada avaliando apenas saídas, logs, tempos e tamanho do binário (sem ler o código-fonte), classificando defeitos em `grave`, `médio` e `menor`.
- Desempenho: 15 execuções cronometradas sobre log de 20.000 linhas informando média, P99, máximo e tamanho de `app.exe`.

PRONTO QUANDO
- Todos os testes `std/unittest` e de caixa-preta passarem, métricas estiverem dentro do orçamento P1 e o crítico cego apontar **0 defeitos graves** e nada acima de **menor** (máximo: **2 rodadas**).

ENTREGAS
- Código-fonte Nim em `src/`, testes em `tests/`, binário `app.exe` compilado com `--mm:orc -d:release`, tamanho em bytes e relatório medido.

AMBIENTE
- Windows x64 com Nim 2.4.2 e `gcc` no PATH; artefatos auxiliares em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura completa do protocolo, restrições P0 de stdlib pura em Nim `--mm:orc`, verificação em caixa-preta + crítico cego e critério de parada (0 graves).
- Variável: formato de log e níveis (`INFO`/`WARN`/`ERROR`/`FATAL`), cálculo da taxa de erro, flags CLI e orçamento P1 (20.000 linhas em 50 ms).

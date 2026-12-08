# Pedido Refinado — Detector de Arquivos Duplicados (Nim)

[VISÃO] Uma ferramenta de linha de comando compilada em Nim que varre recursivamente uma pasta, compara arquivos pelo conteúdo exato e lista grupos de duplicatas de forma determinística no terminal ou em JSON.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Precisão absoluta na detecção (nunca apontar arquivos com conteúdo diferente como duplicados)
2. Segurança de dados (somente leitura: nunca apagar, mover ou modificar arquivos)
3. Velocidade de varredura filtrando por tamanho antes do hash
4. Binário compacto e CLI previsível

RESTRIÇÕES (P0 — contratos inegociáveis)
- Escrito em **Nim 2.2+** (`--mm:orc`, `-d:release`), usando **apenas a biblioteca padrão** (`std/*`): zero dependências externas e zero pacotes do Nimble.
- Entregue como código-fonte compilável em único binário `app.exe` (`nim c --mm:orc -d:release -o:app.exe ...`).
- Nunca modificar ou remover arquivos analisados; nunca lançar stack trace por pasta inexistente ou argumento inválido (retornar exit code `1` com mensagem clara em `stderr`).
- Garantir comparação exata por conteúdo (agrupamento por tamanho + hash completo + desempate/verificação byte a byte em caso de colisão) e ordenação alfabética determinística dos caminhos em cada grupo.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Windows x64, compilado com Nim 2.4.2 (`--mm:orc`, `-d:release`).
- Orçamento de desempenho e tamanho:
  - Varrer árvore com **200 arquivos** em **média <= 80 ms**, **P99 <= 140 ms** e **máximo <= 200 ms**.
  - Tamanho do binário `app.exe` compilado com `-d:release`: **<= 500 KB**.

ESCOPO / CENA
- Varredura recursiva do diretório informado (`walkDirRec`), ignorando diretórios especiais e links simbólicos se houver risco de ciclo.
- Agrupamento de arquivos idênticos:
  - informar total de arquivos analisados, total de grupos duplicados e total de bytes desperdiçados (soma de `(qtd_copias - 1) * tamanho` por grupo);
  - listar cada grupo com tamanho do arquivo e os caminhos ordenados alfabeticamente;
  - ordenar os grupos de forma determinística (ex.: pelo primeiro caminho ou tamanho).

INTERFACES / CONTROLES
- CLI:
  - Aceita pasta via flag `--dir <caminho>` **ou** argumento posicional `<caminho>`.
  - Flag opcional `--format texto|json` (padrão `texto`; valor inválido retorna exit code `1` em `stderr`).
  - Flag `--help` (ou `-h`): imprime instruções de uso e exemplos e sai com código `0`.
- Códigos de saída:
  - `0`: varredura concluída em pasta válida (ou `--help`).
  - `1`: ausência de argumento, flag desconhecida ou diretório inexistente.

VERIFICAÇÃO
- Caixa-preta e testes automatizados (`std/unittest` em `tests/test_duplicados.nim`):
  1. Pasta com subpastas contendo 2 arquivos idênticos e 1 distinto identifica exatamente 1 grupo duplicado e calcula bytes desperdiçados corretos.
  2. Saída em `--format json` válida contendo grupos, caminhos ordenados e totais.
  3. Diretório inexistente retorna exit code `1` em `stderr` sem stack trace.
- Crítico cego: subagente novo a cada rodada avaliando apenas saídas, logs, tempos e tamanho do binário (sem ler o código-fonte), classificando defeitos em `grave`, `médio` e `menor`.
- Desempenho: 15 execuções cronometradas sobre pasta com 200 arquivos informando média, P99, máximo e tamanho de `app.exe`.

PRONTO QUANDO
- Todos os testes `std/unittest` e de caixa-preta passarem, métricas estiverem dentro do orçamento P1 e o crítico cego apontar **0 defeitos graves** e nada acima de **menor** (máximo: **2 rodadas**).

ENTREGAS
- Código-fonte Nim em `src/`, testes em `tests/`, binário `app.exe` compilado com `--mm:orc -d:release`, tamanho em bytes e relatório medido.

AMBIENTE
- Windows x64 com Nim 2.4.2 e `gcc` no PATH; artefatos auxiliares em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura completa do protocolo, restrições P0 de stdlib pura em Nim `--mm:orc`, verificação em caixa-preta + crítico cego e critério de parada (0 graves).
- Variável: algoritmo de agrupamento por tamanho + hash, flags CLI (`--dir`, `--format`) e orçamento P1 (200 arquivos em 80 ms).

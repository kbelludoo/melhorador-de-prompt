# Pedido Refinado — Resumo de CSV de Vendas (Nim)

[VISÃO] Uma ferramenta de linha de comando compilada em Nim que lê um arquivo CSV de vendas de varejo e imprime um resumo financeiro determinístico no terminal ou em JSON, tratando erros de formato e casos de borda sem falhar.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Correção dos cálculos e tolerância a linhas malformadas (nunca perder ou corromper totais por causa de BOM, aspas com vírgula ou linha quebrada)
2. Contratos de CLI e códigos de saída previsíveis
3. Velocidade de leitura e baixo consumo de memória no alvo P1
4. Binário compacto e código organizado

RESTRIÇÕES (P0 — contratos inegociáveis)
- Escrito em **Nim 2.2+** (`--mm:orc`, `-d:release`), usando **apenas a biblioteca padrão** (`std/*`): zero dependências externas e zero pacotes do Nimble.
- Entregue como código-fonte compilável em único binário `app.exe` (`nim c --mm:orc -d:release -o:app.exe ...`).
- Nunca lançar exceção não tratada nem stack trace para o usuário por causa de arquivo inexistente, CSV vazio, BOM UTF-8 ou linha malformada; retornar código de saída `1` com mensagem clara em `stderr`.
- Nunca usar aritmética imprecisa na apresentação: formatar valores monetários sempre com 2 casas decimais (`%.2f`, separador `.`) e ordenar a lista de produtos alfabeticamente para saída 100% determinística.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Windows x64, compilado com Nim 2.4.2 (`--mm:orc`, `-d:release`).
- Orçamento de desempenho e tamanho:
  - Processar um CSV de **10.000 linhas** em **média <= 30 ms**, **P99 <= 60 ms** e **máximo <= 100 ms**.
  - Tamanho do binário `app.exe` compilado com `-d:release`: **<= 500 KB**.

ESCOPO / CENA
- Leitura de CSV com cabeçalho `produto,quantidade,preco_unitario`, suportando:
  - UTF-8 com ou sem BOM (`\xEF\xBB\xBF` no início do arquivo);
  - campos entre aspas contendo vírgula (ex.: `"Cabo HDMI, 2m"`);
  - espaços em branco ao redor dos campos e linhas em branco (ignoradas);
  - linhas de dados malformadas (colunas faltando/sobrando, quantidade não inteira ou <= 0, preço não numérico ou < 0): devem ser ignoradas sem interromper as linhas válidas, contabilizando-as em `linhas_ignoradas`.
- Cálculo do resumo sobre as linhas válidas:
  - total de linhas válidas e total de linhas ignoradas;
  - quantidade total de itens vendidos (soma de `quantidade`);
  - faturamento total (soma de `quantidade * preco_unitario`);
  - ticket médio por linha válida (`faturamento_total / linhas_validas`);
  - produto campeão em faturamento (em empate, primeiro em ordem alfabética);
  - detalhamento por produto ordenado alfabeticamente (nome, quantidade, faturamento).

INTERFACES / CONTROLES
- CLI:
  - Aceita arquivo via flag `--input <caminho>` **ou** argumento posicional `<caminho>`.
  - Flag opcional `--format texto|json` (padrão `texto`; formato inválido retorna código de saída `1` em `stderr`).
  - Flag `--help` (ou `-h`): imprime instruções de uso e exemplos e sai com código `0`.
- Códigos de saída:
  - `0`: execução concluída com pelo menos 1 linha válida processada (ou `--help`).
  - `1`: ausência de argumento de entrada, flag desconhecida, arquivo inexistente, cabeçalho inválido ou CSV sem nenhuma linha válida.

VERIFICAÇÃO
- Caixa-preta e testes automatizados (`std/unittest` em `tests/test_csv_resumo.nim`):
  1. Caso normal: `normal.csv` (4 linhas válidas) confere faturamento `1590.00`, `7` itens, campeão `Monitor` e exit code `0`.
  2. Casos de borda: `bordas.csv` (BOM UTF-8, `"Cabo HDMI, 2m"`, linha malformada e linha em branco) confere `2` linhas válidas, `1` ignorada, faturamento `121.00` e exit code `0`.
  3. CSV vazio (só cabeçalho) e arquivo inexistente retornam exit code `1` com mensagem limpa em `stderr` e zero stack trace.
  4. Saída JSON (`--format json`) retorna JSON válido contendo os campos do resumo e produtos ordenados.
- Crítico cego: subagente novo a cada rodada avaliando apenas saídas dos testes, logs, tempos e tamanho do binário (sem ler o código-fonte), classificando defeitos em `grave`, `médio` e `menor`.
- Desempenho: 30 execuções cronometradas sobre arquivo de 10.000 linhas reportando média, P99, máximo e tamanho final de `app.exe`.

PRONTO QUANDO
- Todos os testes de `std/unittest` e de caixa-preta passarem, métricas de tempo e tamanho estiverem dentro do orçamento P1 e o crítico cego apontar **0 defeitos graves** e nada acima de **menor** (limite máximo: **2 rodadas**).

ENTREGAS
- Código-fonte Nim organizado em `src/`, testes em `tests/`, binário `app.exe` compilado com `--mm:orc -d:release`, tamanho em bytes, e relatório medido (média, P99, máximo, custo/tempo, rodadas, limites conhecidos e o que foi descartado).

AMBIENTE
- Windows x64 com Nim 2.4.2 e compilador C (`gcc`) no PATH; scripts de avaliação e registros em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura completa do protocolo, restrições P0 de stdlib pura em Nim `--mm:orc`, verificação em caixa-preta + crítico cego e critério de parada (0 graves em até N rodadas).
- Variável: formato de entrada (`produto,quantidade,preco_unitario`), regras de agregação do CSV, flags CLI e metas numéricas de tempo/tamanho.

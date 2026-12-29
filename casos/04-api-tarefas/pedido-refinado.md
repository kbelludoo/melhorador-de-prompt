# Pedido Refinado — API REST de Lista de Tarefas (Nim)

[VISÃO] Uma API HTTP JSON compilada em Nim para gerenciar uma lista de tarefas em memória com endpoints REST completos, validação estrita de entrada e tratamento previsível de erros.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Estabilidade do servidor e aderência estrita aos códigos HTTP e contratos JSON
2. Validação estrita de payloads e parâmetros sem derrubar o servidor
3. Latência baixa por requisição local no alvo P1
4. Binário compacto e código organizado

RESTRIÇÕES (P0 — contratos inegociáveis)
- Escrito em **Nim 2.2+** (`--mm:orc`, `-d:release`), usando **apenas a biblioteca padrão** (`std/asynchttpserver` ou `std/net`, `std/json`, `std/strutils`, `std/os`, `std/parseopt`): zero dependências externas e zero pacotes do Nimble.
- Entregue como código-fonte compilável em único binário `app.exe` (`nim c --mm:orc -d:release -o:app.exe ...`).
- O processo servidor nunca pode travar ou encerrar por causa de requisição HTTP inválida, corpo vazio ou recurso ausente; responder sempre com JSON de erro (`{"error":"..."}`) e código HTTP `4xx` adequado.
- Toda resposta deve incluir header `Content-Type: application/json; charset=utf-8`.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Windows x64 (`127.0.0.1`), compilado com Nim 2.4.2 (`--mm:orc`, `-d:release`).
- Orçamento de desempenho e tamanho:
  - Responder 15 requisições sequenciais locais em **média <= 25 ms**, **P99 <= 50 ms** e **máximo <= 80 ms** por requisição.
  - Tamanho do binário `app.exe` compilado com `-d:release`: **<= 800 KB**.

ESCOPO / CENA
- Modelo de tarefa em JSON: `{"id": 1, "title": "...", "done": false}`.
- Endpoints obrigatórios:
  - `GET /health`: retorna HTTP `200` com `{"status":"ok"}`.
  - `GET /tasks`: retorna HTTP `200` com array JSON das tarefas ordenado por `id` crescente.
  - `POST /tasks`: recebe `{"title":"..."}` (e `done` opcional, padrão `false`); se `title` estiver ausente ou vazio após `strip`, retorna `400`; se válido, cria com próximo `id` inteiro sequencial e retorna HTTP `201` com o objeto criado.
  - `GET /tasks/{id}`: retorna HTTP `200` com a tarefa ou `404` se não existir.
  - `PUT /tasks/{id}`: atualiza `title` e/ou `done` (validando que `title`, se enviado, não fique vazio) e retorna HTTP `200` com o objeto atualizado, ou `404` se não existir.
  - `DELETE /tasks/{id}`: remove a tarefa e retorna HTTP `200` (com `{"deleted":true}`) ou `204`, ou `404` se não existir.

INTERFACES / CONTROLES
- CLI:
  - Flag `--port <N>` (padrão `8080`; porta inválida sai com código `1` em `stderr`).
  - Flag `--help` (ou `-h`): imprime instruções de uso, flags e endpoints e sai com código `0`.
- Bind exclusivo em `127.0.0.1:<porta>`.

VERIFICAÇÃO
- Caixa-preta e testes automatizados (`std/unittest` em `tests/test_api_tarefas.nim`):
  1. `GET /health` retorna `200` e `{"status":"ok"}`.
  2. Fluxo completo CRUD: `POST /tasks` -> `201`, `GET /tasks` lista o item, `PUT /tasks/{id}` atualiza `done=true`, `DELETE /tasks/{id}` remove e `GET /tasks/{id}` seguinte retorna `404`.
  3. `POST /tasks` com `{"title":""}` retorna `400` com JSON de erro.
- Crítico cego: subagente novo a cada rodada avaliando apenas saídas HTTP, status codes, payloads, tempos e tamanho do binário (sem ler o código-fonte), classificando defeitos em `grave`, `médio` e `menor`.
- Desempenho: 15 requisições cronometradas via `std/httpclient` informando média, P99, máximo e tamanho de `app.exe`.

PRONTO QUANDO
- Todos os testes `std/unittest` e de caixa-preta passarem, métricas estiverem dentro do orçamento P1 e o crítico cego apontar **0 defeitos graves** e nada acima de **menor** (máximo: **2 rodadas**).

ENTREGAS
- Código-fonte Nim em `src/`, testes em `tests/`, binário `app.exe` compilado com `--mm:orc -d:release`, tamanho em bytes e relatório medido.

AMBIENTE
- Windows x64 com Nim 2.4.2 e `gcc` no PATH; artefatos auxiliares em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura completa do protocolo, restrições P0 de stdlib pura em Nim `--mm:orc`, verificação em caixa-preta + crítico cego e critério de parada (0 graves).
- Variável: endpoints REST `/health` e `/tasks`, códigos HTTP esperados, flag `--port` e orçamento P1 (25 ms, 800 KB).

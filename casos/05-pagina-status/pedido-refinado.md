# Pedido Refinado — Página de Status de Serviços (HTML/CSS/JS)

[VISÃO] Uma página web autocontida em um único `index.html` que exibe o estado operacional de serviços (online, degradado, fora do ar), histórico de incidentes e métricas de disponibilidade, abrindo instantaneamente sem servidor nem internet.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Clareza visual imediata do estado de cada serviço (leitura em menos de 2 segundos)
2. Zero dependências externas (funcionar 100% offline em arquivo único)
3. Responsividade entre desktop (1440px) e mobile (375px)
4. Tamanho compacto do HTML final

RESTRIÇÕES (P0 — contratos inegociáveis)
- Entrega em um único arquivo `index.html` com HTML5, CSS e JavaScript embutidos: **zero** frameworks (sem React/Tailwind/Bootstrap), **zero** fontes externas, **zero** CDNs e **zero** requisições de rede obrigatórias.
- Nenhum erro no console do navegador (`console.error` = 0) e zero overflow horizontal em 375px e 1440px.
- Contraste de texto e indicadores acessível (>= 4.5:1) nos modos claro e escuro.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Chrome/Edge desktop (1440×900) e mobile (375×812).
- Orçamento:
  - Tamanho total de `index.html`: **<= 50 KB**.
  - Tempo de renderização inicial (`DOMContentLoaded` até pintura completa): **<= 50 ms**.

ESCOPO / CENA
- Cabeçalho com resumo global ("Todos os sistemas operacionais" ou alerta de degradação/incidente ativo), timestamp da última atualização e botão de alternância de tema (claro/escuro).
- Lista de pelo menos 6 serviços agrupados por categoria (ex.: API, Banco de Dados, Autenticação, CDN) com indicador visual de status (`Operacional`, `Degradado`, `Fora do ar`), latência em `ms` e uptime dos últimos 30 dias em `%`.
- Barra de filtro por texto e por status (`Todos`, `Operacional`, `Com alerta`).
- Seção de histórico recente de incidentes (últimos 3 eventos com data, duração e resolução).

INTERFACES / CONTROLES
- Campo de busca filtra serviços em tempo real ao digitar.
- Botões de filtro por status alternam a listagem sem recarregar a página.
- Botão de tema alterna `data-theme="dark"|"light"` persistindo em `localStorage`.

VERIFICAÇÃO
- Caixa-preta e testes automatizados:
  1. Abrir `index.html` localmente sem rede: 0 erros de console e 0 requisições externas.
  2. Testar filtro por texto e botões de status conferindo contagem visível de serviços.
  3. Verificar ausência de overflow horizontal em 375px e 1440px e tamanho final `<= 50 KB`.
- Crítico visual cego: subagente novo a cada rodada avaliando apenas capturas de tela (desktop + mobile, claro + escuro) e métricas medidas, classificando defeitos em `grave`, `médio` e `menor`.

PRONTO QUANDO
- Todas as verificações passarem, tamanho `<= 50 KB`, 0 erros de console e crítico cego com **0 defeitos graves** e nada acima de **menor** (máximo: **3 rodadas**).

ENTREGAS
- Arquivo único `index.html`, tamanho em bytes, capturas desktop/mobile e relatório com métricas medidas (tempo de carga, tamanho, rodadas, limites conhecidos).

AMBIENTE
- Navegador local (Chrome/Edge); artefatos auxiliares e capturas em `trabalho/`.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura completa do protocolo, restrições P0 offline em arquivo único, verificação com crítico cego e critério de parada (0 graves).
- Variável: domínio da interface (serviços/incidentes), filtros/controles e metas numéricas (50 KB, 50 ms).

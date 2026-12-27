# Pedido Refinado — Automação de Planilha de Vendas (Python)

[VISÃO] Um script em Python que toda segunda-feira lê a planilha de vendas da semana anterior, consolida os totais por vendedor e envia um resumo em texto para a caixa de entrada do dono da loja, sem intervenção manual.

PRIORIDADES (nesta ordem, quando entrarem em conflito)
1. Totais corretos mesmo com linhas incompletas ou valores formatados como texto
2. Nunca enviar o resumo duas vezes na mesma semana
3. Rodar sozinho no agendador, sem travar esperando entrada do teclado
4. Código curto e legível para manutenção futura

RESTRIÇÕES (P0 — contratos inegociáveis)
- Python 3.11 ou superior, usando apenas a biblioteca padrão: zero pacotes externos instalados via pip.
- Nunca alterar a planilha original; o script abre o arquivo somente para leitura.
- Nunca enviar e-mail com total zerado por erro de leitura: se nenhuma linha válida for encontrada, registrar o erro em log e sair sem enviar.
- Senha do e-mail lida de variável de ambiente, nunca escrita no código nem no log.

ALVO (P1 — máquina e métricas numéricas)
- Ambiente/máquina-alvo: Windows 11, executado pelo Agendador de Tarefas toda segunda às 8h.
- Orçamento: processar planilha de 5.000 linhas em média <= 2 s e máximo <= 5 s.
- Memória de pico <= 100 MB durante a leitura e consolidação.
- E-mail de resumo com no máximo 50 linhas de texto puro.

ESCOPO / CENA
- Leitura de arquivo CSV exportado da planilha, com colunas data, vendedor, produto, quantidade e valor.
- Consolidação por vendedor: quantidade de itens, faturamento total e ticket médio da semana.
- Comparação com a semana anterior: variação percentual do faturamento por vendedor.
- Registro em arquivo de log com data, linhas lidas, linhas ignoradas e resultado do envio.

INTERFACES / CONTROLES
- Comando único sem argumentos obrigatórios; flag opcional --dry-run imprime o resumo no terminal sem enviar e-mail.
- Flag --arquivo recebe o caminho do CSV; sem ela, usa o arquivo vendas.csv da pasta do script.
- Código de saída 0 quando o resumo é enviado ou impresso; código de saída 1 em erro de leitura, arquivo ausente ou falha de envio.

VERIFICAÇÃO
- Caixa-preta com testes automatizados usando três arquivos de exemplo: semana normal com totais conferidos à mão, semana com linhas incompletas e valores como texto, e arquivo vazio esperando código de saída 1 sem envio.
- Teste de idempotência: rodar duas vezes seguidas na mesma semana e conferir que o segundo envio é bloqueado pelo registro em log.
- Crítico cego: revisor novo a cada rodada vendo apenas o e-mail gerado, o log e os resultados dos testes, classificando defeitos em grave, médio e menor.
- Desempenho: 10 execuções cronometradas sobre o arquivo de 5.000 linhas reportando média, P99 e máximo.

PRONTO QUANDO
- Todos os testes de caixa-preta passarem, o tempo ficar dentro do orçamento P1 e o crítico cego apontar 0 defeitos graves e nada acima de menor, com limite máximo de 3 rodadas.

ENTREGAS
- Script Python único, arquivos de exemplo dos testes, instruções de agendamento no Windows e relatório com média, P99, máximo, tamanho do script e limites conhecidos.

AMBIENTE
- Python 3.11 instalado no Windows 11 da loja; pasta de trabalho com o CSV semanal e o log de envios; credenciais de e-mail em variável de ambiente.

FIXO × VARIÁVEL (para reaproveitar o pedido como molde)
- Fixo: estrutura de prioridades, restrições de segurança, verificação de caixa-preta com idempotência e critério de parada com crítico cego.
- Variável: formato da planilha de entrada, destinatário do resumo, dia e horário do agendamento e orçamento de tempo em segundos.

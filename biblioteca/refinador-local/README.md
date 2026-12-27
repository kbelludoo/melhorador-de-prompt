# Refinador local

## Pedido reutilizável

VISÃO Refinar pedidos em português e comparar estrutura.
P0 Núcleo Nim sem dependências externas, preservar texto original sem inventar metas, detectar métricas duplicadas, exemplos descartados e conflitos explícitos. Reescrita por regras. Contar tokens com ferramenta opcional. CLI, página local e instruções Cursor, OpenCode, Antigravity.
P1 CLI média <=50 ms P99 <=150 ms máximo <=300 ms, binários <=5 MB.
VERIFICAÇÃO Regressão, adversariais, HTTP e navegador. Aceitar no máximo defeitos menores.

## Uso

Salve o pedido em UTF-8. Comece com as instruções de compilação no [README](../../README.md). Experimente primeiro com o texto abaixo em `pedido.txt`.

```text
Crie uma consulta de pedidos rápida.
Latência <= 80 ms
Não usar serviços externos.
Exemplo descartado: 10 ms 10 ms 10 ms
```

Execute `./avaliador/avaliar_prompt.exe pedido.txt --refinar --json`. Compare `antes`, `depois`, `delta`, `conflitos` e `pendencias`. O exemplo tem uma métrica distinta. Acrescente uma linha `Latência >= 120 ms` e confira o conflito. O pedido continua disponível em `refinado`, sem escolha automática do limite.

## Limites das regras

- A contagem ignora aspas duplas, crases, linhas iniciadas por Exemplo, Ignorar:, Descartado: ou > e sufixos com Exemplo descartado:. Valores iguais com mesma unidade contam uma vez, mesmo se usados para indicadores diferentes. Uma métrica irrelevante sem marcação pode passar. Conserve metas reais fora de citações.
- Escreva uma diretiva por linha ou separe por ponto e vírgula. O detector compara “usar X” e “não usar X” e limites fechados >= e <= de mesmo nome e unidade. Não converte unidades nem interpreta sinônimos. Conflitos exigem revisão humana.
- O refinamento usa regras em português. Preserva o original dentro do novo texto e evita reaplicar o molde a pedidos já gerados ou com nota máxima. A nota estática não testa a solução gerada por uma IA.

## Editores

Abra a raiz do projeto e experimente `/refinar pedido.txt`. Os arquivos de integração são instruções de agente. O reconhecimento automático depende da versão e configuração do editor. Se o comando não aparecer, indique ao agente o arquivo correspondente e o caminho do pedido.

| Editor | Instrução |
|---|---|
| Cursor | [Comando](../../.cursor/commands/refinar.md) |
| OpenCode | [Comando](../../.opencode/commands/refinar.md) |
| Antigravity | [Workflow](../../.agent/workflows/refinar.md) |

O processamento da CLI é local. Ao usar um agente externo, considere como o editor trata o texto da conversa.

## Tokens e testes

O comparador opcional usa Python e tiktoken. A primeira execução pode baixar o vocabulário. As contagens são do texto em o200k_base, sem mensagens de sistema, cache ou cobrança do provedor. Economia negativa significa aumento. Para comparar com outro texto, passe o segundo arquivo. Verifique a equivalência de conteúdo separadamente.

```powershell
python -m venv trabalho/tokens
./trabalho/tokens/Scripts/python.exe -m pip install tiktoken==0.14.0
./trabalho/tokens/Scripts/python.exe avaliador/tokens.py casos/01-csv-resumo/pedido-vago.txt
./trabalho/tokens/Scripts/python.exe avaliador/tokens.py pedido.txt alternativa.txt --encoding o200k_base
python avaliador/testar_refino.py
nim c -r --mm:orc -d:release avaliador/testar_avaliador.nim
nim c --mm:orc -d:release avaliador/montar_pacote_cego.nim
nim c -r --mm:orc -d:release avaliador/testar_cache.nim
```

O teste de refinamento usa a biblioteca padrão do Python, inicia um servidor temporário e mede 100 chamadas de processo com um pedido curto. A medição inclui gravação da entrada e leitura do JSON. Execute sem a opção de otimização do Python para manter as asserções.

# Modelo de página da biblioteca de pedidos

Cada pedido que funcionou vira uma pasta em `biblioteca/<nome>/` com um `README.md` neste formato. A página precisa se explicar sozinha: quem chega só com o link (pessoa ou IA) tem de entender o que foi feito e como adaptar ao próprio caso.

````markdown
# Nome do pedido

Uma frase dizendo o que este pedido entrega e para quem serve.

> **Para usar:** copie o link desta página, cole num chat de IA, conte o seu caso e peça o pedido adaptado mantendo a estrutura.

## A ferramenta

Modelo(s) usado(s), nível de esforço, ambiente (máquina, runtime, ferramentas) e o que preparar antes de colar o pedido.

## O pedido

Link para o texto inteiro, ou o texto inteiro aqui, sem resumo e sem cortes.

### O que muda para o seu caso (FIXO × VARIÁVEL)

- **Fixo**: o que se mantém de um caso para o outro (estrutura, prioridades, verificação, critério de parada).
- **Variável**: o que precisa ser trocado (objeto, referências, máquina-alvo, metas numéricas).

## O que saiu

Resultado (arquivo, link, vídeo), rodadas/tentativas, custo, tempo, defeitos restantes e limites conhecidos (o que deu errado e o que foi descartado).
````

## Regras da página

- O pedido entra inteiro, sem resumo e sem cortes (ou por link para o arquivo original).
- Todo número é medido: custo, tempo, tentativas e desempenho saem do que aconteceu de verdade.
- O limite entra junto com o resultado: o que saiu errado e o que foi descartado.

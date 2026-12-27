# Estudo de caso — Uno com escada

Esta pasta é só o **índice** do estudo de caso que deu origem ao Protocolo
Corretor Cego. As entregas originais continuam nas pastas da raiz, intactas,
para não quebrar links, histórico nem as referências dos testes:

| Pasta | O que é |
|---|---|
| [`../pedidos/`](../pedidos/) | Os pedidos originais entregues aos modelos (`01-circuito.txt` é o molde que virou o template) |
| [`../fable/`](../fable/), [`../opus/`](../opus/), [`../astra/`](../astra/) | Entregas de três modelos (Fable 5.2, Opus 5.5 e GPT-6.2 Astra) para o mesmo pedido: jogo de corrida 3D no navegador com Fiat Uno e escada no teto |
| [`../nim/`](../nim/) | A mesma entrega implementada em Nim |
| [`../biblioteca/uno-com-escada/`](../biblioteca/uno-com-escada/README.md) | O pedido que funcionou, salvo no molde reutilizável da biblioteca |
| [`../resultados/`](../resultados/RELATORIO-CIENTIFICO.md) | O experimento A/B posterior (`n = 12` pares) que mediu o efeito do protocolo |

## Produto × estudo

- **Produto** (o que você instala e usa): [`../protocolo/`](../protocolo/PROTOCOLO-CEGO.md),
  [`../src/`](../src/corretor_cego.nim) (CLI `corretor-cego`),
  [`../avaliador/`](../avaliador/) e [`../casos/`](../casos/README.md).
- **Estudo** (evidência e história): as pastas da tabela acima. Nada nelas é
  necessário para usar o protocolo ou a CLI.

Mover fisicamente as pastas do estudo para cá quebraria os caminhos citados
no README, nos testes (`pedidos/01-circuito.txt` entra na suíte do avaliador)
e no histórico do repositório; por isso a separação é por índice e
documentação, não por mudança de endereço.

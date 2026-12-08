# O prompt vale mais que a IA?

O experimento de [01-circuito.txt](../pedidos/01-circuito.txt) mostra na prática que **o prompt define o teto e a verificação; o modelo define custo, tempo e acabamento para chegar lá**.

## A tese

O mesmo texto foi entregue a três modelos diferentes: Claude Fable 5.2, Claude Opus 5.5 e GPT-6.2 Astra.
Todos receberam as mesmas prioridades, restrições, máquina-alvo, descrição de cena, controles e regras de verificação.

Como resultado, os três entregaram jogos de corrida 3D jogáveis em WebGPU puro:
- cada versão em um único `index.html` autocontido, que abre sem rede;
- sem engine 3D, sem biblioteca de física e sem assets externos;
- com o Fiat Uno Mille EP 1996 azul-claro e a escada de alumínio no teto;
- com o circuito fechado e os mesmos controles básicos (`W`, `S`, `A`, `D`, `Espaço`, `C`, `R`).

Nenhum modelo inventou esses contratos por conta própria. Foi o pedido que definiu **o que** seria entregue, **o que nunca poderia acontecer** e **como a entrega seria julgada**.

## A evidência medida

Os números abaixo vêm dos testes registrados neste repositório ([README](../README.md) e [PROCESSO.md do Astra](../astra/PROCESSO.md)):

| Métrica | Fable 5.2 | Opus 5.5 | GPT-6.2 Astra |
|---|---|---|---|
| Circuito | Serra da Mata | Circuito da Serra | Serra do Lume |
| Esforço | Alto | Alto | Ultra |
| Tempo de trabalho | 7 h 12 min | 5 h | 6 h 49 min |
| Rodadas do crítico visual | 8 | 11 | 19 |
| Defeitos graves na última rodada | 4 | 5 | 0 |
| Preço de API | US$ 347,64 | US$ 87,81 | US$ 371,02 |
| Tamanho no fim do teste | 546 KB | 338 KB | 467 KB |

### A ressalva honesta: o modelo ainda importa

Dizer que "só o prompt importa" seria falso. Os dados mostram diferenças reais entre modelos:
- **Acabamento**: apenas o Astra chegou a **0 defeitos graves** (na rodada 19, restando 3 médios e 1 menor); Fable e Opus encerraram com 4 e 5 graves.
- **Custo**: o Opus custou **US$ 87,81** — cerca de **4× menos** que o Fable (US$ 347,64) e o Astra (US$ 371,02).
- **Disciplina no critério de parada**: o Opus parou por conta própria na rodada 11 e avisou que a tarefa ainda não estava pronta, porque o prompt definia explicitamente quando parar.
- **Desempenho real (Astra)**: em duas medições da volta de 60 s no M4 Max, a GPU teve média de 6,87 ms e 7,02 ms (abaixo dos 11 ms pedidos), mas ainda teve 8 e 6 quadros acima de 16,7 ms (e 12,61 ms de média numa terceira medição).

Portanto, a conclusão fiel aos fatos é: **o prompt define o teto do projeto e a régua de validação; o modelo define quanto custa, quanto tempo leva e quão perto desse teto você chega**.

## O que tornou o pedido forte

1. **Prioridades ordenadas para conflitos**: quando qualidade visual, fidelidade às fotos, FPS e tamanho brigam, o modelo sabe o que sacrificar primeiro.
2. **Restrições P0 negativas**: proibir `three.js`, assets externos e alocação por quadro bloqueou atalhos fáceis antes da primeira linha de código.
3. **Orçamento numérico no alvo**: 2560×1440 a 120 Hz, GPU média <= 11 ms e máximo <= 16,7 ms durante uma volta roteirizada de 60 s.
4. **Crítico cego com escala objetiva**: um subagente novo a cada rodada vendo apenas renders e referências (nunca o código), classificando defeitos em grave, médio e menor.
5. **Critério de parada explícito**: pronto somente quando não restar nada acima de menor.
6. **Ambiente real declarado**: caminhos exatos de Chrome, Python/Playwright, `ffmpeg`, `node` e pasta `trabalho/`.

## Antes e depois

| Pedido vago | Pedido no padrão Corretor Cego |
|---|---|
| *"Faz um jogo de corrida 3D no navegador."* | **VISÃO**: Uno Mille EP 1996 azul-claro, duas portas, escada de alumínio no teto, em circuito de asfalto. |
| Sem restrições técnicas. | **P0**: WebGPU puro, zero bibliotecas 3D/física, zero assets externos, um `index.html`, zero alocação por quadro. |
| *"Tem que rodar liso."* | **P1**: 2560×1440 no M4 Max; média <= 11 ms e máx <= 16,7 ms numa volta roteirizada de 60 s. |
| IA decide sozinha quando acabou. | **VERIFICAÇÃO / PRONTO QUANDO**: testes de controles + volta gravada + crítico cego novo por rodada até 0 graves. |

## Onde continuar

- Use [PROTOCOLO-CEGO.md](PROTOCOLO-CEGO.md) para transformar qualquer ideia solta nesse formato antes de codificar.
- Consulte [a biblioteca de pedidos](../biblioteca/) e o estudo de caso em [uno-com-escada](../biblioteca/uno-com-escada/README.md) para reaproveitar a estrutura em outros projetos.

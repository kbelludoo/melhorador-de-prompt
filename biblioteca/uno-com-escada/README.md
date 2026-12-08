# Uno com escada — jogo de corrida 3D procedural em WebGPU

Um pedido que transforma "faz um jogo de corrida" num Fiat Uno Mille EP 1996 com escada de alumínio no teto, pilotável num circuito, num único `index.html` sem assets externos e sem biblioteca 3D.

> **Para usar:** copie o link desta página, cole num chat de IA, conte o seu caso (outro carro, outra cena, outro produto visual) e peça o pedido adaptado mantendo a estrutura.

## A ferramenta

- **Modelos**: o mesmo pedido foi dado a três modelos: Claude Fable 5.2 (esforço alto), Claude Opus 5.5 (esforço alto) e GPT-6.2 Astra no Codex (esforço Ultra).
- **Ambiente**: MacBook Pro M4 Max (36 GB), macOS 27.2, Chrome 157 com WebGPU, tela de 120 Hz, 2560×1440. Python 3 com Playwright, `ffmpeg` e `node` no PATH.
- **Preparar antes**: fotos do carro em `referencia/carro/` e capturas de jogos atuais em `referencia/jogo/` (só como patamar de imagem; não estão neste repositório).

## O pedido

Os textos completos, sem cortes, estão na pasta de pedidos:

1. [01-circuito.txt](../../pedidos/01-circuito.txt): o pedido principal (prioridades, restrições, alvo, cena, controles, três verificações, critério de pronto e ambiente). Os três modelos receberam este mesmo texto.
2. [02-som-e-menu.txt](../../pedidos/02-som-e-menu.txt): o pedido seguinte, com controle, painel, tela de início, menu, benchmark e som sintetizado (passado ao Fable 5.2 nas versões Fable e Opus).
3. [03-ajustes.txt](../../pedidos/03-ajustes.txt): três ajustes finais de texto e de volume.

### O que muda para o seu caso (FIXO × VARIÁVEL)

- **Fixo**:
  - A estrutura: `PRIORIDADES` em ordem para conflitos, `RESTRIÇÕES`, `ALVO`, `CENA`, `CONTROLES`, `VERIFICAÇÃO`, `PRONTO QUANDO` e `AMBIENTE`.
  - Restrições negativas explícitas (sem engine, sem biblioteca 3D, sem assets, zero alocação por quadro).
  - Verificação com crítico cego novo a cada rodada, que só vê renders e referências, com escala grave/médio/menor.
  - Volta roteirizada determinística para medir desempenho (média, P99, máximo) e testar controles.
  - Critério de parada: nada acima de "menor".
- **Variável**:
  - O objeto e a cena (carro, pista, paisagem, iluminação).
  - As referências visuais (fotos e capturas).
  - A máquina-alvo e os números do orçamento (resolução, tempo de quadro).
  - Os controles e as câmeras.

## O que saiu

| | Fable 5.2 | Opus 5.5 | GPT-6.2 Astra |
|---|---|---|---|
| Circuito | Serra da Mata | Circuito da Serra | Serra do Lume |
| Esforço | Alto | Alto | Ultra |
| Tempo de trabalho | 7 h 12 min | 5 h | 6 h 49 min |
| Rodadas do crítico visual | 8 | 11 | 19 |
| Defeitos graves na última rodada | 4 | 5 | 0 |
| Preço de API | US$ 347,64 | US$ 87,81 | US$ 371,02 |
| Tamanho no fim do teste | 546 KB | 338 KB | 467 KB |
| Tamanho da versão jogável | 603 KB | 341 KB | 467 KB |

- **Resultado**: três jogos jogáveis, cada um num único `index.html` que abre sem rede, com os mesmos controles básicos e as mesmas restrições respeitadas.
- **Parada**:
  - O Opus parou sozinho na rodada 11, avisando que ainda não estava pronto.
  - O Fable foi interrompido na rodada 8.
  - O Astra foi encerrado após a rodada 19, com 0 graves e 3 médios.
- **Desempenho medido (Astra)**: em duas medições independentes da volta de 60 s, a GPU teve média de 6,87 ms e 7,02 ms, com 8 e 6 de 3.600 quadros acima de 16,7 ms. Uma terceira medição deu 12,61 ms de média, sem causa identificada. O pedido exigia média de até 11 ms e nenhum quadro acima de 16,7 ms, então a meta de máximo não foi cumprida à risca. Detalhes em [PROCESSO.md](../../astra/PROCESSO.md).
- **Limites conhecidos**:
  - Fable e Opus terminaram com defeitos graves abertos (4 e 5).
  - A versão jogável do Astra precisou de correções de compatibilidade para WebKit e Naga.
  - As referências visuais não estão no repositório, então o crítico não pode ser reproduzido com as mesmas imagens.

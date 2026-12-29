# Desenho do A/B executado — casos 06 e 07 (registrado no ciclo 5)

Os casos 06 (automação de planilha em Python) e 07 (roteiro de vídeo de
produto) provam nota do avaliador fora de CLI Nim, mas ainda não têm A/B
executado com modelo. Este desenho fecha a lacuna sem inventar resultado:
o que é determinístico já foi medido; o resto exige rodadas com modelo.

## Parte determinística (medida, sem modelo)

| Caso | Pedido vago | Pedido refinado |
|---|---:|---:|
| 06-automacao-planilha-python | 30/100 | 100/100 |
| 07-roteiro-video-produto | 25/100 | 100/100 |

Nota do avaliador não é prova experimental — é só a régua do pedido.

## Parte com modelo (a executar)

- n = 3 pares por caso, mesmo modelo e temperatura nos dois braços.
- Braço A: pedido vago literal. Braço B: pedido refinado literal.
- Ordem embaralhada e anonimizada; juiz cego novo por par, sem saber o braço.
- Rubrica fixa antes de rodar (0-10 cada): correção/completude,
  restrições respeitadas, verificabilidade da entrega, defeitos graves
  contados à parte (não entram na média, zeram o par se >= 1 grave).
- Caso 06: entrega é script + como testar; juiz confere se trata
  planilha vazia, coluna faltando e e-mail sem credencial no código.
- Caso 07: entrega é roteiro com tempos; juiz confere duração total,
  gancho nos 3 primeiros segundos e chamada para ação sem promessa falsa.
- Critério de sucesso pré-registrado: média B >= média A + 1,0 e
  defeitos graves B <= A, nos dois casos. Se não bater, publicar assim mesmo.
- Registrar prompts, respostas e notas em `resultados/ab-06-07/` com
  bundle/record/status do corretor cego por caso.

## Limite honesto

Enquanto a parte com modelo não rodar, a afirmação válida é só:
"o protocolo eleva a nota do pedido de 25-30 para 100 também fora de
CLI Nim". Qualidade da entrega nesses domínios segue não provada.

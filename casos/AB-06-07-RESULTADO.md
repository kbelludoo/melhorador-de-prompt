# Resultado do A/B executado — casos 06 e 07 (ciclo 6)

Desenho pré-registrado em `AB-06-07-DESENHO.md`: n=3 pares por caso,
mesmo modelo nos dois braços (subagentes), ordem embaralhada e
anonimizada (X/Y), juiz cego novo por par, rubrica 0-10 em
correção/completude, restrições respeitadas e verificabilidade;
defeitos graves contados à parte. Entregas em
`resultados/ab-06-07/entregas/` (a=vago, b=refinado) e pares
anonimizados em `resultados/ab-06-07/pares/`.

## Placar (média da rubrica, graves somados)

| Caso | A vago | B refinado | Diferença | Graves A | Graves B |
|---|---:|---:|---:|---:|---:|
| 06 automação planilha | 5,67 | 9,13 | +3,47 | 6 | 0 |
| 07 roteiro vídeo | 6,77 | 9,43 | +2,67 | 1 | 0 |

Par a par (A -> B): 06: 5,0->9,2; 6,0->9,0; 6,0->9,2.
07: 7,0->9,3; 6,0->9,7; 7,3->9,3. Refinado venceu 6 de 6 pares.

## Critério pré-registrado

Média B >= média A + 1,0 e graves B <= A nos dois casos:
**atingido nos dois** (+3,47 e +2,67; graves 0 contra 6 e 1).

## O que os juízes viram

- Caso 06 vago: os 3 juízes acharam os mesmos 2 graves por entrega —
  envia resumo zerado com planilha vazia/sem coluna e não trava envio
  duplicado. Refinado: valida colunas, não envia zerado, credencial só
  por ambiente, idempotência por log, testes caixa-preta descritos.
- Caso 07 vago: produto só entra em uso aos 8 s, urgência inventada
  ("antes que acabe"), sem método de conferência. Refinado: uso em
  0-2 s, legenda <= 6 palavras, preço sem desconto inventado,
  verificação com cronômetro.

## Limites honestos

- n=3 por caso, um único modelo/família de executores e juízes; juiz é
  modelo, não humano nem execução real (script não rodou contra SMTP,
  vídeo não foi gravado).
- Entrega refinada é mais longa (06: ~20 KB contra ~13 KB; 07: ~5,7 KB
  contra ~3,4 KB): parte do ganho pode ser completude por tamanho.
- Afirmação válida: nestes 2 domínios fora de CLI Nim, o pedido
  refinado produziu entregas melhores e sem defeito grave em 6/6
  pares. Não prova ganho em todo domínio nem com todo modelo.

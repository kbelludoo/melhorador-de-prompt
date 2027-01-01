# Teste grande 2026-12-31 — coocorrência (ciclo 145)

Pedido refinado: 100/100, 0 graves.
Método: `melhorar "<assunto>" --nivel profunda`, 32 assuntos, antes
(CLI 0.4.0 instalada) e depois (regra estrutural), mesmo cache de fontes.

Regra: com 2+ termos de assunto, casar 1 só prova se for o termo
principal no título, termo longo específico no título ou termo
obrigatório; Wikipedia com título de 1 palavra não prova assunto
composto. Nenhum termo novo na lista de genéricos (565 termos).

Placar: antes 29 com fato / 3 sem; depois 25 com fato / 7 sem.
Saíram 3 errados/genéricos: O Príncipe (Maquiavel) p/ castelo,
Compras (definição) p/ lista de compras, Conversores (dispositivos)
p/ conversor de moedas. Perdeu 1 bom: marmita.
Restam genéricos: Boa Viagem (bairro), alongamento de asa,
mudança climática p/ mudança de apartamento.

Suítes 7/7 exit 0: avaliador, cache 9, CLI 39, refino 10
(timeout HTTP na 1ª sob carga, repetida passou), otimização,
A/B 5, pesquisa 125.

Ciclo 146 (contexto final p/ Wikipedia): 22 com fato / 10 sem.
Saíram também podcast genérico, mudança climática e treino
genérico; planilha trocou p/ Google Planilhas. Restam Boa Viagem,
alongamento de asa, food truck definição e xadrez/nim sentido.
Suíte pesquisa 126 OK.

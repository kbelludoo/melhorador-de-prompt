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

Ciclo 147 (sentido pelo título, sem lista nova): os 4
restantes e a marmita. Principal só no parêntese
desambiguador não prova ("Boa Viagem (Salvador)" fora,
"Salvador (Bahia)" dentro); desambiguador fora da consulta
com contexto ausente reprova ("Alongamento (asa)" fora,
rotina dentro; nome próprio com maiúscula é exceção);
unidade após número não é assunto ("Marmita" volta p/
"marmita 1800 calorias"); termo curto no título com
principal só no trecho reprova ("jogo nim" fora, "Xadrez"
dentro p/ "xadrez nim"); título de 1 palavra prova com
assunto efetivo de 1 termo ou resto curto. Parêntese com
2+ termos do assunto é subtítulo ("Nim (linguagem de
programação)" dentro). Food truck: com hambúrguer/cardápio
os fatos já eram os certos; definição só entra se a
consulta for só "food truck" (sentido certo, genérico).
Suítes 7/7 exit 0, pesquisa 127 OK.

Ciclo 148 (instancia especifica pelo nome proprio, sem lista
nova): titulo Wikipedia com palavra capitalizada fora da
consulta (depois da 1a, sigla e sufixo do site fora) e
instancia/lugar nao pedido -- "Corrida Internacional de Sao
Silvestre" p/ "corrida 5 km" e "Energia solar em Portugal"
p/ "energia solar" saem; nome proprio pedido ("Dom
Casmurro", "Tecnica Pomodoro", "Portugal" na consulta) e 1a
palavra ("Fiat Uno") provam. Regua 32: 19 com fato / 13 sem
(aquario voltou com cache novo; 2 errados sairam, nenhum bom
caiu). Suítes 7/7 exit 0, pesquisa 128 OK.

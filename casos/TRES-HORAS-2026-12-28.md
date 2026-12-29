# Três horas melhorando o melhorador — 2026-12-28

Trabalho pedido pelo usuário: melhorar o `melhorador-de-prompt` por
3 horas seguidas (início 20:11 -03), em ciclos curtos, com o
OpenCode como ajudante quando acessível e Muse dirigindo,
conferindo e corrigindo. Pedido refinado com nota 80/100, 0 graves
(`pedidos/2026-12-28-tres-horas-melhorando.md` no workspace de
avaliação). Regras seguidas: Nim puro, 0 Python novo no repo, nada
apagado, sem release, sem segredo em commit, push/merge só pela
dupla verificação.

## Ciclo a ciclo

| Ciclo | O que mudou | Número antes → depois |
|---|---|---|
| 1 | Chave de cache do `bundle` inclui as fontes da pesquisa; `bundle --nivel profunda` traz Wikipedia/Wikidata; versão 0.3.0 | fontes diferentes não reaproveitam mais veredito antigo |
| 2 | Cache de fontes por consulta+nível+mercado+max, TTL 6 h, `--sem-cache-fontes`; `record --pesquisa` deriva a chave sozinho | bundle repetido com pesquisa: 11,4 s → 5 ms; `audit_key` estável |
| 3 | `prompt` aponta termos vagos e sugere métrica por termo; smoke `next`/`status`; teste `--sem-cache-fontes` sem rede | "rápido e robusto" → P99 em ms / defeitos graves ≤ 0 |
| 4 | Lista única de termos vagos (avaliador + prompt + `check --explain`) | "seguro, barato, fácil e confiável": anti-vagueza 25 → 5; refinados seguem 100 |
| 5 | `check --json` com `sugestoes_termos_vagos`; impacto da régua nova nos pedidos reais; desenho A/B 06/07 pré-registrado | 7 pedidos reais: notas idênticas, nenhum abaixo de 80 |
| 6 | A/B executado dos casos 06/07 (n=3 pares, juiz cego); `refine` sugere métrica em comentário sem inflar nota; fix do pipe de 4096 bytes no Windows | ver placares abaixo |
| 7 | Execução real do par 1 do caso 06 contra 5 CSVs; README com placar A/B | refinado R$ 290 correto; vago R$ 11.000 no inválido |
| 8 | Execução dos pares 2 e 3 do caso 06; medição do roteiro 07 par 1 | caso 06 pares 2+3: vago 1/8, refinado 7/8 |
| 9 | Medição dos roteiros 07 pares 2 e 3; este relatório | caso 07, 3 pares: vago 8/24, refinado 20/24 critérios plenos |
| 10 | `prompt "<pedido curto>" --pesquisa` procura o assunto (consulta = pedido ou explícita) e anexa fontes como referência; fix de segfault no Wikidata sem P348 | pedido curto ganha fontes sem o usuário explicar o que já existe informação |
| 11 | `prompt --pesquisa` pré-preenche ESCOPO/CENA com fato citado por fonte, em linha que o avaliador ignora; teste sem rede com cache pré-populado | molde com/sem pesquisa: nota 37 = 37, métricas ancoradas 1 = 1, placeholders 9 = 9 (referência não infla) |

Cada ciclo fechou com suítes verdes, evidência de caixa-preta e
crítico cego novo aprovando com 0 graves (várias rodadas 1
reprovadas por evidência incompleta e corrigidas antes do merge —
o protocolo pegou o próprio trabalho, como devia).

## Placares A/B (fora de CLI Nim)

Juiz cego, n=3 pares por caso (`AB-06-07-RESULTADO.md`):

| Caso | Vago | Refinado | Graves vago → refinado |
|---|---:|---:|---|
| 06 planilha/e-mail | 5,67 | 9,13 | 6 → 0 |
| 07 roteiro de vídeo | 6,77 | 9,43 | 1 → 0 |

Refinado venceu 6 de 6 pares; critério pré-registrado atingido
nos dois casos.

Além do juiz — execução/medição real:

- **Caso 06** (`AB-06-EXECUCAO.md`): scripts rodados de verdade
  contra 5 CSVs. Pares 2+3 nos 4 cenários com comportamento
  esperado: vago 1/8, refinado 7/8. A execução achou erros que
  juiz nenhum viu: vago totalizando R$ 11.000 (par 1) e R$ 140 em
  vez de R$ 90 (par 3) com valor inválido — e um grave no braço
  refinado: o script do par 2 quebra com `KeyError` quando há
  vendedor novo sem semana anterior. Refinado não é sinônimo de
  sem defeito: 1 dos 3 scripts refinados tem esse grave.
- **Caso 07** (`AB-07-EXECUCAO.md`): roteiros medidos com
  cronômetro de fala (150 palavras/min). Critérios plenos:
  vago 8/24, refinado 20/24. Uso até 2 s: vago 1/3, refinado 3/3.
  Preço garantido: vago 0/3, refinado 3/3 no conteúdo. Onde o
  refinado não vence: fala cabendo em todas as cenas, 1/3 pleno
  nos dois braços — a cena do preço nasce apertada nos 3 pares
  refinados (folga 0,6 s; estouro 0,8 s; estouro 0,2 s).

## Números do produto

- `check`: 0,002–0,009 s medidos nos ciclos (alvo ≤ 1 s).
- Bundle com pesquisa repetido: 11,4 s → 5 ms (cache de fontes).
- Otimização de tokens inalterada: pares 285 → 243, corpus
  7890 → 7824 (o corpus cresceu com os documentos novos).
- Suítes ao fim do ciclo 11: avaliador 18 casos, cache 9, CLI 13,
  refino 8, A/B modelos 5, pesquisa 10 — todas verdes localmente;
  otimização idêntica (pares 285 → 243, corpus 7890 → 7824).
- Pesquisa na internet (P7, antes das 3 horas): A/B de qualidade
  9,83 com pesquisa profunda vs 5,83 sem, citações inventadas 0.

## Estado dos merges

Ciclos 1–10 mergeados na `master` (PRs #9 a #20, com branches
refeitas quando houve conflito de ordem). Ciclo 11 refeito em
pasta persistente após reinício da VM que perdeu o clone em
`/tmp` antes do push. Nenhuma release publicada — release é
decisão do usuário.

## Limites honestos

- A/B com n=3 por caso, um único modelo/família de executores e
  juízes; entrega refinada é mais longa, parte do ganho pode ser
  completude por tamanho. Não prova ganho em todo domínio.
- Caso 06: SMTP real e idempotência entre execuções não provados;
  vago do par 2 nunca executou (dependência externa `schedule`),
  o 0/5 dele prova "não roda sem instalar", não a lógica.
- Caso 07: medição de roteiro, não de vídeo gravado; retenção,
  arquivo ≤ 50 MB e crítico cego só existem depois de gravar.
- Detecção de termo vago é por lista fixa; termo fora da lista
  passa sem dica. Pedidos antigos com "seguro/barato" perdem
  pontos na régua nova — intencional, medido sem derrubar nenhum
  pedido real aprovado.
- Fonte em cache pode ficar até 6 h desatualizada dentro do TTL.

## Pendências

- **Ponte do OpenCode ajudante:** o ajudante trabalhou no app do
  PC (auditoria somente-leitura; as sugestões boas viraram os
  ciclos 3–4), mas a ponte tailnet do roteador não respondeu do
  ambiente de Muse durante as 3 horas — os ciclos não dependeram
  dela. Consertar a publicação `tailscale serve` do caminho
  `/router` continua pendente de verificação.
- **Release:** versão 0.3.0 no código, sem release publicada;
  decisão do usuário.
- **Próximos candidatos:** A/B com modelo de outra família;
  executar o caso 06 contra SMTP de teste; gravar um roteiro do
  caso 07 e medir retenção de verdade.

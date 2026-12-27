# Quanto custa encurtar o pedido?

Em 36 pares locais, o consumo caiu de **2.956 para 2.641 tokens** (−10,66%). Os acertos estritos ficaram em **6 de 36** nas duas versões. A análise de conteúdo encontrou uma regressão. Para tarefas com limites ou seleção de números, confira o resultado antes de adotar a versão curta.

## Resultados

Cada linha compara o original com o resultado do otimizador em 12 tarefas. Os contadores são os do servidor de cada modelo, incluindo a formatação de chat. A soma entre modelos descreve esta bateria, sem equivalência de preço ou vocabulário entre eles.

| Modelo local | Acertos estritos | Conteúdo¹ | Entrada | Saída | Total | Teto atingido |
|---|---:|---:|---:|---:|---:|---:|
| [TinyLlama 1.1B Chat Q8_0](tinyllama-1.1b-chat-v1.0.Q8_0.jsonl) | 0 → 0 | 1 → 1 | 628 → 579 | 642 → 617 | 1.270 → 1.196 | 9 → 8 |
| [Gemma 4 E2B Q2_K](gemma-4-e2b-Q2_K.jsonl) | 1 → 1 | 1 → 1 | 436 → 407 | 412 → 233 | 848 → 640 | 6 → 3 |
| [Qwen2.5 1.5B Instruct Q4_K_M](qwen2.5-1.5b-instruct-q4_k_m.jsonl) | 5 → 5 | 9 → 8 | 724 → 691 | 114 → 114 | 838 → 805 | 0 → 0 |
| Total | 6 → 6 | 11 → 10 | 1.788 → 1.677 | 1.168 → 964 | 2.956 → 2.641 | 15 → 11 |

¹ A métrica primária, definida antes do teste, exige fim normal e texto exato desconsiderando espaços externos, ou JSON equivalente com tipos corretos. A segunda leitura foi criada **após observar as respostas**. Aceita espaços junto às vírgulas nas listas numéricas, cercas Markdown em JSON e diferenças de caixa ou pontuação final simples na tradução, negação e lógica. Não atribui pontos a respostas truncadas.

**Caso filtro.** Ao retirar “Por favor,” e iniciar “Liste” com maiúscula, o Qwen trocou `4, 7` por `7, 8`. A tarefa pedia valores maiores que 3 e menores ou iguais a 7 na lista 3, 4, 7 e 8, sem espaços. O original acertou os valores. A versão curta incluiu 8 e omitiu 4. Nos outros oito pares alterados desse modelo, a resposta textual foi idêntica.

**Controles.** Em tradução, unidade e cópia, o otimizador manteve o pedido. Os nove controles produziram respostas idênticas entre versões. Considerando apenas os 27 pares alterados, os tokens caíram de 2.346 para 2.031 (−13,43%) e os acertos estritos ficaram em 4/27 nos dois lados. Os pares alterados testaram a remoção de fórmulas de abertura, sem avaliar todas as regras do otimizador.

## Custo e tempo

API paga em ambas as versões **R$ 0**. Energia e depreciação não foram medidas. Com preço de entrada E e de saída S por milhão de tokens, a diferença simulada é (111 E + 204 S) / 1.000.000 se a mesma tarifa valer para todos os modelos. O [resumo](resumo.json) permite aplicar tarifas por modelo. Dos 315 tokens economizados, 204 vieram de respostas mais curtas, incluindo respostas incorretas. A redução de entrada isolada foi 6,21%.

| Tempo de 36 chamadas por versão | Original | Otimizado |
|---|---:|---:|
| Soma | 77,45 s | 67,61 s |
| Média | 2.151,39 ms | 1.877,97 ms |
| P99 e máximo | 6.175,59 ms | 5.860,03 ms |

P99 pelo posto superior, igual ao máximo nesta amostra pequena. Tempos de requisição local sem carga do modelo nem otimização prévia, em computador compartilhado com outras tarefas, incluindo compilação. Não interprete a diferença como ganho garantido de velocidade.

## Método e reprodução

Windows, llama.cpp build 12340 (8954f1948), CPU com quatro threads, contexto 2.048, um slot, temperatura 0, seed 42, cache de prompt desativado, máximo de 64 tokens e timeout de rede de 120 s. Ordem alternada dentro de cada par. Um ensaio por variante e tarefa. Os dois primeiros modelos tiveram poucos acertos, então acrescentamos o Qwen com os mesmos critérios. Os registros incluem SHA-256 dos GGUF, respostas e contadores. Nenhum peso está no Git. Os arquivos brutos somam 32.625 bytes com LF.

Para conferir as evidências sem modelos, rode na raiz com Python 3.11 ou superior.

```powershell
python avaliador/testar_ab_modelos.py
$dados = (Get-ChildItem resultados/ab-local/*.jsonl).FullName
python avaliador/resumir_ab.py @dados
```

Para uma simulação de tarifa, acrescente `--precos 1 4` ao último comando. Os valores são exemplos hipotéticos por milhão. Para repetir a inferência, prepare o [otimizador local](../../README.md) e substitua os caminhos pelos seus. Use uma pasta nova a cada execução.

```powershell
& $py avaliador/ab_modelos.py C:/llama/llama-server.exe trabalho/nova-rodada C:/modelos/tinyllama-1.1b-chat-v1.0.Q8_0.gguf C:/modelos/gemma-4-e2b-Q2_K.gguf C:/modelos/qwen2.5-1.5b-instruct-q4_k_m.gguf
```

Amostra pequena, duas quantizações de baixo desempenho e muitos cortes impedem concluir que a otimização mantém a qualidade em geral. Uma resposta que falha no formato pode conter informação útil. A métrica exploratória cobre apenas os desvios descritos acima.

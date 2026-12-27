# Otimização semântica por regras

## Pedido reutilizável

VISÃO Compactação sem alterar requisitos explícitos. PRIORIZAR intenção, nota e economia. P0 manter original se houver conflito detectado, queda na nota, novos diagnósticos ou se tokens não diminuírem. Não sobrescrever arquivos. Núcleo Nim sem dependências externas, tokenizador local opcional. P1 após carregar o tokenizador, média <=100 ms P99 <=300 ms máximo <=500 ms em pedidos curtos. CLI <5 MB.
ESCOPO Fórmulas de abertura, limites inclusivos simples e molde conhecido. Incorporar melhorias úteis dos branches. CLI JSON e web. VERIFICAÇÃO Pares esperados, regressão, navegador, contagem real e comparação de versões. Sem promessa de equivalência universal. Aceitar no máximo defeitos menores.

## O que muda

“Por favor, quero que você crie uma API rápida para consultar pedidos” vira “Crie uma API rápida para consultar pedidos”. Limites inclusivos com rótulos conhecidos podem virar comparações. “A cobertura de testes deve ser de no mínimo 95%.” vira “Cobertura de testes >= 95%.”. A regra numérica requer que todas as linhas sejam limites reconhecidos. Frases com condições adicionais ficam intactas.

O modo econômico também reconhece quatro títulos em sequência no protocolo e um sufixo exato do refinador. O corpo dos pedidos estruturados é preservado. O candidato precisa usar menos tokens e passar pelas comparações de nota, métricas, diagnósticos e termos vagos. Conflito detectado mantém o original e retorna código 2. A CLI de avaliação usa código 1 para erro de entrada. O botão depende do caminho do Python passado ao servidor conforme o [guia de execução](../../README.md).

A proteção é heurística. Revise trocas de tom, pedidos autorreferentes, citações e textos com formatação obrigatória. A nota estática e a contagem de tokens não medem a qualidade das respostas geradas. O servidor inicia o Python a cada otimização e aguarda a conclusão. O tempo de inicialização e o carregamento do vocabulário não entram nas medidas aquecidas.

## Medições no Windows com Nim 2.4.2 e o200k_base

| Amostra | Textos reduzidos | Antes | Depois | Economia |
|---|---:|---:|---:|---:|
| Pares sintéticos com saída esperada | 9 de 20 | 285 | 243 | 14,74% |
| Pedidos da pasta casos | 6 de 14 | 7.889 | 7.823 | 0,84% |
| Molde do refinador | 1 de 1 | 95 | 92 | 3,16% |

Nos seis pedidos do repositório só mudaram títulos. O teste reverteu os títulos e comparou o texto integral. Os seis mantiveram 100/100. As contagens podem variar com as quebras de linha e o vocabulário. Os casos foram usados durante o desenvolvimento. Não houve teste independente das respostas finais de um modelo.

| 100 chamadas | Média | P99 | Máximo |
|---|---:|---:|---:|
| Otimizador Python aquecido incluindo subprocessos Nim | 9,05 ms | 13,62 ms | 13,65 ms |
| CLI Nim de refinamento | 7,33 ms | 9,23 ms | 9,89 ms |

Binários locais em bytes: avaliador 463257, corretor 568706, web 830440. Testes 17/17 do avaliador, 9/9 do cache e 5/5 da CLI. Edge em 390 e 1280 px, exemplo de 27 para 21 tokens. Uma revisão cega de duas permitidas, sem defeitos apontados. Aproximadamente 11 minutos de trabalho, sem API de inferência paga nos testes. Custo da revisão indisponível.

## Reproduzir

Após a preparação descrita na raiz, execute no PowerShell

```powershell
& $py -B -X utf8 avaliador/testar_otimizacao.py
python avaliador/testar_refino.py
nim c --mm:orc -d:release -o:avaliador/corretor-cego.exe src/corretor_cego.nim
nim c --mm:orc -d:release avaliador/montar_pacote_cego.nim
nim c -r --mm:orc -d:release avaliador/testar_avaliador.nim
nim c -r --mm:orc -d:release avaliador/testar_cache.nim
nim c -r --mm:orc -d:release avaliador/testar_cli.nim
./avaliador/corretor-cego.exe --help
```

## Contribuições incorporadas

- `muse/p0-cli-corretor-cego` em 94febfa forneceu a CLI, o pacote Nimble e testes. Os instaladores e o workflow de CI ficaram fora. A instalação global e Linux não foram validados.
- `muse/p1-avaliador-anti-gaming` em 7f7ef2d forneceu a análise de seções e moldes incompletos. A integração diferencia `metricas_count` (distintas) de `metricas_ancoradas` (com contexto para pontuar). Ambos os branches passaram nas três suítes em cópias isoladas.
- `muse/p2-casos-e-organizacao` em 58902e8 forneceu dois pares adicionais, testes e o índice do estudo de caso. Foram testados na versão integrada.
- `fix/protocolo-revisao` já fazia parte do histórico da master.

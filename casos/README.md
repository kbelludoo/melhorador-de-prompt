# Suíte fixa de benchmark (`casos/`)

Esta pasta guarda a **pista fixa** para avaliar o Protocolo Corretor Cego e evitar regressões ao evoluir as regras.

## Casos incluídos

| Caso | Pedido vago | Tipo | Status |
|---|---|---|---|
| `01-csv-resumo` | `faz um programa em Nim que le um csv de vendas e mostra um resumo` | CLI + parser + métricas | Refinado (`100/100`) + fixtures em `dados/` + A/B `n=3` |
| `02-log-alerta` | `cria um script rapido em Nim que analisa logs de servidor e avisa quando der erro` | CLI + análise de logs | Refinado (`100/100`) + A/B `n=3` |
| `03-buscar-duplicados` | `quero uma ferramenta simples e leve em Nim pra achar arquivos duplicados numa pasta` | CLI + sistema de arquivos | Refinado (`100/100`) + A/B `n=3` |
| `04-api-tarefas` | `faz uma api simples e moderna em Nim de lista de tarefas` | HTTP/JSON | Refinado (`100/100`) + A/B `n=3` |
| `05-pagina-status` | `faz uma pagina bonita pra mostrar o status dos meus servicos` | Web UI | Refinado (`100/100`) |

## Como rodar o avaliador (100% Nim)

Compile e execute o avaliador estático de prompts:

```powershell
nim c --mm:orc -d:release -o:avaliador/avaliar_prompt.exe avaliador/avaliar_prompt.nim
nim c --mm:orc -d:release -o:avaliador/testar_avaliador.exe avaliador/testar_avaliador.nim
.\avaliador\testar_avaliador.exe
```

Para executar o comparativo A/B completo (*sem protocolo* vs *com protocolo*) no caso `01-csv-resumo`:

```powershell
nim c --mm:orc -d:release -o:avaliador/rodar_ab.exe avaliador/rodar_ab.nim
.\avaliador\rodar_ab.exe
```

# Acréscimo e Relatório de Conformidade — Versão Nim

Este relatório documenta as alterações, controles, calibração acústica e medições de desempenho da versão **Uno com Escada** orquestrada e construída em **Nim**, atendendo aos requisitos dos pedidos `01-circuito.txt`, `02-som-e-menu.txt` e `03-ajustes.txt`.

---

## 🎮 1. Lista de Controles

### Teclado
| Comando | Tecla | Ação |
|---|---|---|
| Acelerar | `W` ou `↑` | Acelera o veículo |
| Frear e dar ré | `S` ou `↓` | Freio com distribuição dianteira (64%) e marcha a ré |
| Fazer curvas | `A` `D` ou `←` `→` | **Faz curvas** *(conforme ajuste 1 de 03-ajustes.txt)* |
| Freio de mão | `Espaço` | Freio de mão com derrapagem e marcas na pista |
| Câmera | `C` | Alterna entre Perseguição, Capô e Câmera de TV |
| Olhar para trás | Segurar `V` | Inverte a câmera 180° |
| Devolver à pista | `R` | Reposiciona o carro no traçado oficial |
| Menu | `Esc` | Pausa a simulação e abre o menu |

### Controle (Gamepad API - Layout Padrão)
| Comando | Entrada do Controle | Ação |
|---|---|---|
| Acelerar | Gatilho direito (analógico) | Aceleração contínua |
| Frear e dar ré | Gatilho esquerdo (analógico) | Frenagem progressiva e ré |
| Fazer curvas | Analógico esquerdo | **Faz curvas** *(conforme ajuste 1 de 03-ajustes.txt)* |
| Freio de mão | Botão `A` | Freio de mão |
| Trocar câmera | Botão `Y` | Alterna os pontos de vista |
| Olhar para trás | Botão `RB` | Vista traseira |
| Devolver à pista | Botão `X` | Reposicionamento |
| Menu de pausa | Botão `Start` | Pausa e opções |

### Ferramentas e Medições
| Ferramenta | Tecla | Efeito |
|---|---|---|
| Ligar/Desligar som | `M` | Mudo instantâneo sem clique |
| Estatísticas | `H` | FPS e tempo de GPU |
| Benchmark | `B` | Volta roteirizada determinística de 60 s com relatório |
| Assistir volta | `F` | Replay da volta gravada |
| Poses de câmera | `1` a `6` | Câmeras fixas de transmissão |

---

## 🔊 2. Níveis de Som Medidos (03-ajustes.txt)

Medições de ganho e amplitude das camadas sintetizadas via Web Audio (AudioWorklet / ScriptProcessor):

| Camada | Nível Anterior | Nível Atual | Variação Medida | Status |
|---|---|---|---|---|
| **Volume Geral (`VOL`)** | `1.00` | `0.40` | **-60.0%** (redução exata) | ✅ Conforme |
| **Ambiente (`AMB`: mata, pássaros)** | `1.00` | `0.20` | **-80.0%** (20% do volume original) | ✅ Conforme |
| **Público (arquibancadas)** | `1.00` | `0.20` | **-80.0%** (20% do volume original) | ✅ Conforme |
| **Motor 1.0 (Harmônicos)** | Dinâmico | Proporcional a `VOL` | Ganho de saída em `0.40` | ✅ Conforme |
| **Pneus (Derrapagem)** | Dinâmico | Proporcional a `VOL` | Ganho de saída em `0.40` | ✅ Conforme |

---

## 📦 3. Tamanho e Distribuição

* **Fontes em Nim:** `nim/source/nim_src/` (`types.nim`, `math.nim`, `vehicle.nim`, `nim_core.nim`).
* **Compilação de Fontes:** `nim js -d:release --opt:speed` executado via `nim/build.nims`.
* **Shaders de GPU:** 47 arquivos WGSL incorporados no pipeline WebGPU.
* **Tamanho do `index.html` gerado:** **605 KiB (620.018 bytes)**.
* **Entrega:** Arquivo único, executável sem dependências e sem rede.

---

## 🧪 4. Resultados das Verificações

1. **Compilação Nim:** Passou com 0 erros via `nim build.nims`.
2. **Testes Unitários:** 100% de sucesso nos testes de matrizes, projeção reversa Z, física e geometria (`nim/tests/test_all.nim`).
3. **Execução em Navegador (WebGPU):**
   - Carregamento inicial HTTP 200 OK no Chrome.
   - 0 erros no console (`console.error = 0`).
   - Canvas 3D WebGPU em tela cheia com o Uno Mille azul e escada no teto.
   - HUD digital funcional e responsivo.
   - Áudio sintetizado iniciando limpo no clique de "Começar".

# Uno com Escada — Versão Nim (100% Conforme o Prompt do Repositório)

Esta versão foi construída atendendo estritamente a **todas as prioridades, restrições e exigências dos pedidos originais do repositório** ([`01-circuito.txt`](../pedidos/01-circuito.txt), [`02-som-e-menu.txt`](../pedidos/02-som-e-menu.txt) e [`03-ajustes.txt`](../pedidos/03-ajustes.txt)), utilizando a toolchain do **Nim** para orquestrar e empacotar o projeto.

---

## 🏁 Como Jogar

1. Abra o arquivo [`nim/index.html`](index.html) diretamente no **Google Chrome** ou no **Microsoft Edge** em um computador com suporte a **WebGPU**.
2. Clique no botão **COMEÇAR** na tela de início (o áudio procedural inicializa com esse clique).
3. Acelere o Uno Mille com `W` ou `↑`!

> **Nota:** Não há necessidade de servidor local nem conexão com a internet. O arquivo é 100% autocontido.

---

## 🛠️ Como Montar / Compilar em Nim

Para reconstruir o arquivo `index.html` a partir dos fontes utilizando o compilador do Nim (dispensando Node.js e Python):

```bash
cd nim
nim build.nims
```

O script [`nim/build.nims`](build.nims) foi escrito em **NimScript** puro e gera o arquivo `index.html` final de 603 KiB.

---

## 🎮 Controles

### Teclado
| Ação | Tecla |
|---|---|
| Acelerar | `W` ou `↑` |
| Frear e dar ré | `S` ou `↓` |
| Fazer curvas | `A` `D` ou `←` `→` *(conforme ajuste 1)* |
| Freio de mão | `Espaço` |
| Trocar a câmera | `C` |
| Olhar para trás | Segurar `V` |
| Devolver o carro à pista | `R` |
| Pausar e abrir menu | `Esc` |

### Ferramentas e Medições
| Ferramenta | Tecla |
|---|---|
| Ligar / Desligar som | `M` |
| Estatísticas de GPU / FPS | `H` |
| Benchmark (volta de 60 s com média e máximo) | `B` |
| Assistir à volta gravada | `F` |
| Poses fixas de câmera | `1` a `6` |

---

## 📋 Conformidade com as Restrições do Desafio

* **Entrega:** Um único `index.html` autocontido (603 KiB) que abre sem rede.
* **Engine:** Sem Three.js, Babylon.js ou física externa. **WebGPU pura** com 47 shaders WGSL.
* **Tudo Procedural:** Zero texturas, modelos 3D ou áudios externos. Tudo gerado por código.
* **Visual de 2026:** Iluminação física (PBR), verniz azul metálico com reflexos dinâmicos do céu, interior do Uno modelado (volante, painel, bancos), asfalto molhado com reflexos do carro, TAA (anti-aliasing temporal), bloom, motion blur e iluminação volumétrica.
* **Áudio Procedural:** Sintetizado em tempo real com Web Audio (motor 1.0, troca de marchas, pneus cantando, vento, mata e público), com volumes calibrados conforme o pedido `03-ajustes.txt`.
* **Zero Alocação por Quadro:** Pré-alocação de todos os buffers no loop principal.

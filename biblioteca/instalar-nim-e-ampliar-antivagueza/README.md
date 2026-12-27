# Instalar toolchain Nim e ampliar caçador de termos vagos (sem quebrar regressão)

Este pedido pega uma instrução vaga do tipo *"faz tudo que conseguir"* e a transforma em uma especificação verificável que (1) instala Nim 2.4.2 + MinGW sem admin numa máquina limpa, (2) recompila e revalida todas as ferramentas do `avaliador/` e (3) amplia a lista de termos vagos do avaliador estático sem quebrar a suíte de regressão. Termina auditada por crítico cego independente e registrada no livro de rodadas.

> **Para usar:** copie o link desta página, cole num chat de IA, conte o seu caso e peça o pedido adaptado mantendo a estrutura.

## A ferramenta

- **Modelo/executor**: OpenCode com GLM-5.3-Flash (z-ai), 1 sessão, 1 rodada de código.
- **Ambiente**: Windows 11, PowerShell, sem Nim/compilador C pré-instalados; downloads oficiais (`nim-lang.org` + winlibs) extraídos com bsdtar em `D:\projetos\tools\`.
- **Preparar antes**: nada além do repositório (o pedido já carrega as URLs e os caminhos).

## O pedido

O texto inteiro está em [`pedido-r1.md`](pedido-r1.md) (cópia do pacote cacheável Bloco 2 usado na rodada 1). Estrutura resumida:

- **VISÃO**: ferramentas compilam do zero numa máquina sem compilador e o caçador de termos vagos cobre vocabulário real, sem quebrar a regressão 20/20.
- **PRIORIDADES**: 1. regressão verde (11/11 + 9/9, exit=0); 2. refinados 100/100; 3. cobertura de termos; 4. zero dependências.
- **RESTRIÇÕES (P0)**: nunca editar `casos/`/`pedidos/`; nunca adicionar termos presentes nos casos refinados ("adequado", "util", "limpo/limpa"); mudança restrita a `avaliar_prompt.nim`; compilação `nim c --mm:orc -d:release` exit=0; UTF-8 preservado.
- **ALVO (P1)**: suítes <= 1500 ms cada; `avaliar_prompt` <= 50 ms/arquivo; evidência do crítico <= 4 KB.
- **VERIFICAÇÃO**: caixa-preta (compilar 9 fontes, 2 suítes, ponta a ponta antes/depois, tempos medidos) + crítico cego novo por rodada.
- **PRONTO QUANDO**: 0 críticos/graves, nada acima de menor; limite de 2 rodadas.

### O que muda para o seu caso (FIXO × VARIÁVEL)

- **Fixo**: estrutura do template, prioridades, método de verificação caixa-preta, crítico cego novo por rodada, critério de parada e limite de rodadas.
- **Variável**: objeto da mudança (qual arquivo/termos), versões de compilador, caminhos de instalação (`D:\projetos\tools\`), metas numéricas de latência/tamanho e a lista de termos vagos do seu domínio.

## O que saiu

- **Execução**: 9/9 fontes compiladas (exit=0, 6,2–12,4 s cada); `testar_avaliador` 11/11 (218,63 ms); `testar_cache` 9/9 (297,87 ms); refinados 100/100 estáveis; pedido de inchaço nota 15 → 5 com termos vagos 3 → 8; CAIXA ALTA acentuada detectada; `--json` e exit codes OK.
- **Latência real `avaliar_prompt` (n=30)**: média 8,34 ms | P99 8,88 ms | máx 28,49 ms. `avaliar_prompt.exe` = 348.524 bytes.
- **Auditoria**: crítico cego `graves=0 | medios=0 | menores=1` → **APROVADA** (1º ciclo de 1 rodada, 0 re-trabalho de código). Defeito menor corrigido na hora (latência real na evidência).
- **Nível 0 validado em produção**: veredito gravado em cache JSONL e recuperado na re-execução com `cache_hit_pct=100,0`, exit=3.
- **Custo/tempo**: ~70 s de compilação total, 315,6 MB de downloads, 1 rodada.
- **Limites**: termos vagos são lista fixa (fora dela não pegam); penalidade satura em 0; 2 subagentes "general" retornaram sem texto nesta sessão (usar "explore" como crítico); registro completo em `trabalho/rodadas.md` (seção 7).

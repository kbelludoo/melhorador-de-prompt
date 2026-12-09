# Integração MBVM-DB + Cache-First (3 Níveis de Economia)

- **Motor externo utilizado**: `D:\projetos\mbvm-db\mbvm.exe` (sem alterações em `D:\projetos\mbvm-db`)
- **Ambiente**: Windows x64, Nim 2.4.2 (`--mm:orc -d:release`)

## Nível 0 — Cache Local de Vereditos (`--cache-db`, 0 tokens)
- **Chave composta (`audit_key`)**: `652d9ae5f8f4ab712c538c0e29b79036f7191bbd` (`sha1(prefix_sha1 + ":" + evid_sha1)`)
- **2ª auditoria com mesma especificação e evidência**: `exit=3`, `local_cache_hit=true`, tempo = **11.56 ms**, pacote `--out` não gerado (**0 tokens** enviados ao LLM).

## Nível 1 — Executor com `mbvm slice-budget` (`avaliador/*.nim` vs fatia cirúrgica)
- **Container gerado (`mbvm build`)**: `D:\projetos\uno-com-escada-main\trabalho\cache-bench\avaliador.mbvm8k2` = **6696 bytes** (`6.5 KB`) em **14.50 ms**
- **Fontes brutos (`9` arquivos em `avaliador/*.nim`)**: **101353 bytes** (~**25339 tokens** estimados)
- **Saída de `mbvm slice-budget ... evaluatePrompt 200`**: **220 bytes** (~**55 tokens** estimados)
- **Redução real de contexto para o Executor**: **-99.8%**
- **Desempenho de `slice-budget` (N = 30 execuções)**: média = **7.80 ms** | P99 = **12.80 ms** | máximo = **12.80 ms**

```text
⚡ [MBVM-NIM] Símbolo 'evaluatePrompt' fatiado por orçamento (200 tokens) em 0.2474 ms (1 símbolos)
@MBVM:slice:target%mode=dynamic_slice

📦 pkg avaliar_prompt
  proc evaluatePrompt*(path: string): AvaliacaoResult
```

## Nível 2 — Crítico Cego (`FIXO → VARIÁVEL` com `montar_pacote_cego.exe`)
- O Crítico Cego **nunca** recebe `.mbvm8k2` nem trechos de `src/`; recebe apenas `Bloco 1 + Bloco 2` fixos (**7.062 bytes** / ~**1.766 tokens**) no KV-cache + evidências compactas no bloco variável (**70,24%** em cache entre rodadas).

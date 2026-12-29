# Package

version       = "0.3.0"
author        = "kbelludoo"
description   = "Melhorador de Prompt - Protocolo Corretor Cego: CLI corretor-cego, avaliador estatico e pacote de auditoria cega em Nim, zero dependencias"
license       = "PolyForm-Noncommercial-1.0.0"
srcDir        = "src"
bin           = @["corretor_cego"]
namedBin      = {"corretor_cego": "corretor-cego"}.toTable

# Dependencies

requires "nim >= 2.2.0"

# Tasks

task test, "Compila as ferramentas em bin/ e roda as suites (avaliador, cache, CLI, refino, otimizacao, A/B)":
  let ext = when defined(windows): ".exe" else: ""
  mkDir("bin")
  let ferramentas = [
    ("avaliador/avaliar_prompt.nim", "avaliar_prompt"),
    ("avaliador/montar_pacote_cego.nim", "montar_pacote_cego"),
    ("src/corretor_cego.nim", "corretor-cego"),
    ("avaliador/testar_avaliador.nim", "testar_avaliador"),
    ("avaliador/testar_cache.nim", "testar_cache"),
    ("avaliador/testar_cli.nim", "testar_cli"),
    ("avaliador/web.nim", "web"),
    ("avaliador/tokens.nim", "tokens"),
    ("avaliador/resumir_ab.nim", "resumir_ab"),
    ("avaliador/ab_modelos.nim", "ab_modelos"),
    ("avaliador/testar_refino.nim", "testar_refino"),
    ("avaliador/testar_otimizacao.nim", "testar_otimizacao"),
    ("avaliador/testar_ab_modelos.nim", "testar_ab_modelos"),
    ("avaliador/testar_pesquisa.nim", "testar_pesquisa"),
    ("avaliador/harness_cientifico.nim", "harness_cientifico"),
    ("avaliador/medir_cache.nim", "medir_cache"),
    ("avaliador/medir_mbvm_cache.nim", "medir_mbvm_cache"),
    ("avaliador/rodar_ab.nim", "rodar_ab"),
  ]
  for (fonte, nome) in ferramentas:
    exec "nim c --mm:orc -d:release --hints:off --warnings:off -o:bin/" &
         nome & ext & " " & fonte
  exec "bin/testar_avaliador" & ext
  exec "bin/testar_cache" & ext
  exec "bin/testar_cli" & ext
  exec "bin/testar_refino" & ext
  exec "bin/testar_otimizacao" & ext
  exec "bin/testar_ab_modelos" & ext
  exec "bin/testar_pesquisa" & ext

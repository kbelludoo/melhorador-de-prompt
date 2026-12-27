# Package

version       = "0.1.0"
author        = "kbelludoo"
description   = "Melhorador de Prompt - Protocolo Corretor Cego: CLI corretor-cego, avaliador estatico e pacote de auditoria cega em Nim, zero dependencias"
license       = "PolyForm-Noncommercial-1.0.0"
srcDir        = "src"
bin           = @["corretor_cego"]
namedBin      = {"corretor_cego": "corretor-cego"}.toTable

# Dependencies

requires "nim >= 2.2.0"

# Tasks

task test, "Compila as ferramentas em bin/ e roda as 3 suites (avaliador, cache, CLI)":
  let ext = when defined(windows): ".exe" else: ""
  mkDir("bin")
  let ferramentas = [
    ("avaliador/avaliar_prompt.nim", "avaliar_prompt"),
    ("avaliador/montar_pacote_cego.nim", "montar_pacote_cego"),
    ("src/corretor_cego.nim", "corretor-cego"),
    ("avaliador/testar_avaliador.nim", "testar_avaliador"),
    ("avaliador/testar_cache.nim", "testar_cache"),
    ("avaliador/testar_cli.nim", "testar_cli"),
  ]
  for (fonte, nome) in ferramentas:
    exec "nim c --mm:orc -d:release --hints:off --warnings:off -o:bin/" &
         nome & ext & " " & fonte
  exec "bin/testar_avaliador" & ext
  exec "bin/testar_cache" & ext
  exec "bin/testar_cli" & ext

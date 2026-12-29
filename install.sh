#!/bin/sh
# Instala a CLI corretor-cego em ~/.local/bin (Linux/macOS).
# Requer Nim >= 2.2 no PATH. Uso: ./install.sh
set -eu
cd "$(dirname "$0")"
command -v nim >/dev/null 2>&1 || { echo "Erro: nim nao encontrado no PATH (instale Nim >= 2.2)"; exit 1; }
BIN_DIR="${CORRETOR_CEGO_BIN_DIR:-$HOME/.local/bin}"
mkdir -p "$BIN_DIR"
nim c --mm:orc -d:release --hints:off --warnings:off \
  -o:"$BIN_DIR/corretor-cego" src/corretor_cego.nim
echo "Instalado: $BIN_DIR/corretor-cego"
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "Aviso: ~/.local/bin nao esta no seu PATH; adicione para chamar 'corretor-cego' direto." ;;
esac
"$BIN_DIR/corretor-cego" --version

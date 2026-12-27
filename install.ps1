# Instala a CLI corretor-cego em %USERPROFILE%\bin (Windows).
# Requer Nim >= 2.2 no PATH. Uso: .\install.ps1
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Get-Command nim -ErrorAction SilentlyContinue)) {
  Write-Error "nim nao encontrado no PATH (instale Nim >= 2.2)"
}
$destino = Join-Path $env:USERPROFILE "bin"
New-Item -ItemType Directory -Force $destino | Out-Null
nim c --mm:orc -d:release --hints:off --warnings:off `
  -o:"$destino\corretor-cego.exe" src/corretor_cego.nim
Write-Host "Instalado: $destino\corretor-cego.exe"
if ($env:PATH -notlike "*$destino*") {
  Write-Host "Aviso: $destino nao esta no seu PATH; adicione para chamar 'corretor-cego' direto."
}
& "$destino\corretor-cego.exe" --version

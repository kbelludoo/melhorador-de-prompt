# Instala a CLI corretor-cego em %USERPROFILE%\bin (Windows).
# Executavel unico, sempre o mesmo nome/caminho:
# %USERPROFILE%\bin\corretor-cego.exe (atualiza no lugar, sem v2/v3).
# Requer Nim >= 2.2 no PATH. Uso: .\install.ps1
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Get-Command nim -ErrorAction SilentlyContinue)) {
  Write-Error "nim nao encontrado no PATH (instale Nim >= 2.2)"
}
$destino = Join-Path $env:USERPROFILE "bin"
$exe = Join-Path $destino "corretor-cego.exe"
New-Item -ItemType Directory -Force $destino | Out-Null
nim c --mm:orc -d:release --hints:off --warnings:off `
  -o:"$exe" src/corretor_cego.nim
# Programa nativo que falha nao lanca erro no PowerShell 5.1:
# sem conferir, o script rodaria um exe velho como se fosse novo.
if ($LASTEXITCODE -ne 0) {
  Write-Error "compilacao falhou (nim saiu com codigo $LASTEXITCODE); $exe nao foi atualizado"
}
if (-not (Test-Path $exe)) {
  Write-Error "compilacao nao gerou $exe"
}
Write-Host "Instalado: $exe"
if ($env:PATH -notlike "*$destino*") {
  Write-Host "Aviso: $destino nao esta no seu PATH; adicione para chamar 'corretor-cego' direto."
}
& $exe --version
if ($LASTEXITCODE -ne 0) {
  Write-Error "$exe --version falhou (codigo $LASTEXITCODE)"
}

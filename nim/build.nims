# build.nims - Build runner oficial do Uno com Escada em Nim
# Conforme exigencias de pedidos/01-circuito.txt, 02-som-e-menu.txt e 03-ajustes.txt

import std/[os, strutils, sequtils, algorithm]

mode = ScriptMode.Verbose

echo "=========================================================="
echo "  Build do Uno com Escada (Fiat Uno Mille EP 1996) em Nim"
echo "=========================================================="

let srcDir = "source"
let nimSrc = srcDir / "nim_src" / "nim_core.nim"
let wgslDir = srcDir / "wgsl"
let jsDir = srcDir / "js"
let shellFile = srcDir / "shell.html"
let buildDir = "build"
let compiledNimJs = buildDir / "game_nim.js"
let outFile = "index.html"

# 1. Compila os fontes Nim para JavaScript otimizado
mkDir(buildDir)
let nimCompileCmd = "nim js -d:release --opt:speed --hints:off --warnings:off -o:" & compiledNimJs & " " & nimSrc
echo "Compilando modulos Nim: " & nimCompileCmd
exec(nimCompileCmd)

if not fileExists(compiledNimJs):
  echo "ERRO: Falha ao compilar modulos Nim!"
  quit(1)

let nimJsCode = readFile(compiledNimJs)

# 2. Carrega Shaders WGSL para o pipeline WebGPU
var wgslEntries: seq[string] = @[]
for kind, path in walkDir(wgslDir):
  if kind == pcFile and path.endsWith(".wgsl"):
    let baseName = extractFilename(path).changeFileExt("")
    let rawContent = readFile(path)
    let escaped = rawContent.replace("\\", "\\\\").replace("`", "\\`").replace("${", "\\${")
    wgslEntries.add("WGSL[\"" & baseName & "\"] = `" & escaped & "`;")

let wgslBundle = "const WGSL = {};\n" & wgslEntries.join("\n")

# 3. Carrega os módulos complementares da engine WebGPU
var jsFiles: seq[string] = @[]
for kind, path in walkDir(jsDir):
  if kind == pcFile and path.endsWith(".js"):
    jsFiles.add(path)

jsFiles.sort()

var jsBundle: seq[string] = @[]
for path in jsFiles:
  let filename = extractFilename(path)
  let content = readFile(path)
  jsBundle.add("// ---- " & filename & "\n" & content)

let combinedJs = jsBundle.join("\n")

# 4. Injeta os Shaders WebGPU, a Engine e o Código Nim dentro do shell.html
let shellHtml = readFile(shellFile)
let fullGameCode = "(()=>{'use strict';\n" &
                   wgslBundle & "\n" &
                   combinedJs & "\n" &
                   "// ==== Codigo Compilado de Fontes Nim ====\n" &
                   nimJsCode & "\n" &
                   "})();"

let finalHtml = shellHtml.replace("/*__CODE__*/", fullGameCode)
writeFile(outFile, finalHtml)

echo "=========================================================="
echo "  BUILD CONCLUIDO COM SUCESSO EM NIM!"
echo "  Arquivo gerado : " & outFile
echo "  Tamanho final  : " & $(finalHtml.len div 1024) & " KiB (" & $finalHtml.len & " bytes)"
echo "  Fontes Nim     : " & nimSrc
echo "  WebGPU Shaders : " & $wgslEntries.len & " arquivos WGSL"
echo "=========================================================="

## Monta o index.html do estudo de caso Uno (astra) concatenando as partes JS.
## Equivalente ao antigo build.py, em Nim puro.
import std/[os, strutils]

let root = parentDir(currentSourcePath())
const parts = ["geometry", "spectators", "world", "car", "drive", "matrices",
               "pavement", "occlusion", "visibility", "canopy", "ambient",
               "render", "hud", "main"]
var scriptParts: seq[string] = @[]
for name in parts:
  scriptParts.add(readFile(root / (name & ".js")))
let script = scriptParts.join("\n")
let outPath = if paramCount() >= 1: absolutePath(paramStr(1))
              else: parentDir(root) / "index.html"
writeFile(outPath, readFile(root / "page.html").replace("/*__GAME__*/", script))
echo extractFilename(outPath), "  ", formatSize(getFileSize(outPath))

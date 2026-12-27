## Testes offline dos criterios, integridade e pareamento (porte de
## testar_ab_modelos.py).
##
## Dependencia: modulos Nim equivalentes aos .py, com esta interface:
##   ab_modelos.correct(answer: string, expected: JsonNode,
##                      finish: string): bool
##     expected string vira JsonNode JString; objeto/lista vao como JsonNode.
##   resumir_ab.load(path: string): tuple[meta: JsonNode,
##       pairs: seq[tuple[original, otimizado: JsonNode]]]
##     levanta ValueError em registro invalido.
##   resumir_ab.report(path: string, precos: seq[float]): JsonNode
##   resumir_ab.contentOk(row: JsonNode): bool
import std/[unittest, os, json, strutils, math]
import ab_modelos
import resumir_ab

let dataDir = parentDir(parentDir(currentSourcePath())) / "resultados" / "ab-local"

suite "A/B de modelos locais":
  test "content_ok flexibiliza so a apresentacao":
    let row = %*{"case": "filtro", "expected": "4,7",
                 "answer": "4, 7", "finish": "stop"}
    check contentOk(row)
    var errada = parseJson($row)
    errada["answer"] = %"7, 8"
    check not contentOk(errada)
    var truncada = parseJson($row)
    truncada["finish"] = %"length"
    check not contentOk(truncada)

  test "correct exato para texto":
    check correct(" 45\n", %"45", "stop")
    for answer in ["45.", "Resposta: 45", "045"]:
      check not correct(answer, %"45", "stop")
    check not correct("45", %"45", "length")
    check not correct("Bom dia!", %"bom dia", "stop")

  test "correct para JSON sem coerção nem chave duplicada":
    let esperado = %*{"total": 7}
    check correct(" { \"total\": 7 } ", esperado, "stop")
    for answer in ["{\"total\":7.0}", "{\"total\":7,\"total\":7}",
                   "{\"total\":\"7\"}", "[]", "7"]:
      check not correct(answer, esperado, "stop")
    check correct("[]", newJArray(), "stop")

  test "amostras reais: n, custo hipotetico e soma das partes":
    var paths: seq[string] = @[]
    for kind, p in walkDir(dataDir):
      if kind == pcFile and p.endsWith(".jsonl"):
        paths.add(p)
    check paths.len >= 2
    for p in paths:
      let result = report(p, @[1.0, 2.0])
      for variant in ["original", "otimizado"]:
        let data = result["todos"][variant]
        check data["n"].getInt() == 12
        let esperado = (float(data["entrada"].getInt()) +
                        2.0 * float(data["saida"].getInt())) / 1e6
        check abs(data["custo_hipotetico"].getFloat() - esperado) < 1e-12
        check data["total"].getInt() ==
              result["alterados"][variant]["total"].getInt() +
              result["controles"][variant]["total"].getInt()

  test "load rejeita uso, nota, ordem e amostra incompleta":
    var primeiro = ""
    for kind, p in walkDir(dataDir):
      if kind == pcFile and p.endsWith(".jsonl"):
        primeiro = p
        break
    check primeiro.len > 0
    var rows: seq[JsonNode] = @[]
    for line in readFile(primeiro).splitLines():
      if line.strip().len > 0:
        rows.add(parseJson(line))
    let tmpDir = getTempDir() / "corretor-cego-teste-ab"
    createDir(tmpDir)
    let path = tmpDir / "invalido.jsonl"
    for erro in ["uso", "nota", "ordem", "incompleto"]:
      var copy: seq[JsonNode] = @[]
      for r in rows:
        copy.add(parseJson($r))
      case erro
      of "uso":
        copy[1]["usage"]["total_tokens"] =
          %(copy[1]["usage"]["total_tokens"].getInt() + 1)
      of "nota":
        copy[1]["ok"] = %(not copy[1]["ok"].getBool())
      of "ordem":
        swap(copy[1], copy[2])
      else:
        copy.setLen(copy.len - 1)
      var linhas: seq[string] = @[]
      for r in copy:
        linhas.add($r)
      writeFile(path, linhas.join("\n"))
      expect ValueError:
        discard load(path)
    removeDir(tmpDir)

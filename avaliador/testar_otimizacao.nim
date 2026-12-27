## Porte de testar_otimizacao.py para Nim puro (so stdlib).
##
## Requer os binarios `tokens` e `avaliar_prompt` compilados ao lado
## deste teste (tokens.nim e CLI, sem interface importavel; a contagem
## independente de tokens usa bpe.nim importado). Sem chamadas a
## modelos. Vocabulario BPE com cache em ~/.cache/corretor-cego.
##
## Compilar e rodar (na raiz do repo):
##   nim c --mm:orc -d:release -o:avaliador/avaliar_prompt avaliador/avaliar_prompt.nim
##   nim c --mm:orc -d:release -o:avaliador/tokens avaliador/tokens.nim
##   nim c --mm:orc -d:release -o:avaliador/testar_otimizacao avaliador/testar_otimizacao.nim
##   ./avaliador/testar_otimizacao

import std/[os, osproc, streams, json, strutils, algorithm, monotimes,
            times, math]
import bpe, tokens

let dirTeste = getAppDir()
let avaliadorExe = dirTeste / (when defined(windows): "avaliar_prompt.exe"
                               else: "avaliar_prompt")

proc rodar(exe: string, args: openArray[string], entrada: string): JsonNode =
  let p = startProcess(exe, args = args, options = {poUsePath})
  p.inputStream.write(entrada)
  p.inputStream.close()
  let saida = p.outputStream.readAll()
  let code = p.waitForExit()
  p.close()
  doAssert code in {0, 2}, exe & " saiu com " & $code & ": " & saida
  parseJson(saida)

proc evaluate(texto: string): JsonNode =
  rodar(avaliadorExe, ["-", "--refinar", "--json"], texto)

# (fonte, esperado); esperado vazio = fonte inalterada
let pairs = [
  ("Eu gostaria que você crie uma tabela de vendas.",
   "Crie uma tabela de vendas."),
  ("Por favor, quero que você crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos.",
   "Crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos."),
  ("Por gentileza, gere o JSON `{\"id\":42}` sem alterar o ID.", ""),
  ("Por favor, liste só os nomes.\r\nNão exiba CPF. 🐍",
   "Liste só os nomes.\r\nNão exiba CPF. 🐍"),
  ("Preciso que você escreva o valor \"A & B\".",
   "Escreva o valor \"A & B\"."),
  ("O tempo de resposta deve ser de no máximo 100 ms.",
   "Tempo de resposta <= 100 ms."),
  ("A cobertura de testes deve ser de no mínimo 95%.",
   "Cobertura de testes >= 95%."),
  ("A latência deve ser menor ou igual a 2,5 ms.\r\nO consumo de memória deve ser de no máximo 2 GB.",
   "Latência <= 2,5 ms.\r\nConsumo de memória <= 2 GB."),
  ("A taxa de sucesso deve ser maior ou igual a 99,9%.",
   "Taxa de sucesso >= 99,9%."),
  ("Por favor, gere o JSON `{\"id\":42}` sem excluir o ID.",
   "Gere o JSON `{\"id\":42}` sem excluir o ID."),
  ("Crie um CSV.", ""),
  ("Por favor, analise a primeira palavra desta frase.", ""),
  ("Por favor, traduza esta mensagem literalmente.", ""),
  ("Por favor, liste os itens.\nUsar X; não usar X", ""),
  ("A latência deve ser de no máximo 5 ms.\nA latência deve ser de no mínimo 10 ms.", ""),
  ("A latência deve ser menor que 5 ms.", ""),
  ("O tempo de resposta deve ser de no máximo 1 ms em laboratório.", ""),
  ("```\nPor favor, crie algo.\n```", ""),
  ("Se possível, crie um relatório.", ""),
  ("Não quero que você gere arquivos.", ""),
]

proc lerUtf8Sig(caminho: string): string =
  result = readFile(caminho)
  if result.startsWith("\xEF\xBB\xBF"):
    result = result[3 .. ^1]

let raiz = parentDir(dirTeste)
var corpus: seq[string] = @[]
# walkDirRec em vez de glob: o padrao com separadores nao casa no Windows.
for caminho in walkDirRec(raiz / "casos"):
  if extractFilename(caminho).startsWith("pedido-"):
    corpus.add(caminho)
corpus.sort()
doAssert corpus.len >= 10, "corpus com " & $corpus.len & " casos"

let enc = carregarBpe()
var total, saved, changes = 0
for (source, esperado) in pairs:
  let data = optimize(source)
  let target = data["refinado"].getStr()
  doAssert target == (if esperado.len > 0: esperado else: source),
    source & " -> " & target & " (" & data["regra"].getStr() & ")"
  let a = contarTokens(enc, source)
  let b = contarTokens(enc, target)
  doAssert a >= b and a - b == data["tokens"]["economia"].getInt() and
           data["delta"].getInt() >= 0
  doAssert optimize(target)["refinado"].getStr() == target
  total += a
  saved += a - b
  if a > b: inc changes
echo "pares ", pairs.len, " reduções ", changes, " tokens ", total,
     " -> ", total - saved, " economia ", saved

total = 0; saved = 0; changes = 0
for caminho in corpus:
  let source = lerUtf8Sig(caminho)
  let data = optimize(source)
  let target = data["refinado"].getStr()
  let a = contarTokens(enc, source)
  let b = contarTokens(enc, target)
  doAssert a >= b and data["delta"].getInt() >= 0, caminho
  if source != target:
    doAssert data["regra"].getStr() == "títulos do protocolo", caminho
    var restored = target
    for (full, short) in Headings:
      restored = restored.replace(short, full)
    doAssert restored == source, caminho
    doAssert data["depois"]["nota"].getInt() == 100, caminho
    inc changes
  doAssert optimize(target)["refinado"].getStr() == target, caminho
  total += a
  saved += a - b
echo "corpus ", corpus.len, " reduções ", changes, " tokens ", total,
     " -> ", total - saved
doAssert changes >= 1

let body = "Crie um relatório."
let wrapped = evaluate(body)["refinado"].getStr()
let meta = optimize(wrapped)
doAssert body in meta["refinado"].getStr() and
         meta["tokens"]["economia"].getInt() > 0 and
         meta["delta"].getInt() >= 0
echo "molde ", meta["tokens"]

var tempos: seq[float] = @[]
for i in 0 ..< 100:
  let inicio = getMonoTime()
  discard optimize(pairs[i mod pairs.len][0])
  tempos.add(float((getMonoTime() - inicio).inNanoseconds) / 1e6)
let avg = sum(tempos) / float(tempos.len)
tempos.sort()
let p99 = tempos[98]
let peak = tempos[^1]
echo "100 chamadas aquecidas média=", avg.formatFloat(ffDecimal, 2),
     " P99=", p99.formatFloat(ffDecimal, 2),
     " máximo=", peak.formatFloat(ffDecimal, 2), " ms"
doAssert avg <= 100 and p99 <= 300 and peak <= 500

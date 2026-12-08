import std/[os, osproc, json, strutils, strformat]

type
  CasoTeste = object
    nome: string
    caminho: string
    esperaVago: bool

let avaliadorExe = getAppDir() / "avaliar_prompt.exe"
if not fileExists(avaliadorExe):
  stderr.writeLine("Erro: avaliador_prompt.exe nao encontrado em " & avaliadorExe)
  quit(1)

let raiz = parentDir(getAppDir())
let casos = @[
  CasoTeste(nome: "01-csv-resumo (vago)", caminho: raiz / "casos" / "01-csv-resumo" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "02-log-alerta (vago)", caminho: raiz / "casos" / "02-log-alerta" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "03-buscar-duplicados (vago)", caminho: raiz / "casos" / "03-buscar-duplicados" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "04-api-tarefas (vago)", caminho: raiz / "casos" / "04-api-tarefas" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "05-pagina-status (vago)", caminho: raiz / "casos" / "05-pagina-status" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "pedidos/01-circuito.txt", caminho: raiz / "pedidos" / "01-circuito.txt", esperaVago: false),
  CasoTeste(nome: "01-csv-resumo (refinado)", caminho: raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "02-log-alerta (refinado)", caminho: raiz / "casos" / "02-log-alerta" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "03-buscar-duplicados (refinado)", caminho: raiz / "casos" / "03-buscar-duplicados" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "04-api-tarefas (refinado)", caminho: raiz / "casos" / "04-api-tarefas" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "05-pagina-status (refinado)", caminho: raiz / "casos" / "05-pagina-status" / "pedido-refinado.md", esperaVago: false)
]

echo "| Caso | Nota | Est. | Verif. | AntiVag | Metricas | Graves | Medios | Menores | Status |"
echo "|---|---:|---:|---:|---:|---:|---:|---:|---:|---|"

var falhou = false
for c in casos:
  let (outp, code) = execCmdEx(quoteShell(avaliadorExe) & " " & quoteShell(c.caminho) & " --json")
  if code != 0:
    stderr.writeLine("Falha ao executar avaliador em " & c.caminho & ": " & outp)
    quit(1)
  let j = parseJson(outp)
  let nota = j["nota"].getInt()
  let est = j["estrutura"].getInt()
  let verif = j["verificabilidade"].getInt()
  let anti = j["anti_vagueza"].getInt()
  let met = j["metricas_count"].getInt()
  let g = j["graves"].len
  let m = j["medios"].len
  let mn = j["menores"].len

  var ok = true
  if c.esperaVago:
    if nota > 30 or g == 0:
      ok = false
  else:
    if nota < 80 or g > 0:
      ok = false

  if not ok:
    falhou = true

  let status = if ok: "OK" else: "FALHA"
  echo &"| {c.nome} | {nota} | {est} | {verif} | {anti} | {met} | {g} | {m} | {mn} | {status} |"

if falhou:
  stderr.writeLine("ERRO: Um ou mais criterios do avaliador estatico falharam.")
  quit(1)
else:
  echo "\nTodos os criterios do avaliador estatico passaram."

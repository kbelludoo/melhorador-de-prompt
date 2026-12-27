import std/[os, osproc, json, strutils, strformat]

type
  CasoTeste = object
    nome: string
    caminho: string
    esperaVago: bool

proc acharRaiz(): string =
  ## Raiz do repo sem depender de onde o binario de teste foi compilado.
  for cand in [parentDir(parentDir(currentSourcePath())),
               parentDir(getAppDir()), getAppDir(), getCurrentDir()]:
    if dirExists(cand / "casos"):
      return cand
  return parentDir(parentDir(currentSourcePath()))

proc acharExe(nome, envVar, raiz: string): string =
  ## Aceita binario com ou sem .exe, em bin/, avaliador/ ou ao lado do teste.
  let doEnv = getEnv(envVar)
  if doEnv.len > 0 and fileExists(doEnv):
    return doEnv
  for dir in [getAppDir(), raiz / "bin", raiz / "avaliador", raiz]:
    for ext in ["", ".exe"]:
      let cand = dir / (nome & ext)
      if fileExists(cand):
        return cand
  return ""

let raiz = acharRaiz()
let avaliadorExe = acharExe("avaliar_prompt", "AVALIADOR_EXE", raiz)
if avaliadorExe.len == 0:
  stderr.writeLine("Erro: avaliar_prompt nao encontrado (compile com `nimble test` ou defina AVALIADOR_EXE)")
  quit(1)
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
  CasoTeste(nome: "05-pagina-status (refinado)", caminho: raiz / "casos" / "05-pagina-status" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "06-automacao-planilha-python (vago)", caminho: raiz / "casos" / "06-automacao-planilha-python" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "06-automacao-planilha-python (refinado)", caminho: raiz / "casos" / "06-automacao-planilha-python" / "pedido-refinado.md", esperaVago: false),
  CasoTeste(nome: "07-roteiro-video-produto (vago)", caminho: raiz / "casos" / "07-roteiro-video-produto" / "pedido-vago.txt", esperaVago: true),
  CasoTeste(nome: "07-roteiro-video-produto (refinado)", caminho: raiz / "casos" / "07-roteiro-video-produto" / "pedido-refinado.md", esperaVago: false)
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

# --- Anti-gaming: armadilhas que antes tiravam 100/100 ---
let tmpDir = getTempDir() / "corretor-cego-test-avaliador"
createDir(tmpDir)

proc notaDe(nome, conteudo: string): tuple[nota, graves: int] =
  let caminho = tmpDir / nome
  writeFile(caminho, conteudo)
  let (outp, code) = execCmdEx(quoteShell(avaliadorExe) & " " &
                               quoteShell(caminho) & " --json")
  if code != 0:
    stderr.writeLine("Falha no avaliador em " & nome & ": " & outp)
    quit(1)
  let j = parseJson(outp)
  (j["nota"].getInt(), j["graves"].len)

let gaming = notaDe("gaming.md", """
VISAO bla bla bla bla bla bla bla bla bla bla bla bla bla bla bla bla
PRIORIDADES nada
RESTRICOES P0 nunca sem nenhum zero proibido nao
ALVO P1 10 ms 20 ms 30 ms 40 kb 50 % 60 hz
ESCOPO CENA INTERFACES CONTROLES
VERIFICACAO caixa-preta teste automatizado unittest
PRONTO QUANDO grave menor rodadas passarem
AMBIENTE FIXO VARIAVEL
""")
echo &"| gaming (secoes vazias + numeros soltos) | {gaming.nota} | graves={gaming.graves} | " &
     (if gaming.nota < 50 and gaming.graves > 0: "OK" else: "FALHA")
if gaming.nota >= 50 or gaming.graves == 0: falhou = true

let molde = notaDe("molde.md", """
[VISAO] <descreva o produto aqui com detalhes>
PRIORIDADES
1. <requisito mais importante do projeto>
RESTRICOES (P0)
- <o que nunca pode quebrar aqui>
ALVO (P1)
- Orcamento: media <= <valor em ms aqui>
VERIFICACAO
- Caixa-preta: <testes que exercitam cada entrada>
PRONTO QUANDO
- <criterio de parada bem definido>
FIXO x VARIAVEL
- Fixo: <estrutura fixa do molde>
- Variavel: <parte variavel do molde>
""")
echo &"| molde nao preenchido (placeholders) | {molde.nota} | graves={molde.graves} | " &
     (if molde.nota < 50 and molde.graves > 0: "OK" else: "FALHA")
if molde.nota >= 50 or molde.graves == 0: falhou = true

# Regressao (uso real): conteudo na linha do cabecalho ("Fixo: ...") conta.
let fixoInline = notaDe("fixo-inline.md", """
VISAO
Ferramenta de linha de comando que baixa um video de URL publica para arquivo local retomando downloads interrompidos.
PRIORIDADES
1. Nunca entregar arquivo corrompido como completo. 2. Retomar apos queda de rede.
RESTRICOES (P0)
Nunca sobrescrever arquivo existente sem confirmacao e nenhuma dependencia externa alem da stdlib.
ALVO (P1)
Download de 100 MB com media >= 20 MB/s e memoria maxima <= 64 MB.
ESCOPO / CENA
Um unico video por execucao, sem playlists nem conversao de formato.
INTERFACES / CONTROLES
Comando baixar com URL e saida opcional, progresso em stderr e resultado em stdout.
VERIFICACAO
Teste de caixa-preta com servidor local conferindo hash do arquivo e retomada apos matar a conexao no meio.
PRONTO QUANDO
Hash confere nos dois cenarios e nenhum defeito grave ou medio aberto.
FIXO x VARIAVEL
Fixo: protocolo, restricoes e criterios de verificacao. Variavel: URL, caminho de saida e tamanho do arquivo.
AMBIENTE
Nim 2.4.4 em Linux e Windows, zero dependencias externas.
""")
echo &"| fixo inline na linha do cabecalho | {fixoInline.nota} | graves={fixoInline.graves} | " &
     (if fixoInline.nota >= 95 and fixoInline.graves == 0: "OK" else: "FALHA")
if fixoInline.nota < 95 or fixoInline.graves > 0: falhou = true

if falhou:
  stderr.writeLine("ERRO: Um ou mais criterios do avaliador estatico falharam.")
  quit(1)
else:
  echo "\nTodos os criterios do avaliador estatico passaram."

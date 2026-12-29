import std/[os, osproc, json, strutils, strformat, unicode]
import avaliar_prompt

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

# Regressao ciclo 18 (performance): minusculas troca unicode.toLower
# no avaliador; a saida tem que ser byte a byte a mesma. BMP inteiro,
# astral amostrado, acentos e UTF-8 invalido contra a referencia.
var minusculasOk = true
var bloco = ""
for cp in 0 .. 0xFFFF:
  if cp >= 0xD800 and cp <= 0xDFFF: continue
  bloco.add(Rune(cp))
  if bloco.len > 8192:
    if minusculas(bloco) != unicode.toLower(bloco): minusculasOk = false
    bloco = ""
if bloco.len > 0 and minusculas(bloco) != unicode.toLower(bloco):
  minusculasOk = false
bloco = ""
var cpAstral = 0x10000
while cpAstral <= 0x10FFFF:
  bloco.add(Rune(cpAstral))
  cpAstral += 37
  if bloco.len > 8192:
    if minusculas(bloco) != unicode.toLower(bloco): minusculasOk = false
    bloco = ""
if bloco.len > 0 and minusculas(bloco) != unicode.toLower(bloco):
  minusculasOk = false
for s in ["", "ABC xyz 123", "VISÃO RESTRIÇÕES ÇÃÕ ÁÉÍÓÚ ÀÂÊÔ Ü",
          "İıſKǄǅǆ ΣΣΣ ẞß", "ﬀ ﬁ ﬂ", "\xC3\x97\xC3\xB7",
          "\xFF\xFE ABC", "\xC3", "\xC3\x28ABC", "abc\x80\x80XYZ",
          "\xE0\x80\x80ABC", "\xF4\x90\x80\x80ABC", "a\x00B\x00Ç"]:
  if minusculas(s) != unicode.toLower(s): minusculasOk = false
echo "| minusculas == unicode.toLower (BMP+astral+invalidos) | " &
     (if minusculasOk: "OK" else: "FALHA")
if not minusculasOk: falhou = true

# Nota dourada com acentos maiusculos: secoes acentuadas tem que
# pontuar igual ao pedido sem acento equivalente.
let acentuado = evaluateText("""
[VISÃO] Ferramenta de linha de comando que baixa um vídeo de URL pública para arquivo local retomando downloads interrompidos após queda de rede.
PRIORIDADES
1. Nunca entregar arquivo corrompido como completo. 2. Retomar após queda de rede sem baixar de novo.
RESTRIÇÕES (P0)
Nunca sobrescrever arquivo existente sem confirmação e nenhuma dependência externa além da biblioteca padrão.
ALVO (P1)
Download de 100 MB com média >= 20 MB/s e memória máxima <= 64 MB em Linux e Windows.
ESCOPO / CENA
Um único vídeo por execução, sem playlists nem conversão de formato ou edição de metadados.
INTERFACES / CONTROLES
Comando baixar com URL e saída opcional, progresso em stderr e resultado final em stdout.
VERIFICAÇÃO
Teste de caixa-preta com servidor local conferindo o hash do arquivo e a retomada após matar a conexão no meio.
PRONTO QUANDO
Hash confere nos dois cenários e nenhum defeito grave ou médio aberto ao final das rodadas.
FIXO × VARIÁVEL
Fixo: protocolo, restrições e critérios de verificação. Variável: URL, caminho de saída e tamanho do arquivo.
AMBIENTE
Nim 2.4.4 em Linux e Windows, zero dependências externas instaladas.
""")
echo &"| pedido acentuado maiusculo (nota dourada) | {acentuado.nota} | graves={acentuado.graves.len} | " &
     (if acentuado.nota >= 95 and acentuado.graves.len == 0: "OK" else: "FALHA")
if acentuado.nota < 95 or acentuado.graves.len > 0: falhou = true

# Ciclo 20 rodada 2: a conta da nota fecha e o placeholder tem
# fonte unica. Componentes - penalidades + ajuste = nota, em
# molde, pedido bom, conflito e texto gigante (clamp incluido).
proc contaFecha(r: AvaliacaoResult): bool =
  r.estrutura + r.verificabilidade + r.antiVagueza -
    r.penalidadePlaceholders - r.penalidadeConflitos -
    r.penalidadeTamanho + r.ajusteLimite == r.nota
let conflito = evaluateText(
  "usar cache\nnao usar cache\nlimite <= 10 ms\nlimite >= 20 ms\n")
var gigante = acentuado
let giganteRes = evaluateText(repeat("palavra concreta do pedido ", 600))
let contaOk = contaFecha(evaluateText("[VISAO] <descreva o produto aqui>\n" &
    "PRIORIDADES\n1. <requisito mais importante>\n" &
    "RESTRICOES (P0)\n- <o que nunca pode quebrar; sem excecao>\n" &
    "PRONTO QUANDO\n- Limite: <N> rodadas\n")) and
  contaFecha(acentuado) and contaFecha(conflito) and
  contaFecha(giganteRes) and gigante.penalidadeTamanho == 0
echo "| conta da nota fecha (componentes-penalidades=total) | " &
     (if contaOk: "OK" else: "FALHA")
if not contaOk: falhou = true

# listarPlaceholders: ';', <N> e palavra minuscula solta (<valor>,
# <arquivo> sem crases, ciclo 23) contam; comparador, tag HTML,
# <...> literal e <arquivo> entre crases nao contam.
let listaPh = listarPlaceholders(
  "<requisito mais importante> <o que nunca quebra; sem excecao> " &
  "<SO, hardware/runtime> <N> media <= X ms check <arquivo> " &
  "preencha <valor> e os <...> e `<caminho>` em <br> <p> texto " &
  "</p> <div> <h1> titulo </h1> <DIV> <span> fim")
let phOk = listaPh == @["<requisito mais importante>",
  "<o que nunca quebra; sem excecao>", "<SO, hardware/runtime>", "<N>",
  "<arquivo>", "<valor>"]
echo "| placeholders fonte unica (; <N> <valor> sim; <= tag HTML e crases nao) | " &
     (if phOk: "OK" else: "FALHA " & $listaPh)
if not phOk: falhou = true

if falhou:
  stderr.writeLine("ERRO: Um ou mais criterios do avaliador estatico falharam.")
  quit(1)
else:
  echo "\nTodos os criterios do avaliador estatico passaram."

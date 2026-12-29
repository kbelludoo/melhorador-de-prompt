## Testes de caixa-preta da CLI corretor-cego (prompt/check/bundle/record/
## next/status), exercitando o binario compilado como um usuario faria.
import std/[unittest, os, osproc, strutils, json, sha1, times]

proc acharRaiz(): string =
  for cand in [parentDir(parentDir(currentSourcePath())),
               parentDir(getAppDir()), getAppDir(), getCurrentDir()]:
    if dirExists(cand / "casos"):
      return cand
  return parentDir(parentDir(currentSourcePath()))

proc acharExe(nome, envVar, raiz: string): string =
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
let cli = acharExe("corretor-cego", "CORRETOR_CEGO_EXE", raiz)
let tmpDir = getTempDir() / "corretor-cego-test-cli"

proc run(args: openArray[string]): tuple[outp: string, code: int] =
  var cmd = quoteShell(cli)
  for a in args: cmd.add(" " & quoteShell(a))
  let (o, c) = execCmdEx(cmd)
  result = (outp: o, code: c)

suite "corretor-cego CLI":
  setup:
    createDir(tmpDir)
    check cli.len > 0

  test "help e version saem com 0":
    check run(["--help"]).code == 0
    let v = run(["--version"])
    check v.code == 0
    check "corretor-cego" in v.outp

  test "check reprova pedido vago e aprova refinado":
    let vago = run(["check", raiz / "casos" / "01-csv-resumo" / "pedido-vago.txt"])
    check vago.code == 1
    let refinado = run(["check", raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"])
    check refinado.code == 0
    check "100/100" in refinado.outp

  test "prompt gera template com todas as secoes":
    let outPath = tmpDir / "pedido.md"
    let r = run(["prompt", "faz um app de tarefas", "--out", outPath])
    check r.code == 0
    let texto = readFile(outPath)
    for secao in ["VISAO", "PRIORIDADES", "RESTRICOES (P0", "ALVO (P1",
                  "VERIFICACAO", "PRONTO QUANDO", "FIXO x VARIAVEL"]:
      check secao in texto

  test "ciclo bundle -> record -> cache hit -> status -> next":
    let pedido = tmpDir / "pedido-ciclo.md"
    let evid = tmpDir / "evidencia.md"
    let pacote = tmpDir / "pacote.md"
    let cacheDb = tmpDir / "vereditos.jsonl"
    let rodadas = tmpDir / "rodadas.md"
    for f in [pacote, cacheDb, rodadas]:
      if fileExists(f): removeFile(f)
    writeFile(pedido, readFile(raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"))
    writeFile(evid, "testes passaram, media 25 ms")

    let b1 = run(["bundle", "--pedido", pedido, "--evidencia", evid,
                  "--rodada", "1", "--out", pacote, "--cache-db", cacheDb])
    check b1.code == 0
    check fileExists(pacote)
    check "INICIO DO BLOCO VARIAVEL" in readFile(pacote)

    let gate = run(["bundle", "--pedido", pedido, "--evidencia", evid,
                    "--rodada", "1", "--gate", "fail"])
    check gate.code == 2

    let rec = run(["record", "--pedido", pedido, "--evidencia", evid,
                   "--rodada", "1", "--veredito", "graves=0 medios=0 menores=1 APROVADA",
                   "--cache-db", cacheDb, "--rodadas", rodadas])
    check rec.code == 0

    let hit = run(["bundle", "--pedido", pedido, "--evidencia", evid,
                   "--rodada", "2", "--cache-db", cacheDb])
    check hit.code == 3
    check "CACHE_LOCAL_HIT" in hit.outp

    let st = run(["status", "--rodadas", rodadas])
    check st.code == 0
    check "APROVADA" in st.outp

    let nx = run(["next", "--rodadas", rodadas])
    check nx.code == 0
    check nx.outp.strip().splitLines()[0] == "2"

  test "record --audit-key grava na chave das fontes, bundle puro nao acerta":
    let pedido = tmpDir / "pedido-auditkey.md"
    let evid = tmpDir / "evidencia-auditkey.md"
    let cacheDb = tmpDir / "vereditos-auditkey.jsonl"
    let rodadas = tmpDir / "rodadas-auditkey.md"
    for f in [cacheDb, rodadas]:
      if fileExists(f): removeFile(f)
    writeFile(pedido, readFile(raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"))
    writeFile(evid, "testes passaram")
    let rec = run(["record", "--pedido", pedido, "--evidencia", evid,
                   "--rodada", "1", "--veredito", "APROVADA",
                   "--audit-key", "chave-com-fontes-x",
                   "--cache-db", cacheDb, "--rodadas", rodadas])
    check rec.code == 0
    check "chave-com-fontes-x" in readFile(rodadas)
    let b = run(["bundle", "--pedido", pedido, "--evidencia", evid,
                 "--rodada", "2", "--cache-db", cacheDb])
    check b.code == 0

  test "status aceita veredito APROVADO (masculino) e rejeita REPROVADO":
    let dir = getTempDir() / "corretor-cego-teste-status"
    createDir(dir)
    let rodadas = dir / "rodadas.md"
    writeFile(rodadas, "| Rodada 1 | APROVADO: 0 graves, 0 medios | abc |\n")
    check run(["status", "--rodadas", rodadas]).code == 0
    writeFile(rodadas, "| Rodada 1 | REPROVADO: 1 grave | abc |\n")
    check run(["status", "--rodadas", rodadas]).code == 1
    removeDir(dir)

  test "status sem rodadas reprova e comando desconhecido sai com 1":
    let vazio = tmpDir / "rodadas-vazio.md"
    if fileExists(vazio): removeFile(vazio)
    check run(["status", "--rodadas", vazio]).code == 1
    check run(["comando-que-nao-existe"]).code == 1

  test "check le de stdin e --explain mostra secoes":
    let refinado = raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"
    # execCmdEx com input: readAll de pipe truncava a saida no Windows.
    let (o, c) = execCmdEx(quoteShell(cli) & " check - --explain",
                           input = readFile(refinado))
    check c == 0
    check "Secoes:" in o
    check "[x] VISAO" in o
    check "ancoradas" in o

  test "prompt aponta termos vagos e sugere metricas sem quebrar molde":
    let r = run(["prompt", "faz algo rápido e robusto"])
    check r.code == 0
    check "VISAO" in r.outp
    check "Dicas: termos vagos" in r.outp
    check "rápido" in r.outp
    check "robusto" in r.outp
    check "P99" in r.outp
    let limpo = run(["prompt", "lista arquivos csv com 10 colunas"])
    check limpo.code == 0
    check "Dicas: termos vagos" notin limpo.outp

  test "check --json traz sugestoes por termo vago sem quebrar campos":
    let arquivo = tmpDir / "vago-json.md"
    writeFile(arquivo, "Quero algo rapido, seguro e barato.\n")
    let r = run(["check", arquivo, "--json"])
    check "\"sugestoes_termos_vagos\"" in r.outp
    check "\"termo\":\"rapido\"" in r.outp or "\"termo\": \"rapido\"" in r.outp
    check "metrica_sugerida" in r.outp
    check "\"nota\"" in r.outp
    check "\"termos_vagos\"" in r.outp
    let limpo = tmpDir / "limpo-json.md"
    writeFile(limpo, "ALVO (P1): P99 <= 200 ms em 100 casos.\n")
    let r2 = run(["check", limpo, "--json"])
    check "\"sugestoes_termos_vagos\":[]" in r2.outp or
          "\"sugestoes_termos_vagos\": []" in r2.outp

  test "termos vagos unificados: prompt e check --explain sugerem metrica":
    # seguro/barato/facil/confiavel antes so apareciam nas dicas do prompt;
    # agora a lista e unica e o avaliador tambem detecta.
    let r = run(["prompt", "faz algo seguro, barato, fácil e confiável"])
    check r.code == 0
    check "Dicas: termos vagos" in r.outp
    for termo in ["seguro", "barato", "fácil", "confiável"]:
      check termo in r.outp
    check "casos de ataque" in r.outp
    check "custo maximo" in r.outp
    let pedido = tmpDir / "pedido-vago-ciclo4.md"
    writeFile(pedido, "VISAO\nSistema seguro e barato para todos.\n")
    let c = run(["check", pedido, "--explain"])
    check "Termos vagos:" in c.outp
    check "seguro" in c.outp
    check "Sugestoes de metrica por termo vago:" in c.outp
    check "casos de ataque" in c.outp
    check "custo maximo" in c.outp

  test "record cria rodadas em pasta nova e smoke next/status 2 rodadas":
    let dir = getTempDir() / "corretor-cego-teste-ciclo3"
    removeDir(dir)
    let pedido = tmpDir / "pedido-ciclo3.md"
    let evid = tmpDir / "evidencia-ciclo3.md"
    writeFile(pedido, readFile(raiz / "casos" / "01-csv-resumo" / "pedido-refinado.md"))
    writeFile(evid, "testes passaram")
    let rodadas = dir / "sub" / "rodadas.md"
    let cacheDb = dir / "vereditos.jsonl"
    for rodada in ["1", "2"]:
      let rec = run(["record", "--pedido", pedido, "--evidencia", evid,
                     "--rodada", rodada, "--veredito", "APROVADA 0 graves",
                     "--cache-db", cacheDb, "--rodadas", rodadas])
      check rec.code == 0
    check fileExists(rodadas)
    let nx = run(["next", "--rodadas", rodadas])
    check nx.code == 0
    check nx.outp.strip().splitLines()[0] == "3"
    check run(["status", "--rodadas", rodadas]).code == 0
    removeDir(dir)

  test "prompt curto --pesquisa anexa fontes do cache e dicas, sem rede":
    # Cache de fontes pre-populado: prova a montagem sem tocar a rede.
    let cacheDir = tmpDir / "cache-fontes-ciclo10"
    createDir(cacheDir / "fontes")
    proc semearCache(consulta: string) =
      let chave = $secureHash(consulta & "|rapida|en-US|5")
      writeFile(cacheDir / "fontes" / (chave & ".json"),
        $(%*{"gravado_em": epochTime(), "fontes": [
          {"titulo": "Fiat Uno 1994 ficha tecnica",
           "url": "https://exemplo.invalid/uno94",
           "trecho": "motor 1.0, 58 cv"}]}))
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    defer: delEnv("CORRETOR_CEGO_CACHE_DIR")
    # Com valor: consulta explicita.
    semearCache("Fiat Uno 1994 especificacoes")
    let r = run(["prompt", "faca um Uno 94 rapido", "--pesquisa",
                 "Fiat Uno 1994 especificacoes"])
    check r.code == 0
    check "VISAO" in r.outp
    check "REFERENCIAS PESQUISADAS (referencia, nao sao requisitos)" in r.outp
    check "Fiat Uno 1994 ficha tecnica" in r.outp
    check "https://exemplo.invalid/uno94" in r.outp
    check "Dicas: termos vagos" in r.outp
    check "P99" in r.outp
    # Sem valor: consulta limpa do pedido ("faca um Uno 94" -> "Uno 94").
    semearCache("Uno 94")
    let r2 = run(["prompt", "faca um Uno 94", "--pesquisa"])
    check r2.code == 0
    check "REFERENCIAS PESQUISADAS" in r2.outp
    check "motor 1.0, 58 cv" in r2.outp
    # Nivel invalido continua erro claro.
    let r3 = run(["prompt", "faca um Uno 94", "--pesquisa",
                  "--nivel", "turbo"])
    check r3.code == 1
    # Ciclo 11: ESCOPO pre-preenchido com fato citado, sem inflar nota.
    let semPath = tmpDir / "molde-sem-pesquisa.md"
    let comPath = tmpDir / "molde-com-pesquisa.md"
    check run(["prompt", "faca um Uno 94", "--out", semPath]).code == 0
    check run(["prompt", "faca um Uno 94", "--pesquisa",
               "--out", comPath]).code == 0
    let comTexto = readFile(comPath)
    let posFato = comTexto.find(
      "# Referencia a confirmar (nao e requisito): motor 1.0, 58 cv")
    check posFato > comTexto.find("ESCOPO / CENA")
    check posFato < comTexto.find("INTERFACES / CONTROLES")
    check "https://exemplo.invalid/uno94" in comTexto
    let semJson = parseJson(run(["check", "--json", semPath]).outp)
    let comJson = parseJson(run(["check", "--json", comPath]).outp)
    check comJson["nota"].getInt() == semJson["nota"].getInt()
    check comJson["metricas_ancoradas"].getInt() ==
          semJson["metricas_ancoradas"].getInt()
    check comJson["placeholders_nao_preenchidos"].getInt() ==
          semJson["placeholders_nao_preenchidos"].getInt()

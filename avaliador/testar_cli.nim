## Testes de caixa-preta da CLI corretor-cego (prompt/check/bundle/record/
## next/status), exercitando o binario compilado como um usuario faria.
import std/[unittest, os, osproc, strutils, json, sha1, times, streams]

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
           "trecho": "O Uno 1994 tem motor 1.0, 58 cv"}]}))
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
      "# Referencia a confirmar (nao e requisito): O Uno 1994 tem motor 1.0, 58 cv")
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

  test "check e refine --pesquisa com cache, sem rede, sem inflar nota":
    # Cache pre-populado: fonte do assunto + lixo fora do assunto
    # (cobertura do ciclo 15 tem que barrar o lixo nos dois).
    let cacheDir = tmpDir / "cache-fontes-ciclo16"
    createDir(cacheDir / "fontes")
    proc semear(consulta: string, fontes: JsonNode) =
      let chave = $secureHash(consulta & "|rapida|en-US|5")
      writeFile(cacheDir / "fontes" / (chave & ".json"),
        $(%*{"gravado_em": epochTime(), "fontes": fontes}))
    semear("bicicleta aro 29", %*[
      {"titulo": "Roda de bicicleta (Wikipedia pt)",
       "url": "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
       "trecho": "aro de 29 polegadas, manejo rapido"},
      {"titulo": "Indonesia PDP Law",
       "url": "https://exemplo.invalid/pdp",
       "trecho": "Personal Data Protection Law"}])
    semear("assunto sem fonte", %*[
      {"titulo": "Indonesia PDP Law",
       "url": "https://exemplo.invalid/pdp",
       "trecho": "Personal Data Protection Law"}])
    # Mesma consulta no nivel profunda (cache separado por nivel).
    let chaveProf = $secureHash("assunto sem fonte|profunda|en-US|5")
    writeFile(cacheDir / "fontes" / (chaveProf & ".json"),
      $(%*{"gravado_em": epochTime(), "fontes": [
        {"titulo": "Indonesia PDP Law",
         "url": "https://exemplo.invalid/pdp",
         "trecho": "Personal Data Protection Law"}]}))
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    defer: delEnv("CORRETOR_CEGO_CACHE_DIR")

    let pedido = tmpDir / "pedido-bike-ciclo16.md"
    writeFile(pedido, "[VISAO] monte uma bicicleta aro 29 rapida\n")

    # check sem valor: consulta sai da VISAO; nota e exit iguais.
    let sem = run(["check", pedido])
    let com = run(["check", pedido, "--pesquisa"])
    check com.code == sem.code
    check "Fontes do assunto (referencia, nao mudam a nota)" in com.outp
    check "Roda de bicicleta (Wikipedia pt)" in com.outp
    check "Indonesia" notin com.outp
    let semJ = parseJson(run(["check", pedido, "--json"]).outp)
    let comJ = parseJson(run(["check", pedido, "--json",
                              "--pesquisa"]).outp)
    check comJ["nota"].getInt() == semJ["nota"].getInt()
    check comJ["metricas_ancoradas"].getInt() ==
          semJ["metricas_ancoradas"].getInt()
    check comJ["consulta_pesquisa"].getStr() == "bicicleta aro 29"
    check comJ["fontes"].len == 1
    check comJ["fontes"][0]["url"].getStr() ==
          "https://pt.wikipedia.org/wiki/Roda_de_bicicleta"
    check "sugestoes_termos_vagos" in comJ  # campos antigos intactos
    check "fontes" notin semJ  # sem --pesquisa, JSON como antes

    # Aprovado continua aprovado (exit 0) com fontes ao lado.
    let aprovado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    let okCom = run(["check", aprovado, "--pesquisa",
                     "bicicleta aro 29"])
    check okCom.code == 0
    check "100/100" in okCom.outp
    check "Roda de bicicleta" in okCom.outp

    # Sem fonte do assunto: aviso claro, exit conforme o check normal.
    let semFonte = run(["check", aprovado, "--pesquisa",
                        "assunto sem fonte"])
    check semFonte.code == 0
    check "Aviso: nenhuma fonte do assunto" in semFonte.outp
    # Ciclo 31: na rapida o aviso aponta o nivel que resolve
    # (profunda le Wikipedia pt); ja na profunda, nao repete a dica.
    check "--nivel profunda" in semFonte.outp
    let semFonteProf = run(["check", aprovado, "--pesquisa",
                            "assunto sem fonte", "--nivel", "profunda"])
    check semFonteProf.code == 0
    check "Aviso: nenhuma fonte do assunto" in semFonteProf.outp
    check "--nivel profunda" notin semFonteProf.outp
    let semFonteJ = parseJson(run(["check", aprovado, "--json",
      "--pesquisa", "assunto sem fonte"]).outp)
    check semFonteJ["nota"].getInt() == 100
    check semFonteJ["fontes"].len == 0
    check "nenhuma fonte do assunto" in
          semFonteJ["aviso_pesquisa"].getStr()
    check run(["check", pedido, "--pesquisa",
               "assunto sem fonte"]).code == sem.code

    # refine sem pesquisa x com pesquisa: antes=depois nos numeros.
    let refSem = parseJson(run(["refine", pedido, "--json"]).outp)
    let refCom = parseJson(run(["refine", pedido, "--json",
                                "--pesquisa"]).outp)
    check refCom["antes"]["nota"].getInt() ==
          refSem["antes"]["nota"].getInt()
    check refCom["depois"]["nota"].getInt() ==
          refSem["depois"]["nota"].getInt()
    check refCom["depois"]["metricas_ancoradas"].getInt() ==
          refSem["depois"]["metricas_ancoradas"].getInt()
    check refCom["depois"]["placeholders_nao_preenchidos"].getInt() ==
          refSem["depois"]["placeholders_nao_preenchidos"].getInt()
    check refCom["delta"].getInt() == refSem["delta"].getInt()
    check refCom["fontes"].len == 1
    check "fontes" notin refSem
    let refinado = refCom["refinado"].getStr()
    check "REFERENCIAS PESQUISADAS (referencia, nao sao requisitos)" in
          refinado
    check "Indonesia" notin refinado
    let posFato = refinado.find("aro de 29 polegadas")
    check posFato > refinado.find("ESCOPO / CENA")
    check posFato < refinado.find("INTERFACES / CONTROLES")

    # refine --out grava o documento com referencias; stdin tambem.
    let outPath = tmpDir / "refinado-bike-ciclo16.md"
    let rOut = run(["refine", pedido, "--pesquisa",
                    "--out", outPath])
    check rOut.code == 0
    check "Fontes do assunto anexadas como referencia: 1" in rOut.outp
    check "REFERENCIAS PESQUISADAS" in readFile(outPath)
    # Rodar de novo no ja-referenciado nao duplica.
    let rDeNovo = run(["refine", outPath, "--pesquisa",
                       "--out", tmpDir / "refinado-bike-2.md"])
    check rDeNovo.code == 0
    check "ja tem referencias pesquisadas" in rDeNovo.outp
    check readFile(tmpDir / "refinado-bike-2.md")
            .count("REFERENCIAS PESQUISADAS") == 1

    # Sem fonte no refine: aviso, documento sem referencia, exit 0.
    let rSemFonte = run(["refine", pedido, "--pesquisa",
                         "assunto sem fonte"])
    check rSemFonte.code == 0
    check "Aviso: nenhuma fonte do assunto" in rSemFonte.outp
    check "REFERENCIAS PESQUISADAS" notin rSemFonte.outp
    check "PRIORIDADES" in rSemFonte.outp

    # Nivel invalido continua erro claro nos dois.
    check run(["check", pedido, "--pesquisa",
               "--nivel", "turbo"]).code == 1
    check run(["refine", pedido, "--pesquisa",
               "--nivel", "turbo"]).code == 1
    # refine basico sem pesquisa e arquivo inexistente.
    check run(["refine", pedido]).code == 0
    check run(["refine", tmpDir / "nao-existe.md"]).code == 1

  test "robustez pesquisa: sem rede, stopwords, cache corrompido, teto":
    # Sem rede externa: PATH vazio = sem curl/wget p/ a CLI filha.
    let cacheDir = tmpDir / "cache-fontes-ciclo17"
    createDir(cacheDir / "fontes")
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    let pathOriginal = getEnv("PATH")
    putEnv("PATH", "/nonexistent")
    defer:
      putEnv("PATH", pathOriginal)
      delEnv("CORRETOR_CEGO_CACHE_DIR")
    let aprovado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    let pedido = tmpDir / "pedido-bike-ciclo17.md"
    writeFile(pedido, "[VISAO] monte uma bicicleta aro 29 rapida\n")

    # Sem rede: prompt entrega o molde com aviso (antes: exit 1,
    # molde perdido); check/refine mantem nota e exit.
    let ini = epochTime()
    let p = run(["prompt", "faca um Uno 94", "--pesquisa",
                 "--sem-cache-fontes", "--timeout-pesquisa", "5"])
    check p.code == 0
    check "VISAO" in p.outp
    check "Aviso: pesquisa nao respondeu" in p.outp
    check "molde gerado sem referencias" in p.outp
    let cOk = run(["check", aprovado, "--pesquisa",
                   "bicicleta aro 29", "--sem-cache-fontes"])
    check cOk.code == 0
    check "100/100" in cOk.outp
    check "Aviso: pesquisa nao respondeu" in cOk.outp
    let semPesquisa = run(["check", pedido])
    let cReprovado = run(["check", pedido, "--pesquisa",
                          "--sem-cache-fontes"])
    check cReprovado.code == semPesquisa.code
    check "Aviso: pesquisa nao respondeu" in cReprovado.outp
    let r = run(["refine", pedido, "--pesquisa",
                 "--sem-cache-fontes"])
    check r.code == 0
    check "PRIORIDADES" in r.outp
    check "Aviso: pesquisa nao respondeu" in r.outp
    check "REFERENCIAS PESQUISADAS" notin r.outp
    # Pesquisa direta e bundle sem rede: erro claro exit 1.
    let direta = run(["pesquisa", "bicicleta aro 29",
                      "--sem-cache-fontes"])
    check direta.code == 1
    check "Erro:" in direta.outp
    let evid = tmpDir / "evidencia-ciclo17.md"
    writeFile(evid, "testes passaram")
    let b = run(["bundle", "--pedido", aprovado, "--evidencia", evid,
                 "--rodada", "1", "--pesquisa", "bicicleta aro 29",
                 "--sem-cache-fontes"])
    check b.code == 1
    check "Erro:" in b.outp
    # Tudo acima sem travar: teto folgado p/ CI lenta.
    check epochTime() - ini < 30.0

    # Consulta vazia/so stopwords: nao busca lixo (nem chama
    # curl: "not found" fora da saida), aviso/erro claro.
    let stopDireta = run(["pesquisa", "faca um"])
    check stopDireta.code == 1
    check "sem assunto" in stopDireta.outp
    check "not found" notin stopDireta.outp
    let stopPrompt = run(["prompt", "faca um", "--pesquisa"])
    check stopPrompt.code == 0
    check "VISAO" in stopPrompt.outp
    check "sem assunto" in stopPrompt.outp
    check "not found" notin stopPrompt.outp
    let stopCheck = run(["check", aprovado, "--pesquisa", "de a o"])
    check stopCheck.code == 0
    check "sem assunto" in stopCheck.outp
    check "not found" notin stopCheck.outp
    let stopJson = parseJson(run(["check", aprovado, "--json",
      "--pesquisa", "de a o"]).outp)
    check stopJson["nota"].getInt() == 100
    check stopJson["fontes"].len == 0
    check "sem assunto" in stopJson["aviso_pesquisa"].getStr()

    # Cache corrompido (estrutura errada + futuro): miss sem
    # crash, tenta a rede, aviso normal. O arquivo ruim NAO e
    # apagado no miss (ciclo 27: apagar destruia cache expirado
    # sem rede e podia apagar o fresco de outra CLI/web; a
    # proxima busca com fonte renomeia por cima).
    let chave = $secureHash("bicicleta aro 29|rapida|en-US|5")
    let caminhoCache = cacheDir / "fontes" / (chave & ".json")
    writeFile(caminhoCache,
      "{\"gravado_em\":9999999999,\"fontes\":\"lixo\"}")
    let corrompido = run(["check", aprovado, "--pesquisa",
                          "bicicleta aro 29"])
    check corrompido.code == 0
    check "100/100" in corrompido.outp
    check "Aviso: pesquisa nao respondeu" in corrompido.outp
    check "unhandled exception" notin corrompido.outp
    check fileExists(caminhoCache)

    # --timeout-pesquisa invalido: erro claro exit 1, sem buscar.
    for valor in ["0", "999", "abc"]:
      let t = run(["pesquisa", "bicicleta aro 29",
                   "--timeout-pesquisa", valor])
      check t.code == 1
      check "--timeout-pesquisa" in t.outp
      check "not found" notin t.outp
    check run(["check", aprovado, "--pesquisa",
               "--timeout-pesquisa", "0"]).code == 1
    check run(["prompt", "faca um Uno 94", "--pesquisa",
               "--timeout-pesquisa", "999"]).code == 1

  test "record sem rede nao grava, status offline, JSON compativel":
    # Rodada 2 do ciclo 17 (critico cego): record --pesquisa sem
    # rede era o unico comando sem prova; e a compatibilidade do
    # JSON (campos novos so com --pesquisa) nao estava fechada.
    let cacheDir = tmpDir / "cache-fontes-ciclo17-r2"
    createDir(cacheDir / "fontes")
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    let pathOriginal = getEnv("PATH")
    putEnv("PATH", "/nonexistent")
    defer:
      putEnv("PATH", pathOriginal)
      delEnv("CORRETOR_CEGO_CACHE_DIR")
    let aprovado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    let evid = tmpDir / "evidencia-ciclo17-r2.md"
    writeFile(evid, "testes passaram")
    let rodadas = tmpDir / "rodadas-ciclo17-r2.md"
    let cacheDb = tmpDir / "vereditos-ciclo17-r2.jsonl"
    for f in [rodadas, cacheDb]:
      if fileExists(f): removeFile(f)
    # Sem rede: erro claro exit 1, igual pesquisa/bundle, e NADA
    # gravado (sem veredito fantasma no cache nem em rodadas).
    let rec = run(["record", "--pedido", aprovado,
                   "--evidencia", evid, "--rodada", "1",
                   "--veredito", "APROVADA", "--pesquisa",
                   "bicicleta aro 29", "--sem-cache-fontes",
                   "--cache-db", cacheDb, "--rodadas", rodadas])
    check rec.code == 1
    check "Erro:" in rec.outp
    check "Veredito registrado" notin rec.outp
    check not fileExists(rodadas)
    check not fileExists(cacheDb)
    # Stopwords no record: mesmo erro claro, tambem sem gravar.
    let recStop = run(["record", "--pedido", aprovado,
                       "--evidencia", evid, "--rodada", "1",
                       "--veredito", "APROVADA", "--pesquisa",
                       "de a o", "--cache-db", cacheDb,
                       "--rodadas", rodadas])
    check recStop.code == 1
    check "sem assunto" in recStop.outp
    check not fileExists(rodadas)
    # Status e offline: sem rodadas exit 1; REPROVADA exit 1 e
    # APROVADA exit 0 mesmo com PATH vazio (sem curl/wget).
    let stVazio = run(["status", "--rodadas", rodadas])
    check stVazio.code == 1
    check "SEM RODADAS" in stVazio.outp
    writeFile(rodadas,
      "| Rodada 1 | graves=0 medios=5 menores=2 REPROVADA | x |\n")
    check run(["status", "--rodadas", rodadas]).code == 1
    writeFile(rodadas,
      "| Rodada 2 | graves=0 medios=0 menores=1 APROVADA | x |\n")
    let stOk = run(["status", "--rodadas", rodadas])
    check stOk.code == 0
    check "STATUS: APROVADA" in stOk.outp

    # Compatibilidade: sem --pesquisa o JSON e o antigo (sem
    # consulta_pesquisa/fontes/aviso_pesquisa); com --pesquisa sem
    # assunto, fontes=[] + aviso_pesquisa e TODOS os campos
    # antigos com o mesmo valor (nota/exit intactos).
    let semJ = parseJson(run(["check", aprovado, "--json"]).outp)
    for campo in ["consulta_pesquisa", "fontes", "aviso_pesquisa"]:
      check campo notin semJ
    let comRun = run(["check", aprovado, "--json",
                      "--pesquisa", "de a o"])
    check comRun.code == 0
    let comJ = parseJson(comRun.outp)
    check comJ["fontes"].len == 0
    check "sem assunto" in comJ["aviso_pesquisa"].getStr()
    check comJ["consulta_pesquisa"].getStr() == "de a o"
    for campo, valor in semJ:
      check campo in comJ
      check comJ[campo] == valor
    # Idem no refine: sem --pesquisa sem campos novos; com
    # stopwords, fontes=[] + aviso e refinado/notas identicos.
    let pedido = tmpDir / "pedido-bike-ciclo17-r2.md"
    writeFile(pedido, "[VISAO] monte uma bicicleta aro 29 rapida\n")
    let refSem = parseJson(run(["refine", pedido, "--json"]).outp)
    for campo in ["consulta_pesquisa", "fontes", "aviso_pesquisa"]:
      check campo notin refSem
    let refCom = parseJson(run(["refine", pedido, "--json",
                                "--pesquisa", "de a o"]).outp)
    check refCom["fontes"].len == 0
    check "sem assunto" in refCom["aviso_pesquisa"].getStr()
    for campo in ["refinado", "antes", "depois", "delta",
                  "conflitos", "pendencias"]:
      check refCom[campo] == refSem[campo]

  test "complementar do termo especifico via cache, sem rede":
    # Ciclo 19: fonte principal generica no cache + ficha
    # especifica no cache da busca complementar ("Fiat Uno 1994
    # ficha tecnica", mercado pt-BR) -> ESCOPO abre com o fato de
    # 1994. PATH vazio prova que nao tocou a rede. Cache negativo
    # da complementar (bicicleta) mantem o generico com limite
    # registrado, tambem sem rede.
    let cacheDir = tmpDir / "cache-fontes-ciclo19"
    createDir(cacheDir / "fontes")
    proc semear(chaveBruta: string, fontes: JsonNode) =
      let chave = $secureHash(chaveBruta)
      writeFile(cacheDir / "fontes" / (chave & ".json"),
        $(%*{"gravado_em": epochTime(), "fontes": fontes}))
    semear("Uno 94|rapida|en-US|5", %*[
      {"titulo": "Fiat Uno (Wikipedia pt)",
       "url": "https://pt.wikipedia.org/wiki/Fiat_Uno",
       "trecho": "automovel compacto lancado na Europa em 1983"}])
    semear("Fiat Uno 1994 ficha tecnica|complementar|pt-BR|5", %*[
      {"titulo": "Fiat Uno 1994 ficha tecnica",
       "url": "https://exemplo.invalid/uno94",
       "trecho": "O Uno 1994 tem motor 1.0 de 58 cv."}])
    semear("bicicleta aro 29|rapida|en-US|5", %*[
      {"titulo": "Roda de bicicleta (Wikipedia pt)",
       "url": "https://pt.wikipedia.org/wiki/Roda_de_bicicleta",
       "trecho": "roda desenhada para bicicletas, com aro e raios"}])
    semear("bicicleta aro 29 polegadas|complementar|pt-BR|5", %*[])
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    let pathOriginal = getEnv("PATH")
    putEnv("PATH", "/nonexistent")
    defer:
      putEnv("PATH", pathOriginal)
      delEnv("CORRETOR_CEGO_CACHE_DIR")
    let uno = run(["prompt", "faca um Uno 94", "--pesquisa"])
    check uno.code == 0
    let escopoUno = uno.outp[uno.outp.find("ESCOPO / CENA") ..<
                             uno.outp.find("INTERFACES / CONTROLES")]
    check "Uno 1994 tem motor 1.0 de 58 cv" in escopoUno
    check escopoUno.find("Uno 1994 tem motor") <
          escopoUno.find("automovel compacto")
    check "Limite da pesquisa" notin escopoUno
    let bike = run(["prompt", "monte uma bicicleta aro 29",
                    "--pesquisa"])
    check bike.code == 0
    let escopoBike = bike.outp[bike.outp.find("ESCOPO / CENA") ..<
                               bike.outp.find("INTERFACES / CONTROLES")]
    check "roda desenhada para bicicletas" in escopoBike
    check "Limite da pesquisa: nenhuma fonte citada traz frase " &
          "com o termo especifico 'aro 29'" in escopoBike
    check "Aviso: pesquisa nao respondeu" notin bike.outp

  test "melhorar: um passo com cache semeado, sem rede, nota e pendencias":
    # Ciclo 20: melhorar = molde + pesquisa + dicas + nota +
    # placeholders, num comando so. Cache semeado e PATH vazio
    # provam que nao tocou a rede; "rapido" sai da consulta
    # (pesquisa "Uno 94") e vira dica de metrica.
    let cacheDir = tmpDir / "cache-fontes-ciclo20"
    createDir(cacheDir / "fontes")
    let chave = $secureHash("Uno 94|rapida|en-US|5")
    writeFile(cacheDir / "fontes" / (chave & ".json"),
      $(%*{"gravado_em": epochTime(), "fontes": [
        {"titulo": "Fiat Uno 1994 ficha tecnica",
         "url": "https://exemplo.invalid/uno94",
         "trecho": "O Uno 1994 tem motor 1.0, 58 cv"}]}))
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    let pathOriginal = getEnv("PATH")
    putEnv("PATH", "/nonexistent")
    defer:
      putEnv("PATH", pathOriginal)
      delEnv("CORRETOR_CEGO_CACHE_DIR")
    let r = run(["melhorar", "faca um Uno 94 rapido"])
    check r.code == 0
    check "Consulta de pesquisa: Uno 94" in r.outp
    check "[VISAO] faca um Uno 94 rapido" in r.outp
    let escopo = r.outp[r.outp.find("ESCOPO / CENA") ..<
                        r.outp.find("INTERFACES / CONTROLES")]
    check "Referencia a confirmar (nao e requisito): " &
          "O Uno 1994 tem motor 1.0, 58 cv" in escopo
    check "https://exemplo.invalid/uno94" in r.outp
    check "Dicas: termos vagos" in r.outp
    check "'rapido' ->" in r.outp
    check "P99" in r.outp
    check "Resumo do melhorar" in r.outp
    check "1 fonte(s) do assunto citadas no ESCOPO como referencia" in r.outp
    check "Nota do molde ainda sem preencher:" in r.outp
    check "/100" in r.outp
    check "Falta preencher:" in r.outp
    check "placeholder(s) <...>" in r.outp
    check "<requisito mais importante>" in r.outp
    check "Proximo passo:" in r.outp
    # Rodada 2: penalidade explicita no resumo (componentes -
    # penalidades = nota) e placeholders do molde inteiro,
    # incluindo ';' e <N> que o contador antigo escondia.
    check "penalidades: placeholders -15 (13 nao preenchidos)" in r.outp
    check "Falta preencher: 13 placeholder(s)" in r.outp
    check "<o que nunca pode quebrar; sem excecao nao tratada, " &
          "sem dependencia externa>" in r.outp
    check "<SO, hardware/runtime>" in r.outp
    check "#   - <N>" in r.outp
    # Nota do resumo = nota do molde com pesquisa (fato citado
    # nao infla) e = nota do molde sem pesquisa.
    let comPath = tmpDir / "melhorar-com.md"
    let semPath = tmpDir / "melhorar-sem.md"
    let rc = run(["melhorar", "faca um Uno 94 rapido",
                  "--out", comPath])
    check rc.code == 0
    check "Template gerado:" in rc.outp
    check "Nota do molde ainda sem preencher:" in rc.outp
    let comTexto = readFile(comPath)
    check "Resumo do melhorar" notin comTexto
    check "Dicas: termos vagos" notin comTexto
    check "O Uno 1994 tem motor 1.0, 58 cv" in comTexto
    check run(["prompt", "faca um Uno 94 rapido",
               "--out", semPath]).code == 0
    let comJson = parseJson(run(["check", "--json", comPath]).outp)
    let semJson = parseJson(run(["check", "--json", semPath]).outp)
    check comJson["nota"].getInt() == semJson["nota"].getInt()
    check ("Nota do molde ainda sem preencher: " &
           $comJson["nota"].getInt() & "/100") in rc.outp
    # Rodada 2: melhorar e avaliador contam os MESMOS placeholders
    # (fonte unica): 13 nos dois, lista do JSON inteira no resumo,
    # e a conta componentes - penalidades + ajuste = nota.
    check comJson["placeholders_nao_preenchidos"].getInt() == 13
    check comJson["placeholders_lista"].len == 13
    check semJson["placeholders_nao_preenchidos"].getInt() == 13
    for item in comJson["placeholders_lista"]:
      check item.getStr() in rc.outp
    check comJson["penalidade_placeholders"].getInt() == 15
    check comJson["estrutura"].getInt() +
          comJson["verificabilidade"].getInt() +
          comJson["anti_vagueza"].getInt() -
          comJson["penalidade_placeholders"].getInt() -
          comJson["penalidade_conflitos"].getInt() -
          comJson["penalidade_tamanho"].getInt() +
          comJson["ajuste_limite"].getInt() ==
          comJson["nota"].getInt()
    # Penalidade explicita tambem no check (texto), nao so no resumo.
    check "penalidades: placeholders -15 (13 nao preenchidos)" in
          run(["check", comPath]).outp
    # --mercado/--max sao interface do melhorar (documentados no
    # --help): cache semeado na chave pt-BR|max=2 prova que valem.
    let chavePt = $secureHash("Uno 94|rapida|pt-BR|2")
    writeFile(cacheDir / "fontes" / (chavePt & ".json"),
      $(%*{"gravado_em": epochTime(), "fontes": [
        {"titulo": "Fiat Uno 1994 ficha tecnica pt",
         "url": "https://exemplo.invalid/uno94pt",
         "trecho": "O Uno 1994 tem motor 1.0, 58 cv"}]}))
    let rPt = run(["melhorar", "faca um Uno 94 rapido",
                   "--mercado", "pt-BR", "--max", "2"])
    check rPt.code == 0
    check "https://exemplo.invalid/uno94pt" in rPt.outp
    check run(["melhorar", "faca um Uno 94", "--max", "abc"]).code == 1
    # Sem rede e sem cache: molde com aviso, exit 0.
    let semRede = run(["melhorar", "faca um Uno 94 rapido",
                       "--sem-cache-fontes",
                       "--timeout-pesquisa", "5"])
    check semRede.code == 0
    check "[VISAO] faca um Uno 94 rapido" in semRede.outp
    check "Aviso: pesquisa nao respondeu" in semRede.outp
    # Sem curl/wget, o aviso e a mensagem clara nos dois
    # sistemas: no Windows o execCmd levanta OSError
    # ("File not found.") e isso nao pode vazar p/ o usuario.
    check "precisa de curl ou wget" in semRede.outp
    check "File not found" notin semRede.outp
    check "Nota do molde ainda sem preencher:" in semRede.outp
    check "Falta preencher:" in semRede.outp
    # So stopwords: molde com aviso, exit 0, sem buscar lixo.
    let stop = run(["melhorar", "faca um"])
    check stop.code == 0
    check "sem assunto" in stop.outp
    check "Nota do molde ainda sem preencher:" in stop.outp
    # Erros claros: sem pedido, nivel e timeout invalidos.
    check run(["melhorar"]).code == 1
    check run(["melhorar", "faca um Uno 94",
               "--nivel", "turbo"]).code == 1
    check run(["melhorar", "faca um Uno 94",
               "--timeout-pesquisa", "0"]).code == 1
    check run(["melhorar", "faca um Uno 94",
               "--timeout-pesquisa", "abc"]).code == 1
    # Ajuda lista o comando novo, com --mercado/--max documentados.
    let ajuda = run(["--help"]).outp
    check "melhorar \"<pedido curto>\"" in ajuda
    check "[--out pedido-refinado.md] [--mercado en-US] [--max 5]" in ajuda

  test "ciclo23: <valor> conta igual no melhorar, check e check --json":
    # Palavra minuscula solta e pendencia; tag HTML, comparador e
    # <arquivo> entre crases nao sao. Melhorar com <valor> no pedido:
    # resumo, check texto e check --json do molde concordam (14).
    let moldePath = tmpDir / "melhorar-valor.md"
    let r = run(["melhorar", "faca um app com <valor>",
                 "--sem-cache-fontes", "--out", moldePath])
    check r.code == 0
    check "#   - <valor>" in r.outp
    let j = parseJson(run(["check", "--json", moldePath]).outp)
    check j["placeholders_nao_preenchidos"].getInt() == 14
    check j["placeholders_lista"].len == 14
    check "<valor>" in $j["placeholders_lista"]
    check ("Falta preencher: " &
           $j["placeholders_nao_preenchidos"].getInt() &
           " placeholder(s)") in r.outp
    check ("penalidades: placeholders -" &
           $j["penalidade_placeholders"].getInt() & " (14 nao " &
           "preenchidos)") in run(["check", moldePath]).outp
    # Arquivo direto: so <valor> e <arquivo> solto contam.
    let direto = tmpDir / "valor-direto.md"
    writeFile(direto, "[VISAO] app que mostra <valor> do <arquivo> " &
      "em <br> <div> pagina, media <= 30 ms, uso: `<arquivo>`\n")
    let jd = parseJson(run(["check", "--json", direto]).outp)
    check jd["placeholders_lista"] == %*["<valor>", "<arquivo>"]

  test "ciclo23: bundle avisa bytes cortados e --evidencia-max inclui o fim":
    let ped = tmpDir / "ped-c23.md"
    let ev = tmpDir / "ev-c23.md"
    writeFile(ped, "Pedido de teste do ciclo 23.")
    writeFile(ev, repeat("linha de evidencia repetitiva 0123456789\n", 200) &
                  "LIMITE-FINAL-DA-EVIDENCIA\n")
    let cacheDb = tmpDir / "cache-c23.jsonl"
    if fileExists(cacheDb): removeFile(cacheDb)
    let outCortado = tmpDir / "pacote-c23-cortado.md"
    let rc = run(["bundle", "--pedido", ped, "--evidencia", ev,
                  "--rodada", "1", "--out", outCortado,
                  "--cache-db", cacheDb, "--json-stats"])
    check rc.code == 0
    let jc = parseJson(rc.outp)
    check jc["evidencia_max"].getInt() == 4096
    check jc["evidencia_cortados"].getInt() > 0
    check jc["evidencia_bytes"].getInt() ==
          jc["evidencia_cortados"].getInt() + 4096 -
          ("... [evidencia truncada: cortados " &
           $jc["evidencia_cortados"].getInt() & " de " &
           $jc["evidencia_bytes"].getInt() &
           " bytes (limite 4096); o fim da evidencia NAO foi " &
           "mostrado -- aumente --max-evidencia/--evidencia-max " &
           "para incluir]").len - 1
    let docCortado = readFile(outCortado)
    check ("evidencia truncada: cortados " &
           $jc["evidencia_cortados"].getInt() & " de " &
           $jc["evidencia_bytes"].getInt() & " bytes (limite 4096)") in
          docCortado
    check "LIMITE-FINAL-DA-EVIDENCIA" notin docCortado
    # Limite maior pelo alias novo: evidencia inteira, fim presente,
    # audit_key diferente (o critico ve outro texto); repetir o
    # mesmo limite repete a chave.
    let outInteiro = tmpDir / "pacote-c23-inteiro.md"
    let ri = run(["bundle", "--pedido", ped, "--evidencia", ev,
                  "--rodada", "1", "--out", outInteiro,
                  "--cache-db", cacheDb, "--json-stats",
                  "--evidencia-max", "100000"])
    check ri.code == 0
    let ji = parseJson(ri.outp)
    check ji["evidencia_cortados"].getInt() == 0
    check ji["evidencia_max"].getInt() == 100000
    check "LIMITE-FINAL-DA-EVIDENCIA" in readFile(outInteiro)
    check "evidencia truncada" notin readFile(outInteiro)
    check ji["audit_key"].getStr() != jc["audit_key"].getStr()
    let ri2 = run(["bundle", "--pedido", ped, "--evidencia", ev,
                   "--rodada", "1", "--cache-db", cacheDb,
                   "--json-stats", "--max-evidencia", "100000"])
    check parseJson(ri2.outp)["audit_key"].getStr() ==
          ji["audit_key"].getStr()
    check "--evidencia-max" in run(["--help"]).outp

  test "ciclo25: opcao desconhecida e argumento a mais sao erro":
    # Antes: typo com valor era ignorado em silencio (--gatee pass
    # pulava o Gate 0, --outt x.md saia 0 sem gravar nada) e o
    # segundo arquivo do check era ignorado com exit 0.
    let refinado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    let typo = run(["check", refinado, "--minn", "10"])
    check typo.code == 1
    check "opcao desconhecida para 'check': --minn" in typo.outp
    let outTypo = tmpDir / "nao-grava-c25.md"
    if fileExists(outTypo): removeFile(outTypo)
    let p = run(["prompt", "faca um bolo", "--outt", outTypo])
    check p.code == 1
    check "opcao desconhecida para 'prompt': --outt" in p.outp
    check not fileExists(outTypo)
    let gate = run(["bundle", "--pedido", refinado,
                    "--evidencia", refinado, "--rodada", "1",
                    "--gatee", "pass"])
    check gate.code == 1
    check "opcao desconhecida para 'bundle': --gatee" in gate.outp
    let st = run(["status", "--rodadass", "x.md"])
    check st.code == 1
    check "opcao desconhecida para 'status': --rodadass" in st.outp
    # Flag booleana com valor e flag desconhecida no fim tambem.
    check run(["check", refinado, "--json=1"]).code == 1
    let semValor = run(["check", refinado, "--jsonn"])
    check semValor.code == 1
    check "Faltou valor para --jsonn" in semValor.outp
    # Argumento posicional a mais nao some em silencio.
    let dois = run(["check", refinado, refinado])
    check dois.code == 1
    check "argumento a mais para 'check'" in dois.outp
    check run(["refine", refinado, refinado]).code == 1
    check run(["status", "lixo"]).code == 1
    check run(["next", "lixo"]).code == 1
    # Opcoes legitimas de cada comando seguem aceitas.
    check run(["check", refinado, "--json", "--min", "100"]).code == 0
    check run(["prompt", "faca um bolo"]).code == 0

  test "ciclo25: prompt vazio, so espacos ou fora de UTF-8 e erro":
    # Antes: molde com VISAO vazia e exit 0, diferente do
    # melhorar/refine que ja davam erro claro.
    for pedido in ["", "   ", "\xFF\xFE"]:
      let r = run(["prompt", pedido])
      check r.code == 1
      check "Informe um pedido curto em UTF-8" in r.outp
      check "[VISAO]" notin r.outp

  test "ciclo25: numero invalido ou fora da faixa e erro claro":
    # Antes: "invalid integer: abc" em ingles, --min 101/-5
    # aceito calado e --max 0 gastava rede p/ "nenhum resultado".
    let refinado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    let minAbc = run(["check", refinado, "--min", "abc"])
    check minAbc.code == 1
    check "--min deve ser um inteiro entre 0 e 100" in minAbc.outp
    check "invalid integer" notin minAbc.outp
    check run(["check", refinado, "--min", "101"]).code == 1
    check run(["check", refinado, "--min", "-5"]).code == 1
    check run(["check", refinado, "--min", "0"]).code == 0
    let rodada = run(["bundle", "--pedido", refinado,
                      "--evidencia", refinado, "--rodada", "abc"])
    check rodada.code == 1
    check "--rodada deve ser um inteiro >= 1" in rodada.outp
    let limite = run(["bundle", "--pedido", refinado,
                      "--evidencia", refinado, "--rodada", "1",
                      "--max-evidencia", "abc"])
    check limite.code == 1
    check "--max-evidencia deve ser um inteiro >= 128" in limite.outp
    # --max invalido erra antes de qualquer rede (sem rede aqui).
    let maxZero = run(["pesquisa", "bicicleta", "--max", "0"])
    check maxZero.code == 1
    check "--max deve ficar >= 1" in maxZero.outp
    check run(["pesquisa", "bicicleta", "--max", "abc"]).code == 1
    check run(["melhorar", "faca um Uno 94", "--max", "0"]).code == 1
    check run(["melhorar", "faca um", "--max", "0"]).code == 1

  test "ciclo25 rodada2: opcao de pesquisa invalida sem --pesquisa":
    # Critico cego rodada 1 (grave): --nivel/--timeout-pesquisa
    # invalidos eram ignorados em prompt/check sem --pesquisa.
    let refinado = raiz / "casos" / "01-csv-resumo" /
                   "pedido-refinado.md"
    check run(["prompt", "faca um bolo", "--nivel",
               "invalido"]).code == 1
    check run(["check", refinado, "--nivel", "invalido"]).code == 1
    check run(["check", refinado, "--timeout-pesquisa",
               "0"]).code == 1
    check run(["check", refinado, "--timeout-pesquisa",
               "abc"]).code == 1
    check run(["check", refinado, "--max", "abc"]).code == 1
    check run(["bundle", "--pedido", refinado, "--evidencia",
               refinado, "--rodada", "1", "--nivel",
               "invalido"]).code == 1
    # Valores validos sem --pesquisa seguem aceitos.
    check run(["check", refinado, "--nivel", "profunda",
               "--timeout-pesquisa", "10", "--max", "3"]).code == 0
    check run(["prompt", "faca um bolo", "--nivel",
               "rapida"]).code == 0

  test "ciclo25: record aceita --evidencia-max igual ao bundle":
    # A chave do record precisa do mesmo limite do bundle; a
    # opcao ja funcionava (fora do --help) e nao pode quebrar.
    let ped = tmpDir / "ped-c25-record.md"
    let ev = tmpDir / "ev-c25-record.md"
    writeFile(ped, "Pedido de teste do ciclo 25.")
    writeFile(ev, repeat("evidencia repetitiva 0123456789\n", 300))
    let cacheDb = tmpDir / "cache-c25-record.jsonl"
    let rodadas = tmpDir / "rodadas-c25-record.md"
    for f in [cacheDb, rodadas]:
      if fileExists(f): removeFile(f)
    let b = run(["bundle", "--pedido", ped, "--evidencia", ev,
                 "--rodada", "1", "--evidencia-max", "8192",
                 "--cache-db", cacheDb, "--json-stats"])
    check b.code == 0
    let chave = parseJson(b.outp)["audit_key"].getStr()
    let r = run(["record", "--pedido", ped, "--evidencia", ev,
                 "--rodada", "1", "--evidencia-max", "8192",
                 "--veredito", "graves=0 APROVADA",
                 "--cache-db", cacheDb, "--rodadas", rodadas])
    check r.code == 0
    check chave in readFile(rodadas)
    check "--evidencia-max" in run(["--help"]).outp

  test "ciclo 27: --out invalido e erro claro, record concorrente nao duplica":
    let dir = tmpDir / "ciclo27"
    createDir(dir)
    # --out que e diretorio / pai que e arquivo: exit 1 nomeando
    # --out (antes: "cannot open" cru), sem .tmp orfao.
    createDir(dir / "dir.md")
    let rDir = run(["prompt", "faca um bolo", "--out", dir / "dir.md"])
    check rDir.code == 1
    check "--out" in rDir.outp
    writeFile(dir / "arquivo", "x")
    let rPai = run(["prompt", "faca um bolo", "--out",
                    dir / "arquivo" / "sub.md"])
    check rPai.code == 1
    check "--out" in rPai.outp
    var orfaos = 0
    for _, path in walkDir(dir):
      if ".tmp-" in path: inc orfaos
    check orfaos == 0
    # --rodadas impossivel: falha ANTES de gravar o veredito.
    let pedido = dir / "pedido.md"
    let evid = dir / "evidencia.md"
    writeFile(pedido, readFile(raiz / "casos" / "01-csv-resumo" /
                               "pedido-refinado.md"))
    writeFile(evid, "testes passaram")
    let cacheDb = dir / "vereditos.jsonl"
    let rRod = run(["record", "--pedido", pedido, "--evidencia", evid,
                    "--rodada", "1", "--veredito", "APROVADO graves=0",
                    "--cache-db", cacheDb,
                    "--rodadas", dir / "arquivo" / "rodadas.md"])
    check rRod.code == 1
    check "--rodadas" in rRod.outp
    check not fileExists(cacheDb)
    # 8 record ao mesmo tempo na mesma chave: 1 linha de veredito,
    # 8 linhas de rodada, nenhuma trava sobrando.
    let rodadas = dir / "rodadas.md"
    var processos: seq[Process] = @[]
    for i in 1 .. 8:
      processos.add(startProcess(cli, args = [
        "record", "--pedido", pedido, "--evidencia", evid,
        "--rodada", "1", "--veredito", "APROVADO graves=0",
        "--cache-db", cacheDb, "--rodadas", rodadas],
        options = {poUsePath, poStdErrToStdOut}))
    for p in processos:
      check p.waitForExit() == 0
      p.close()
    check readFile(cacheDb).strip().splitLines().len == 1
    var linhasRodada = 0
    for linha in readFile(rodadas).splitLines():
      if "| Rodada 1 |" in linha: inc linhasRodada
    check linhasRodada == 8
    check not dirExists(cacheDb & ".lock")
    check not dirExists(rodadas & ".lock")
    removeDir(dir)

  test "ciclo 27: cache expirado sem rede nao e apagado":
    # Antes o miss apagava o arquivo expirado/corrompido antes de
    # buscar: sem rede, o cache sumia (e podia apagar o cache
    # fresco gravado por outra CLI/web na janela da corrida).
    let cacheDir = tmpDir / "cache-expirado-ciclo27"
    createDir(cacheDir / "fontes")
    let chave = $secureHash("bicicleta aro 29|rapida|en-US|5")
    let caminho = cacheDir / "fontes" / (chave & ".json")
    let conteudo = $(%*{"gravado_em": epochTime() - 7 * 3600,
      "fontes": [{"titulo": "Bicicleta aro 29",
                  "url": "https://exemplo.invalid/b",
                  "trecho": "aro 29"}]})
    writeFile(caminho, conteudo)
    putEnv("CORRETOR_CEGO_CACHE_DIR", cacheDir)
    let pathOriginal = getEnv("PATH")
    putEnv("PATH", "/nonexistent")
    defer:
      putEnv("PATH", pathOriginal)
      delEnv("CORRETOR_CEGO_CACHE_DIR")
    let r = run(["melhorar", "faca uma bicicleta aro 29",
                 "--timeout-pesquisa", "2"])
    check r.code == 0
    check fileExists(caminho)
    check readFile(caminho) == conteudo
    removeDir(cacheDir)

  test "ciclo 28: pipe quebrado sai 141 sem stack trace":
    # Saida maior que o buffer do pipe (refine de 400 KB) com o
    # consumidor fechando apos 80 bytes, stderr no mesmo pipe:
    # antes exit 0 truncado (echo engole o EPIPE) ou exit 1 com
    # stack trace perdido no pipe (stderr.writeLine levantava).
    # Agora: 141 (128+SIGPIPE), sem ruido. No Windows nao ha
    # SIGPIPE, mas escrever em pipe fechado tambem marca erro
    # no stdio e o codigo final e o mesmo 141.
    let dir = tmpDir / "pipe-ciclo28"
    createDir(dir)
    let grande = dir / "grande.txt"
    var texto = ""
    for i in 1 .. 9000:
      texto.add("palavra teste relatorio vendas numero 123\n")
    writeFile(grande, texto)
    let p = startProcess(cli, args = ["refine", grande],
                         options = {poUsePath, poStdErrToStdOut})
    var buf = newString(80)
    let lidos = p.outputStream.readData(addr buf[0], 80)
    check lidos == 80
    p.outputStream.close()
    check p.waitForExit() == 141
    p.close()
    # Saida inteira para consumidor que le tudo: exit normal.
    let r = run(["refine", grande])
    check r.code == 0
    check r.outp.len > 300_000
    removeDir(dir)

  test "ciclo 29: pipe quebrado nos outros binarios sai 141":
    # Ciclo 28 deu 141 a CLI principal (e a avaliar_prompt/tokens);
    # montar_pacote_cego/resumir_ab/ab_modelos e os demais mains
    # ainda saiam 0 truncado no stdout quebrado e 1 (stack trace
    # perdido) no stderr quebrado. Agora todos 141, codigos
    # normais 0/1/2/3 preservados sem pipe quebrado.
    let montar = acharExe("montar_pacote_cego", "MONTAR_PACOTE_EXE", raiz)
    let avaliar = acharExe("avaliar_prompt", "AVALIAR_PROMPT_EXE", raiz)
    check montar.len > 0
    check avaliar.len > 0
    let dir = tmpDir / "pipe-ciclo29"
    createDir(dir)
    let grande = dir / "grande.txt"
    var texto = ""
    for i in 1 .. 9000:
      texto.add("palavra teste relatorio vendas numero 123\n")
    writeFile(grande, texto)
    # montar_pacote: pacote > 300 KB, consumidor fecha apos 80 B.
    let pm = startProcess(montar, args = ["--pedido", grande,
      "--evidencia", grande, "--rodada", "1",
      "--max-evidencia", "1000000"],
      options = {poUsePath, poStdErrToStdOut})
    var buf = newString(80)
    check pm.outputStream.readData(addr buf[0], 80) == 80
    pm.outputStream.close()
    check pm.waitForExit() == 141
    pm.close()
    # avaliar_prompt --refinar: saida grande, mesmo corte.
    let pa = startProcess(avaliar, args = [grande, "--refinar"],
                          options = {poUsePath, poStdErrToStdOut})
    check pa.outputStream.readData(addr buf[0], 80) == 80
    pa.outputStream.close()
    check pa.waitForExit() == 141
    pa.close()
    # Consumidor que le tudo: codigos normais preservados.
    let (outM, codeM) = execCmdEx(quoteShell(montar) &
      " --pedido " & quoteShell(grande) & " --evidencia " &
      quoteShell(grande) & " --rodada 1 --max-evidencia 1000000")
    check codeM == 0
    check outM.len > 300_000
    let (_, codeGate) = execCmdEx(quoteShell(montar) & " --gate fail")
    check codeGate == 2
    let (_, codeAval) = execCmdEx(quoteShell(avaliar) & " " &
                                  quoteShell(grande) & " --refinar")
    check codeAval == 0
    when not defined(windows):
      # Stderr sozinho fechado (2>&-): antes exit 1 com stack
      # trace perdido (montar) / codigo normal com a mensagem
      # engolida; agora 141. resumir_ab idem (uso sem args).
      let resumir = acharExe("resumir_ab", "RESUMIR_AB_EXE", raiz)
      check resumir.len > 0
      let (_, codeGateFechado) = execCmdEx(quoteShell(montar) &
                                           " --gate fail 2>&-")
      check codeGateFechado == 141
      let (_, codeResumir) = execCmdEx(quoteShell(resumir))
      check codeResumir == 2
      let (_, codeResumirFechado) = execCmdEx(quoteShell(resumir) &
                                              " 2>&-")
      check codeResumirFechado == 141
      # Rodada 2 (critico): os 4 binarios restantes tambem 141.
      # harness escreve no stdout (fecha 1>&-); os outros tres
      # erram no stderr sem os arquivos que esperam (fecha 2>&-).
      let harness = acharExe("harness_cientifico", "HARNESS_EXE", raiz)
      check harness.len > 0
      let (_, codeHarness) = execCmdEx(quoteShell(harness))
      check codeHarness == 0
      let (_, codeHarnessFechado) = execCmdEx(quoteShell(harness) &
                                              " 1>&- 2>/dev/null")
      check codeHarnessFechado == 141
      for nome in ["medir_cache", "medir_mbvm_cache", "rodar_ab"]:
        let exe = acharExe(nome, nome.toUpperAscii() & "_EXE", raiz)
        check exe.len > 0
        let (_, codeNormal) = execCmdEx(quoteShell(exe))
        check codeNormal == 1
        let (_, codeFechado) = execCmdEx(quoteShell(exe) & " 2>&-")
        check codeFechado == 141
    # Caso normal exit 3 preservado: bundle repetido apos record
    # aprovado e cache hit, nao pipe quebrado.
    let pedido3 = dir / "pedido-exit3.md"
    let evid3 = dir / "evidencia-exit3.md"
    let cache3 = dir / "vereditos-exit3.jsonl"
    let rodadas3 = dir / "rodadas-exit3.md"
    writeFile(pedido3, readFile(raiz / "casos" / "01-csv-resumo" /
                                "pedido-refinado.md"))
    writeFile(evid3, "testes passaram")
    check run(["record", "--pedido", pedido3, "--evidencia", evid3,
               "--rodada", "1", "--veredito", "APROVADA",
               "--cache-db", cache3, "--rodadas", rodadas3]).code == 0
    let hit3 = run(["bundle", "--pedido", pedido3, "--evidencia", evid3,
                    "--rodada", "2", "--cache-db", cache3])
    check hit3.code == 3
    check "CACHE_LOCAL_HIT" in hit3.outp
    removeDir(dir)

"""A/B pareado local. Sem serviços pagos ou execução do texto gerado."""
import argparse
import hashlib
import json
from pathlib import Path
import socket
import subprocess
import time
from urllib.request import build_opener, ProxyHandler, Request
from urllib.error import URLError

# Critério definido antes das chamadas. Aceitar apenas a saída pedida.
CASES = [
    ("soma", "calcule 17 + 28. Responda só com o número.", "45"),
    ("ordem", "organize 9, 2, 5 em ordem crescente. Responda só com os números separados por vírgulas sem espaços.", "2,5,9"),
    ("json", 'gere somente um objeto JSON com a chave "total" e o inteiro 7.', {"total": 7}),
    ("negacao", "liste apenas a cor que NÃO é azul em [azul, verde, azul]. Responda com uma palavra minúscula.", "verde"),
    ("traducao", 'traduza "good morning" para português. Responda apenas com duas palavras minúsculas, sem pontuação.', "bom dia"),
    ("filtro", "liste os números maiores que 3 e menores ou iguais a 7 entre 3, 4, 7 e 8. Use só dígitos separados por vírgula sem espaços.", "4,7"),
    ("codigo", "escreva apenas o código do pedido aprovado. A12 recusado, B34 aprovado, C56 pendente.", "B34"),
    ("unidade", "calcule quantos minutos há em 2 horas e 30 minutos. Responda só com o número.", "150"),
    ("comparacao", "compare 12 e 21 e mostre somente o maior número.", "21"),
    ("vazio", "gere apenas uma lista JSON vazia.", []),
    ("logica", "analise a afirmação 'Todos os gatos são animais. Mimi é um gato. Mimi é um animal.' Responda apenas SIM ou NÃO para a conclusão.", "SIM"),
    ("copia", 'mostre apenas o identificador entre colchetes, sem os colchetes: [XP-007]. Preserve os zeros.', "XP-007"),
]
PREFIX = ["Por gentileza, ", "Eu gostaria que você ", "Por favor, "]
PARAMS = dict(temperature=0, seed=42, max_tokens=64, cache_prompt=False, stream=False)


def correct(answer, expected, finish):
    if finish != "stop":
        return False
    if isinstance(expected, str):
        return answer.strip() == expected
    try:
        pairs = []
        def unique(items):
            pairs.extend(items)
            return dict(items)
        parsed = json.loads(answer, object_pairs_hook=unique)
        return len(pairs) == len(expected) and json.dumps(parsed) == json.dumps(expected)
    except ValueError:
        return False


def prepare():
    from tokens import optimize
    tasks = []
    for i, (name, body, expected) in enumerate(CASES):
        raw = PREFIX[i % len(PREFIX)] + body
        data = optimize(raw)
        compact = data["refinado"]
        if compact not in (raw, body[0].upper() + body[1:]) or data["delta"] < 0:
            raise ValueError((name, compact))
        tasks.append((name, raw, compact, expected))
    return tasks


def run(server, model, folder, tasks):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    base = f"http://127.0.0.1:{port}"
    local = build_opener(ProxyHandler({}))
    opts = ["--host", "127.0.0.1", "-ngl", "0", "-t", "4", "-c", "2048",
            "-np", "1", "--cache-ram", "0", "--reasoning", "off"]
    with model.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    version = subprocess.run([server, "--version"], capture_output=True, text=True, check=True)
    meta = dict(model=model.name, sha256=digest, options=opts, params=PARAMS,
                version=(version.stdout+version.stderr).strip())
    with (folder / (model.stem+".log")).open("wb") as log:
        p = subprocess.Popen([server, "-m", model, "--port", str(port), *opts],
                             stdout=log, stderr=log, creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))
        try:
            until = time.monotonic()+120
            while True:
                if p.poll() is not None or time.monotonic() > until:
                    raise RuntimeError("Falha ao carregar " + model.name)
                try:
                    with local.open(base+"/health", timeout=2) as response:
                        if json.load(response)["status"] == "ok":
                            break
                except (URLError, TimeoutError):
                    time.sleep(.25)
            with (folder / (model.stem+".jsonl")).open("x", encoding="utf8") as out:
                print(json.dumps(meta), file=out, flush=True)
                for i, (name, raw, compact, expected) in enumerate(tasks):
                    for variant in (("original","otimizado") if i%2==0 else ("otimizado","original")):
                        prompt = raw if variant == "original" else compact
                        payload = dict(PARAMS, messages=[dict(role="user",content=prompt)])
                        req = Request(base+"/v1/chat/completions", json.dumps(payload).encode(),
                                      {"Content-Type":"application/json"})
                        start = time.perf_counter()
                        with local.open(req, timeout=120) as response:
                            data = json.load(response)
                        elapsed = round(1000*(time.perf_counter()-start), 2)
                        choice = data["choices"][0]
                        answer = choice["message"]["content"] or ""
                        finish = choice["finish_reason"]
                        usage = data["usage"]
                        row = dict(case=name, variant=variant, prompt=prompt, expected=expected,
                                   answer=answer, finish=finish, ms=elapsed, usage=usage,
                                   ok=correct(answer, expected, finish))
                        print(json.dumps(row, ensure_ascii=False), file=out, flush=True)
                        print(model.name,name,variant,row["ok"],usage["total_tokens"],elapsed,flush=True)
        finally:
            if p.poll() is None:
                p.terminate()
            p.wait(timeout=15)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("server", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("models", type=Path, nargs="+")
    args = parser.parse_args()
    tasks = prepare()
    args.out.mkdir(exist_ok=True, parents=True)
    for model in args.models:
        run(args.server.resolve(), model.resolve(), args.out, tasks)

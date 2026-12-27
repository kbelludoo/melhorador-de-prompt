"""Valida os pares e calcula totais a partir dos registros, sem chamar modelos."""
import argparse
import json
import math
import re
from pathlib import Path
from statistics import mean
from ab_modelos import CASES, PARAMS, PREFIX, correct


def require(value, msg):
    if not value:
        raise ValueError(msg)


def load(path):
    meta, *rows = [json.loads(line) for line in path.read_text(encoding="utf8").splitlines()]
    require(meta["params"] == PARAMS, "Parâmetros divergentes")
    require(len(rows) == 2*len(CASES), "Amostra incompleta")
    pairs = []
    for i, (name, body, expected) in enumerate(CASES):
        original, optimized = rows[2*i:2*i+2][::(-1 if i%2 else 1)]
        raw = PREFIX[i % len(PREFIX)] + body
        require(original["prompt"] == raw, name)
        require(optimized["prompt"] in {raw, body[0].upper()+body[1:]}, name)
        for row, variant in [(original,"original"), (optimized,"otimizado")]:
            require(row["case"] == name and row["variant"] == variant, name)
            require(row["expected"] == expected and row["ms"] > 0, name)
            require(row["ok"] == correct(row["answer"], expected, row["finish"]), name)
            u = row["usage"]
            require(u["total_tokens"] == u["prompt_tokens"] + u["completion_tokens"], name)
            require(0 < u["prompt_tokens"] and 0 <= u["completion_tokens"] <= 64, name)
        pairs.append((original, optimized))
    return meta, pairs


def content_ok(row):
    """Análise exploratória posterior. Só flexibiliza a apresentação."""
    answer = row["answer"].strip()
    expected = row["expected"]
    if isinstance(expected, str):
        if row["case"] in ("ordem", "filtro"):
            answer = re.sub(r"\s*,\s*", ",", answer)
        if row["case"] in ("traducao", "negacao", "logica"):
            answer = answer.rstrip(".!").casefold()
            expected = expected.casefold()
    else:
        match = re.fullmatch(r"```(?:json)?\s*(.*?)\s*```", answer, re.S | re.I)
        if match:
            answer = match[1]
    return correct(answer, expected, row["finish"])


def totals(rows, prices):
    times = sorted(r["ms"] for r in rows)
    usage = [sum(r["usage"][key] for r in rows)
             for key in ["prompt_tokens", "completion_tokens", "total_tokens"]]
    result = dict(n=len(rows), acertos=sum(r["ok"] for r in rows),
                  conteudo=sum(content_ok(r) for r in rows),
                  limite=sum(r["finish"] == "length" for r in rows),
                  entrada=usage[0], saida=usage[1], total=usage[2],
                  media_ms=round(mean(times), 2), p99_ms=times[math.ceil(.99*len(times))-1],
                  max_ms=max(times), soma_ms=round(sum(times),2), custo_api_local=0)
    if prices is not None:
        result["custo_hipotetico"] = round(sum(t*p for t,p in zip(usage,prices))/1e6, 9)
    return result


def summarize(pairs, prices=None):
    if not pairs:
        return {}
    a, b = zip(*pairs)
    return dict(original=totals(a, prices), otimizado=totals(b, prices),
                ganhos_conteudo=[x["case"] for x,y in pairs if content_ok(y) and not content_ok(x)],
                perdas_conteudo=[x["case"] for x,y in pairs if content_ok(x) and not content_ok(y)],
                ganhos=[x["case"] for x,y in pairs if y["ok"] and not x["ok"]],
                perdas=[x["case"] for x,y in pairs if x["ok"] and not y["ok"]],
                respostas_identicas=sum(x["answer"] == y["answer"] for x,y in pairs))


def report(path, prices=None):
    meta, pairs = load(path)
    changed = [(x,y) for x,y in pairs if x["prompt"] != y["prompt"]]
    controls = [(x,y) for x,y in pairs if x["prompt"] == y["prompt"]]
    return dict(modelo=meta["model"], todos=summarize(pairs,prices),
                alterados=summarize(changed,prices), controles=summarize(controls,prices))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", type=Path, nargs="+")
    parser.add_argument("--precos", type=float, nargs=2, metavar=("ENTRADA","SAIDA"),
                        help="Simulação por milhão de tokens na mesma moeda")
    args = parser.parse_args()
    if args.precos and any(not math.isfinite(p) or p < 0 for p in args.precos):
        parser.error("Preços precisam ser finitos e não negativos")
    print(json.dumps([report(p,args.precos) for p in args.files], indent=2))

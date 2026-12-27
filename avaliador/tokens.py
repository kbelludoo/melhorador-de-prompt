"""Compare dois textos ou o pedido e a saída da CLI. Tokenizador opcional."""
import argparse
import json
import subprocess
import sys
from pathlib import Path

import tiktoken


def measure(source, target, name):
    enc = tiktoken.get_encoding(name)
    a, b = (len(enc.encode_ordinary(text)) for text in (source, target))
    return dict(encoding=name, antes=a, depois=b, economia=a-b,
                percentual=round(100*(a-b)/a, 2) if a else None)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pedido", type=Path)
    parser.add_argument("alternativa", nargs="?", type=Path)
    parser.add_argument("--encoding", default="o200k_base")
    args = parser.parse_args()
    source = args.pedido.read_bytes().decode("utf-8-sig")
    if args.alternativa:
        target = args.alternativa.read_bytes().decode("utf-8-sig")
    else:
        cli = Path(__file__).resolve().with_name("avaliar_prompt.exe" if sys.platform == "win32" else "avaliar_prompt")
        run = subprocess.run([cli, args.pedido, "--refinar", "--json"], stdout=subprocess.PIPE)
        if run.returncode:
            sys.exit("Não foi possível refinar. Confira a entrada e os conflitos com --refinar.")
        target = json.loads(run.stdout)["refinado"]
    print(json.dumps(measure(source, target, args.encoding)))

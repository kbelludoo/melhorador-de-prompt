"""Executar com o mesmo Python de tokens.py. Sem chamadas a modelos."""
import statistics
import time
from pathlib import Path

import tiktoken
from tokens import optimize, evaluate, HEADINGS

pairs = [
    ("Eu gostaria que você crie uma tabela de vendas.", "Crie uma tabela de vendas."),
    ("Por favor, quero que você crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos.",
     "Crie uma API rápida para consultar pedidos.\nLatência <= 100 ms\nNão usar serviços externos."),
    ("Por gentileza, gere o JSON `{\"id\":42}` sem alterar o ID.", None),
    ("Por favor, liste só os nomes.\r\nNão exiba CPF. 🐍", "Liste só os nomes.\r\nNão exiba CPF. 🐍"),
    ("Preciso que você escreva o valor \"A & B\".", "Escreva o valor \"A & B\"."),
    ("O tempo de resposta deve ser de no máximo 100 ms.", "Tempo de resposta <= 100 ms."),
    ("A cobertura de testes deve ser de no mínimo 95%.", "Cobertura de testes >= 95%."),
    ("A latência deve ser menor ou igual a 2,5 ms.\r\nO consumo de memória deve ser de no máximo 2 GB.",
     "Latência <= 2,5 ms.\r\nConsumo de memória <= 2 GB."),
    ("A taxa de sucesso deve ser maior ou igual a 99,9%.", "Taxa de sucesso >= 99,9%."),
    ("Por favor, gere o JSON `{\"id\":42}` sem excluir o ID.", "Gere o JSON `{\"id\":42}` sem excluir o ID."),
    ("Crie um CSV.", None),
    ("Por favor, analise a primeira palavra desta frase.", None),
    ("Por favor, traduza esta mensagem literalmente.", None),
    ("Por favor, liste os itens.\nUsar X; não usar X", None),
    ("A latência deve ser de no máximo 5 ms.\nA latência deve ser de no mínimo 10 ms.", None),
    ("A latência deve ser menor que 5 ms.", None),
    ("O tempo de resposta deve ser de no máximo 1 ms em laboratório.", None),
    ("```\nPor favor, crie algo.\n```", None),
    ("Se possível, crie um relatório.", None),
    ("Não quero que você gere arquivos.", None),
]
root = Path(__file__).resolve().parents[1]
original = [(p.read_bytes().decode("utf-8-sig"), None)
            for p in sorted((root / "casos").glob("*/pedido-*"))]
assert len(original) >= 10
enc = tiktoken.get_encoding("o200k_base")
total = saved = changes = 0
for source, expected in pairs:
    data = optimize(source)
    target = data["refinado"]
    assert target == (expected or source), (source, target, data["regra"])
    a, b = (len(enc.encode_ordinary(s)) for s in (source, target))
    assert a >= b and a-b == data["tokens"]["economia"] and data["delta"] >= 0
    assert optimize(target)["refinado"] == target
    total += a
    saved += a-b
    changes += int(a > b)
print("pares", len(pairs), "reduções", changes, "tokens", total, "->", total-saved,
      "economia", saved)
total = saved = changes = 0
for source, _ in original:
    data = optimize(source)
    target = data["refinado"]
    a, b = (len(enc.encode_ordinary(s)) for s in (source, target))
    assert a >= b and data["delta"] >= 0
    if source != target:
        assert data["regra"] == "títulos do protocolo"
        restored = target
        for full, short in HEADINGS.items():
            restored = restored.replace(short, full)
        assert restored == source
        assert data["depois"]["nota"] == 100
        changes += 1
    assert optimize(target)["refinado"] == target
    total += a
    saved += a-b
print("corpus", len(original), "reduções", changes, "tokens", total, "->", total-saved)
assert changes >= 1
body = "Crie um relatório."
wrapped = evaluate(body)["refinado"]
meta = optimize(wrapped)
assert body in meta["refinado"] and meta["tokens"]["economia"] > 0 and meta["delta"] >= 0
print("molde", meta["tokens"])
times = []
for i in range(100):
    start = time.perf_counter()
    optimize(pairs[i % len(pairs)][0])
    times.append((time.perf_counter()-start)*1000)
avg, p99, peak = statistics.mean(times), sorted(times)[98], max(times)
print(f"100 chamadas aquecidas média={avg:.2f} P99={p99:.2f} máximo={peak:.2f} ms")
assert avg <= 100 and p99 <= 300 and peak <= 500

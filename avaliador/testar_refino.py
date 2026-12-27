"""Testes de caixa-preta. Requer os dois binários compilados ao lado deste arquivo."""
import http.client
import json
import socket
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parent
suffix = ".exe" if sys.platform == "win32" else ""
cli = root / ("avaliar_prompt" + suffix)
web = root / ("web" + suffix)
sample = "Faça algo robusto."


def check(text, code=0):
    path.write_bytes(text.encode())
    p = subprocess.run([cli, path, "--refinar", "--json"], capture_output=True, timeout=5)
    assert p.returncode == code, (p.returncode, p.stderr, text)
    if code == 1:
        return
    data = json.loads(p.stdout)
    assert text in data["refinado"]
    assert data["depois"]["nota"] - data["antes"]["nota"] == data["delta"]
    assert bool(data["conflitos"]) == (code == 2)
    return data


def request(method, route, body="", headers=None):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=3)
    try:
        conn.request(method, route, body.encode(), headers or {})
        r = conn.getresponse()
        return r.status, r.read()
    finally:
        conn.close()


with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / "pedido com espaços.txt"
    assert subprocess.check_output([cli, "--help"]).decode().startswith("Uso:")
    assert subprocess.run([cli, path], capture_output=True).returncode == 1
    path.write_bytes(b"\xff")
    assert subprocess.run([cli, path, "--refinar"], capture_output=True).returncode == 1
    check("  ", 1)
    base = check(sample)
    assert base["delta"] > 0 and base["pendencias"]
    for extra in [' Exemplo descartado: `10 ms 10 ms 10 ms 10 ms 10 ms`',
                  '\nExemplo: 10 ms 20 ms', ' "20 ms"', '\n> 1 MB', '\n```\n100 ms\n```',
                  '\nExemplo descartado: ' + '10 ms ' * 30]:
        a = check(sample+extra)["antes"]
        assert a["metricas_count"] == 0 and a["nota"] == base["antes"]["nota"]
    assert check("10 ms 10ms 10 MS 10 ms 10 ms")["antes"]["metricas_count"] == 1
    assert check("2,5 s 2.5s 4 MB 400x300 400×300")["antes"]["metricas_count"] == 3
    for text in ["Usar SQLite; não usar SQLite.", "Tempo >= 100ms\nTempo <= 50 ms"]:
        assert check(text, 2)["refinado"] == text
    check("Tempo >= 100ms\nTempo <= 100 ms")
    check("Tempo >= 100ms\nOutro <= 50 ms")
    parcial = check("VISAO\nBaixar videos de URL publica retomando interrupcoes sem corromper o arquivo final entregue.\n\nRESTRIÇÕES (P0)\nNunca sobrescrever arquivo existente sem confirmacao explicita do usuario final.\n")
    assert parcial["refinado"].count("RESTRIÇÕES (P0)") == 1, parcial["refinado"]
    assert parcial["delta"] > 0
    bom = check("Escreva uma funcao que soma vendas por produto e imprime os 10 maiores. Nunca altere o arquivo original. Deve processar 100 mil linhas usando no maximo 50 MB de memoria. Inclua testes com arquivo vazio e linha malformada. Pronto quando os testes passarem e a saida bater com o exemplo calculado a mao para conferencia final do resultado entregue ao usuario.")
    assert len(bom["antes"]["sinais_qualidade"]) >= 3, bom["antes"]
    draft = check("Não excluir arquivos.\r\nPreserve os acentos 🐍.")["refinado"]
    assert check(draft)["refinado"] == draft
    print("CLI OK", base["antes"]["nota"], "->", base["depois"]["nota"])
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    proc = subprocess.Popen([web, str(port)], cwd=tmp)
    try:
        for attempt in range(50):
            try:
                status, html = request("GET", "/")
                break
            except ConnectionRefusedError:
                time.sleep(.04)
        else:
            raise RuntimeError("Servidor indisponível")
        assert status == 200 and b"Melhorador de Prompt" in html
        h = {"X-Prompt":"1"}
        assert request("POST", "/refinar", sample)[0] == 403
        assert request("POST", "/refinar", sample, dict(h, Origin="http://example.org"))[0] == 403
        assert request("POST", "/refinar", " ", h)[0] == 400
        assert request("GET", "/arquivo")[0] == 404
        code, body = request("POST", "/refinar", sample, h)
        assert code == 200 and json.loads(body) == base
        print("HTTP OK")
    finally:
        proc.terminate()
        proc.wait(timeout=5)
    times = []
    for _ in range(100):
        start = time.perf_counter()
        check(sample)
        times.append((time.perf_counter()-start)*1000)
    avg, p99, peak = statistics.mean(times), sorted(times)[98], max(times)
    print(f"n=100 média={avg:.2f} P99={p99:.2f} máximo={peak:.2f} ms CLI={cli.stat().st_size} web={web.stat().st_size} bytes")
    assert avg <= 50 and p99 <= 150 and peak <= 300
    assert max(cli.stat().st_size, web.stat().st_size) <= 5_000_000

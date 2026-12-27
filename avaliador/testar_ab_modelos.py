"""Testes offline dos critérios, integridade e pareamento."""
from copy import deepcopy
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from ab_modelos import correct
from resumir_ab import load, report, content_ok

DATA = Path(__file__).resolve().parents[1] / "resultados" / "ab-local"


class CheckAB(unittest.TestCase):
    def test_content(self):
        row = dict(case="filtro", expected="4,7", answer="4, 7", finish="stop")
        self.assertTrue(content_ok(row))
        self.assertFalse(content_ok(dict(row, answer="7, 8")))
        self.assertFalse(content_ok(dict(row, finish="length")))

    def test_exact(self):
        self.assertTrue(correct(" 45\n", "45", "stop"))
        for answer in ("45.", "Resposta: 45", "045"):
            self.assertFalse(correct(answer, "45", "stop"))
        self.assertFalse(correct("45", "45", "length"))
        self.assertFalse(correct("Bom dia!", "bom dia", "stop"))

    def test_json(self):
        self.assertTrue(correct(' { "total": 7 } ', {"total":7}, "stop"))
        for answer in ('{"total":7.0}', '{"total":7,"total":7}', '{"total":"7"}', '[]', '7'):
            self.assertFalse(correct(answer, {"total":7}, "stop"))
        self.assertTrue(correct("[]", [], "stop"))

    def test_samples(self):
        paths = list(DATA.glob("*.jsonl"))
        self.assertGreaterEqual(len(paths), 2)
        for path in paths:
            result = report(path, [1,2])
            for variant in ("original", "otimizado"):
                data = result["todos"][variant]
                self.assertEqual(data["n"], 12)
                self.assertEqual(data["custo_hipotetico"], (data["entrada"]+2*data["saida"])/1e6)
                self.assertEqual(data["total"], sum(result[k][variant]["total"] for k in ["alterados", "controles"]))

    def test_reject(self):
        rows = [json.loads(line) for line in next(DATA.glob("*.jsonl")).read_text("utf8").splitlines()]
        with TemporaryDirectory() as tmp:
            path = Path(tmp)/"invalido.jsonl"
            for error in ("uso","nota","ordem","incompleto"):
                copy = deepcopy(rows)
                if error == "uso":
                    copy[1]["usage"]["total_tokens"] += 1
                elif error == "nota":
                    copy[1]["ok"] = not copy[1]["ok"]
                elif error == "ordem":
                    copy[1], copy[2] = copy[2], copy[1]
                else:
                    copy.pop()
                path.write_text("\n".join(map(json.dumps,copy)), encoding="utf8")
                with self.assertRaises(ValueError):
                    load(path)


if __name__ == "__main__":
    unittest.main()

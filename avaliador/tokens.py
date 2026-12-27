"""Compare dois textos ou o pedido e a saída da CLI. Tokenizador opcional."""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

import tiktoken

CLI = Path(__file__).resolve().with_name("avaliar_prompt.exe" if sys.platform == "win32" else "avaliar_prompt")

# Só reescrever a abertura de um pedido direto. O complemento é opaco.
OPENING = re.compile(
    r"^(?:(?:por (?:favor|gentileza),? )?(?:eu )?(?:gostaria|quero|preciso) que (?:você |voce )?(?:por favor,? )?|"
    r"por (?:favor|gentileza),? |(?:eu )?(?:venho )?solicitar que (?:você |voce )?)"
    r"(crie|gere|implemente|escreva|analise|explique|liste|compare|resuma|revise|descreva|calcule|faça|organize|mostre|construa|corrija|adicione|desenvolva|verifique|traduza) ",
    re.I)
LITERAL = re.compile(
    r"\b(?:literalmente|literal|verbatim|transcreva|reproduza|exatamente|integralmente|"
    r"sem alterações|sem alterar|palavra por palavra|este prompt|esta mensagem|"
    r"primeira palavra|primeira frase|texto acima|pedido acima|caracteres deste|"
    r"essa frase|esta frase|meu pedido|meu texto|esta solicitação|minhas palavras|"
    r"ortografia|gramática|pontuação|tom de voz|sem mudar)\b", re.I)
BOUND = re.compile(
    r"(?:O |A )?(tempo de resposta|latência|tamanho do arquivo|consumo de memória|"
    r"taxa de sucesso|cobertura de testes) deve ser (?:de )?"
    r"(no máximo|no mínimo|menor ou igual a|maior ou igual a) "
    r"([0-9]+(?:[.,][0-9]+)? ?(?:ms|s|KB|MB|GB|%))(\.?)", re.I)
HEADINGS = {
    "PRIORIDADES (nesta ordem, quando entrarem em conflito)": "PRIORIDADES (ordem em conflitos)",
    "RESTRIÇÕES (P0 — contratos inegociáveis)": "RESTRIÇÕES (P0 inegociáveis)",
    "ALVO (P1 — máquina e métricas numéricas)": "ALVO (P1 máquina e métricas numéricas)",
    "FIXO × VARIÁVEL (para reaproveitar o pedido como molde)": "FIXO × VARIÁVEL (molde reutilizável)",
}


def candidates(source):
    if LITERAL.search(source):
        return
    if re.match(r"^(?:# Pedido Refinado [^\n]+\n\r?\n)?\[VISÃO\] ", source) and "```" not in source and "~~~" not in source:
        titles = [line for line in source.splitlines() if line in HEADINGS]
        if titles == list(HEADINGS):
            draft = []
            for line in source.splitlines(keepends=True):
                title = line.rstrip("\r\n")
                draft.append(HEADINGS.get(title, title) + line[len(title):])
            yield "títulos do protocolo", "".join(draft)
    match = OPENING.match(source)
    if match:
        yield "pedido direto", match[1].capitalize() + " " + source[match.end():]
    # Só aceitar um pedido inteiramente composto por limites explícitos.
    # Um exemplo, bloco de código ou qualificador cancela a transformação.
    lines = source.splitlines(keepends=True)
    compact = []
    for line in lines:
        text = line.rstrip("\r\n")
        limit = BOUND.fullmatch(text)
        if not limit:
            break
        op = "<=" if limit[2].lower() in ("no máximo", "menor ou igual a") else ">="
        compact.append(f"{limit[1].capitalize()} {op} {limit[3]}{limit[4]}" + line[len(text):])
    else:
        if compact:
            yield "limites inclusivos", "".join(compact)
    # O molde precisa coincidir por inteiro. Nunca alterar instruções no corpo.
    header = "[VISÃO] Pedido original\n"
    suffix = ("\n\nPRIORIDADES (nesta ordem, quando entrarem em conflito)\n"
              "1. Atenda ao pedido original preservando todas as restrições explícitas e o objetivo declarado.\n"
              "2. Corretude e previsibilidade antes de desempenho e tamanho.\n"
              "RESTRIÇÕES (P0 — contratos inegociáveis)\n"
              "Não invente requisitos, não altere o objetivo e nunca omita pendências ou limites conhecidos da entrega.\n"
              "ALVO (P1 — máquina e métricas numéricas)\n"
              "Limites mensuráveis do pedido original, quando existirem, conferidos com valores observados na verificação.\n"
              "ESCOPO / CENA\n"
              "Somente o que o pedido original descreve, sem funcionalidades adicionais não solicitadas pelo usuário.\n"
              "INTERFACES / CONTROLES\n"
              "Entradas, comandos e saídas como descritos no pedido original, mantendo os formatos combinados.\n"
              "VERIFICAÇÃO\n"
              "Para cada requisito, apresente um teste de caixa-preta automatizado ou uma evidência observável e reproduzível do comportamento.\n"
              "FIXO × VARIÁVEL (para reaproveitar o pedido como molde)\n"
              "Fixo: protocolo, restrições e critérios de verificação. Variável: dados e valores de cada execução do pedido.\n"
              "PRONTO QUANDO\n"
              "Cada requisito tiver evidência de caixa-preta aprovada e nenhum defeito grave ou médio restar; registre pendências sem afirmar conclusão.")
    if source.startswith(header) and source.endswith(suffix):
        body = source[len(header):-len(suffix)]
        yield "molde compacto", (header + body +
            "\n\nPRIORIDADES\nCumpra o pedido original, suas restrições explícitas e o objetivo declarado, nesta ordem.\n"
            "RESTRIÇÕES (P0)\nNão invente requisitos, não altere o objetivo e nunca omita pendências conhecidas.\n"
            "ALVO (P1)\nLimites mensuráveis do pedido, conferidos com valores observados na verificação final.\n"
            "ESCOPO / CENA\nSomente o descrito no pedido original, sem funcionalidades adicionais não solicitadas.\n"
            "INTERFACES / CONTROLES\nEntradas, comandos e saídas como descritos, mantendo os formatos combinados.\n"
            "VERIFICAÇÃO\nPor requisito, teste de caixa-preta automatizado ou evidência observável e reproduzível.\n"
            "FIXO × VARIÁVEL\nFixo: protocolo e critérios. Variável: dados de cada execução.\n"
            "PRONTO QUANDO\nEvidência aprovada por requisito, sem defeito grave ou médio; pendências registradas.")


def evaluate(text):
    run = subprocess.run([CLI, "-", "--refinar", "--json"], input=text.encode(), capture_output=True, timeout=5)
    if run.returncode not in (0, 2):
        raise ValueError("Pedido vazio ou inválido.")
    return json.loads(run.stdout)


def optimize(source, name="o200k_base"):
    base = evaluate(source)
    before = base["antes"]
    chosen, after, rule = source, before, "original"
    stats = measure(source, source, name)
    if not base["conflitos"]:
        for method, candidate in candidates(source):
            cost = measure(source, candidate, name)
            if cost["depois"] >= stats["depois"]:
                continue
            checked = evaluate(candidate)
            score = checked["antes"]
            if checked["conflitos"] or score["nota"] < before["nota"]:
                continue
            if any(score[k] != before[k] for k in (
                "metricas_count", "metricas_ancoradas", "termos_vagos",
                "placeholders_nao_preenchidos", "cache_higiene_ok")):
                continue
            if any(set(score[k]) - set(before[k]) for k in (
                "graves", "medios", "menores", "secoes_sem_conteudo")):
                continue
            chosen, after, rule, stats = candidate, score, method, cost
    return dict(base, refinado=chosen, depois=after, delta=after["nota"]-before["nota"],
                tokens=stats, regra=rule)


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
    parser.add_argument("--otimizar", action="store_true", help="Retorna JSON com o pedido mais curto aprovado")
    args = parser.parse_args()
    source = (sys.stdin.buffer.read() if str(args.pedido) == "-" else args.pedido.read_bytes()).decode("utf-8-sig")
    if args.otimizar:
        if args.alternativa:
            parser.error("--otimizar aceita apenas o pedido original")
        try:
            data = optimize(source, args.encoding)
        except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
            parser.error(str(exc))
        print(json.dumps(data))
        sys.exit(2 if data["conflitos"] else 0)
    if args.alternativa:
        target = args.alternativa.read_bytes().decode("utf-8-sig")
    else:
        run = subprocess.run([CLI, args.pedido, "--refinar", "--json"], stdout=subprocess.PIPE)
        if run.returncode:
            sys.exit("Não foi possível refinar. Confira a entrada e os conflitos com --refinar.")
        target = json.loads(run.stdout)["refinado"]
    print(json.dumps(measure(source, target, args.encoding)))

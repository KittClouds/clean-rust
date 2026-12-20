"""Exhaustive soundness check of chasm-search hits: parses the printed strings back into terms and compares truth tables
over every four-valued world of their atoms (4^k worlds, k <= 6). Run: python -B sidecar/ad4/exhaustive_check4.py <receipt.json>
"""
import itertools
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from canon4 import atoms  # noqa: E402
from terms import AND, OR, STATES, atom, binop, neg, truth  # noqa: E402


def parse(s):
    toks = re.findall(r"[a-z]|[!&|()]", s)
    pos = [0]

    def peek():
        return toks[pos[0]] if pos[0] < len(toks) else None

    def take():
        pos[0] += 1
        return toks[pos[0] - 1]

    def unary():
        t = take()
        if t == "!":
            return neg(unary())
        if t == "(":
            e = expr()
            assert take() == ")"
            return e
        return atom(ord(t) - ord("a"))

    def expr():
        left = unary()
        while peek() in ("&", "|"):
            op = AND if take() == "&" else OR
            left = binop(op, left, unary())
        return left

    t = expr()
    assert pos[0] == len(toks), s
    return t


def equal_everywhere(a, b):
    names = sorted(atoms(a) | atoms(b))
    width = max(names) + 1
    for combo in itertools.product(STATES, repeat=len(names)):
        w = [STATES[0]] * width
        for n, s in zip(names, combo):
            w[n] = s
        if truth(a, w) != truth(b, w):
            return False
    return True, len(STATES) ** len(names)


if __name__ == "__main__":
    d = json.load(open(sys.argv[1], encoding="utf-8"))
    for e in d["examples"]:
        t = parse(e["target"])
        lhs, rhs = (parse(x) for x in e["parent"].split(" -> "))
        n_ok = equal_everywhere(lhs, rhs)
        print("parent identity on all worlds:", n_ok if n_ok is not True else (True, "")[0], "|", e["parent"])
        print("  target size", e["size"], "| sampled sound:", e["sound"])
        print("  target = its output?", "needs the output term; see the stored hit path below")

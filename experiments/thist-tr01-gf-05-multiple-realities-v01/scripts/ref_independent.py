"""Independent checks in plain Python: no code or algorithm shared with the Rust organs where a different one exists.

usage: python -I -B ref_independent.py <fixtures.json> <real-data-dir> <real.json> <out.json>
"""
import json
import sys
from fractions import Fraction
from itertools import permutations

fixtures, data, real_path, out = sys.argv[1:5]
fx = json.load(open(fixtures, encoding="utf-8"))


def closure(n, edges):
    succ = [set() for _ in range(n)]
    for u, v in edges:
        succ[u].add(v)
    memo = [None] * n
    for root in range(n):
        stack = [(root, False)]
        while stack:
            u, done = stack.pop()
            if memo[u] is not None:
                continue
            if done:
                reach = set(succ[u])
                for v in succ[u]:
                    reach |= memo[v]
                memo[u] = reach
            else:
                stack.append((u, True))
                stack.extend((v, False) for v in succ[u] if memo[v] is None)
    return memo


# 1. Dimension at most two, by trying every ordering as the first extension.
perms = {n: list(permutations(range(n))) for n in (6, 7, 8)}


def dim_le_2(n, rel):
    comparable = [(x, y) for x in range(n) for y in rel[x]]
    incomparable = [(x, y) for x in range(n) for y in range(x + 1, n) if y not in rel[x] and x not in rel[y]]
    for p in perms[n]:
        pos = [0] * n
        for i, v in enumerate(p):
            pos[v] = i
        if any(pos[x] > pos[y] for x, y in comparable):
            continue
        below = [0] * n  # in-degree in the forced partner order
        for x, y in comparable:
            below[y] += 1
        for x, y in incomparable:
            below[x if pos[x] < pos[y] else y] += 1
        if sorted(below) == list(range(n)):
            return True
    return False


disagree = sum(dim_le_2(o["n"], closure(o["n"], o["edges"])) != o["dim_le_2"] for o in fx["orders"])
result = {"orders_checked": len(fx["orders"]), "dim_le_2_true": sum(o["dim_le_2"] for o in fx["orders"]),
          "dimension_disagreements": disagree}


# 2. Transitions: check the returned matrices against the definition with exact rationals.
def mink(a, b):
    return -a[0] * b[0] + sum(p * q for p, q in zip(a[1:], b[1:]))


def rank_and_det(rows):
    a = [list(r) for r in rows]
    cols = len(a[0]) if a else 0
    r, det = 0, Fraction(1)
    for c in range(cols):
        p = next((i for i in range(r, len(a)) if a[i][c] != 0), None)
        if p is None:
            det = Fraction(0)
            continue
        if p != r:
            a[r], a[p] = a[p], a[r]
            det = -det
        det *= a[r][c]
        for i in range(r + 1, len(a)):
            f = a[i][c] / a[r][c]
            a[i] = [u - f * v for u, v in zip(a[i], a[r])]
        r += 1
    return r, det


bad = 0
for fr in fx["frames"]:
    x = [[Fraction(v) for v in p] for p in fr["x"]]
    y = [[Fraction(v) for v in p] for p in fr["y"]]
    f = [[Fraction(v) for v in r] for r in fr["matrix"]]
    dim = fr["m"] + 1
    cols = [[f[i][j] for i in range(dim)] for j in range(dim)]
    eta = [[(-1 if a == 0 else 1) if a == b else 0 for b in range(dim)] for a in range(dim)]
    ok = all(mink(cols[a], cols[b]) == eta[a][b] for a in range(dim) for b in range(dim))
    ok &= all([sum(f[i][k] * p[k] for k in range(dim)) for i in range(dim)] == q for p, q in zip(x, y))
    ok &= f[0][0] > 0
    rank, _ = rank_and_det(x)
    _, det = rank_and_det(f)
    ok &= rank == fr["rank"] and det == (-1) ** fr["reflections"]
    # A determinant +1 solution is missing only when the landmarks span everything and the map is improper.
    ok &= fr["proper_exists"] == (rank < dim or det == 1)
    ok &= fr["reflections"] <= rank
    bad += not ok
result.update({"transitions_checked": len(fx["frames"]), "transition_failures": bad})


# 3. Real graphs: width by augmenting paths on the closure, cross-reality counts from scratch.
def width(n, rel):
    match = [None] * n
    sys.setrecursionlimit(20000)

    def augment(u, seen):
        for v in rel[u]:
            if v not in seen:
                seen.add(v)
                if match[v] is None or augment(match[v], seen):
                    match[v] = u
                    return True
        return False

    return n - sum(augment(u, set()) for u in range(n))


real = json.load(open(real_path, encoding="utf-8"))
rows = {}
for name in ("lineage", "dependency", "dependency_core"):
    g = json.load(open(f"{data}/{name}.json", encoding="utf-8"))
    rel = closure(g["n"], g["edges"])
    got = {"nodes": g["n"], "relations": sum(map(len, rel)), "width": width(g["n"], rel)}
    want = {"nodes": real[name]["shape"]["nodes"], "relations": real[name]["analysis"]["relations"],
            "width": real[name]["analysis"]["width"]}
    rows[name] = {"python": got, "agrees": got == want}
    if "directory_contains" in g and name.startswith("dependency"):
        contains = {(a, b) for a, b in g["directory_contains"]}
        same = sum(b in rel[a] for a, b in contains)
        opposite = sum(a in rel[b] for a, b in contains)
        key = "cross_reality_on_crates" if name == "dependency" else "cross_reality_on_core_crates"
        rows[name]["cross_agrees"] = (same, opposite) == (real[key]["pairs_in_both_same_direction"],
                                                          real[key]["pairs_in_both_opposite_direction"])
result["real"] = rows
result["all_agree"] = disagree == 0 and bad == 0 and all(r["agrees"] and r.get("cross_agrees", True) for r in rows.values())
json.dump(result, open(out, "w", encoding="utf-8", newline="\n"), indent=2)
print(json.dumps(result))
sys.exit(0 if result["all_agree"] else 1)

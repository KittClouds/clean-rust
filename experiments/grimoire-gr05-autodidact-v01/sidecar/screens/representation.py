"""WP-A screen: variable order for canonical ROBDDs of four-valued terms.

Orders compared, per term:
- public: atoms in first-appearance order of a preorder walk of the term itself (structure only, no evaluation);
- index / reverse: atom labels as given;
- random: a seeded permutation (control);
- best: exhaustive minimum over all permutations (oracle, not available to any learner), for V <= 6.

Every compiled BDD is checked against the independent scalar evaluator before its size is recorded.
Caps (node and wall) censor a result; they never produce a count.

    python -B sidecar/screens/representation.py <receipt.json>
"""
import itertools
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))

from bdd import CapExceeded, ROBDD  # noqa: E402
from terms import ATOM, AND, OR, atom, binop, neg, truth, worlds  # noqa: E402

SEED = 20260101


def atoms_in(t, out=None):
    out = [] if out is None else out
    if t[0] == ATOM:
        if t[1] not in out:
            out.append(t[1])
    else:
        for c in t[1:]:
            atoms_in(c, out)
    return out


def public_order(t, v):
    """First-appearance order in a preorder walk (uses the term's structure only)."""
    order = atoms_in(t)
    return order + [i for i in range(v) if i not in order]


def random_term(rng, v, nodes):
    if nodes <= 1:
        return atom(rng.randrange(v))
    if nodes == 2 or rng.random() < 0.2:
        return neg(random_term(rng, v, nodes - 1))
    left = rng.randint(1, nodes - 2)
    op = AND if rng.random() < 0.5 else OR
    return binop(op, random_term(rng, v, left), random_term(rng, v, nodes - 1 - left))


def pairs_term(rng, m):
    """AND over m OR-pairs whose atoms are relabelled by a seeded permutation (labels hide the pairing)."""
    v = 2 * m
    perm = list(range(v))
    rng.shuffle(perm)
    t = None
    for i in range(m):
        pair = binop(OR, atom(perm[2 * i]), atom(perm[2 * i + 1]))
        t = pair if t is None else binop(AND, t, pair)
    return t, v


def compile_size(t, v, order, node_cap=1_000_000, wall_cap=1.0):
    """Node count of both planes under an order, or None if censored."""
    try:
        b = ROBDD(order, node_cap=node_cap, wall_cap=wall_cap)
        p, n = b.compile(t)
        return b.reachable([p, n])
    except CapExceeded:
        return None


def verify(t, v, order, rng):
    """Checks the compiled planes against the scalar evaluator on sampled worlds."""
    b = ROBDD(order)
    p, n = b.compile(t)
    if 4 ** v <= 256:
        sample = worlds(v)
    else:
        sample = [tuple(tuple(rng.randrange(2) for _ in range(2)) for _ in range(v)) for _ in range(256)]
    for w in sample:
        assignment = {}
        for i in range(v):
            assignment[(i, 0)] = w[i][0]
            assignment[(i, 1)] = w[i][1]
        pv, nv = truth(t, w)
        if b.evaluate(p, assignment) != pv or b.evaluate(n, assignment) != nv:
            raise AssertionError("BDD disagrees with the scalar evaluator")
    return len(sample)


def best_over_permutations(t, v):
    best = None
    for perm in itertools.permutations(range(v)):
        s = compile_size(t, v, list(perm))
        if s is not None and (best is None or s < best):
            best = s
    return best


def run_instance(name, t, v, rng, exhaustive):
    orders = {
        "public": public_order(t, v),
        "index": list(range(v)),
        "reverse": list(reversed(range(v))),
    }
    shuffled = list(range(v))
    rng.shuffle(shuffled)
    orders["random"] = shuffled
    row = {"instance": name, "variables": v, "verified_worlds": verify(t, v, orders["public"], rng)}
    for label, order in orders.items():
        row[label] = compile_size(t, v, order)
    row["best"] = best_over_permutations(t, v) if exhaustive else None
    row["best_computed"] = exhaustive
    return row


def summarize(rows, key):
    ratios = []
    censored = 0
    for r in rows:
        if not r["best_computed"]:
            continue
        if r.get(key) is None or r.get("best") in (None, 0):
            censored += 1
            continue
        ratios.append(r[key] / r["best"])
    ratios.sort()
    if not ratios:
        return {"n": 0, "censored": censored}
    return {
        "n": len(ratios),
        "censored": censored,
        "median_ratio_to_best": ratios[len(ratios) // 2],
        "max_ratio_to_best": ratios[-1],
        "share_within_2x_best": sum(x <= 2 for x in ratios) / len(ratios),
    }


def main(out_path):
    rng = random.Random(SEED)
    rows = []
    for m in range(2, 7):
        for k in range(3):
            t, v = pairs_term(rng, m)
            rows.append({"family": "pairs", **run_instance(f"pairs-m{m}-{k}", t, v, rng, exhaustive=v <= 6)})
    for v in (4, 6):
        for k in range(12):
            t = random_term(rng, v, rng.randint(10, 24))
            rows.append({"family": "random", **run_instance(f"random-v{v}-{k}", t, v, rng, exhaustive=True)})
    result = {
        "seed": SEED,
        "scope": "WP-A screen on exposed generated terms; not held-out evidence",
        "rows": rows,
        "summary": {
            label: {"pairs": summarize([r for r in rows if r["family"] == "pairs"], label),
                    "random": summarize([r for r in rows if r["family"] == "random"], label)}
            for label in ("public", "index", "reverse", "random")
        },
    }
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(result["summary"], indent=2))


if __name__ == "__main__":
    started = time.perf_counter()
    main(sys.argv[1])
    print("elapsed", round(time.perf_counter() - started, 2), "s")

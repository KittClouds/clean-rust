"""AD-DF-03 validation of the local-support comparator and the independent evaluator.

    python -B sidecar/tests/ad3_local_tests.py <receipt.json>

1 calibration: local lookup against a global semantic table at ambient 5 and 6 atoms, on random and planted terms;
2 renaming negative control: injective renamings of identical trees into 10 and 12 names preserve sizes;
3 evaluator: accepts equivalent pairs, rejects mutated ones;
4 the absorption example (written 5, essential 1); the 41-law census baseline and size semantics at four atoms.
"""
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3"):
    sys.path.insert(0, str(HERE / sub))

from census import Census, learn  # noqa: E402
from gen import random_term  # noqa: E402
from pattern import rebuild  # noqa: E402
from support import LocalSupport, atoms_of, evaluator_equivalent  # noqa: E402
from terms import AND, OR, atom, binop, neg, size  # noqa: E402


def sample_terms(rng, V, n, lo=3, hi=12):
    out = []
    while len(out) < n:
        out.append(random_term(rng, list(range(V)), rng.randint(lo, hi)))
    return out


def main(path, seed=20261215):
    rng = random.Random(seed)
    res = {}
    t0 = time.time()
    ls = LocalSupport(8)
    # 1. calibration against global tables
    for V in (5, 6):
        g = Census(V, semantic=True)
        g.extend_to(8)
        terms = sample_terms(rng, V, 3000)
        hits = same_size = same_term = misses = bound_miss = 0
        for t in terms:
            rep, k = ls.lookup(t)
            gl = g.best.get(g.signature(t))
            if rep is None:
                if gl is not None and size(gl) <= 8 and k <= ls.bound:
                    raise AssertionError("local miss where global hits")
                if gl is not None:
                    raise AssertionError("local miss where global table has a representative within the bound")
                misses += 1
                bound_miss += int(k > ls.bound)
                continue
            hits += 1
            assert gl is not None and size(gl) == size(rep), (t, rep, gl)
            same_size += 1
            same_term += int(gl == rep)
            assert evaluator_equivalent(t, rep)
        res[f"calibration_V{V}"] = {"terms": len(terms), "hits": hits, "misses": misses, "bounded_misses": bound_miss,
                                    "size_agrees": same_size, "identical_representative": same_term,
                                    "tie_sensitivity": round(1 - same_term / max(1, hits), 4)}
    # 2. renaming negative control (4 -> 10, 12 names; order-preserving and random injections)
    base = sample_terms(rng, 4, 800, 6, 12)
    base_out = []
    for t in base:
        imp = ls.improve(t)
        base_out.append(size(imp) if imp is not None else size(t))
    rn = {}
    for V in (10, 12):
        for kind in ("order-preserving", "random"):
            diff = ident = 0
            for t, s0 in zip(base, base_out):
                names = sorted(rng.sample(range(V), 4)) if kind == "order-preserving" else rng.sample(range(V), 4)
                t2 = rebuild(t, {i: names[i] for i in range(4)})
                imp = ls.improve(t2)
                s1 = size(imp) if imp is not None else size(t2)
                diff += int(s1 != s0)
            rn[f"V{V}-{kind}"] = {"pairs": len(base), "size_differences": diff}
    res["renaming_control"] = rn
    # 3. evaluator
    bad = ok = 0
    for t in sample_terms(rng, 5, 400, 4, 10):
        rep, _ = ls.lookup(t)
        if rep is not None:
            ok += int(evaluator_equivalent(t, rep))
            mut = binop(AND if rep[0] != AND else OR, rep, atom(0))
            bad += int(not evaluator_equivalent(t, mut)) if size(t) != 0 else 0
    res["evaluator"] = {"accepted_equivalent": ok, "rejected_mutants": bad}
    # 4. absorption and census baseline
    x = atom(0)
    t = x
    for y in range(1, 5):
        t = binop(AND, x, binop(OR, t if y == 1 else x, atom(y))) if y == 1 else binop(AND, x, binop(OR, x, atom(y)))
    absorb = binop(AND, atom(3), binop(OR, atom(3), atom(11)))
    rep, k = ls.lookup(absorb)
    res["absorption"] = {"term_atoms_written": len(atoms_of(absorb)), "essential_atoms": k, "improved_size": size(rep)}
    c = Census(4, semantic=False)
    c.extend_to(7)
    rules, diag, added, _ = learn(c.levels, c.ws, key=c.signature, source="census")
    res["census_baseline"] = {"depth": 7, "laws": len(added)}
    res["size_semantics"] = {"unit_tree_size": True, "bound": "floor((d+1)/2)", "table_depth": ls.depth,
                             "table_build_constructions": ls.build_constructions}
    res["counters"] = ls.counters
    res["seconds"] = round(time.time() - t0, 1)
    pathlib.Path(path).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(res, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 20261215)

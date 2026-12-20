"""AD-DF-04 two-step chasm search under the AC matcher (ac4). Exposed seeds only (block 30000-30999).

    python -B sidecar/ad4/chasm_search4.py <out.json> [targets=3000]

A TARGET is a random AC-canonical term that the AC census7 and Local8 over operand regions both leave unchanged.
A CHASM HIT is a target where one candidate parent law P, applied alone on top of census7, makes Local8 save more nodes than
it could before. Candidate parents: laws the AC learner itself verified from its own Local8 gaps on 1500 random background
tasks, kept only if census7 cannot reduce their left side (P1). Soundness is sampled per hit. Honest limit: a null is a null
for THIS candidate generator, not for every law that could exist.
"""
import json
import pathlib
import random
import sys
import time
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import sweep4 as S4  # noqa: E402
from gen import random_term  # noqa: E402
import itertools  # noqa: E402
from canon4 import atoms  # noqa: E402
from terms import STATES, truth  # noqa: E402


def equal_on_all_worlds(a, b):
    """Exhaustive: every four-valued world of the atoms of both terms (4^k, k <= 6)."""
    names = sorted(atoms(a) | atoms(b))
    width = max(names) + 1
    for combo in itertools.product(STATES, repeat=len(names)):
        w = [STATES[0]] * width
        for n, s in zip(names, combo):
            w[n] = s
        if truth(a, w) != truth(b, w):
            return False
    return True
from terms import fmt, size  # noqa: E402

SEEDS = {"background": 30951, "targets": 30950, "eval": 30952}
BG_TASKS, BG_SIZE = 1500, (6, 14)
TARGET_SIZE = (13, 24)


def mk_census_rules(learner):
    return learner.census_rules


def main(out, n_targets):
    t0 = time.perf_counter()
    S4.run3.configure(4)
    sup = S4.run3.get_support()
    L = X.ACLearner(sup, seed=SEEDS["background"])
    rng = random.Random(SEEDS["background"])
    for _ in range(BG_TASKS):
        L.step(random_term(rng, list(range(5)), rng.randint(*BG_SIZE)))
    census = L.census_rules
    learned = [x for x in L.laws if x["family"] != "census"]

    # candidate parents: learned, census7-irreducible left sides
    cands, rejected = [], Counter()
    for x in learned:
        # one renaming for the whole rule, fixed by the left side (the right side's atoms are a subset of it)
        l, pairs = X.canon(X.flat(x["l"]))
        r = X.rename(X.flat(x["r"]), {a: i for i, a in pairs})
        if X.nsize(census.nf(l, X.Cost())) != X.nsize(l):
            rejected["census_reducible_lhs"] += 1
            continue
        cands.append((l, r, x["family"]))
    cen_laws = [(x["l"], x["r"]) for x in L.laws if x["family"] == "census"]
    rules_by = [X.Rules(cen_laws + [(X.tree(l), X.tree(r))]) for l, r, _ in cands]

    # targets: census7 and Local8 both stuck
    rng_t = random.Random(SEEDS["targets"])
    funnel = Counter()
    hits, single = [], 0
    targets_checked = 0
    while funnel["barrier"] < n_targets and targets_checked < 150 * n_targets:
        targets_checked += 1
        t = X.canon(X.flat(random_term(rng_t, list(range(6)), rng_t.randint(*TARGET_SIZE))))[0]
        if X.nsize(t) < TARGET_SIZE[0]:
            continue
        funnel["generated"] += 1
        if X.nsize(census.nf(t, X.Cost())) != X.nsize(t):
            funnel["census_reduces"] += 1
            continue
        if X.improve(sup, t, X.Cost()) is not None:
            funnel["local8_reduces"] += 1
            continue
        funnel["barrier"] += 1
        if not cands:
            continue
        for (l, r, fam), rules in zip(cands, rules_by):
            n = rules.nf(t, X.Cost())
            if X.nsize(n) < X.nsize(t):
                single += 1
            n2 = X.improve(sup, n, X.Cost())
            if n2 is None or X.nsize(n2) >= X.nsize(n):
                continue
            ok = equal_on_all_worlds(X.tree(t), X.tree(n2))
            hits.append({"target": fmt(X.tree(t)), "size": X.nsize(t), "parent": fmt(X.tree(l)) + " -> " + fmt(X.tree(r)), "output": fmt(X.tree(n2)),
                         "after_P": X.nsize(n), "after_P_Local8": X.nsize(n2), "saving": X.nsize(t) - X.nsize(n2),
                         "sound_exhaustive": ok, "family": fam})

    by = Counter(h["parent"] for h in hits)
    res = {"stage": "AD-DF-04 two-step chasm search, AC matcher (exposed, no fresh seed, no freeze)", "seeds": SEEDS,
           "background_tasks": BG_TASKS, "learned_laws": len(learned), "rejected": dict(rejected),
           "candidate_parents": [fmt(X.tree(l)) + " -> " + fmt(X.tree(r)) for l, r, _ in cands],
           "funnel": dict(funnel), "targets_checked": targets_checked,
           "single_step_shrinks_by_P": single, "two_step_hits": len(hits),
           "targets_with_a_hit": len({h["target"] for h in hits}),
           "hits_by_parent": dict(by), "unsound_hits": sum(not h["sound_exhaustive"] for h in hits),
           "candidates_identity_exhaustive": sum(equal_on_all_worlds(X.tree(l), X.tree(r)) for l, r, _ in cands),
           "saving_distribution": dict(sorted(Counter(h["saving"] for h in hits).items())),
           "examples": hits[:12], "seconds": round(time.perf_counter() - t0, 1)}
    pathlib.Path(out).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in res.items() if k not in ("examples", "candidate_parents")}, indent=1))
    print("candidates:", len(cands))
    for p in res["candidate_parents"]:
        print("  ", p)


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 3000)

"""AD-DF-04 probe 1: natural rate of AC two-step chasms with a widened parent library (owner GO 2026-12-16). Exposed only.

    python -B sidecar/ad4/natural_rate4.py <out.json> [barrier_targets=6000]

Targets: the funnel and seed of chasm-search-ac-exposed-a001, continued, so its 1,500 barrier targets are the first 1,500 here.
Parents: one AC learner, snapshots after more and larger background tasks; stage 1 repeats the earlier 16-law library.
Hit: a target census7 and Local8 both leave unchanged, where census7 + ONE parent then lets Local8 save more. The whole library
used at once is reported separately. Every hit is checked on all worlds.
"""
import json
import math
import pathlib
import random
import sys
import time
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import sweep4 as S4  # noqa: E402
from chasm_search4 import TARGET_SIZE, equal_on_all_worlds  # noqa: E402
from gen import random_term  # noqa: E402
from terms import fmt  # noqa: E402

SEEDS = {"targets": 30950, "background": 30951, "background_wide": 30953}
STAGES = [("1500 tasks, size 6-14", 1500, (6, 14)), ("+6000 tasks, size 6-14", 6000, (6, 14)), ("+6000 tasks, size 12-22", 6000, (12, 22))]


def exact_ci(k, n, a=0.05):
    """Clopper-Pearson by bisection on the binomial tail."""
    def cdf(k_, p):
        return sum(math.exp(math.lgamma(n + 1) - math.lgamma(i + 1) - math.lgamma(n - i + 1) + i * math.log(p) + (n - i) * math.log1p(-p)) for i in range(k_ + 1))

    def solve(f):
        lo, hi = 1e-12, 1 - 1e-12
        for _ in range(80):
            m = (lo + hi) / 2
            lo, hi = (m, hi) if f(m) else (lo, m)
        return lo
    return [0.0 if k == 0 else solve(lambda p: 1 - cdf(k - 1, p) < a / 2), 1.0 if k == n else solve(lambda p: cdf(k, p) > a / 2)]


def main(out, n_targets):
    t0 = time.perf_counter()
    S4.run3.configure(4)
    sup = S4.run3.get_support()
    nc = X.Cost()
    L = X.ACLearner(sup, seed=SEEDS["background"])
    census, cen_laws = L.census_rules, [(x["l"], x["r"]) for x in L.laws]
    n_census, skipped, snaps = len(cen_laws), 0, []
    rng = random.Random(SEEDS["background"])
    for i, (name, n, sz) in enumerate(STAGES):
        if i == 1:
            rng = random.Random(SEEDS["background_wide"])
        for _ in range(n):
            try:
                L.step(random_term(rng, list(range(5)), rng.randint(*sz)))
            except ValueError:                          # canonical form above its cap
                skipped += 1
        snaps.append((name, len(L.laws)))
        print(name, len(L.laws) - n_census, round(time.perf_counter() - t0), flush=True)
    learned = [(x["l"], x["r"]) for x in L.laws[n_census:]]
    blind = [X.nsize(census.nf(X.flat(l), nc)) == X.nsize(X.flat(l)) for l, _ in learned]
    sound = [equal_on_all_worlds(l, r) for l, r in learned]

    rng_t, funnel, targets = random.Random(SEEDS["targets"]), Counter(), []
    funnel_1500 = None
    while len(targets) < n_targets:
        t = X.canon(X.flat(random_term(rng_t, list(range(6)), rng_t.randint(*TARGET_SIZE))))[0]
        if X.nsize(t) < TARGET_SIZE[0]:
            continue
        funnel["generated"] += 1
        if X.nsize(census.nf(t, nc)) != X.nsize(t):
            funnel["census_reduces"] += 1
        elif X.improve(sup, t, nc) is not None:
            funnel["local8_reduces"] += 1
        else:
            funnel["barrier"] += 1
            targets.append(t)
            if len(targets) == 1500:
                funnel_1500 = dict(funnel)
    print("targets", dict(funnel), round(time.perf_counter() - t0), flush=True)

    solo = [X.Rules([p]) for p in learned]
    full = [X.Rules(cen_laws + [p]) for p in learned]
    hits, shrinks = [], Counter()
    for ti, t in enumerate(targets):
        for pi in range(len(learned)):
            if not blind[pi] or solo[pi].nf(t, nc) == t:
                continue
            n = full[pi].nf(t, nc)
            shrinks[pi] += 1
            pairs = []
            b = X.improve(sup, n, nc, pairs)
            if b is not None:
                s, r = pairs[0]
                hits.append({"target_index": ti, "parent_index": pi, "target": fmt(X.tree(t)), "parent": fmt(learned[pi][0]) + " -> " + fmt(learned[pi][1]),
                             "sizes": [X.nsize(t), X.nsize(n), X.nsize(b)], "first_gap": fmt(X.tree(s)) + " -> " + fmt(X.tree(r)),
                             "sound": equal_on_all_worlds(X.tree(t), X.tree(b))})
    stages = []
    for name, upto in snaps:
        k_l = upto - n_census
        lib = X.Rules([(x["l"], x["r"]) for x in L.laws[:upto]])
        row = {"stage": name, "laws": k_l, "census_blind_parents": sum(blind[:k_l])}
        for label, m in (("first_1500", 1500), ("all", len(targets))):
            if m > len(targets):
                continue
            hs = [h for h in hits if h["parent_index"] < k_l and h["target_index"] < m]
            k = len({h["target_index"] for h in hs})
            joint = shr = 0
            for t in targets[:m]:
                a = lib.nf(t, nc)
                shr += a != t
                joint += a != t and X.improve(sup, a, nc) is not None
            row[label] = {"targets": m, "targets_hit": k, "rate": k / m, "ci95": exact_ci(k, m), "parents_with_a_hit": len({h["parent_index"] for h in hs}),
                          "whole_library_shrinks": shr, "whole_library_then_gap": joint}
        stages.append(row)
        print(row, flush=True)
    res = {"stage": "AD-DF-04 widened natural-rate probe (exposed, no fresh seed, no freeze)", "seeds": SEEDS, "funnel_first_1500": funnel_1500, "funnel": dict(funnel),
           "distinct_targets": len(set(targets)), "skipped_background_tasks": skipped, "stages": stages, "laws_sound_all_worlds": [sum(sound), len(sound)],
           "hits_sound": [sum(h["sound"] for h in hits), len(hits)], "single_parent_shrinks": sum(shrinks.values()), "hits": hits,
           "hits_by_parent": dict(Counter(h["parent"] for h in hits).most_common()),
           "laws": [{"law": fmt(l) + " -> " + fmt(r), "census_blind": b} for (l, r), b in zip(learned, blind)], "seconds": round(time.perf_counter() - t0, 1)}
    pathlib.Path(out).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in res.items() if k not in ("hits", "laws", "stages")}, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 6000)

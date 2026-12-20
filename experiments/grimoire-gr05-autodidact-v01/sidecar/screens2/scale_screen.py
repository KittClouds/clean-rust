"""AD-DF-02 scale screen beyond four atoms (exposed, not frozen).

Laws are acquired once at four atoms (au-shape on a mixed history, and the depth-7 census) and applied unchanged at
V atoms: a law is a pattern over subterm values, so it does not depend on V. Comparators at each V:
  laws-au, laws-census, laws-both   shrinking normalisation (sound, incomplete)
  memo-d5, memo-d6                  bounded exact semantic table over V atoms + peephole (build cost grows with V)
  packed                            arithmetic packed signatures over 4**V worlds, used to verify every answer and
                                    as the independent equivalence check (on-demand memoised subterm signatures)
Exactness against the minimum is available only where an exact census is built (V=6, depth 10); elsewhere reduction
only. Table builds that exceed the cap are reported as censored, never as errors. Different operation counts are
reported in their own units; seconds and peak bytes are measured.

    python -B sidecar/screens2/scale_screen.py <receipt.json>
"""
import json
import pathlib
import sys
import time
import tracemalloc

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(HERE / "ad"), str(HERE / "ad2"), str(HERE / "screens2")]

import gen2  # noqa: E402
from census import Census  # noqa: E402
from gen2 import family_population  # noqa: E402
from learner import MODES, Learner, Oracle2, develop  # noqa: E402
from packed import Packed, PackedTable  # noqa: E402
from pattern import Cost, index_rules, normalize2  # noqa: E402
from terms import ATOM, binop, neg, size  # noqa: E402
import dev_screen as ds  # noqa: E402

FAMS = ("abs", "dist", "dem", "neutral")
PER_FAM = 30
BASE = 9900
TABLE_CAP_SECONDS = 120.0
VS = (4, 6, 8, 10, 12)
EXACT_V6_DEPTH = 10


class Memo:
    """Bounded exact memo: packed semantic table over V atoms to `depth`, peephole bottom-up to fixpoint."""

    def __init__(self, V, depth):
        self.V, self.depth = V, depth
        self.table = PackedTable(V, depth)
        self.cost = Cost()
        self.pk = Packed(V)

    def build(self):
        tracemalloc.start()
        t0 = time.perf_counter()
        self.table.build()
        self.build_seconds = time.perf_counter() - t0
        _, self.build_peak = tracemalloc.get_traced_memory()
        tracemalloc.stop()
        self.cost.constructions += self.table.constructions

    def answer(self, t):
        best = self.table.best
        self.pk.cache.clear()

        def go(x):
            if x[0] == ATOM:
                return x
            y = neg(go(x[1])) if x[0] == 1 else binop(x[0], go(x[1]), go(x[2]))
            self.cost.lookups += 1
            b = best.get(self.pk.sig(y))
            return b if (b is not None and size(b) < size(y)) else y

        a = t
        while True:
            b = go(a)
            if size(b) >= size(a):
                return a
            a = b


def library_of(laws):
    return index_rules([(x["l"], x["r"]) for x in laws])


def run_arm(name, fn, targets, pk, exact=None):
    t0 = time.perf_counter()
    answers = [fn(t) for t in targets]
    secs = time.perf_counter() - t0
    t1 = time.perf_counter()
    wrong = sum(not pk.equal(t, a) for t, a in zip(targets, answers))
    vsecs = time.perf_counter() - t1
    red = sum(size(t) - size(a) for t, a in zip(targets, answers)) / len(targets)
    out = {"answer_seconds": round(secs, 4), "mean_reduction": round(red, 3), "wrong": wrong,
           "verify_seconds": round(vsecs, 4)}
    if exact is not None:
        ex = [exact(t) for t in targets]
        out["oracle_censored"] = sum(e is None for e in ex)
        out["minimal_of_covered"] = sum(1 for a, e in zip(answers, ex) if e is not None and size(a) == e) / max(1, sum(e is not None for e in ex))
    return out, answers


def main(out_path):
    t_all = time.time()
    # acquisition at four atoms, once
    gen2.configure(4)
    oracle = Oracle2()
    hist = ds.history("mixed", BASE)
    au = Learner(MODES["au-shape"], seed=BASE)
    develop(au, hist, oracle, (120,))
    cen = Learner(MODES["census7"], seed=BASE)
    both = Learner(MODES["au-census"], seed=BASE)
    develop(both, hist, oracle, (120,))
    libs = {"laws-au": library_of(au.laws), "laws-census": library_of(cen.laws), "laws-both": library_of(both.laws)}
    report = {"stage": "exposed-scale", "base_seed": BASE, "acquisition_at_4_atoms": {
        "au_laws": len(au.laws), "au_acq": au.acq.as_dict(), "au_seconds": round(au.t_acq, 3),
        "census_laws": len(cen.laws), "census_acq": cen.acq.as_dict(), "census_seconds": round(cen.t_acq, 3),
        "both_laws": len(both.laws), "both_acq": both.acq.as_dict()}, "per_V": {}, "censored": []}
    for V in VS:
        gen2.configure(V)
        targets = []
        for i, f in enumerate(FAMS):
            targets += family_population(f, BASE + 100 * V + 10 * i, PER_FAM, 8, 12)[0]
        pk = Packed(V)
        row = {"targets": len(targets), "worlds": 4 ** V, "arms": {}}
        exact = None
        if V == 6:
            ex_c = Census(6, semantic=True)  # exact census for scoring only (evaluator-side)
            ex_c.extend_to(EXACT_V6_DEPTH)
            row["exact_census_constructions"] = ex_c.total_constructed()

            def exact(t, c=ex_c):
                hit = c.best.get(c.signature(t))
                return None if hit is None else size(hit)
        for name, idx in libs.items():
            cost = Cost()
            res, _ = run_arm(name, lambda t, idx=idx, cost=cost: normalize2(t, idx, cost), targets, pk, exact)
            res["cost"] = cost.as_dict()
            row["arms"][name] = res
        for depth in (5, 6):
            name = f"memo-d{depth}"
            m = Memo(V, depth)
            m.build()
            if m.table.censored or m.build_seconds > TABLE_CAP_SECONDS:
                row["arms"][name] = {"censored": True, "reason": m.table.censored or "time cap",
                                     "level_reached": m.table.reached, "build_seconds": round(m.build_seconds, 2),
                                     "build_peak_bytes": m.build_peak, "build_constructions": m.table.constructions}
                report["censored"].append(f"V={V} {name}")
                continue
            res, _ = run_arm(name, m.answer, targets, pk, exact)
            res.update({"build_seconds": round(m.build_seconds, 3), "build_peak_bytes": m.build_peak,
                        "build_constructions": m.table.constructions, "lookups": m.cost.lookups,
                        "table_retained": m.table.retained})
            row["arms"][name] = res
        # memory of one packed equivalence check at this V
        tracemalloc.start()
        Packed(V).equal(targets[0], targets[1])
        row["packed_check_peak_bytes"] = tracemalloc.get_traced_memory()[1]
        tracemalloc.stop()
        report["per_V"][str(V)] = row
        print("V", V, {k: (v.get("mean_reduction"), v.get("wrong"), v.get("answer_seconds"), v.get("build_seconds")) for k, v in row["arms"].items()}, flush=True)
    report["elapsed_seconds"] = round(time.time() - t_all, 1)
    pathlib.Path(out_path).write_text(json.dumps(report, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(sys.argv[1])

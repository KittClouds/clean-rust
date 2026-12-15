"""Do acquired generalised laws enable acquiring further useful laws? (fresh stage, deterministic re-development)

Second-generation law: a law whose adopting gap had a residual (answer != task), i.e. earlier laws had already
shrunk the target before the improver saw it. Reported per history: share of gaps with residual, number of
second-generation laws, functional contribution of those laws (library without them), and lhs sizes against the
improver's table reach.

    python -B analysis2/bootstrap_fresh.py <out.json>
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "sidecar" / "ad"), str(ROOT / "sidecar" / "ad2"), str(ROOT / "sidecar" / "screens2")]

import dev_screen as ds  # noqa: E402
from learner import IMPROVER_DEPTH, MODES, Learner, Oracle2, develop  # noqa: E402
from terms import size  # noqa: E402


def main(out):
    base = ds.BASES["fresh"]
    oracle = Oracle2()
    tset = ds.tests(base)
    res = {}
    for h in ds.HISTORIES:
        ht = ds.history(h, base)
        row = {}
        for arm in ("au-shape", "au-raw"):
            L = Learner(MODES[arm], seed=base)
            develop(L, ht, oracle, ds.SNAPS)
            gaps = L.gaps
            resid = {g["id"] for g in gaps if g["task"] != g["answer"]}
            second = [x for x in L.laws if x["lineage"].get("adopted_at_gap") in resid]
            first = [x for x in L.laws if x not in second]
            full = ds.evaluate_all(L, tset, oracle)["_pooled"]["minimal_rate"]
            without = Learner(MODES["none"])
            without.laws = list(first)
            without._rebuild()
            wo = ds.evaluate_all(without, tset, oracle)["_pooled"]["minimal_rate"]
            row[arm] = {"gaps": len(gaps), "gaps_with_residual": len(resid), "laws": len(L.laws),
                        "second_generation_laws": len(second), "pooled": full, "pooled_without_second_generation": wo,
                        "second_generation_contribution": round(full - wo, 4),
                        "lhs_sizes_second_gen": sorted(size(x["l"]) for x in second),
                        "lhs_sizes_first_gen": sorted(size(x["l"]) for x in first), "improver_depth": IMPROVER_DEPTH}
        res[h] = row
        print(h, {a: (r["gaps"], r["gaps_with_residual"], r["second_generation_laws"], r["pooled"], r["second_generation_contribution"]) for a, r in row.items()})
    pathlib.Path(out).write_text(json.dumps({"stage": "fresh", "per_history": res}, indent=1) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(sys.argv[1])

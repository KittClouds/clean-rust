"""WP-C screen driver: exposed static screen of the discovery arms, then (in a separate function) developmental histories.

    python -B sidecar/screens/static_screen.py screen <receipt.json> <seed-ordinary> <seed-composed> <count-each>

The screen uses exposed targets only. No arm reads the oracle.
"""
import json
import pathlib
import random
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))

from census import Census  # noqa: E402
from discovery import (  # noqa: E402
    C1Flat, C2Memo, C3Supplied, C4SelfLaws, C5SelfLawsTable, Ops, Oracle, acquire, solve_checked,
)
from gen import check_supplied, population  # noqa: E402
from terms import size  # noqa: E402


def population_targets(kind, seed, count):
    targets, dup, attempts = population(kind, seed, count, 6, 9)
    return targets, {"duplicates_removed": dup, "attempts": attempts}


def static_screen(targets, oracle, ws, sig):
    """Each arm answers every target. C4/C5 use rules acquired once from the unpruned census."""
    acq = Census(4, semantic=False)
    acq_ops = Ops()
    rules, diag = acquire(acq, [], ws, sig, acq_ops, "screen-acquisition")

    c1, c2, c3 = C1Flat(), C2Memo(), C3Supplied()
    c4 = C4SelfLaws()
    c4.rules = list(rules)
    c5 = C5SelfLawsTable()
    c5.rebuild(rules)

    arms = {c1.name: c1, c2.name: c2, c3.name: c3, c4.name: c4, c5.name: c5}
    per_arm = {}
    for name, arm in arms.items():
        ops_total = Ops()
        records = []
        for t in targets:
            ops = Ops()
            rec = solve_checked(arm, t, ws, sig, ops, oracle.min_size(t))
            rec["ops"] = ops.as_dict()
            ops_total.add(ops)
            records.append(rec)
        per_arm[name] = {"records": records, "ops": ops_total.as_dict()}
    return {
        "acquisition": {"rules": len(rules), **diag, "ops": acq_ops.as_dict()},
        "arms": per_arm,
    }


def summarize(per_arm):
    out = {}
    for name, block in per_arm.items():
        recs = block["records"]
        answered = [r for r in recs if r["status"] == "answered"]
        out[name] = {
            "targets": len(recs),
            "answered": len(answered),
            "incomplete": len(recs) - len(answered),
            "wrong": sum(1 for r in answered if not r["correct"]),
            "minimal": sum(1 for r in answered if r["minimal"]),
            "mean_excess_size": (sum(r["size"] - r["oracle"] for r in answered) / len(answered)) if answered else None,
            "ops": block["ops"],
        }
    return out


def main(argv):
    out_path, seed_o, seed_c, count = argv[1], int(argv[2]), int(argv[3]), int(argv[4])
    oracle = Oracle()
    ws, sig = oracle.ws, oracle.sig
    bad = check_supplied(ws)
    ordinary, meta_o = population_targets("ordinary", seed_o, count)
    composed, meta_c = population_targets("composed", seed_c, count)
    targets = ordinary + composed
    assert all(size(t) <= 9 for t in targets)
    started = time.perf_counter()
    block = static_screen(targets, oracle, ws, sig)
    result = {
        "scope": "WP-C exposed screen; development data; not held-out",
        "seeds": {"ordinary": seed_o, "composed": seed_c},
        "targets": {"ordinary": len(ordinary), "composed": len(composed), **{"ordinary_meta": meta_o, "composed_meta": meta_c}},
        "supplied_law_failures": len(bad),
        "oracle_constructions": oracle.constructions,
        "declared": {"K_LEARN": 7, "C1_CAP": 20000, "ORACLE_DEPTH": 9, "V": 4},
        "acquisition": block["acquisition"],
        "summary": summarize(block["arms"]),
        "elapsed_seconds_not_a_result": round(time.perf_counter() - started, 2),
    }
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: result[k] for k in ("targets", "supplied_law_failures", "oracle_constructions", "acquisition")}, indent=2))
    print(json.dumps(result["summary"], indent=2))


if __name__ == "__main__":
    main(sys.argv)

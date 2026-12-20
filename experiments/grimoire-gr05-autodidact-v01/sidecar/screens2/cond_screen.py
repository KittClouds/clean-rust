"""Conditional acquisition screen on the adverse controls: instance-valid generalisations that fail universal
verification. Counterexample-only G1 and G2, plus the G3 control (domain exposure).

    python -B sidecar/screens2/cond_screen.py <receipt.json>
"""
import json
import pathlib
import sys
from collections import Counter

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))
sys.path.insert(0, str(HERE / "ad2"))

from census import Census  # noqa: E402
from au import generalizations, verify  # noqa: E402
from cond import learn_conditions  # noqa: E402
from pattern import Cost  # noqa: E402
from terms import fmt, size  # noqa: E402


def main(out_path):
    c = Census(3, semantic=False)
    c.extend_to(7)
    pairs = [(t, c.best[c.signature(t)]) for lv in c.levels for t in lv if size(c.best[c.signature(t)]) < size(t)]
    cost = Cost()
    seen, rows = set(), []
    for l, r in pairs:
        for L, R, _info in generalizations(l, r, "shape", cost):
            if (L, R) in seen:
                continue
            seen.add((L, R))
            v = verify(L, R, cost)
            if v["status"] != "invalid":
                continue
            cond = learn_conditions(L, R, v["eq_mask"], cost)
            rows.append({"rule": f"{fmt(L)} -> {fmt(R)}", "k": v["k"], "equal_worlds": v["equal_worlds"],
                         "worlds": v["worlds"], "cond": {g: ({kk: vv for kk, vv in x.items() if kk != "bits"}
                                                            if isinstance(x, dict) else x) for g, x in cond.items()}})
    summary = Counter()
    for r in rows:
        co = r["cond"]
        if co.get("status") != "ok":
            summary[f"status_{co.get('status')}"] += 1
            continue
        for g in ("G1", "G2", "G3"):
            if co[g].get("admissible"):
                summary[f"{g}_admissible"] += 1
            if co[g].get("exact"):
                summary[f"{g}_exact"] += 1
            if co[g].get("certified") is False:
                summary[f"{g}_certification_failed"] += 1
    report = {"scope": "conditional acquisition screen, exposed 3-atom adverse controls", "invalid_generalisations": len(rows),
              "summary": dict(summary), "cost": cost.as_dict(), "examples": rows[:8]}
    pathlib.Path(out_path).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(len(rows), dict(summary))
    for r in rows[:6]:
        co = r["cond"]
        print(r["rule"], "eq", r["equal_worlds"], "/", r["worlds"], {g: (co[g].get("guard_worlds"), co[g].get("admissible")) for g in ("G1", "G2", "G3") if g in co})


if __name__ == "__main__":
    main(sys.argv[1])

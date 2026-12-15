"""Experience ledger for the Stage 3 developmental histories (ANAMNESIS retention requirement, no driver change).

Re-runs the frozen development from the declared seeds, then writes, per history:
- the ordered target terms with each arm's answer size and minimality,
- the gap experience pairs (target, exact answer) the learner held,
- every acquired rule with its family and an independent re-check over all worlds,
- the checkpoint diagnostics.

It asserts that the re-run reproduces the development summaries in the Stage 3 receipt, so the ledger describes the
same run that the predictions were checked against.

    python -I -B analysis/export_experience.py receipts/development/stage3-fresh-eval-a001.json receipts/development/experience-ledger-stage3-a001.json
"""
import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "sidecar" / "ad"))
sys.path.insert(0, str(HERE / "sidecar" / "screens"))

from census import check  # noqa: E402
from development import STAGE3_HISTORY_SEEDS, develop_history  # noqa: E402
from discovery import Oracle  # noqa: E402
from gen import population  # noqa: E402
from terms import fmt, size  # noqa: E402


def main(receipt, out_path):
    source = json.loads(pathlib.Path(receipt).read_text(encoding="utf-8"))
    oracle = Oracle()
    ws = oracle.ws
    ledger = {"scope": "experience ledger for Stage 3 development histories; re-run of the frozen driver",
              "source_receipt": str(receipt), "histories": []}
    for h_index, seed in enumerate(STAGE3_HISTORY_SEEDS, start=1):
        dev, learner = develop_history(oracle, seed)
        recorded = source["histories"][h_index - 1]["development"]["development_summary"]
        if dev["development_summary"] != recorded:
            raise SystemExit(f"history {h_index}: re-run does not reproduce the receipt; ledger refused")
        targets, _dup, _att = population("ordinary", seed, 192, 6, 9)
        rules = []
        for l, r in learner.rules:
            independent = check(l, r, ws)
            rules.append({
                "rule": f"{fmt(l)} -> {fmt(r)}",
                "lhs_size": size(l),
                "rhs_size": size(r),
                "family": learner.rule_source.get((l, r), "unknown"),
                "worlds_checked": len(ws),
                "recheck_pass": bool(independent),
            })
        ledger["histories"].append({
            "history": h_index,
            "seed": seed,
            "targets": [fmt(t) for t in targets],
            "gap_pairs": [{"target": fmt(t), "exact_answer": fmt(o)} for t, o in learner.pairs],
            "rules": rules,
            "rules_by_family": {fam: sum(1 for r in rules if r["family"] == fam) for fam in ("census", "experience")},
            "all_rules_recheck_pass": all(r["recheck_pass"] for r in rules),
            "checkpoints": learner.checkpoints,
        })
    pathlib.Path(out_path).write_text(json.dumps(ledger, indent=1) + "\n", encoding="utf-8", newline="\n")
    print("ledger written:", out_path)
    for h in ledger["histories"]:
        print("history", h["history"], "rules", len(h["rules"]), h["rules_by_family"], "recheck", h["all_rules_recheck_pass"],
              "gap pairs", len(h["gap_pairs"]))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

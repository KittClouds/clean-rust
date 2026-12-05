#!/usr/bin/env python3
"""ROB-01B developmental diagnosis on the complete ROB-01A notation population.

Reuses the ROB-01A F (medium) inspected passages whose surface class is NOTATION, joins
their identity_to_target labels (evaluator-only, post-run), and reports what a surface
shortcut (P) and the grammar-aware verifier (V1) would commit. Diagnostic only: this is
historical reuse, not fresh validation, and no native credit is issued.

Writes: raw/rob01b/historical_notation.json
"""
import json
import os
import re
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
R01A = os.path.join(os.path.dirname(ROOT), "gen-v4-rob-01a")


def load(p):
    return json.load(open(p, encoding="utf-8"))


def main():
    counts = Counter()
    per_split = {}
    spec_hits = 0
    for split in ("dev", "audit"):
        obs = load(os.path.join(R01A, "raw", "rob01a", f"observations_{split}.json"))
        labs = {w["world_id"]: w for w in load(os.path.join(R01A, "inputs", "rob01a_labels_EVALUATOR_ONLY.json"))["worlds"]}
        worlds_in = {w["world_id"]: w for w in load(os.path.join(R01A, "inputs", f"rob01a_worlds_{split}.json"))["worlds"]}
        c = Counter()
        for w in obs["worlds"]:
            lab = labs[w["world_id"]]
            pmap = {p["pid"]: p for p in lab["passages"]}
            for p in worlds_in[w["world_id"]]["passages"]:
                t = (p.get("title", "") + " " + p.get("text", ""))
                if re.search(r"series accept|unique within a namespace|case-insensitive", t):
                    spec_hits += 1
            for q in w["queries"]:
                r = q["arms"]["F"]["medium"]
                for pid_s, cls in r["classes"].items():
                    if cls != "NOTATION":
                        continue
                    ident = pmap[int(pid_s)]["identity_to_target"]
                    c["notation_total"] += 1
                    c["identity_" + ident] += 1
        per_split[split] = dict(c)
        counts.update(c)
    out = {
        "schema": "rob01b.historical_notation/v1",
        "population": "ROB-01A F medium inspected passages with surface class NOTATION (dev+audit)",
        "counts": dict(counts),
        "surface_shortcut_P": {
            "SAME_committed": counts["notation_total"],
            "correct_same": counts["identity_same"],
            "false_same_distinct": counts["identity_distinct"],
            "unsupported_same_unresolved": counts["identity_unresolved"],
        },
        "grammar_specification_sentences_in_ROB01A_text": spec_hits,
        "note": ("ROB-01A packets contain no identifier-specification passage, so the grammar-aware verifier "
                 "cannot authorise any notation equivalence on this population (V1 would abstain)."),
        "per_split": per_split,
    }
    p = os.path.join(ROOT, "raw", "rob01b", "historical_notation.json")
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()

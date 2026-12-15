"""Split the 28 V03 applicability controls into a feasible view and an evaluator view.

Feasible view: opaque case refs and runtime inputs only (need, passages with text, authority, rev, doc,
ns, runtime_visible and any typed applicability field). No expected outcome, basis, category or control
name. Evaluator view: the mapping from opaque ref to original id, expected outcome, reason codes, basis.

The operator (v03/operator_v03.py) reads only the feasible view. It never opens the evaluator view.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "applicability_controls_v03.json")
FEA = os.path.join(HERE, "feasible", "applicability_feasible_v03.json")
EVA = os.path.join(HERE, "evaluator", "applicability_evaluator_v03.json")

PASSAGE_KEYS = ("id", "ns", "doc", "rev", "runtime_visible", "authority", "text", "applicability_typed",
                "bound_to", "byte_range", "rank", "acquisition_cost")


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def main():
    src = json.load(open(SRC, encoding="utf-8"))
    feasible, evaluator = [], []
    for i, c in enumerate(src["cases"]):
        ref = f"k{i + 1:03d}"
        feasible.append({
            "case_ref": ref,
            "need": c["need"],
            "passages": [{k: p[k] for k in PASSAGE_KEYS if k in p} for p in c["passages"]],
        })
        evaluator.append({
            "case_ref": ref,
            "original_id": c["id"],
            "category": c["category"],
            "expected": c["expected"],
            "basis": c["basis"],
        })
    os.makedirs(os.path.dirname(FEA), exist_ok=True)
    os.makedirs(os.path.dirname(EVA), exist_ok=True)
    with open(FEA, "w", encoding="utf-8") as f:
        json.dump({"instrument": "ROB-04 V03 applicability controls, FEASIBLE view",
                   "source_sha256": sha(SRC), "cases": feasible}, f, indent=1, sort_keys=True)
    with open(EVA, "w", encoding="utf-8") as f:
        json.dump({"instrument": "ROB-04 V03 applicability controls, EVALUATOR view (not for operator input)",
                   "source_sha256": sha(SRC), "cases": evaluator}, f, indent=1, sort_keys=True)
    print("feasible", len(feasible), sha(FEA))
    print("evaluator", len(evaluator), sha(EVA))


if __name__ == "__main__":
    main()

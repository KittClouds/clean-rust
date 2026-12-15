"""Physically separate feasible runtime inputs from evaluator-only expectations (v02).

Writes:
  harness/feasible/cwb_feasible_v02.json        - what the operator may read
  harness/evaluator_only/cwb_evaluator_v02.json - expectations and id map (operator must never read this)

Feasible case keys: case_ref, need, passages (runtime fields only), native, truncation,
corpus_completeness. These are runtime declarations, not expectations.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "cwb_v02.json")
FEA_DIR = os.path.join(HERE, "harness", "feasible")
EVA_DIR = os.path.join(HERE, "harness", "evaluator_only")
os.makedirs(FEA_DIR, exist_ok=True)
os.makedirs(EVA_DIR, exist_ok=True)

FEASIBLE_PASSAGE_KEYS = {"id", "ns", "doc", "rev", "runtime_visible", "text", "authority", "bound_to",
                         "byte_range", "rank", "acquisition_cost"}

wb = json.load(open(SRC, encoding="utf-8"))
feasible_cases, evaluator_map = [], []
for i, c in enumerate(wb["cases"]):
    opaque = f"c{i:03d}"
    passages = [{k: v for k, v in p.items() if k in FEASIBLE_PASSAGE_KEYS} for p in c["passages"]]
    fc = {"case_ref": opaque, "need": c["need"], "passages": passages, "native": c.get("native")}
    if c.get("truncation") is not None:
        fc["truncation"] = c["truncation"]
    if c.get("corpus_completeness") is not None:
        fc["corpus_completeness"] = c["corpus_completeness"]
    feasible_cases.append(fc)
    evaluator_map.append({"case_ref": opaque, "original_id": c["id"], "family": c["family"],
                          "kind": c["kind"], "control": c["control"], "expected": c["expected"],
                          "basis": c["basis"]})

feasible = {"instrument": "ROB-04 B0 workbench v02, feasible view", "version": "v02",
            "note": "Runtime inputs only. Opaque case references. No expectations.", "cases": feasible_cases}
evaluator = {"instrument": "ROB-04 B0 workbench v02, evaluator-only view", "version": "v02",
             "note": "Expectations and id map. Must not be read by the operator.", "cases": evaluator_map}

fp = os.path.join(FEA_DIR, "cwb_feasible_v02.json")
ep = os.path.join(EVA_DIR, "cwb_evaluator_v02.json")
json.dump(feasible, open(fp, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
json.dump(evaluator, open(ep, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print("feasible", fp, hashlib.sha256(open(fp, "rb").read()).hexdigest())
print("evaluator", ep, hashlib.sha256(open(ep, "rb").read()).hexdigest())
print("cases", len(feasible_cases))

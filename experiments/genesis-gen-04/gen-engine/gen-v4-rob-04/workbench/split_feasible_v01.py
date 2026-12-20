"""Physically separate feasible runtime inputs from evaluator-only expectations.

Writes:
  harness/feasible/cwb_feasible_v01.json   - what the operator may read
  harness/evaluator_only/cwb_evaluator_v01.json - expectations and id map (operator must never read this)

Feasible file: opaque case ids (c000..), need text, passages with runtime-visible
fields only, native budget block. No family, kind, control, basis or expected fields.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "cwb_v01.json")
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
    passages = []
    for p in c["passages"]:
        passages.append({k: v for k, v in p.items() if k in FEASIBLE_PASSAGE_KEYS})
    feasible_cases.append({"case_ref": opaque, "need": c["need"], "passages": passages,
                           "native": c.get("native")})
    evaluator_map.append({"case_ref": opaque, "original_id": c["id"], "family": c["family"],
                          "kind": c["kind"], "control": c["control"], "expected": c["expected"],
                          "basis": c["basis"]})

feasible = {"instrument": "ROB-04 B0 workbench, feasible view", "version": "v01",
            "note": "Runtime inputs only. Opaque case references. No expectations.", "cases": feasible_cases}
evaluator = {"instrument": "ROB-04 B0 workbench, evaluator-only view", "version": "v01",
             "note": "Expectations and id map. Must not be read by the operator.", "cases": evaluator_map}

fp = os.path.join(FEA_DIR, "cwb_feasible_v01.json")
ep = os.path.join(EVA_DIR, "cwb_evaluator_v01.json")
json.dump(feasible, open(fp, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
json.dump(evaluator, open(ep, "w", encoding="utf-8"), indent=2, ensure_ascii=False)

print("feasible", fp, hashlib.sha256(open(fp, "rb").read()).hexdigest())
print("evaluator", ep, hashlib.sha256(open(ep, "rb").read()).hexdigest())
print("cases", len(feasible_cases))

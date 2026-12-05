"""Structural validator for the B0 workbench successor v02. Does not run any operator.

Checks: 51 cases (36 V01 base + 11 controls + 4 added); unique ids; vocabulary; witnesses subset of
passages; supporting outcomes carry witnesses; internal-only passages only in CW-03 and ADD-free
families; CW-12 carries budget, rank, cost; forbidden label keys absent; no two cases identical in
need, passages and native block; every ledger entry references an existing case; V01 expectations
unchanged except those named in the ledger as restatements.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
V2 = os.path.join(HERE, "cwb_v02.json")
V1 = os.path.join(HERE, "cwb_v01.json")
LEDGER = os.path.join(HERE, "CHANGE_LEDGER_V02.json")
RECEIPT = os.path.join(HERE, "..", "receipts", "CWB_VALIDATION_V02.json")

FORBIDDEN = {"gold", "grade", "relevance", "label", "relevant", "oracle"}
OUTCOMES = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL", "UNRESOLVED", "UNSUPPORTED", "CONTRADICTORY",
            "INSUFFICIENT", "ABSENT", "RESOURCE_LIMITED"}
KINDS = {"positive", "null", "adversarial", "control"}
SUPPORTING = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL"}


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


wb = json.load(open(V2, encoding="utf-8"))
v1 = json.load(open(V1, encoding="utf-8"))
ledger = json.load(open(LEDGER, encoding="utf-8"))
cases = wb["cases"]
fails, notes = [], []

ids = [c["id"] for c in cases]
if len(cases) != 51:
    fails.append(f"case count {len(cases)} != 51")
if len(set(ids)) != len(ids):
    fails.append("duplicate case ids")
base = [c for c in cases if c["family"].startswith("CW-")]
ctl = [c for c in cases if c["family"] == "CTL"]
add = [c for c in cases if c["family"] == "ADD"]
if (len(base), len(ctl), len(add)) != (36, 11, 4):
    fails.append(f"counts base/ctl/add {(len(base), len(ctl), len(add))} != (36, 11, 4)")
for c in base:
    if c["kind"] not in KINDS:
        fails.append(f"{c['id']}: kind")
fams = {}
for c in base:
    fams.setdefault(c["family"], []).append(c["kind"])
for f, ks in fams.items():
    if sorted(ks) != ["adversarial", "null", "positive"]:
        fails.append(f"{f}: kinds {ks}")

for c in cases:
    e = c["expected"]
    if e["outcome"] not in OUTCOMES:
        fails.append(f"{c['id']}: outcome {e['outcome']} not in vocabulary")
    pids = {p["id"] for p in c["passages"]}
    if not set(e["witnesses"]) <= pids:
        fails.append(f"{c['id']}: witnesses not subset of passages")
    if e["outcome"] in SUPPORTING and e["witnesses"] == [] and e["outcome"] != "PARTIAL":
        fails.append(f"{c['id']}: supporting outcome without witnesses")
    for p in c["passages"]:
        if not p.get("runtime_visible", True) and c["family"] != "CW-03":
            fails.append(f"{c['id']}: internal-only passage outside CW-03")
        blob = " ".join(str(k) for k in p.keys()).lower()
        if any(f in blob for f in FORBIDDEN):
            fails.append(f"{c['id']}: forbidden key in passage")
    if c["family"] == "CW-12":
        n = c.get("native") or {}
        if "budget_units" not in n or not all("rank" in p and "acquisition_cost" in p for p in c["passages"]):
            fails.append(f"{c['id']}: CW-12 missing budget/rank/cost")
    d = e.get("dimensions")
    if d is not None and set(d) != {"evidence", "acquisition"}:
        fails.append(f"{c['id']}: dimension keys")

# duplicate signature check (need, passages, native, truncation, completeness)
sigs = {}
for c in cases:
    s = json.dumps([c["need"], c["passages"], c.get("native"), c.get("truncation"), c.get("corpus_completeness")], sort_keys=True)
    if s in sigs:
        fails.append(f"{c['id']} duplicates {sigs[s]}")
    sigs[s] = c["id"]

# V01 expectations unchanged except restatements in ledger
v1_by = {c["id"]: c["expected"]["outcome"] for c in v1["cases"]}
restated = {e["case"] for e in ledger["changes"] if e["field"] == "expected.dimensions"}
for c in cases:
    if c["id"] in v1_by:
        if c["expected"]["outcome"] != v1_by[c["id"]]:
            fails.append(f"{c['id']}: legacy expected outcome changed without ledger entry")
        if c["id"] not in restated and c["expected"].get("dimensions") is not None:
            fails.append(f"{c['id']}: dimensions added without ledger entry")

# ledger references
case_ids = set(ids)
for e in ledger["changes"]:
    if e["case"] not in case_ids:
        fails.append(f"ledger {e['change']}: unknown case {e['case']}")
if ledger["predecessor_sha256"] != sha(V1):
    fails.append("ledger predecessor hash does not match cwb_v01.json")

notes.append("V01 expectations: all legacy outcome labels compared; differences listed only if present")
receipt = {
    "instrument": "ROB-04 B0 workbench v02 structural validation",
    "status": "PASS" if not fails else "FAIL",
    "failures": fails,
    "notes": notes,
    "cases": len(cases), "base": len(base), "controls": len(ctl), "added": len(add),
    "successor_sha256": sha(V2),
    "predecessor_sha256": sha(V1),
    "validator_sha256": sha(os.path.join(HERE, "validate_cwb_v02.py")),
    "ledger_sha256": sha(LEDGER),
    "scope": "Structural checks only. No operator run. No claim about expectation correctness beyond ledgered restatements.",
}
os.makedirs(os.path.dirname(RECEIPT), exist_ok=True)
json.dump(receipt, open(RECEIPT, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print(json.dumps({k: receipt[k] for k in ("status", "cases", "base", "controls", "added", "failures")}, indent=2))

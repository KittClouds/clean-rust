"""Deterministic contract checks for the ROB-04 B0 workbench (cwb_v01.json).

Writes receipts/CWB_VALIDATION_V01.json next to the workbench folder.
Checks are structural. They do not run any GENESIS engine and do not
evaluate any operator. Expected outcomes are authored from the design rules.
"""
import hashlib
import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "cwb_v01.json")
RECEIPT = os.path.join(HERE, "..", "receipts", "CWB_VALIDATION_V01.json")

OUTCOMES = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL", "UNRESOLVED", "UNSUPPORTED",
            "CONTRADICTORY", "INSUFFICIENT", "ABSENT", "RESOURCE_LIMITED"}
KINDS = {"positive", "null", "adversarial", "control"}
FAMILIES = {f"CW-{i:02d}": i for i in range(1, 13)}
CONTROLS = {"missing_information", "incorrect_observation", "permuted_observation",
            "namespace_mismatch", "stale_source_revision", "incompatible_authority",
            "graph_truncation_budget", "duplicate_overlapping_evidence",
            "unsupported_composition_rule", "already_sufficient_native", "genuine_source_absence"}
CASE_KEYS = {"id", "family", "kind", "control", "need", "passages", "expected", "basis"}
OPTIONAL_CASE_KEYS = {"native"}
FORBIDDEN_KEYS = {"gold", "grade", "relevance", "label", "relevant", "oracle"}
NEEDS_WITNESS = {"SUPPORTED", "ALREADY_SUFFICIENT", "PARTIAL"}

failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


with open(SRC, encoding="utf-8") as f:
    wb = json.load(f)

check(set(wb["outcome_vocabulary"]) == OUTCOMES, "outcome vocabulary differs from validator")
check(set(wb["kind_vocabulary"]) == KINDS, "kind vocabulary differs from validator")

cases = wb["cases"]
ids = [c["id"] for c in cases]
check(len(ids) == len(set(ids)), "duplicate case ids")

base = [c for c in cases if c["family"] in FAMILIES]
ctl = [c for c in cases if c["family"] == "CTL"]
check(len(base) >= 36, f"base diagnostic cases {len(base)} < 36")
check(len(base) == 36, f"expected exactly 36 base cases, found {len(base)}")

per_family = {}
for fam in FAMILIES:
    kinds = sorted(c["kind"] for c in base if c["family"] == fam)
    per_family[fam] = kinds
    check(kinds == ["adversarial", "null", "positive"],
          f"{fam} kinds are {kinds}, need positive, null and adversarial")

ctl_names = [c["control"] for c in ctl]
check(set(ctl_names) == CONTROLS, f"control set mismatch: missing {CONTROLS - set(ctl_names)}, extra {set(ctl_names) - CONTROLS}")
check(len(ctl_names) == len(set(ctl_names)), "a control appears more than once")
check(len(cases) == 47, f"total cases {len(cases)} != 47")

signatures = set()
outcome_counts = Counter()
for c in cases:
    cid = c["id"]
    keys = set(c.keys())
    check(CASE_KEYS <= keys and keys <= CASE_KEYS | OPTIONAL_CASE_KEYS, f"{cid}: key set {sorted(keys)}")
    check(c["kind"] in KINDS, f"{cid}: bad kind {c['kind']}")
    check(c["control"] is None or c["control"] in CONTROLS, f"{cid}: bad control {c['control']}")
    if c["kind"] == "control":
        check(c["family"] == "CTL", f"{cid}: control case outside CTL family")
    exp = c["expected"]
    check(exp["outcome"] in OUTCOMES, f"{cid}: bad outcome {exp['outcome']}")
    outcome_counts[exp["outcome"]] += 1
    pids = [p["id"] for p in c["passages"]]
    check(len(pids) == len(set(pids)), f"{cid}: duplicate passage ids")
    for p in c["passages"]:
        check(FORBIDDEN_KEYS.isdisjoint(p.keys()), f"{cid}: forbidden key in passage {p['id']}")
        check("runtime_visible" in p, f"{cid}: passage {p['id']} lacks runtime_visible")
        if not p.get("runtime_visible", True):
            check(c["family"] == "CW-03", f"{cid}: internal-only passage outside CW-03")
    check(FORBIDDEN_KEYS.isdisjoint(c.keys()) and FORBIDDEN_KEYS.isdisjoint(exp.keys()),
          f"{cid}: forbidden key at case level")
    w = exp["witnesses"]
    check(set(w) <= set(pids), f"{cid}: witnesses {w} not in passages {pids}")
    if exp["outcome"] in NEEDS_WITNESS:
        check(len(w) >= 1, f"{cid}: outcome {exp['outcome']} requires a witness")
    if exp["outcome"] not in NEEDS_WITNESS:
        check(len(w) == 0 or exp["outcome"] in {"UNSUPPORTED"}, f"{cid}: non-supporting outcome lists witnesses")
    if c["family"] == "CW-12":
        check("native" in c and all("rank" in p and "acquisition_cost" in p for p in c["passages"]),
              f"{cid}: CW-12 needs native budget and rank/cost")
    sig = (c["need"], tuple((p["doc"], p["rev"], p["text"], p.get("rank"), p.get("acquisition_cost")) for p in c["passages"]), json.dumps(c.get("native"), sort_keys=True))
    check(sig not in signatures, f"{cid}: duplicate need, document and passage set")
    signatures.add(sig)

result = {
    "instrument": wb["instrument"],
    "version": wb["version"],
    "workbench_sha256": sha256(SRC),
    "validator_sha256": sha256(os.path.abspath(__file__)),
    "total_cases": len(cases),
    "base_cases": len(base),
    "control_cases": len(ctl),
    "families": len(FAMILIES),
    "per_family_kinds": per_family,
    "controls_present": sorted(set(ctl_names)),
    "outcome_counts": dict(sorted(outcome_counts.items())),
    "failures": failures,
    "status": "PASS" if not failures else "FAIL",
    "exposure": wb["exposure"],
    "scope_note": "Structural and contract checks only. No GENESIS engine run. No operator evaluated.",
}

os.makedirs(os.path.dirname(RECEIPT), exist_ok=True)
with open(RECEIPT, "w", encoding="utf-8") as f:
    json.dump(result, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(json.dumps({k: result[k] for k in ("status", "total_cases", "base_cases", "control_cases", "outcome_counts", "failures")}, indent=2))
sys.exit(0 if not failures else 1)

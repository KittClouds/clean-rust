"""Adds the H10 (V04) hardening column to the completeness matrix.

Writes only hardening_v04_status, hardening_v04_evidence and hardening_v04_note on each row, plus the
hardening_v04 block. Every v01, v02 and v03 field is checked to be unchanged before the file is written.
Rows the H10 revision did not revisit keep hardening_v04_status = null. Usage:
  python -I update_matrix_v04.py <experiment-root>
"""
import copy
import json
import os
import sys
from collections import Counter

root = sys.argv[1]
mpath = os.path.join(root, "GR00-K0-COMPLETENESS-MATRIX-V01.json")
dpath = os.path.join(root, "receipts", "DEFECT-INJECTION-RECEIPT-V04.json")

with open(mpath, encoding="utf-8") as fh:
    m = json.load(fh)
original_rows = copy.deepcopy(m["rows"])
with open(dpath, encoding="utf-8") as fh:
    defects = json.load(fh)

IMPL = "IMPLEMENTED"
PART = "PARTIAL"
DEF = "DEFERRED"

REC_RERUN = "receipts/H10-REGRESSION-RERUN-CURRENT-TREE.json"
DEFECT_REC = "receipts/DEFECT-INJECTION-RECEIPT-V04.json"
DISCARD = ("workspace/crates/grimoire-k0/src/registry.rs Registry::discard_pending and has_pending; "
           "workspace/crates/grimoire-k0/tests/hardening_a03.rs pending_discard_conformance_sequence; "
           "receipts/GR00-PENDING-DISCARD-CONFORMANCE.json")
BINDERS = ("fixtures/h10-binders-v04.gr00; workspace/crates/grimoire-k0/tests/hardening_a03.rs "
           "nested_binder_fixture_matches_hand_derived_expectations; receipts/H10-THREEWAY-DIFFERENTIAL-H10-BINDERS.json")
MULTI = ("fixtures/multictx-v04-population.gr00 (expectations: fixtures/multictx-v04-population.gr00.expectations.json); "
         "scripts/gen_multictx_v04.py; scripts/verify_multictx_v04.py; "
         "receipts/GR00-MULTICONTEXT-COVERAGE-RECEIPT-A.json; receipts/GR00-MULTICONTEXT-COVERAGE-RECEIPT-B.json; "
         "receipts/H10-THREEWAY-DIFFERENTIAL-MULTICONTEXT.json")
BINDER_NOTE = ("Candidate and v03 reference agree and match the hand-derived expectations. The clean-room reference "
               "does not evaluate this fixture, so independent verification is outstanding.")

UPDATES = {
    "OG-05.2": (IMPL, "workspace/crates/grimoire-k0/tests/hardening_a03.rs signature_has_no_result_field_and_canonical_form_is_unchanged; "
                      "GR00-FINAL-READINESS-CONTRACT-AMENDMENT-03.md A03-C1",
                "Closed against the amended requirement (A03-C1): no result_type field, canonical signature form unchanged. "
                "The v02 status is not changed by this revision."),
    "OG-06.2": (DEF, "GR00-FINAL-READINESS-CONTRACT-AMENDMENT-03.md A03-C2; "
                     "workspace/crates/grimoire-k0/tests/hardening_a03.rs reserved_computational_types_are_rejected_at_declaration",
                "Owner-authorized out of scope (classification OWNER_AUTHORIZED_OUT_OF_SCOPE). Reserved computational types are rejected at declaration."),
    "OG-16.12": (IMPL, DISCARD,
                 "Discard is atomic and idempotent and does not advance the generation. Closes the A02-C2 residual."),
    "OG-18.5": (PART, DISCARD,
                "The A02-C2 residual (no discard for pending declarations) is closed. Residual: other operations are not audited."),
    "OG-13.2": (PART, BINDERS, BINDER_NOTE + " Claim limited to the nested binders in that fixture."),
    "OG-20.4": (PART, BINDERS + "; " + MULTI, BINDER_NOTE),
    "CT-05g": (PART, BINDERS, BINDER_NOTE),
    "OG-20.9": (PART, REC_RERUN + "; receipts/H10-THREEWAY-DIFFERENTIAL-MULTICONTEXT.json",
                "A = B byte-identical on four development populations and the binder fixture. C is not qualified. Terminal differential not run."),
    "OG-24.3": (PART, MULTI,
                "Seeded multi-context development population generated (4 contexts, 128 worlds, stratified plans, 35,041 output lines). "
                "Development only. Terminal population not generated; independent reference not qualified."),
    "CT-09": (PART, "GR00-TERMINAL-READINESS-V04.md",
              "H10 verdict GR00_SISA_K0_HOLD. Open blocker: independent clean-room reference. Two contract ambiguities need an owner amendment. Not terminal."),
}

by_defect = {e["defect"]: e for e in defects["entries"]}
for i in range(1, 13):
    code = "D%02d" % i
    rid = "OG-26.D%02d" % i
    e = by_defect[code]
    if e["verdict"] == "DETECTED":
        UPDATES[rid] = (IMPL, DEFECT_REC + " " + code, "Detected by the V04 rerun on the current tree. Control PASS.")
    else:
        UPDATES[rid] = (PART, DEFECT_REC + " " + code,
                        "Not detected on the current tree (" + e["verdict"] + "). Investigate before any claim.")

ADDITIONAL = {}
for code in ("D13", "D14", "D15"):
    e = by_defect[code]
    ADDITIONAL["OG-26." + code] = {
        "requirement": e["description"],
        "hardening_v04_status": IMPL if e["verdict"] == "DETECTED" else PART,
        "hardening_v04_evidence": DEFECT_REC + " " + code,
        "hardening_v04_note": "Verdict: " + e["verdict"] + ".",
    }

touched = 0
for row in m["rows"]:
    rid = row["id"]
    if rid in UPDATES:
        status, evidence, note = UPDATES[rid]
        row["hardening_v04_status"] = status
        row["hardening_v04_evidence"] = evidence
        row["hardening_v04_note"] = note
        touched += 1
    else:
        row["hardening_v04_status"] = None
        row["hardening_v04_evidence"] = None
        row["hardening_v04_note"] = "Not revisited by the H10 revision. Earlier status stands unchanged."

row_ids = {r["id"] for r in m["rows"]}
missing = [k for k in UPDATES if k not in row_ids]
if missing:
    raise SystemExit("row ids not in matrix: %s" % missing)

for before, after in zip(original_rows, m["rows"]):
    if before["id"] != after["id"]:
        raise SystemExit("row order changed at %s" % before["id"])
    b = {k: v for k, v in before.items() if not k.startswith("hardening_v04_")}
    a = {k: v for k, v in after.items() if not k.startswith("hardening_v04_")}
    if a != b:
        raise SystemExit("an earlier field changed in row %s" % before["id"])

counts = Counter(v[0] for v in UPDATES.values())
m["hardening_v04"] = {
    "date": "2026-12-07",
    "scope": "GR-00 SISA-K0 H10 final readiness closure (amendment 03). v01, v02 and v03 fields are unchanged.",
    "rule": "hardening_v04_status is null where the H10 revision did not revisit the row. A non-null status cites its evidence. "
            "IMPLEMENTED requires a named test, receipt or check. Binder and multi-context rows stay PARTIAL until the independent reference is qualified.",
    "rows_revisited": touched,
    "status_counts_revisited_rows": dict(sorted(counts.items())),
    "additional_rows": ADDITIONAL,
    "receipts": [
        "receipts/GR00-PENDING-DISCARD-CONFORMANCE.json",
        "receipts/DEFECT-INJECTION-RECEIPT-V04.json",
        "receipts/H10-REGRESSION-RERUN-CURRENT-TREE.json",
        "receipts/GR00-MULTICONTEXT-COVERAGE-RECEIPT-A.json",
        "receipts/GR00-MULTICONTEXT-COVERAGE-RECEIPT-B.json",
        "receipts/H10-THREEWAY-DIFFERENTIAL-H10-BINDERS.json",
        "receipts/H10-THREEWAY-DIFFERENTIAL-MULTICONTEXT.json",
        "receipts/GR00-CLEANROOM-REFERENCE-EXPOSURE-RECEIPT.json",
    ],
    "unqualified_evidence": {
        "reference/gr00_cleanroom_reference_UNQUALIFIED.py": "Clean-room runner. Not qualified: isolation not established; rejects the binder fixture and the multi-context population. Its output is not evidence of conformance."
    },
    "terminal_disposition": "HOLD. See GR00-TERMINAL-READINESS-V04.md. A4 not authorized.",
}

with open(mpath, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(m, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
print("revisited rows:", touched, dict(sorted(counts.items())))
print("defects:", {k: v["verdict"] for k, v in by_defect.items()})

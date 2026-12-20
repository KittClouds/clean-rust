"""Provenance geometry (AE-04E): identity, dependence and authority, exact.

Binary hypothesis H (fair prior). A capture reads H with reliability 9/10 (likelihood ratio 9).
Records carry: capture_id (identity), group_id (declared shared latent error source; equal group
means one latent error, so the group contributes ONE observation), derived_from (ancestry of
derived consequences), reading.

Evidence modes:
  naive      every record is an independent observation
  content    records deduplicated by (reading) content only
  capture    records deduplicated by capture_id; each capture independent
  dependence deduplicated by capture_id; one observation per declared group
  authority  dependence, and derived records (non-empty derived_from) excluded from evidence

Scenarios and expected posteriors are precommitted here before the run.
Retraction: exact recomputation from the retained record set is the reference; the incremental
log-odds subtraction is checked against it.
"""
from __future__ import annotations

import json
import sys
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"
R = F(9, 10)
LR = R / (1 - R)  # 9


def posterior_from_units(units):
    """units: list of readings (0/1), each one independent observation. Returns P(H=1)."""
    odds = F(1)
    for reading in units:
        odds *= LR if reading == 1 else 1 / LR
    return odds / (1 + odds)


def evidence_units(records, mode):
    if mode == "naive":
        return [r["reading"] for r in records]
    if mode == "content":
        seen = set()
        out = []
        for r in records:
            if r["reading"] not in seen:
                seen.add(r["reading"])
                out.append(r["reading"])
        return out
    if mode == "capture":
        seen = {}
        for r in records:
            seen.setdefault(r["capture_id"], r["reading"])
        return list(seen.values())
    if mode in ("dependence", "authority"):
        recs = [r for r in records if not (mode == "authority" and r["derived_from"])]
        groups = {}
        for r in recs:
            groups.setdefault(r["group_id"], r["reading"])
        return list(groups.values())
    raise ValueError(mode)


def scenario_records():
    s = {}
    # S1: four replays of one capture (same capture_id, same group, identical content)
    s["S1_four_replays_of_one_capture"] = dict(
        records=[dict(capture_id="c1", group_id="g1", reading=1, derived_from=[]) for _ in range(4)],
        expected=F(9, 10))
    # S2: four distinct captures, distinct sources, identical content, genuinely independent
    s["S2_four_independent_identical_content"] = dict(
        records=[dict(capture_id=f"c{i}", group_id=f"g{i}", reading=1, derived_from=[]) for i in range(4)],
        expected=F(6561, 6562))
    # S3: four distinct captures sharing one latent error (one declared group)
    s["S3_four_captures_shared_latent_error"] = dict(
        records=[dict(capture_id=f"c{i}", group_id="shared", reading=1, derived_from=[]) for i in range(4)],
        expected=F(9, 10))
    # S4: one capture plus three derived consequences of that capture
    s["S4_capture_plus_three_derived"] = dict(
        records=[dict(capture_id="c1", group_id="g1", reading=1, derived_from=[])]
        + [dict(capture_id=f"d{i}", group_id=f"gd{i}", reading=1, derived_from=["c1"]) for i in range(3)],
        expected=F(9, 10))
    return s


MODES = ["naive", "content", "capture", "dependence", "authority"]
results = {}
checks = []
for name, sc in scenario_records().items():
    per_mode = {m: posterior_from_units(evidence_units(sc["records"], m)) for m in MODES}
    results[name] = {m: str(v) for m, v in per_mode.items()}
    # the mode that is correct for the scenario must match the expected posterior
    correct_mode = {"S1_four_replays_of_one_capture": "capture",
                    "S2_four_independent_identical_content": "capture",
                    "S3_four_captures_shared_latent_error": "dependence",
                    "S4_capture_plus_three_derived": "authority"}[name]
    checks.append({"check": f"{name}: {correct_mode} mode equals expected",
                   "match": per_mode[correct_mode] == sc["expected"],
                   "expected": str(sc["expected"]), "computed": str(per_mode[correct_mode])})
    # content dedup must fail for S2 (identical content, independent captures) and naive must fail for S3/S4
results["S2_four_independent_identical_content"]["content_undercount"] = str(
    posterior_from_units(evidence_units(scenario_records()["S2_four_independent_identical_content"]["records"], "content")))
checks.append({"check": "content-only dedup undercounts genuinely independent identical captures (S2)",
               "match": posterior_from_units(evidence_units(scenario_records()["S2_four_independent_identical_content"]["records"], "content")) != F(6561, 6562),
               "expected": "not 6561/6562", "computed": results["S2_four_independent_identical_content"]["content"]})
checks.append({"check": "naive counting overcounts shared latent error (S3)",
               "match": posterior_from_units(evidence_units(scenario_records()["S3_four_captures_shared_latent_error"]["records"], "naive")) != F(9, 10),
               "expected": "not 9/10", "computed": results["S3_four_captures_shared_latent_error"]["naive"]})
checks.append({"check": "naive counting overcounts derived consequences (S4)",
               "match": posterior_from_units(evidence_units(scenario_records()["S4_capture_plus_three_derived"]["records"], "naive")) != F(9, 10),
               "expected": "not 9/10", "computed": results["S4_capture_plus_three_derived"]["naive"]})

# Retraction: from S2 remove one capture; exact recompute vs incremental log-odds subtraction
recs = scenario_records()["S2_four_independent_identical_content"]["records"]
readings_full = evidence_units(recs, "capture")
odds_full = F(1)
for x in readings_full:
    odds_full *= LR if x == 1 else 1 / LR
retracted = recs[:-1]
exact = posterior_from_units(evidence_units(retracted, "capture"))
incremental_odds = odds_full / (LR if recs[-1]["reading"] == 1 else 1 / LR)
incremental = incremental_odds / (1 + incremental_odds)
checks.append({"check": "retraction of one independent capture: incremental division equals recomputation",
               "match": incremental == exact, "expected": str(exact), "computed": str(incremental)})

# S4 retraction of the ancestral capture invalidates derived support
recs4 = scenario_records()["S4_capture_plus_three_derived"]["records"]
kept = [r for r in recs4 if r["capture_id"] != "c1" and "c1" not in r["derived_from"]]
after = posterior_from_units(evidence_units(kept, "authority"))
checks.append({"check": "retracting the ancestral capture invalidates derived support (posterior returns to 1/2)",
               "match": after == F(1, 2), "expected": "1/2", "computed": str(after)})

summary = {
    "schema": "ae04.provenance_geometry/1",
    "status": "exact_verification_run",
    "authority": "proposed",
    "qualification": "HOLD",
    "likelihood_ratio": str(LR),
    "results": results,
    "retraction_check": {"exact": str(exact), "incremental": str(incremental)},
    "checks": checks,
    "all_match": all(c["match"] for c in checks),
    "n_checks": len(checks),
    "n_mismatch": sum(1 for c in checks if not c["match"]),
    "scope_note": "Static independent-group model. Markov-switching retraction is NOT covered here (AE-03: likelihood division not exact under regime switching).",
}
(MAN / "EVIDENCE-DEPENDENCE-VERIFICATION.json").write_text(json.dumps(summary, indent=1, default=str), encoding="utf-8")
print("checks", len(checks), "mismatches", summary["n_mismatch"])
for k, v in results.items():
    print(k, v)

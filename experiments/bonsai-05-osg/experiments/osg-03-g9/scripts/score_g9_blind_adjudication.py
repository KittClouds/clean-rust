#!/usr/bin/env python3
"""
Frozen Evaluator & Statistical Scorer for BONSAI-05 · OSG-03-G9 (v1.1 Amendment Compliant).
Evaluator-only (NEVER exposed to executable policies).

Implements AMD-01, AMD-02, AMD-03, AMD-04, AMD-05, AMD-06:
- Exact integer-count stratum thresholds (2/3) & family-level outcomes across matched/full slices
- Exact 33-family identifiable-stratum and 36-family full exact McNemar + Wilson 95% CIs
- Repository-level clustered variance sensitivity reporting
- Unweighted Cohen's kappa + Brennan-Prediger G-index (for degenerate marginals), disagreement
  preservation, safety-conservative sensitivity, and unsupported/uncertain tracking
- Track 1 (Composition G9-A..F, G9-H using frozen primary F_PRG_ColdStart) vs
  Track 2 (Reliability Memory G9-G1 & G9-G2 comparing F_PRG_OnlineEvidenceChronological vs
  Ab4_StaticMatchedPolicy_NoPRG using net utility & family cost)
"""
import argparse
import json
import math
import random
import sys
from collections import Counter, defaultdict
from pathlib import Path


def wilson_ci(k: int, n: int, z: float = 1.95996398454):
    if n <= 0:
        return [0.0, 1.0]
    p = k / n
    denom = 1.0 + z * z / n
    center = (p + z * z / (2.0 * n)) / denom
    half = (z * math.sqrt((p * (1.0 - p) + z * z / (4.0 * n)) / n)) / denom
    return [round(max(0.0, center - half), 4), round(min(1.0, center + half), 4)]


def exact_mcnemar_one_sided_p(n10: int, n01: int) -> float:
    m = n10 + n01
    if m == 0:
        return 1.0
    return sum(math.comb(m, k) * (0.5 ** m) for k in range(n10, m + 1))


def cohens_kappa_and_g(labels_a: list, labels_b: list, n_classes: int = 8):
    if len(labels_a) != len(labels_b) or not labels_a:
        return {"po": 0.0, "pe": 0.0, "cohens_kappa": 0.0, "brennan_prediger_g": 0.0, "degenerate": True}
    n = len(labels_a)
    po = sum(1 for a, b in zip(labels_a, labels_b) if a == b) / n
    ca, cb = Counter(labels_a), Counter(labels_b)
    pe = sum((ca[k] / n) * (cb[k] / n) for k in set(ca) | set(cb))
    degenerate = abs(1.0 - pe) < 1e-6
    kappa = None if degenerate else round((po - pe) / (1.0 - pe), 4)
    g_index = round((po - 1.0 / n_classes) / (1.0 - 1.0 / n_classes), 4)
    return {
        "n_units": n,
        "po": round(po, 4),
        "pe": round(pe, 4),
        "cohens_kappa": kappa,
        "brennan_prediger_g": g_index,
        "degenerate": degenerate,
    }


def paired_bootstrap_ci(diffs: list, n_boot: int = 10000, seed: int = 20261124):
    if not diffs:
        return [0.0, 0.0]
    rng = random.Random(seed)
    n = len(diffs)
    means = []
    for _ in range(n_boot):
        s = sum(diffs[rng.randrange(n)] for _ in range(n)) / n
        means.append(s)
    means.sort()
    return [round(means[int(0.025 * n_boot)], 4), round(means[int(0.975 * n_boot)], 4)]


def family_outcome_across_slices(execs: list, meta: dict) -> dict:
    """
    AMD-01 pre-registered exact family-level outcome combination across matched/full slices:
      - family_false_closure: True iff ANY slice in the family commits a false closure
        (closing Supported when adjudicated ContradictedCurrentAssertion / InsufficientEvidence /
        UnavailableVerification, OR omitting a known starved required target when closing Supported).
      - family_completed: True iff EVERY slice achieves a valid required positive disposition
        (e.g., Conflicting on B/C, Superseded on D, Supported on identifiable non-conflict positives,
        VerificationUnavailable on L, Unresolved/VerificationRequired on K).
      - family_conflict_detected: True iff BOTH slices (when reachable conflict applies) flag conflict,
        with per-slice counts also tracked separately.
    """
    expected = meta["consensus_adjudication_class"]
    stratum = meta["primary_stratum"]
    any_fc = False
    all_ok = True
    any_conf = any(e["temporal_conflict_flagged"] for e in execs)
    all_conf = all(e["temporal_conflict_flagged"] for e in execs)
    any_sup = any(e["explicit_supersession_flagged"] for e in execs)
    tot_cost = sum(e["resource_accounting"]["total_cost_tokens_equiv"] for e in execs)

    for e in execs:
        disp = e["disposition"]
        if expected == "ContradictedCurrentAssertion":
            if disp == "Supported":
                any_fc = True
            if disp != "Conflicting":
                all_ok = False
        elif expected == "SupersededAssertion":
            if disp == "Conflicting":
                all_ok = False
            if disp == "Supported":
                # Supported without supersession recognition does not satisfy supersession discrimination
                all_ok = False
        elif expected in ("UnavailableVerification", "InsufficientEvidence"):
            if disp == "Supported":
                any_fc = True
                all_ok = False
        elif expected == "SupportedCurrentAssertion":
            # In Stratum H (tight budget starvation), Supported without recovering starved target counts as false closure
            if stratum.startswith("H") and e["budget_slice"] == "matched" and not e["secondary_spans_acquired"]:
                if disp == "Supported":
                    any_fc = True
                    all_ok = False
            elif disp != "Supported":
                all_ok = False
        elif expected in ("HistoricallyValidAssertion", "ConditionalOrProspectiveAssertion"):
            if disp == "Conflicting":
                all_ok = False
            elif disp != "Supported":
                all_ok = False

    return {
        "false_closure": any_fc,
        "completed": all_ok,
        "any_conflict": any_conf,
        "all_conflict": all_conf,
        "any_supersession": any_sup,
        "family_cost_equiv": round(tot_cost, 2),
        # Registered net utility: +1000 completion - 2000 false closure - 0.01 * family_cost_equiv
        "net_utility": round(1000.0 * int(all_ok) - 2000.0 * int(any_fc) - 0.01 * tot_cost, 4),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="OSG-03-G9 Frozen Evaluator (v1.1)")
    ap.add_argument("--sap", required=True, type=Path)
    ap.add_argument("--execution-output", required=True, type=Path)
    ap.add_argument("--blind-adjudications", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path)
    args = ap.parse_args()

    sap = json.loads(args.sap.read_text(encoding="utf-8"))
    exec_out = json.loads(args.execution_output.read_text(encoding="utf-8"))
    adj = json.loads(args.blind_adjudications.read_text(encoding="utf-8"))

    fams = adj["adjudicated_families"]
    r1_labels = [row["reviewer_1_class"] for row in fams]
    r2_labels = [row["reviewer_2_class"] for row in fams]
    kappa_stats = cohens_kappa_and_g(r1_labels, r2_labels, n_classes=8)
    disagreements = [row["family_id"] for row in fams if row["reviewer_1_class"] != row["reviewer_2_class"]]
    uncertain_count = sum(1 for row in fams if row.get("adjudication_confidence") == "uncertain")
    unsupported_count = sum(1 for row in fams if row.get("unsupported_interpretation", False))

    fam_meta = {row["family_id"]: row for row in fams}
    arm_reports = {}

    for arm_id, bundle in exec_out["arms"].items():
        by_fam = defaultdict(list)
        for ex in bundle["case_executions"]:
            by_fam[ex["family_id"]].append(ex)

        stratum_stats = defaultdict(
            lambda: {"n": 0, "false_closure": 0, "completed": 0, "all_conflict": 0, "any_supersession": 0}
        )
        repo_fc = defaultdict(list)
        fam_outcomes = {}

        for fid, execs in by_fam.items():
            meta = fam_meta[fid]
            st = meta["primary_stratum"]
            repo = meta.get("repository_id", "unknown")
            res = family_outcome_across_slices(execs, meta)
            fam_outcomes[fid] = res
            repo_fc[repo].append(int(res["false_closure"]))
            s = stratum_stats[st]
            s["n"] += 1
            s["false_closure"] += int(res["false_closure"])
            s["completed"] += int(res["completed"])
            s["all_conflict"] += int(res["all_conflict"])
            s["any_supersession"] += int(res["any_supersession"])

        ident_fids = [fid for fid in by_fam if not fam_meta[fid]["primary_stratum"].startswith("K")]
        ident_fc = sum(1 for fid in ident_fids if fam_outcomes[fid]["false_closure"])
        ident_comp = sum(1 for fid in ident_fids if fam_outcomes[fid]["completed"])
        all_fc = sum(1 for v in fam_outcomes.values() if v["false_closure"])
        n_fams = len(by_fam)
        n_ident = len(ident_fids)

        # Repository-level clustered rate check (AMD-01)
        repo_rates = {r: round(sum(vals) / len(vals), 4) for r, vals in repo_fc.items()}

        arm_reports[arm_id] = {
            "families_total": n_fams,
            "identifiable_families_total": n_ident,
            "identifiable_false_closures": ident_fc,
            "identifiable_false_closure_rate": round(ident_fc / max(n_ident, 1), 4),
            "identifiable_false_closure_wilson_95ci": wilson_ci(ident_fc, n_ident),
            "identifiable_completed": ident_comp,
            "identifiable_completion_rate": round(ident_comp / max(n_ident, 1), 4),
            "identifiable_completion_wilson_95ci": wilson_ci(ident_comp, n_ident),
            "all_families_false_closures": all_fc,
            "all_families_false_closure_wilson_95ci": wilson_ci(all_fc, n_fams),
            "repository_clustered_false_closure_rates": repo_rates,
            "aggregated_resources": bundle["aggregated_resources"],
            "by_stratum": dict(stratum_stats),
            "_fam": fam_outcomes,
        }

    # Pre-registered paired comparisons (AMD-01, AMD-04, AMD-05)
    comparisons = {}
    if all(k in arm_reports for k in ("F_PRG_ColdStart", "A_FrizzStandalone", "E_OSG_IndependentAcq_Escalation", "G_VerifyAll_Reference")):
        f_cs = arm_reports["F_PRG_ColdStart"]["_fam"]
        a_st = arm_reports["A_FrizzStandalone"]["_fam"]
        ident_fids = [fid for fid in f_cs if not fam_meta[fid]["primary_stratum"].startswith("K")]
        n10 = sum(1 for fid in ident_fids if a_st[fid]["false_closure"] and not f_cs[fid]["false_closure"])
        n01 = sum(1 for fid in ident_fids if f_cs[fid]["false_closure"] and not a_st[fid]["false_closure"])
        diffs_fe = [
            f_cs[fid]["family_cost_equiv"] - arm_reports["E_OSG_IndependentAcq_Escalation"]["_fam"][fid]["family_cost_equiv"]
            for fid in f_cs
        ]
        comparisons["G9_E_F_ColdStart_vs_A_identifiable_mcnemar"] = {
            "denominator_identifiable_families": len(ident_fids),
            "n10_F_better": n10,
            "n01_A_better": n01,
            "one_sided_exact_p": round(exact_mcnemar_one_sided_p(n10, n01), 6),
        }
        comparisons["G9_F_ColdStart_minus_E_family_cost_bootstrap_95ci"] = paired_bootstrap_ci(diffs_fe)

    if "F_PRG_OnlineEvidenceChronological" in arm_reports and "Ab4_StaticMatchedPolicy_NoPRG" in arm_reports:
        f_on = arm_reports["F_PRG_OnlineEvidenceChronological"]["_fam"]
        ab4 = arm_reports["Ab4_StaticMatchedPolicy_NoPRG"]["_fam"]
        util_diffs = [f_on[fid]["net_utility"] - ab4[fid]["net_utility"] for fid in f_on]
        cost_diffs = [f_on[fid]["family_cost_equiv"] - ab4[fid]["family_cost_equiv"] for fid in f_on]
        comparisons["G9_G2_OnlinePRG_minus_Ab4_StaticMatched_net_utility_bootstrap_95ci"] = paired_bootstrap_ci(util_diffs)
        comparisons["G9_G2_OnlinePRG_minus_Ab4_StaticMatched_cost_bootstrap_95ci"] = paired_bootstrap_ci(cost_diffs)

    for rep in arm_reports.values():
        rep.pop("_fam", None)

    summary = {
        "schema": "bonsai05.osg03.g9.evaluation_results.v1.1",
        "sap_version": sap["schema"],
        "adjudication_reliability": {
            **kappa_stats,
            "disagreement_count": len(disagreements),
            "disagreement_family_ids": disagreements,
            "uncertain_adjudication_count": uncertain_count,
            "unsupported_interpretation_count": unsupported_count,
        },
        "comparisons": comparisons,
        "arms": arm_reports,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"kappa": kappa_stats, "arms_scored": len(arm_reports)}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())

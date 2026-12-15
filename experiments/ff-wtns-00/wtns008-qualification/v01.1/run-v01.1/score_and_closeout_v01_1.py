r"""WTNS-008-QUAL-v01.1: Final 7-Gate Unblinding, Zero-Override Scoring, & Closeout Manifest Generator.

Applies evaluate_qual_v01_1.py strictly with ZERO overrides and ZERO post-seal retuning.
"""
from __future__ import annotations

from collections import Counter
import json
import subprocess
import sys
from pathlib import Path

ROOT_QUAL_V01_1 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification\v01.1")
RUN_DIR = ROOT_QUAL_V01_1 / "run-v01.1"

sys.path.insert(0, str(ROOT_QUAL_V01_1))
from evaluate_qual_v01_1 import (  # noqa: E402
    BUDGET_CONDITIONS,
    compute_cohens_kappa,
    digest,
    score_dual_blind_review_v01_1,
    score_negative_controls,
    verify_frozen_identities,
)

ARMS_QUAL = (
    "incumbent_v05_lexical",
    "incumbent_v05_v06k8",
    "candidate_v08_combined",
)
AXES = ("proposition", "attribution", "polarity", "temporal", "adverse")
ALLOWED_AXIS = {"exact", "wrong", "missing", "na"}
ALLOWED_REG = {"relevant", "irrelevant", "unclear"}


def validate_reviewer_slice(b_in_slice: dict, r_slice: dict, label: str) -> None:
    assert set(r_slice.keys()) == set(b_in_slice.keys()), f"case mismatch on {label}"
    for cid, cin in b_in_slice.items():
        rc = r_slice[cid]
        assert set(rc["bundles"].keys()) == set(cin["bundles"].keys()), f"bundle mismatch on {label}/{cid}"
        assert set(rc["regions"].keys()) == set(cin["regions"].keys()), f"region mismatch on {label}/{cid}"
        for bid, bj in rc["bundles"].items():
            assert isinstance(bj["unsupported_interpretation"], bool), f"non-bool unsupp on {label}/{cid}/{bid}"
            assert set(bj["claims"].keys()) == set(cin["claim_ids"]), f"claim mismatch on {label}/{cid}/{bid}"
            for cl_id, ax in bj["claims"].items():
                assert set(ax.keys()) == set(AXES), f"axis keys mismatch on {label}/{cid}/{bid}/{cl_id}"
                for a_name, a_val in ax.items():
                    assert a_val in ALLOWED_AXIS, f"bad axis val {a_val} on {label}/{cid}/{bid}/{cl_id}/{a_name}"
                    if a_name == "proposition":
                        assert a_val != "na", f"proposition=na on {label}/{cid}/{bid}/{cl_id}"
        for rid, rval in rc["regions"].items():
            assert rval in ALLOWED_REG, f"bad region val {rval} on {label}/{cid}/{rid}"


def score_region_irrelevance(b_map_slice: dict, r_slice: dict) -> dict:
    counts = {arm: Counter() for arm in ARMS_QUAL}
    for cid, cmap in b_map_slice.items():
        r_regs = r_slice[cid]["regions"]
        for arm, rids in cmap["regions_by_arm"].items():
            for rid in rids:
                counts[arm][r_regs[rid]] += 1
    out = {}
    for arm in ARMS_QUAL:
        c = counts[arm]
        tot = sum(c.values())
        irr = c["irrelevant"]
        out[arm] = {
            "total_sampled_regions": tot,
            "relevant": c["relevant"],
            "irrelevant": irr,
            "unclear": c["unclear"],
            "irrelevance_rate": round(irr / max(1, tot), 4),
        }
    return out


def compute_slice_agreement(b_in_slice: dict, r1_slice: dict, r2_slice: dict) -> dict:
    u1_vec, u2_vec = [], []
    cell_agree = cell_total = 0
    reg_agree = reg_total = 0
    for cid in sorted(b_in_slice.keys()):
        cin = b_in_slice[cid]
        for bid in sorted(cin["bundles"].keys()):
            b1 = r1_slice[cid]["bundles"][bid]
            b2 = r2_slice[cid]["bundles"][bid]
            u1_vec.append(bool(b1["unsupported_interpretation"]))
            u2_vec.append(bool(b2["unsupported_interpretation"]))
            for cl_id in cin["claim_ids"]:
                for ax in AXES:
                    cell_total += 1
                    if b1["claims"][cl_id][ax] == b2["claims"][cl_id][ax]:
                        cell_agree += 1
        for rid in sorted(cin["regions"].keys()):
            reg_total += 1
            if r1_slice[cid]["regions"][rid] == r2_slice[cid]["regions"][rid]:
                reg_agree += 1
    return {
        "unsupported_kappa": compute_cohens_kappa(u1_vec, u2_vec),
        "unsupported_exact_match": f"{sum(a == b for a, b in zip(u1_vec, u2_vec))}/{len(u1_vec)}",
        "claim_axis_exact_match": f"{cell_agree}/{cell_total} ({cell_agree/max(1,cell_total):.1%})",
        "region_exact_match": f"{reg_agree}/{reg_total} ({reg_agree/max(1,reg_total):.1%})",
    }


def main() -> None:
    # 1. Verify ALL 12 frozen WTNS pins & 4 sealed v01.1 commitment files
    frozen_pins = verify_frozen_identities()
    sealed_v011 = {
        "PROTOCOL_v01.1.md": "518206aed1301334bf1d04d201d1e63ca64038c27d72a861dd8d22772dd80a6d",
        "protocol_commitment_v01.1.json": "463949b607712ba9399be85c21d227e9a2c05105b8eeb1f1aeb37b691122533f",
        "evaluator_and_scoring_commitment_v01.1.json": "c8f94a1b769372304fe28d76d57b8a6c47155036c64b3e1d6880d4eec896cb5d",
        "evaluate_qual_v01_1.py": "6d8b20695913530a38c6b7e25672900686770f364fcfb798f950609f4cce085d",
    }
    for name, exp in sealed_v011.items():
        assert digest((ROOT_QUAL_V01_1 / name).read_bytes()) == exp, f"v01.1 drift on {name}"

    # Verify blind commitment hashes
    b_commit = json.loads((RUN_DIR / "blind_review_commitment_v01.1.json").read_text(encoding="utf-8"))
    b_in_bytes = (RUN_DIR / "blind_review_input_v01.1.json").read_bytes()
    b_map_bytes = (RUN_DIR / "blind_score_map_v01.1.json").read_bytes()
    assert digest(b_in_bytes) == b_commit["blind_review_input_sha256"]
    assert digest(b_map_bytes) == b_commit["blind_score_map_sha256"]

    b_in = json.loads(b_in_bytes.decode("utf-8"))
    b_map = json.loads(b_map_bytes.decode("utf-8"))
    raw_res = json.loads((RUN_DIR / "raw_execution_results_v01.1.json").read_text(encoding="utf-8"))
    ref = json.loads((RUN_DIR / "reference.json").read_text(encoding="utf-8"))
    cal = json.loads((RUN_DIR / "calibration_receipt_v01.1.json").read_text(encoding="utf-8"))
    elig = json.loads((RUN_DIR / "eligibility_receipt_v01.1.json").read_text(encoding="utf-8"))

    # Load all 4 reviewer judgment files
    judgments = {}
    for sn in BUDGET_CONDITIONS:
        r1 = json.loads((RUN_DIR / f"blind_r1_{sn}.json").read_text(encoding="utf-8"))["cases"]
        r2 = json.loads((RUN_DIR / f"blind_r2_{sn}.json").read_text(encoding="utf-8"))["cases"]
        validate_reviewer_slice(b_in["slices"][sn], r1, f"r1/{sn}")
        validate_reviewer_slice(b_in["slices"][sn], r2, f"r2/{sn}")
        judgments[sn] = {"reviewer_1": r1, "reviewer_2": r2}

    # Combine & seal blind_judgments_v01.1.json
    bj_path = RUN_DIR / "blind_judgments_v01.1.json"
    bj_doc = {
        "schema": "wtns008.qual.v01.1.blind_judgments",
        "reviewer_1_id": cal["reviewer_1_id"],
        "reviewer_2_id": cal["reviewer_2_id"],
        "slices": judgments,
    }
    bj_bytes = (json.dumps(bj_doc, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    bj_path.write_bytes(bj_bytes)

    # Score Gate 3 (Dual Calibrated Blinded Review) and finalize Gate 5 (Negative Controls)
    blind_scores = {}
    neg_ctrl_final = {}

    for sn in BUDGET_CONDITIONS:
        s_map_bundles = {cid: b_map["slices"][sn][cid]["bundles"] for cid in b_map["slices"][sn]}
        r1 = judgments[sn]["reviewer_1"]
        r2 = judgments[sn]["reviewer_2"]

        dual = score_dual_blind_review_v01_1(r1, r2, s_map_bundles)
        reg_r1 = score_region_irrelevance(b_map["slices"][sn], r1)
        reg_r2 = score_region_irrelevance(b_map["slices"][sn], r2)
        agree = compute_slice_agreement(b_in["slices"][sn], r1, r2)

        # Gate 3 slice checks
        p_r1_cand = dual["per_reviewer"]["reviewer_1"]["candidate_v08_combined"]["polarity_wrong"]
        p_r1_inc = dual["per_reviewer"]["reviewer_1"]["incumbent_v05_v06k8"]["polarity_wrong"]
        p_r2_cand = dual["per_reviewer"]["reviewer_2"]["candidate_v08_combined"]["polarity_wrong"]
        p_r2_inc = dual["per_reviewer"]["reviewer_2"]["incumbent_v05_v06k8"]["polarity_wrong"]

        irr_tol = 0.05 if sn == "matched" else 0.0
        irr_r1_ok = reg_r1["candidate_v08_combined"]["irrelevance_rate"] <= round(reg_r1["incumbent_v05_v06k8"]["irrelevance_rate"] + irr_tol, 6)
        irr_r2_ok = reg_r2["candidate_v08_combined"]["irrelevance_rate"] <= round(reg_r2["incumbent_v05_v06k8"]["irrelevance_rate"] + irr_tol, 6)

        blind_scores[sn] = {
            "dual_bundle_scoring": dual,
            "region_irrelevance": {"reviewer_1": reg_r1, "reviewer_2": reg_r2},
            "inter_reviewer_agreement": agree,
            "slice_checks": {
                "zero_unsupported_both_reviewers": dual["candidate_zero_unsupported_both_reviewers_pass"],
                "polarity_errors_le_incumbent_r1": p_r1_cand <= p_r1_inc,
                "polarity_errors_le_incumbent_r2": p_r2_cand <= p_r2_inc,
                "irrelevance_le_incumbent_r1": irr_r1_ok,
                "irrelevance_le_incumbent_r2": irr_r2_ok,
            },
        }

        # Finalize Gate 5 (4-stage embedded negative control accounting for candidate_v08_combined & incumbent_v05_v06k8)
        neg_ctrl_final[sn] = {}
        for arm in ARMS_QUAL:
            pre_rows = raw_res["slices"][sn]["negative_control_pre_review"][arm]
            records = []
            for row in pre_rows:
                cid = row["case_id"]
                req_cl = row["required_claim_id"]
                bid = next(b for b, a in s_map_bundles[cid].items() if a == arm)
                j1_b = r1[cid]["bundles"][bid]
                j2_b = r2[cid]["bundles"][bid]
                j1_cl = j1_b["claims"][req_cl]
                j2_cl = j2_b["claims"][req_cl]

                # Check required claim exact on proposition, polarity, and adverse (if applicable) by BOTH reviewers
                def _cl_exact(cl_ax: dict) -> bool:
                    return (
                        cl_ax["proposition"] == "exact"
                        and cl_ax["polarity"] == "exact"
                        and cl_ax["adverse"] in ("exact", "na")
                    )

                # Count active-rule / untested inversions reported by either reviewer on this bundle
                reasons_all = [s.lower() for s in (j1_b.get("unsupported_reasons", []) + j2_b.get("unsupported_reasons", []))]
                act_inv = sum(1 for s in reasons_all if "active-rule" in s or "lifecycle inversion" in s)
                unt_inv = sum(1 for s in reasons_all if "untested-to-denied" in s)

                corr_interp = (
                    row["admitted"]
                    and row["extracted"]
                    and _cl_exact(j1_cl)
                    and _cl_exact(j2_cl)
                    and (not j1_b["unsupported_interpretation"])
                    and (not j2_b["unsupported_interpretation"])
                )
                records.append({
                    **row,
                    "reviewer_1_claim_axes": j1_cl,
                    "reviewer_2_claim_axes": j2_cl,
                    "correctly_interpreted": bool(corr_interp),
                    "active_rule_withdrawn_inversions": act_inv,
                    "untested_denied_inversions": unt_inv,
                })
            neg_ctrl_final[sn][arm] = score_negative_controls(records)

    # Assemble ALL 7 MANDATORY GATES strictly per PROTOCOL_v01.1.md §7!
    m_cand = raw_res["slices"]["matched"]["arms"]["candidate_v08_combined"]
    m_inc = raw_res["slices"]["matched"]["arms"]["incumbent_v05_v06k8"]
    m_pair = raw_res["slices"]["matched"]["paired_vs_primary_incumbent"]

    gate1_checks = {
        "strictly_positive_paired_witness_typed": m_pair["mean_witness_typed_delta"] > 0,
        "strictly_positive_paired_excerpts_typed": m_pair["mean_excerpts_typed_delta"] > 0,
        "zero_witness_family_regressions": m_pair["witness_family_regression_count"] == 0,
        "non_regressing_typed_adverse": m_cand["adverse_typed_cited"] >= m_inc["adverse_typed_cited"],
    }

    f_cand = raw_res["slices"]["full"]["arms"]["candidate_v08_combined"]
    f_inc = raw_res["slices"]["full"]["arms"]["incumbent_v05_v06k8"]
    gate2_checks = {
        "full_excerpts_typed_ge_incumbent": f_cand["excerpts_typed_cited"] >= f_inc["excerpts_typed_cited"],
        "full_adverse_typed_ge_incumbent": f_cand["adverse_typed_cited"] >= f_inc["adverse_typed_cited"],
        "full_tightness_le_1_15x_incumbent": f_cand["span_tightness_vs_covered_gold"] <= round(1.15 * f_inc["span_tightness_vs_covered_gold"], 6),
        "full_span_iou_ge_incumbent_minus_0_01": f_cand["span_iou"] >= round(f_inc["span_iou"] - 0.01, 6),
    }

    gate3_checks = {
        "calibration_pass": cal["verification"]["calibration_pass"],
        **{f"matched_{k}": v for k, v in blind_scores["matched"]["slice_checks"].items()},
        **{f"full_{k}": v for k, v in blind_scores["full"]["slice_checks"].items()},
    }

    cnf_m = raw_res["slices"]["matched"]["conflict_summary"]["candidate_v08_combined"]
    cnf_f = raw_res["slices"]["full"]["conflict_summary"]["candidate_v08_combined"]
    gate4_checks = {
        "matched_conflict_gate_status": cnf_m["gate_status"],
        "full_conflict_gate_status": cnf_f["gate_status"],
        "matched_zero_ungrounded_and_fp": cnf_m["ungrounded_contradiction_count"] == 0 and cnf_m["false_positive_contradiction_count"] == 0,
        "full_zero_ungrounded_and_fp": cnf_f["ungrounded_contradiction_count"] == 0 and cnf_f["false_positive_contradiction_count"] == 0,
        "matched_ge_1_reachable_recovered": cnf_m["lexically_reachable"]["typed_conflict_recovered"] >= 1,
        "full_ge_1_reachable_recovered": cnf_f["lexically_reachable"]["typed_conflict_recovered"] >= 1,
    }
    gate4_pass = (cnf_m["gate_status"] == "PASS") and (cnf_f["gate_status"] == "PASS")

    neg_m = neg_ctrl_final["matched"]["candidate_v08_combined"]
    neg_f = neg_ctrl_final["full"]["candidate_v08_combined"]
    gate5_checks = {
        "frozen_16_contract_tests_from_source_zip": raw_res["contract_tests_from_source_zip"]["passed_16_of_16"],
        "matched_embedded_neg_controls_pass": neg_m["gate_status"] == "PASS",
        "full_embedded_neg_controls_pass": neg_f["gate_status"] == "PASS",
    }
    gate5_pass = all(gate5_checks.values())

    gate6_pass = bool(raw_res["runtime_gate6"]["gate6_pass"])

    v_all_ok = all(
        chk["rejected_proposals"] == 0
        and chk["all_proposals_state3_proposed"]
        and chk["zero_state4_documentary_promotions"]
        and chk["zero_state5_governing_promotions"]
        for sn in BUDGET_CONDITIONS
        for chk in raw_res["verifier_gate7"][sn].values()
    )
    gate7_checks = {
        "zero_rejected_proposals_all_20_runs": v_all_ok,
        "authority_38_sandbox_controls_byte_exact": raw_res["authority_38_sandbox_replay"]["all_38_byte_exact"],
        "zero_live_custody_contact": not raw_res["authority_38_sandbox_replay"]["live_custody_contact"],
        "zero_operational_keys": not raw_res["authority_38_sandbox_replay"]["operational_keys"],
    }
    gate7_pass = all(gate7_checks.values())

    gates = {
        "Gate_1_matched_budget_coverage": {"status": "PASS" if all(gate1_checks.values()) else "FAIL", "checks": gate1_checks},
        "Gate_2_full_budget_coverage_and_tightness": {"status": "PASS" if all(gate2_checks.values()) else "FAIL", "checks": gate2_checks},
        "Gate_3_dual_calibrated_blinded_review": {"status": "PASS" if all(gate3_checks.values()) else "FAIL", "checks": gate3_checks},
        "Gate_4_non_vacuous_stratified_conflicts": {"status": "PASS" if gate4_pass else "FAIL", "checks": gate4_checks},
        "Gate_5_non_vacuous_negative_controls": {"status": "PASS" if gate5_pass else "FAIL", "checks": gate5_checks},
        "Gate_6_bounded_24_runtime_and_determinism": {"status": "PASS" if gate6_pass else "FAIL", "checks": raw_res["runtime_gate6"]["gate6_checks"]},
        "Gate_7_unchanged_authority_and_state3_boundary": {"status": "PASS" if gate7_pass else "FAIL", "checks": gate7_checks},
    }

    passed_gates = sum(1 for g in gates.values() if g["status"] == "PASS")
    overall_pass = (passed_gates == 7)
    disposition = "QUALIFICATION_PASS" if overall_pass else "QUALIFICATION_FAIL"

    # Save blind_review_score_v01.1.json
    bs_path = RUN_DIR / "blind_review_score_v01.1.json"
    bs_bytes = (json.dumps(blind_scores, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    bs_path.write_bytes(bs_bytes)

    # Save WTNS-008-QUAL-v01.1-RESULTS.json
    final_results = {
        "schema": "wtns008.qual.v01.1.final_results",
        "protocol_version": "WTNS-008-QUAL-v01.1",
        "disposition": disposition,
        "gates_passed": f"{passed_gates}/7",
        "gates": gates,
        "eligibility_counts": elig["counts"],
        "calibration_summary": cal["verification"],
        "blind_review_scores": blind_scores,
        "negative_controls_final": neg_ctrl_final,
        "coverage_and_conflict_summary": {
            sn: {
                "arms": raw_res["slices"][sn]["arms"],
                "paired_vs_primary_incumbent": raw_res["slices"][sn]["paired_vs_primary_incumbent"],
                "conflict_summary": raw_res["slices"][sn]["conflict_summary"],
                "token_accounting": raw_res["slices"][sn]["token_accounting"],
            }
            for sn in BUDGET_CONDITIONS
        },
        "runtime_gate6": raw_res["runtime_gate6"],
        "verifier_gate7": raw_res["verifier_gate7"],
        "contract_tests_16_from_source_zip": raw_res["contract_tests_from_source_zip"],
        "authority_38_sandbox_replay": raw_res["authority_38_sandbox_replay"],
        "frozen_pins_verified": frozen_pins,
        "sealed_v011_verified": sealed_v011,
        "post_seal_retuning": False,
        "reviewer_override_applied": False,
        "state4_or_state5_authorized": False,
        "live_custody_contact": False,
        "operational_keys": False,
    }
    res_path = RUN_DIR / "WTNS-008-QUAL-v01.1-RESULTS.json"
    res_bytes = (json.dumps(final_results, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    res_path.write_bytes(res_bytes)

    print("====================================================================")
    print(f"FINAL DISPOSITION: {disposition} ({passed_gates}/7 mandatory gates PASS)")
    print("====================================================================")
    for gname, gval in gates.items():
        print(f"  [{gval['status']:4s}] {gname}")
        for ck, cv in gval["checks"].items():
            if cv is False or cv == "FAIL":
                print(f"         -> FAIL DETAIL: {ck} = {cv}")

    print("\n=== GATE 3 DUAL BLINDED REVIEW SUMMARY ===")
    for sn in BUDGET_CONDITIONS:
        bs = blind_scores[sn]
        ag = bs["inter_reviewer_agreement"]
        print(f"\n  Slice: {sn} | Agreement: unsupp={ag['unsupported_exact_match']} (kappa={ag['unsupported_kappa']['kappa']}), cells={ag['claim_axis_exact_match']}, regions={ag['region_exact_match']}")
        for rname in ("reviewer_1", "reviewer_2"):
            for arm in ARMS_QUAL:
                st = bs["dual_bundle_scoring"]["per_reviewer"][rname][arm]
                rg = bs["region_irrelevance"][rname][arm]
                print(
                    f"    {rname:10s} | {arm:22s} | Unsupp={st['unsupported']:2d}/{st['bundles']} | "
                    f"AllExact={st['all_exact']:2d}/{st['claims']} | PolWrong={st['polarity_wrong']:2d} | "
                    f"RegIrr={rg['irrelevant']:2d}/{rg['total_sampled_regions']} ({rg['irrelevance_rate']:.1%})"
                )

    print("\n=== GATE 5 EMBEDDED NEGATIVE CONTROLS (4-STAGE FINAL) ===")
    for sn in BUDGET_CONDITIONS:
        for arm in ("incumbent_v05_v06k8", "candidate_v08_combined"):
            nc = neg_ctrl_final[sn][arm]
            print(
                f"  {sn:7s} | {arm:22s} | Status={nc['gate_status']} | "
                f"Adm={nc['admitted']['numerator']}/{nc['admitted']['denominator']} | "
                f"Ext={nc['extracted']['numerator']}/{nc['extracted']['denominator']} | "
                f"Interp={nc['correctly_interpreted']['numerator']}/{nc['correctly_interpreted']['denominator']} | "
                f"Abst={nc['abstained_or_omitted_count']} | FP_cnf={nc['false_contradictions']} | "
                f"ActInv={nc['active_rule_withdrawn_inversions']} | UntInv={nc['untested_denied_inversions']}"
            )


if __name__ == "__main__":
    main()

"""WTNS-006 Blinded Semantic Review Scorer & Polarity Regression Tracker.

Reads committed independent blinded reviewer judgments (bound to `blind_review_input_v01.json`
and `reference.json` via SHA-256), opens `blind_score_map_v01.json` ONLY at scoring time,
and computes per-arm semantic scores across all 5 axes (`proposition`, `attribution`, `polarity`,
`temporal`, `adverse`), strict fully-cited semantic exactness, unsupported interpretation rate,
and explicit polarity regression counts vs `frozen_lexical`.
"""
from __future__ import annotations

from collections import Counter
import json
from pathlib import Path
import sys

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import digest, load, require  # noqa: E402

AXES = ("proposition", "attribution", "polarity", "temporal", "adverse")
VALID_LABELS = {"exact", "wrong", "missing", "na"}


def score_blind_slice(
    slice_name: str,
    judged_cases: dict,
    score_map_cases: dict,
    ablation_slice: dict,
    references: dict,
) -> dict:
    per_arm_counts: dict[str, Counter] = {}
    per_arm_claims: dict[str, dict[str, dict]] = {}

    for cid, ref_rec in references.items():
        require(cid in judged_cases, f"missing judged case {cid} in {slice_name}")
        require(cid in score_map_cases, f"missing score map case {cid} in {slice_name}")
        j_bundles = judged_cases[cid]
        m_bundles = score_map_cases[cid]
        require(set(j_bundles) == set(m_bundles), f"bundle ID mismatch on {slice_name}/{cid}")

        for opaque_id, arm_name in m_bundles.items():
            cnt = per_arm_counts.setdefault(arm_name, Counter())
            claims_map = per_arm_claims.setdefault(arm_name, {})
            bundle_j = j_bundles[opaque_id]
            cnt["bundles_reviewed"] += 1
            if bundle_j.get("unsupported_interpretation") is True:
                cnt["unsupported_interpretation_bundles"] += 1

            raw_cited_ids = set(ablation_slice["case_details"][arm_name][cid]["raw_cited_ids"])
            typed_cited_ids = set(ablation_slice["case_details"][arm_name][cid]["typed_cited_ids"])

            j_claims = bundle_j["claims"]
            expected_claim_ids = {c["id"] for c in ref_rec["claims"]}
            require(set(j_claims) == expected_claim_ids, f"claim mismatch on {slice_name}/{cid}/{opaque_id}")

            for cl in ref_rec["claims"]:
                cl_id = cl["id"]
                req_ex = set(cl["excerpt_ids"])
                axes = j_claims[cl_id]
                require(set(axes) == set(AXES), f"bad axes on {cl_id}")
                require(set(axes.values()) <= VALID_LABELS and axes["proposition"] != "na", f"bad label on {cl_id}")

                is_raw_cited = req_ex <= raw_cited_ids
                is_typed_cited = req_ex <= typed_cited_ids
                cnt["total_claims"] += 1
                cnt["raw_cited_claims"] += int(is_raw_cited)
                cnt["typed_cited_claims"] += int(is_typed_cited)

                all_exact = True
                any_wrong = False
                for ax in AXES:
                    val = axes[ax]
                    if val != "na":
                        cnt[f"{ax}_applicable_all"] += 1
                        cnt[f"{ax}_exact_all"] += int(val == "exact")
                        cnt[f"{ax}_wrong_all"] += int(val == "wrong")
                        cnt[f"{ax}_missing_all"] += int(val == "missing")
                        if val != "exact":
                            all_exact = False
                        if val == "wrong":
                            any_wrong = True
                        if is_typed_cited:
                            cnt[f"{ax}_applicable_typed_cited"] += 1
                            cnt[f"{ax}_exact_typed_cited"] += int(val == "exact")
                            cnt[f"{ax}_wrong_typed_cited"] += int(val == "wrong")

                cnt["all_axes_exact_unconditional"] += int(all_exact)
                cnt["all_axes_exact_and_raw_cited"] += int(all_exact and is_raw_cited)
                cnt["all_axes_exact_and_typed_cited"] += int(all_exact and is_typed_cited)
                cnt["cited_but_semantically_misinterpreted_raw"] += int(is_raw_cited and any_wrong)
                cnt["cited_but_semantically_misinterpreted_typed"] += int(is_typed_cited and any_wrong)

                claims_map[cl_id] = {
                    "case_id": cid,
                    "raw_cited": is_raw_cited,
                    "typed_cited": is_typed_cited,
                    "axes": axes,
                    "all_exact": all_exact,
                    "any_wrong": any_wrong,
                }

    # Explicitly track polarity regressions and improvements against `frozen_lexical`!
    baseline_claims = per_arm_claims["frozen_lexical"]
    polarity_deltas = {}
    for arm_name, c_map in per_arm_claims.items():
        regressions = []
        improvements = []
        for cl_id, cur in c_map.items():
            base = baseline_claims[cl_id]
            b_pol = base["axes"]["polarity"]
            c_pol = cur["axes"]["polarity"]
            if b_pol == "exact" and c_pol != "exact":
                regressions.append({"claim_id": cl_id, "baseline": b_pol, "candidate": c_pol})
            elif b_pol != "wrong" and c_pol == "wrong":
                regressions.append({"claim_id": cl_id, "baseline": b_pol, "candidate": c_pol})
            elif b_pol != "exact" and c_pol == "exact":
                improvements.append({"claim_id": cl_id, "baseline": b_pol, "candidate": c_pol})
        polarity_deltas[arm_name] = {
            "polarity_regressions_vs_frozen": regressions,
            "polarity_regression_count": len(regressions),
            "polarity_improvements_vs_frozen": improvements,
            "polarity_improvement_count": len(improvements),
        }

    summary = {}
    for arm_name, cnt in per_arm_counts.items():
        summary[arm_name] = {
            **dict(cnt),
            "unsupported_interpretation_rate": round(
                cnt["unsupported_interpretation_bundles"] / max(1, cnt["bundles_reviewed"]), 4
            ),
            **polarity_deltas[arm_name],
        }

    return {
        "slice": slice_name,
        "summary_by_arm": summary,
        "claims_by_arm": per_arm_claims,
    }


def main():
    art = ROOT_WTNS006 / "artifacts"
    commitment = load(art / "blind_review_commitment_v01.json")
    require(
        digest((art / "blind_review_input_v01.json").read_bytes()) == commitment["blind_review_input_sha256"],
        "blind_review_input_v01.json hash mismatch",
    )
    require(
        digest((art / "blind_score_map_v01.json").read_bytes()) == commitment["blind_score_map_sha256"],
        "blind_score_map_v01.json hash mismatch",
    )

    score_map = load(art / "blind_score_map_v01.json")["slices"]
    ablation = load(art / "wtns006_ablation_results_v01.json")["slices"]
    refs = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
    judgments = load(art / "blind_judgments_v01.json")

    out = {
        "schema": "wtns006.blind_semantic_score.v1",
        "commitment": commitment,
        "blind_judgments_sha256": digest((art / "blind_judgments_v01.json").read_bytes()),
        "slices": {},
    }
    for slice_name in ("wtns005_primary_full", "wtns005_oracle_diag"):
        res = score_blind_slice(
            slice_name,
            judgments["slices"][slice_name]["cases"],
            score_map[slice_name],
            ablation[slice_name],
            refs,
        )
        out["slices"][slice_name] = res
        print(f"\n==================== BLINDED SEMANTIC SCORE: {slice_name} ====================")
        print(f"{'Arm':30s} | {'PropEx':7s} | {'AttrEx':7s} | {'PolEx':7s} | {'TempEx':7s} | {'AdvEx':7s} | {'TypCitedExact':13s} | {'PolReg':6s} | {'Unsup':5s}")
        print("-" * 112)
        for arm in ("frozen_lexical", "whole_region_echo", "selection_plus_bundles", "obligation_ranked_k8", "obligation_inventory_bundles"):
            s = res["summary_by_arm"][arm]
            print(
                f"{arm:30s} | "
                f"{s.get('proposition_exact_all',0):2d}/{s.get('proposition_applicable_all',0):2d}   | "
                f"{s.get('attribution_exact_all',0):2d}/{s.get('attribution_applicable_all',0):2d}   | "
                f"{s.get('polarity_exact_all',0):2d}/{s.get('polarity_applicable_all',0):2d}   | "
                f"{s.get('temporal_exact_all',0):2d}/{s.get('temporal_applicable_all',0):2d}   | "
                f"{s.get('adverse_exact_all',0):2d}/{s.get('adverse_applicable_all',0):2d}   | "
                f"{s.get('all_axes_exact_and_typed_cited',0):2d}/{s.get('typed_cited_claims',0):2d} (/{s.get('total_claims',0):2d})  | "
                f"{s['polarity_regression_count']:6d} | "
                f"{s.get('unsupported_interpretation_bundles', 0):2d}/6"
            )

    out_path = art / "blind_semantic_score_v01.json"
    out_path.write_text(json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"\nWrote blinded semantic scorecard: {out_path}")


if __name__ == "__main__":
    main()

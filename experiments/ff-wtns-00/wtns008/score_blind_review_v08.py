"""WTNS-008: Unblind & Score Dual-Reviewer Blinded Judgments + Inter-Reviewer Agreement."""
from __future__ import annotations

from collections import Counter
import json
from pathlib import Path
import sys

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import digest  # noqa: E402

ALLOWED_AXIS = {"exact", "wrong", "missing", "na"}
AXES = ("proposition", "attribution", "polarity", "temporal", "adverse")
ARMS = ("wtns006_frozen_k8", "wtns008_grounded_fast")


def score_single_reviewer_slice(s_in: dict, s_map: dict, r_cases: dict) -> dict:
    arm_stats = {
        a: {
            "bundles_total": 0,
            "unsupported_interpretation_bundles": 0,
            "unsupported_cases": [],
            "claims_total": 0,
            "claims_all_applicable_exact": 0,
            "claims_prop_exact": 0,
            "axis_counts": {ax: Counter() for ax in AXES},
            "polarity_wrong_cases": [],
        }
        for a in ARMS
    }

    for cid, case_in in s_in.items():
        j_bnds = r_cases[cid]["bundles"]
        expected_bids = set(case_in["bundles"].keys())
        assert set(j_bnds.keys()) == expected_bids, f"bundle mismatch on {cid}"
        expected_cids = set(case_in["claim_ids"])

        for bid, b_jud in j_bnds.items():
            arm = s_map[cid][bid]
            st = arm_stats[arm]
            st["bundles_total"] += 1
            if b_jud.get("unsupported_interpretation"):
                st["unsupported_interpretation_bundles"] += 1
                st["unsupported_cases"].append({
                    "case_id": cid,
                    "bundle_id": bid,
                    "reasons": b_jud.get("unsupported_reasons", []),
                })
            c_map = b_jud["claims"]
            assert set(c_map.keys()) == expected_cids, f"claim mismatch on {cid}/{bid}"
            for cl_id, ax_dict in c_map.items():
                st["claims_total"] += 1
                all_exact = True
                for ax in AXES:
                    v = ax_dict[ax]
                    assert v in ALLOWED_AXIS
                    if ax == "proposition":
                        assert v != "na"
                    st["axis_counts"][ax][v] += 1
                    if v in ("wrong", "missing"):
                        all_exact = False
                    if ax == "polarity" and v == "wrong":
                        st["polarity_wrong_cases"].append({"case_id": cid, "claim_id": cl_id})
                if ax_dict["proposition"] == "exact":
                    st["claims_prop_exact"] += 1
                if all_exact:
                    st["claims_all_applicable_exact"] += 1

    out = {}
    for arm in ARMS:
        st = arm_stats[arm]
        out[arm] = {
            "bundles_total": st["bundles_total"],
            "unsupported_interpretation_bundles": st["unsupported_interpretation_bundles"],
            "unsupported_interpretation_rate": round(st["unsupported_interpretation_bundles"] / max(1, st["bundles_total"]), 4),
            "unsupported_cases": st["unsupported_cases"],
            "claims_total": st["claims_total"],
            "claims_all_applicable_exact": st["claims_all_applicable_exact"],
            "claims_prop_exact": st["claims_prop_exact"],
            "axis_counts": {ax: dict(st["axis_counts"][ax]) for ax in AXES},
            "polarity_wrong_count": st["axis_counts"]["polarity"].get("wrong", 0),
            "polarity_wrong_cases": st["polarity_wrong_cases"],
        }
    return out


def compute_agreement(s_in: dict, r1_cases: dict, r2_cases: dict) -> dict:
    unsupp_total = 0
    unsupp_agree = 0
    cell_total = 0
    cell_agree = 0
    disagreements = []

    for cid, case_in in s_in.items():
        for bid in sorted(case_in["bundles"]):
            b1 = r1_cases[cid]["bundles"][bid]
            b2 = r2_cases[cid]["bundles"][bid]
            unsupp_total += 1
            if bool(b1["unsupported_interpretation"]) == bool(b2["unsupported_interpretation"]):
                unsupp_agree += 1
            else:
                disagreements.append({"case_id": cid, "bundle_id": bid, "field": "unsupported_interpretation", "r1": b1["unsupported_interpretation"], "r2": b2["unsupported_interpretation"]})
            for cl_id in case_in["claim_ids"]:
                for ax in AXES:
                    cell_total += 1
                    v1 = b1["claims"][cl_id][ax]
                    v2 = b2["claims"][cl_id][ax]
                    if v1 == v2:
                        cell_agree += 1
                    else:
                        disagreements.append({"case_id": cid, "bundle_id": bid, "claim_id": cl_id, "axis": ax, "r1": v1, "r2": v2})
    return {
        "unsupported_exact_match": f"{unsupp_agree}/{unsupp_total} ({unsupp_agree/max(1,unsupp_total):.1%})",
        "claim_axis_exact_match": f"{cell_agree}/{cell_total} ({cell_agree/max(1,cell_total):.1%})",
        "disagreement_count": len(disagreements),
        "disagreements": disagreements,
    }


def main():
    art = ROOT_WTNS008 / "artifacts"
    commit = json.loads((art / "blind_review_commitment_v08.json").read_text(encoding="utf-8"))
    b_in_bytes = (art / "blind_review_input_v08.json").read_bytes()
    b_map_bytes = (art / "blind_score_map_v08.json").read_bytes()
    assert digest(b_in_bytes) == commit["blind_review_input_sha256"]
    assert digest(b_map_bytes) == commit["blind_score_map_sha256"]

    b_in = json.loads(b_in_bytes.decode("utf-8"))
    b_map = json.loads(b_map_bytes.decode("utf-8"))
    jud = json.loads((art / "blind_judgments_v08.json").read_text(encoding="utf-8"))

    report = {
        "schema": "wtns008.blind_review_score.v1",
        "commitment_verified": True,
        "blind_judgments_sha256": digest((art / "blind_judgments_v08.json").read_bytes()),
        "slices": {},
    }

    for slice_name in ("wtns005_primary_matched", "wtns005_primary_full"):
        s_in = b_in["slices"][slice_name]
        s_map = b_map["slices"][slice_name]
        r1 = jud["slices"][slice_name]["reviewer_1"]["cases"]
        r2 = jud["slices"][slice_name]["reviewer_2"]["cases"]
        s1 = score_single_reviewer_slice(s_in, s_map, r1)
        s2 = score_single_reviewer_slice(s_in, s_map, r2)
        ag = compute_agreement(s_in, r1, r2)
        report["slices"][slice_name] = {
            "reviewer_1": s1,
            "reviewer_2": s2,
            "inter_reviewer_agreement": ag,
        }

        print(f"\n=== DUAL BLINDED REVIEW SCORE: {slice_name} ===")
        print(f"  Agreement: unsupported={ag['unsupported_exact_match']}, cells={ag['claim_axis_exact_match']}")
        for r_label, sc in (("Reviewer 1", s1), ("Reviewer 2", s2)):
            for arm in ARMS:
                a = sc[arm]
                print(
                    f"  {r_label:10s} | {arm:22s} | Unsupp={a['unsupported_interpretation_bundles']}/{a['bundles_total']} | "
                    f"AllExact={a['claims_all_applicable_exact']}/{a['claims_total']} | "
                    f"PropExact={a['claims_prop_exact']}/{a['claims_total']} | "
                    f"PolWrong={a['polarity_wrong_count']}"
                )

    out_path = art / "blind_review_score_v08.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"\nSaved: {out_path}")


if __name__ == "__main__":
    main()

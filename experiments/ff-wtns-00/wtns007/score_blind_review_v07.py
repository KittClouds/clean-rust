"""WTNS-007: Unblind & Score Committed Blinded Judgments (Region Irrelevance + Semantic Review).

Verifies SHA-256 commitments before unblinding, maps opaque `reg_*` and `bnd_*` IDs back to
`wtns005_baseline` vs `wtns007_full_repairs`, and computes:
  - Blinded region irrelevance rate (`relevant`, `irrelevant`, `unclear`, total reviewed)
  - Unsupported interpretation rate (`0%` exit gate!)
  - Semantic claim accuracy (`all_exact`, per-axis `exact`/`wrong`/`missing`/`na`)
  - Polarity regressions explicitly tracked (`wrong` on `polarity` axis!)
"""
from __future__ import annotations

from collections import Counter
import json
from pathlib import Path
import sys

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import digest  # noqa: E402

ALLOWED_REGION = {"relevant", "irrelevant", "unclear"}
ALLOWED_AXIS = {"exact", "wrong", "missing", "na"}
AXES = ("proposition", "attribution", "polarity", "temporal", "adverse")


def main():
    art = ROOT_WTNS007 / "artifacts"
    commit = json.loads((art / "blind_review_commitment_v07.json").read_text(encoding="utf-8"))
    b_input_bytes = (art / "blind_review_input_v07.json").read_bytes()
    b_map_bytes = (art / "blind_score_map_v07.json").read_bytes()

    assert digest(b_input_bytes) == commit["blind_review_input_sha256"], "blind input hash mismatch!"
    assert digest(b_map_bytes) == commit["blind_score_map_sha256"], "blind score map hash mismatch!"

    b_input = json.loads(b_input_bytes.decode("utf-8"))
    b_map = json.loads(b_map_bytes.decode("utf-8"))
    judgments = json.loads((art / "blind_judgments_v07.json").read_text(encoding="utf-8"))

    report = {
        "schema": "wtns007.blind_review_score.v1",
        "commitment_verified": True,
        "blind_judgments_sha256": digest((art / "blind_judgments_v07.json").read_bytes()),
        "slices": {},
    }

    for slice_name in ("wtns005_primary_matched", "wtns005_primary_full"):
        s_in = b_input["slices"][slice_name]
        s_map = b_map["slices"][slice_name]
        s_jud = judgments["slices"][slice_name]["cases"]

        arm_region_counts = {a: Counter() for a in ("wtns005_baseline", "wtns007_full_repairs")}
        arm_bundle_stats = {
            a: {
                "bundles_total": 0,
                "unsupported_interpretation_bundles": 0,
                "claims_total": 0,
                "claims_all_applicable_exact": 0,
                "claims_prop_exact": 0,
                "axis_counts": {ax: Counter() for ax in AXES},
                "polarity_wrong_cases": [],
                "unsupported_cases": [],
            }
            for a in ("wtns005_baseline", "wtns007_full_repairs")
        }

        for cid, case_in in s_in.items():
            assert cid in s_jud, f"missing case {cid} in judgments for {slice_name}"
            j_case = s_jud[cid]

            # Validate EVERY unique region was judged
            j_regs = j_case["regions"]
            expected_rids = set(case_in["regions"].keys())
            assert set(j_regs.keys()) == expected_rids, (
                f"region ID mismatch on {slice_name}/{cid}: missing={expected_rids - set(j_regs.keys())}"
            )
            for rid, val in j_regs.items():
                assert val in ALLOWED_REGION, f"invalid region label {val} on {slice_name}/{cid}/{rid}"

            for arm, rids in s_map[cid]["arm_region_ids"].items():
                for rid in rids:
                    arm_region_counts[arm][j_regs[rid]] += 1
                    arm_region_counts[arm]["total"] += 1

            # Validate EVERY bundle & EVERY claim was judged
            j_bnds = j_case["bundles"]
            expected_bids = set(case_in["bundles"].keys())
            assert set(j_bnds.keys()) == expected_bids, (
                f"bundle ID mismatch on {slice_name}/{cid}: missing={expected_bids - set(j_bnds.keys())}"
            )
            expected_cids = set(case_in["claim_ids"])
            for bid, b_jud in j_bnds.items():
                arm = s_map[cid]["bundle_arm_map"][bid]
                st = arm_bundle_stats[arm]
                st["bundles_total"] += 1
                if b_jud.get("unsupported_interpretation"):
                    st["unsupported_interpretation_bundles"] += 1
                    st["unsupported_cases"].append({"case_id": cid, "bundle_id": bid, "note": b_jud.get("unsupported_note", "")})

                c_map = b_jud["claims"]
                assert set(c_map.keys()) == expected_cids, (
                    f"claim ID mismatch on {slice_name}/{cid}/{bid}: missing={expected_cids - set(c_map.keys())}"
                )
                for cl_id, axes_dict in c_map.items():
                    st["claims_total"] += 1
                    all_exact = True
                    for ax in AXES:
                        v = axes_dict[ax]
                        assert v in ALLOWED_AXIS, f"invalid axis value {v}"
                        if ax == "proposition":
                            assert v != "na", "proposition cannot be na"
                        st["axis_counts"][ax][v] += 1
                        if v in ("wrong", "missing"):
                            all_exact = False
                        if ax == "polarity" and v == "wrong":
                            st["polarity_wrong_cases"].append({"case_id": cid, "claim_id": cl_id})
                    if axes_dict["proposition"] == "exact":
                        st["claims_prop_exact"] += 1
                    if all_exact:
                        st["claims_all_applicable_exact"] += 1

        slice_summary = {}
        for arm in ("wtns005_baseline", "wtns007_full_repairs"):
            rc = arm_region_counts[arm]
            tot_r = max(1, rc.get("total", 0))
            st = arm_bundle_stats[arm]
            slice_summary[arm] = {
                "regions_reviewed": rc.get("total", 0),
                "regions_relevant": rc.get("relevant", 0),
                "regions_irrelevant": rc.get("irrelevant", 0),
                "regions_unclear": rc.get("unclear", 0),
                "irrelevance_rate": round(rc.get("irrelevant", 0) / tot_r, 4),
                "bundles_total": st["bundles_total"],
                "unsupported_interpretation_bundles": st["unsupported_interpretation_bundles"],
                "unsupported_interpretation_rate": round(
                    st["unsupported_interpretation_bundles"] / max(1, st["bundles_total"]), 4
                ),
                "unsupported_cases": st["unsupported_cases"],
                "claims_total": st["claims_total"],
                "claims_all_applicable_exact": st["claims_all_applicable_exact"],
                "claims_prop_exact": st["claims_prop_exact"],
                "axis_counts": {ax: dict(st["axis_counts"][ax]) for ax in AXES},
                "polarity_wrong_count": st["axis_counts"]["polarity"].get("wrong", 0),
                "polarity_wrong_cases": st["polarity_wrong_cases"],
            }
        report["slices"][slice_name] = slice_summary

    out_path = art / "blind_review_score_v07.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    for s_name, s_data in report["slices"].items():
        print(f"\n=== BLINDED REVIEW SCORE: {s_name} ===")
        for arm in ("wtns005_baseline", "wtns007_full_repairs"):
            a = s_data[arm]
            print(
                f"  {arm:22s} | Reg(Rel/Irr/Unc/Tot)={a['regions_relevant']}/{a['regions_irrelevant']}/{a['regions_unclear']}/{a['regions_reviewed']} "
                f"(Irr={a['irrelevance_rate']:.1%}) | "
                f"AllExact={a['claims_all_applicable_exact']}/{a['claims_total']} | "
                f"PropExact={a['claims_prop_exact']}/{a['claims_total']} | "
                f"PolWrong={a['polarity_wrong_count']} | "
                f"Unsupp={a['unsupported_interpretation_bundles']}/{a['bundles_total']}"
            )
    print(f"\nSaved: {out_path}")


if __name__ == "__main__":
    main()

"""WTNS-007: Generate Hash-Committed Anonymized Blinded Review Inputs (Region Irrelevance + Semantic Review).

Generates TWO anonymized review packets comparing `wtns005_baseline` vs `wtns007_full_repairs`
(both feeding frozen `obligation_ranked_k8`) across BOTH `wtns005_primary_matched` and
`wtns005_primary_full`:

  1. Blinded Region Irrelevance Sample (matching WTNS-005 PROTOCOL.md):
     - For each arm (`wtns005_baseline`, `wtns007_full_repairs`) and each case (`r01`–`r06`)
       in `wtns005_primary_matched` and `wtns005_primary_full`, take up to 5 regions in a
       fixed hash order by `sha256(packet / case / side / span_sha256)`.
     - Deduplicate the union across arms per case so identical regions are adjudicated once
       without arm identity or rank!
     - Reviewer labels each region `relevant | irrelevant | unclear`.

  2. Blinded Semantic Proposal Review (matching WTNS-005 PROTOCOL.md + WTNS-006):
     - Opaque per-case SHA-256 bundle IDs for `wtns005_baseline` vs `wtns007_full_repairs`
       on both `wtns005_primary_matched` and `wtns005_primary_full` (12 bundles per slice = 24 total;
       deduplicated if two arms produce identical proposal bundles on a case).
     - Reviewer scores every committed gold claim on `proposition`, `attribution`, `polarity`,
       `temporal`, `adverse` (`exact | wrong | missing | na`) PLUS `unsupported_interpretation`
       (`false | true`) and `unsupported_note`.

Commits SHA-256 hashes of BOTH `blind_review_input_v07.json` AND `blind_score_map_v07.json`
BEFORE any blinded reviewer is invoked. Never open `blind_score_map_v07.json` before judgments
are committed!
"""
from __future__ import annotations

import importlib
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS006))
sys.path.insert(0, str(ROOT_WTNS007))

from contract import CANDIDATE, MAX_TOKENS, cases_from, digest, load, sources_for  # noqa: E402
from evaluate_v07 import FROZEN_PROPOSER_ARM, run_menu_arm, verify_frozen_pins  # noqa: E402
from proposer_v06 import run_arm  # noqa: E402

BLIND_ARMS = ("wtns005_baseline", "wtns007_full_repairs")
BLIND_SALT = "wtns007-dev-blind-review-v01-20261123"
MAX_REGIONS_PER_ARM_CASE = 5


def main():
    pins = verify_frozen_pins()
    out_dir = ROOT_WTNS007 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns007-blindgen-") as tmp:
        with ZipFile(CANDIDATE / "source.zip") as zf:
            for name in ("incumbent_propose.py", "evidence_menu.py"):
                (Path(tmp) / name).write_bytes(zf.read(name))
        sys.path.insert(0, tmp)
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_mod = importlib.import_module("evidence_menu")

        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        r005 = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
        pred005 = load(Path(r"D:\wtns005-qualification\run-v01\predictions.json"))["cases"]
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}
        matched_budgets = {cid: int(pred005[cid]["incumbent"]["trace"]["token_charge"]) for cid in cases005}
        packet_sha = digest(p005.read_bytes())

        slice_budgets = {
            "wtns005_primary_matched": matched_budgets,
            "wtns005_primary_full": {cid: MAX_TOKENS for cid in cases005},
        }

        blind_input = {
            "schema": "wtns007.blind_review_input.v1",
            "slices": {},
        }
        blind_map = {
            "schema": "wtns007.blind_score_map.v1",
            "pins": pins,
            "slices": {},
        }

        total_unique_regions = 0
        total_bundles = 0

        for slice_name, budgets in slice_budgets.items():
            blind_input["slices"][slice_name] = {}
            blind_map["slices"][slice_name] = {}

            for cid, case in cases005.items():
                raw = raw005[cid]
                bud = budgets[cid]

                # 1. Region irrelevance sample (WTNS-005 PROTOCOL.md: up to 5 hash-ordered regions per arm, deduped union)
                region_union: dict[str, dict] = {}
                arm_region_ids: dict[str, list[str]] = {}
                # 2. Proposal bundles (opaque SHA-256 ID per arm)
                bundles_public: dict[str, list[dict]] = {}
                bundle_arm_map: dict[str, str] = {}

                for arm in BLIND_ARMS:
                    rows, _ = run_menu_arm(arm, case, raw, bud, incumbent_mod, menu_mod)
                    prop_out = run_arm(FROZEN_PROPOSER_ARM, case, raw, rows, incumbent_mod, menu_mod)

                    # Fixed hash order per WTNS-005 PROTOCOL.md
                    ordered_rows = sorted(
                        rows,
                        key=lambda r: digest(
                            f"{packet_sha}/{cid}/{r['side']}/{r['evidence']['span_sha256']}".encode()
                        ),
                    )[:MAX_REGIONS_PER_ARM_CASE]

                    arm_rids = []
                    for r in ordered_rows:
                        rid = "reg_" + digest(
                            f"{BLIND_SALT}/region/{slice_name}/{cid}/{r['side']}/{r['evidence']['span_sha256']}".encode()
                        )[:10]
                        arm_rids.append(rid)
                        if rid not in region_union:
                            ev = r["evidence"]
                            ctx_texts = [
                                raw[r["side"]][c["byte_start"]:c["byte_end"]].decode("utf-8").strip()
                                for c in r.get("context", [])
                            ]
                            region_union[rid] = {
                                "side": r["side"],
                                "heading": r["heading"],
                                "byte_start": ev["byte_start"],
                                "byte_end": ev["byte_end"],
                                "context_headings": ctx_texts,
                                "text": raw[r["side"]][ev["byte_start"]:ev["byte_end"]].decode("utf-8"),
                            }
                    arm_region_ids[arm] = arm_rids

                    opaque_bid = "bnd_" + digest(f"{BLIND_SALT}/bundle/{slice_name}/{cid}/{arm}".encode())[:10]
                    sanitized_props = []
                    for p_idx, p in enumerate(prop_out["proposals"]):
                        sanitized_props.append({
                            "proposal_idx": p_idx,
                            "side": p["side"],
                            "role": p["role"],
                            "polarity": p["polarity"],
                            "extended_polarity": p["extended_polarity"],
                            "proposition": p["proposition"],
                            "obligations": p["obligations"],
                            "evidence_bundle": [
                                {
                                    "typed_role": b["typed_role"],
                                    "byte_start": b["span"]["byte_start"],
                                    "byte_end": b["span"]["byte_end"],
                                    "text": b["text"],
                                }
                                for b in p["evidence_bundle"]
                            ],
                        })
                    bundles_public[opaque_bid] = sanitized_props
                    bundle_arm_map[opaque_bid] = arm
                    total_bundles += 1

                total_unique_regions += len(region_union)
                blind_input["slices"][slice_name][cid] = {
                    "family": case["family"],
                    "question": case["question"],
                    "scope": case["scope"],
                    "claim_ids": [c["id"] for c in r005[cid]["claims"]],
                    "regions": dict(sorted(region_union.items())),
                    "bundles": dict(sorted(bundles_public.items())),
                }
                blind_map["slices"][slice_name][cid] = {
                    "arm_region_ids": arm_region_ids,
                    "bundle_arm_map": bundle_arm_map,
                }

        input_path = out_dir / "blind_review_input_v07.json"
        map_path = out_dir / "blind_score_map_v07.json"
        commit_path = out_dir / "blind_review_commitment_v07.json"

        input_bytes = (json.dumps(blind_input, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
        map_bytes = (json.dumps(blind_map, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
        input_path.write_bytes(input_bytes)
        map_path.write_bytes(map_bytes)

        commit_doc = {
            "schema": "wtns007.blind_review_commitment.v1",
            "blind_review_input_sha256": digest(input_bytes),
            "blind_score_map_sha256": digest(map_bytes),
            "references_sha256": digest(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json").read_bytes()),
            "menu_v07_sha256": digest((ROOT_WTNS007 / "menu_v07.py").read_bytes()),
            "proposer_v06_sha256": pins["wtns006_proposer_sha256"],
            "total_unique_regions_to_review": total_unique_regions,
            "total_opaque_bundles_to_review": total_bundles,
        }
        commit_path.write_text(json.dumps(commit_doc, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(commit_doc, indent=2))


if __name__ == "__main__":
    main()

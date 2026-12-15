"""WTNS-008: Generate Hash-Committed Anonymized Blinded Review Packet (WTNS-006 Frozen vs WTNS-008 Fast on Fixed menu_v07)."""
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
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS006))
sys.path.insert(0, str(ROOT_WTNS007))
sys.path.insert(0, str(ROOT_WTNS008))

from contract import CANDIDATE, MAX_TOKENS, cases_from, digest, load, sources_for  # noqa: E402
from evaluate_v08 import verify_all_frozen_pins  # noqa: E402
from menu_v07 import select_v07  # noqa: E402
from proposer_v06 import run_arm as run_proposer_v06  # noqa: E402
from proposer_v08 import run_proposer_v08  # noqa: E402

BLIND_ARMS = ("wtns006_frozen_k8", "wtns008_grounded_fast")
BLIND_SALT = "wtns008-dev-blind-review-v01-20261123"


def main():
    pins = verify_all_frozen_pins()
    out_dir = ROOT_WTNS008 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns008-blindgen-") as tmp:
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

        slice_budgets = {
            "wtns005_primary_matched": matched_budgets,
            "wtns005_primary_full": {cid: MAX_TOKENS for cid in cases005},
        }

        blind_input = {"schema": "wtns008.blind_review_input.v1", "slices": {}}
        blind_map = {"schema": "wtns008.blind_score_map.v1", "pins": pins, "slices": {}}

        for slice_name, budgets in slice_budgets.items():
            blind_input["slices"][slice_name] = {}
            blind_map["slices"][slice_name] = {}

            for cid, case in cases005.items():
                raw = raw005[cid]
                rows, _ = select_v07(case, raw, incumbent_mod, budgets[cid], True, True, True)
                bundles_public = {}
                arm_map = {}

                for arm in BLIND_ARMS:
                    if arm == "wtns006_frozen_k8":
                        prop_out = run_proposer_v06("obligation_ranked_k8", case, raw, rows, incumbent_mod, menu_mod)
                    else:
                        prop_out = run_proposer_v08("wtns008_grounded_fast", case, raw, rows)

                    opaque_bid = "bnd_" + digest(f"{BLIND_SALT}/{slice_name}/{cid}/{arm}".encode())[:10]
                    sanitized = []
                    for p_idx, p in enumerate(prop_out["proposals"]):
                        item = {
                            "proposal_idx": p_idx,
                            "side": p["side"],
                            "role": p["role"],
                            "polarity": p["polarity"],
                            "extended_polarity": p["extended_polarity"],
                            # Expose orthogonal semantic axes uniformly (derived transparently for v06 if absent so no arm-fingerprinting bias on keys!)
                            "statement_polarity": p.get("statement_polarity", p["extended_polarity"]),
                            "epistemic_status": p.get("epistemic_status", "not_separated"),
                            "lifecycle_status": p.get("lifecycle_status", "not_separated"),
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
                        }
                        sanitized.append(item)
                    bundles_public[opaque_bid] = sanitized
                    arm_map[opaque_bid] = arm

                blind_input["slices"][slice_name][cid] = {
                    "family": case["family"],
                    "question": case["question"],
                    "scope": case["scope"],
                    "claim_ids": [c["id"] for c in r005[cid]["claims"]],
                    "bundles": dict(sorted(bundles_public.items())),
                }
                blind_map["slices"][slice_name][cid] = arm_map

        input_path = out_dir / "blind_review_input_v08.json"
        map_path = out_dir / "blind_score_map_v08.json"
        commit_path = out_dir / "blind_review_commitment_v08.json"

        input_bytes = (json.dumps(blind_input, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
        map_bytes = (json.dumps(blind_map, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
        input_path.write_bytes(input_bytes)
        map_path.write_bytes(map_bytes)

        commit_doc = {
            "schema": "wtns008.blind_review_commitment.v1",
            "blind_review_input_sha256": digest(input_bytes),
            "blind_score_map_sha256": digest(map_bytes),
            "rubric_sha256": digest((ROOT_WTNS008 / "BLIND_RUBRIC_V08.md").read_bytes()),
            "references_sha256": digest(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json").read_bytes()),
            "proposer_v08_sha256": digest((ROOT_WTNS008 / "proposer_v08.py").read_bytes()),
            "menu_v07_sha256": pins["wtns007_menu_sha256"],
            "proposer_v06_sha256": pins["wtns006_proposer_sha256"],
        }
        commit_path.write_text(json.dumps(commit_doc, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(commit_doc, indent=2))


if __name__ == "__main__":
    main()

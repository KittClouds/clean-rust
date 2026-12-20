"""WTNS-008: Build Frozen Cross-Reviewer Calibration Packet (from authentic frozen WTNS-006/007 bundles)."""
from __future__ import annotations

import json
from pathlib import Path
import sys

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import digest  # noqa: E402


def main():
    out_dir = ROOT_WTNS008 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    b_in = json.loads((ROOT_WTNS007 / "artifacts" / "blind_review_input_v07.json").read_text(encoding="utf-8"))
    b_map = json.loads((ROOT_WTNS007 / "artifacts" / "blind_score_map_v07.json").read_text(encoding="utf-8"))

    # Select 6 authentic frozen bundles covering the exact known r02/r03/r05 failures + clean r01/r06 controls
    spec = [
        ("cal_01", "wtns005_primary_matched", "r02", "wtns005_baseline", "Known untested->denied inversion"),
        ("cal_02", "wtns005_primary_matched", "r02", "wtns007_full_repairs", "Known single-sided false contradiction on WikiText-103/Exp-6"),
        ("cal_03", "wtns005_primary_full", "r03", "wtns005_baseline", "Known active-rule 'retract'->withdrawn inversion + false contradiction"),
        ("cal_04", "wtns005_primary_full", "r05", "wtns007_full_repairs", "Known false contradiction on Open gates / Active-head / Native opt"),
        ("cal_05", "wtns005_primary_full", "r01", "wtns007_full_repairs", "Clean unsupported=false control with known r01-c2 polarity miss"),
        ("cal_06", "wtns005_primary_full", "r06", "wtns007_full_repairs", "Clean positive control (unsupported=false, all axes exact)"),
    ]

    packet = {
        "schema": "wtns008.calibration_packet.v1",
        "rubric_path": str(ROOT_WTNS008 / "BLIND_RUBRIC_V08.md"),
        "items": {},
    }
    key_map = {
        "schema": "wtns008.calibration_key.v1",
        "items": {},
    }

    for cal_id, slice_name, cid, arm, expected_pattern in spec:
        arm_to_bid = {v: k for k, v in b_map["slices"][slice_name][cid]["bundle_arm_map"].items()}
        orig_bid = arm_to_bid[arm]
        case_obj = b_in["slices"][slice_name][cid]
        packet["items"][cal_id] = {
            "case_id": cid,
            "family": case_obj["family"],
            "question": case_obj["question"],
            "scope": case_obj["scope"],
            "claim_ids": case_obj["claim_ids"],
            "proposals": case_obj["bundles"][orig_bid],
        }
        key_map["items"][cal_id] = {
            "source_slice": slice_name,
            "case_id": cid,
            "source_arm": arm,
            "source_bundle_id": orig_bid,
            "known_pattern": expected_pattern,
        }

    pkt_path = out_dir / "calibration_packet_v08.json"
    key_path = out_dir / "calibration_key_v08.json"
    pkt_bytes = (json.dumps(packet, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    key_bytes = (json.dumps(key_map, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    pkt_path.write_bytes(pkt_bytes)
    key_path.write_bytes(key_bytes)

    print(json.dumps({
        "calibration_packet_sha256": digest(pkt_bytes),
        "calibration_key_sha256": digest(key_bytes),
        "rubric_sha256": digest((ROOT_WTNS008 / "BLIND_RUBRIC_V08.md").read_bytes()),
        "item_count": len(packet["items"]),
    }, indent=2))


if __name__ == "__main__":
    main()

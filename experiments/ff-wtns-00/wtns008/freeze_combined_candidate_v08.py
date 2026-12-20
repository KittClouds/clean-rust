"""WTNS-008: Immutable Combined Development Candidate Freeze Builder & Verifier.

Creates `D:\wtns008\v01-freeze\` preserving exact source bytes, configuration,
calibration rubric, blinded commitments & judgments, manifests, runtime receipts,
unchanged WTNS-005 hardened authority verifier, and full parent lineage pins.

Owner Directive Disposition:
  WTNS_008_DEV_EXIT_ACCEPTED / COMBINED_STACK_FREEZE_AUTHORIZED /
  FRESH_SOURCE_QUALIFICATION_HOLD / AUTHORITY_STATE_3_ONLY
"""
from __future__ import annotations

import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
FREEZE_DIR = Path(r"D:\wtns008\v01-freeze")

sys.path.insert(0, str(ROOT_WTNS005_QUAL))
from contract import arm_manifests, digest  # noqa: E402

EXPECTED_MENU_V07_SHA = "f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589"
EXPECTED_PROPOSER_V08_SHA = "ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2"
EXPECTED_VERIFIER_SHA = "f5824f15595caf3eae2443ae24d4c5a0d42ff7b01c188b4d2de78893122b69f5"
VERIFIER_SRC = Path(r"D:\wtns005\v01-freeze\wtns-verify-hardened.exe")


def write_deterministic_zip(zip_path: Path, entries: list[tuple[str, Path]]) -> tuple[str, dict[str, str]]:
    """Create a reproducible ZIP archive with fixed timestamps and sorted paths."""
    hashes: dict[str, str] = {}
    with ZipFile(zip_path, "w", compression=ZIP_DEFLATED, compresslevel=9) as zf:
        for arcname, src in sorted(entries, key=lambda x: x[0]):
            raw = src.read_bytes()
            hashes[arcname] = digest(raw)
            zi = ZipInfo(arcname, date_time=(1980, 1, 1, 0, 0, 0))
            zi.compress_type = ZIP_DEFLATED
            zi.external_attr = 0o644 << 16
            zf.writestr(zi, raw)
    return digest(zip_path.read_bytes()), hashes


def main():
    if (FREEZE_DIR / "manifest.json").exists():
        raise RuntimeError(f"Freeze already exists and is immutable: {FREEZE_DIR / 'manifest.json'}")

    # 1. Strictly verify owner-authorized candidate SHA-256 pins & unchanged parent lineages!
    menu_v07_path = ROOT_WTNS007 / "menu_v07.py"
    proposer_v08_path = ROOT_WTNS008 / "proposer_v08.py"
    actual_menu_sha = digest(menu_v07_path.read_bytes())
    actual_prop_sha = digest(proposer_v08_path.read_bytes())
    actual_ver_sha = digest(VERIFIER_SRC.read_bytes())

    assert actual_menu_sha == EXPECTED_MENU_V07_SHA, f"menu_v07.py mismatch: {actual_menu_sha}"
    assert actual_prop_sha == EXPECTED_PROPOSER_V08_SHA, f"proposer_v08.py mismatch: {actual_prop_sha}"
    assert actual_ver_sha == EXPECTED_VERIFIER_SHA, f"wtns-verify-hardened.exe mismatch: {actual_ver_sha}"

    parent_004_005 = {str(k): v for k, v in arm_manifests().items()}
    freeze_006_path = ROOT_WTNS006 / "artifacts" / "wtns006_candidate_freeze_v01.json"
    freeze_006 = json.loads(freeze_006_path.read_text(encoding="utf-8"))
    for name, meta in freeze_006["source_files"].items():
        assert digest(Path(meta["path"]).read_bytes()) == meta["sha256"], f"WTNS-006 modified: {name}"

    disp_007_path = ROOT_WTNS007 / "artifacts" / "wtns007_disposition_v01.json"
    disp_007 = json.loads(disp_007_path.read_text(encoding="utf-8"))
    for name, meta in disp_007["source_files"].items():
        assert digest(Path(meta["path"]).read_bytes()) == meta["sha256"], f"WTNS-007 modified: {name}"

    exit_008_path = ROOT_WTNS008 / "artifacts" / "wtns008_exit_audit_v01.json"
    exit_008 = json.loads(exit_008_path.read_text(encoding="utf-8"))
    assert exit_008["all_dev_exit_checks_passed"] is True

    # 2. Materialize immutable freeze directory
    FREEZE_DIR.mkdir(parents=True, exist_ok=True)

    # Copy unchanged WTNS-005 hardened verifier byte-exact
    verifier_dst = FREEZE_DIR / "wtns-verify-hardened.exe"
    shutil.copyfile(VERIFIER_SRC, verifier_dst)
    assert digest(verifier_dst.read_bytes()) == EXPECTED_VERIFIER_SHA

    # Build deterministic source.zip
    source_entries: list[tuple[str, Path]] = [
        ("menu_v07.py", menu_v07_path),
        ("proposer_v08.py", proposer_v08_path),
        ("BLIND_RUBRIC_V08.md", ROOT_WTNS008 / "BLIND_RUBRIC_V08.md"),
        ("test_menu_v07.py", ROOT_WTNS007 / "test_menu_v07.py"),
        ("test_proposer_v08.py", ROOT_WTNS008 / "test_proposer_v08.py"),
        ("wtns007/evaluate_v07.py", ROOT_WTNS007 / "evaluate_v07.py"),
        ("wtns007/benchmark_scaling_v07.py", ROOT_WTNS007 / "benchmark_scaling_v07.py"),
        ("wtns007/generate_blind_packet_v07.py", ROOT_WTNS007 / "generate_blind_packet_v07.py"),
        ("wtns007/score_blind_review_v07.py", ROOT_WTNS007 / "score_blind_review_v07.py"),
        ("wtns007/record_disposition_v07.py", ROOT_WTNS007 / "record_disposition_v07.py"),
        ("wtns007/RESULTS.md", ROOT_WTNS007 / "RESULTS.md"),
        ("wtns008/build_calibration_set_v08.py", ROOT_WTNS008 / "build_calibration_set_v08.py"),
        ("wtns008/evaluate_v08.py", ROOT_WTNS008 / "evaluate_v08.py"),
        ("wtns008/benchmark_scaling_v08.py", ROOT_WTNS008 / "benchmark_scaling_v08.py"),
        ("wtns008/generate_blind_packet_v08.py", ROOT_WTNS008 / "generate_blind_packet_v08.py"),
        ("wtns008/score_blind_review_v08.py", ROOT_WTNS008 / "score_blind_review_v08.py"),
        ("wtns008/record_exit_audit_v08.py", ROOT_WTNS008 / "record_exit_audit_v08.py"),
        ("wtns008/RESULTS.md", ROOT_WTNS008 / "RESULTS.md"),
    ]
    source_zip_path = FREEZE_DIR / "source.zip"
    source_zip_sha, source_file_hashes = write_deterministic_zip(source_zip_path, source_entries)

    # Build deterministic receipts.zip preserving ALL WTNS-007 & WTNS-008 calibration, blinded, runtime & authority receipts
    receipt_entries: list[tuple[str, Path]] = []
    for sub_label, art_dir in (("wtns007", ROOT_WTNS007 / "artifacts"), ("wtns008", ROOT_WTNS008 / "artifacts")):
        for p in sorted(art_dir.glob("*.json")):
            if p.name == "wtns008_combined_freeze_v01.json":
                continue
            receipt_entries.append((f"{sub_label}/{p.name}", p))
    receipts_zip_path = FREEZE_DIR / "receipts.zip"
    receipts_zip_sha, receipt_file_hashes = write_deterministic_zip(receipts_zip_path, receipt_entries)

    # 3. Build immutable freeze manifest
    manifest = {
        "schema": "wtns008.combined_development_freeze.v1",
        "identity": "WTNS-008-v01-combined-development",
        "stage": "combined_development_candidate_frozen",
        "disposition": (
            "WTNS_008_DEV_EXIT_ACCEPTED / COMBINED_STACK_FREEZE_AUTHORIZED / "
            "FRESH_SOURCE_QUALIFICATION_HOLD / AUTHORITY_STATE_3_ONLY"
        ),
        "frozen_components": {
            "menu": {
                "file": "menu_v07.py",
                "origin": str(menu_v07_path),
                "sha256": actual_menu_sha,
                "config": {
                    "REGION_LIMIT": 24,
                    "REGION_LIMIT_PER_SIDE": 12,
                    "TOKEN_LIMIT": 2048,
                    "REGION_TOKENS": 360,
                    "TABLE_BODY_TOKENS": 720,
                    "REGION_BYTES": 1800,
                    "CROSS_HEADING_BYTES": 2048,
                    "CROSS_HEADING_TOKENS": 540,
                    "repairs_enabled": {
                        "decouple_headers": True,
                        "anti_occlusion": True,
                        "cross_heading": True,
                    },
                },
            },
            "proposer": {
                "file": "proposer_v08.py",
                "candidate_arm": "wtns008_grounded_fast",
                "origin": str(proposer_v08_path),
                "sha256": actual_prop_sha,
                "config": {
                    "max_total_proposals": 8,
                    "max_proposals_per_side": 4,
                    "structural_contradiction_contract": True,
                    "orthogonal_three_axis_polarity": True,
                    "precomputed_single_pass": True,
                },
            },
            "authority_verifier": {
                "file": "wtns-verify-hardened.exe",
                "origin": str(VERIFIER_SRC),
                "sha256": actual_ver_sha,
                "unchanged_from": "WTNS-005-v01-development",
            },
            "calibration_rubric": {
                "file": "BLIND_RUBRIC_V08.md",
                "sha256": source_file_hashes["BLIND_RUBRIC_V08.md"],
            },
        },
        "retained_conclusions": [
            "1. Eight of eight developmental exit gates passed (wtns008_exit_audit_v01.json).",
            "2. Ungrounded contradictions fell from 34 to zero across five opened slices (wtns005_primary_matched, wtns005_primary_full, wtns003_full, wtns004_full, wtns005_oracle_diag).",
            "3. Both calibrated reviewers (kappa=1.0 on calibration set) reported zero unsupported interpretations (0/6) on both primary budget slices (matched and full).",
            "4. Genuine opened-slice conflicts remained preserved (WTNS-003 1/1, WTNS-004 1/1, Oracle r02 1/1); primary LoopUS conflict recovery remains incomplete (0/1 explicit negative result).",
            "5. Controlled N=24 proposer speedup was 3.33x against frozen v06 (103.38 ms -> 31.03 ms p50; 4.67x vs unopt 144.99 ms; alpha 1.353 -> 0.721), with byte-exact equivalence to the unoptimized successor (wtns008_grounded_unopt).",
            "6. All 38 hardened authority controls passed byte-exact; all emitted proposals remain strictly State 3 (proposed only), with zero rejected proposals and zero State 4 or State 5 promotions.",
        ],
        "restrictions": {
            "no_changes_to_frozen_parents": True,
            "no_additional_tuning_after_freeze": True,
            "no_state4_or_state5_promotions": True,
            "no_live_custody_integration": True,
            "no_claims_of_fresh_source_generalization": True,
            "no_fresh_qualification_packet_opened": True,
        },
        "parent_lineage_verified_unchanged": {
            "wtns004_v01_freeze_manifest_sha256": parent_004_005[r"D:\wtns004\v01-freeze"],
            "wtns005_v01_freeze_manifest_sha256": parent_004_005[r"D:\wtns005\v01-freeze"],
            "wtns006_candidate_freeze_manifest_sha256": digest(freeze_006_path.read_bytes()),
            "wtns006_proposer_v06_sha256": freeze_006["source_files"]["proposer_v06.py"]["sha256"],
            "wtns007_disposition_manifest_sha256": digest(disp_007_path.read_bytes()),
            "wtns007_menu_v07_sha256": disp_007["source_files"]["menu_v07.py"]["sha256"],
            "wtns008_exit_audit_sha256": digest(exit_008_path.read_bytes()),
        },
        "archives": {
            "source.zip": {
                "path": str(source_zip_path),
                "size_bytes": source_zip_path.stat().st_size,
                "sha256": source_zip_sha,
                "files": source_file_hashes,
            },
            "receipts.zip": {
                "path": str(receipts_zip_path),
                "size_bytes": receipts_zip_path.stat().st_size,
                "sha256": receipts_zip_sha,
                "files": receipt_file_hashes,
            },
        },
        "runtime": {
            "python": platform.python_version(),
            "platform": platform.platform(),
        },
        "fresh_qualification_contact": False,
        "live_custody_contact": False,
        "prose_promoted_to_verified_documentary": False,
    }

    manifest_bytes = (json.dumps(manifest, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    manifest_path = FREEZE_DIR / "manifest.json"
    manifest_path.write_bytes(manifest_bytes)

    # Mirror manifest into workspace artifacts for easy inspection
    mirror_path = ROOT_WTNS008 / "artifacts" / "wtns008_combined_freeze_v01.json"
    mirror_path.write_bytes(manifest_bytes)

    # 4. Self-contained replay verification directly from the frozen archive!
    with TemporaryDirectory(prefix="wtns008-freeze-replay-") as tmp:
        tmp_path = Path(tmp)
        with ZipFile(source_zip_path) as zf:
            for name in ("menu_v07.py", "proposer_v08.py", "test_menu_v07.py", "test_proposer_v08.py"):
                (tmp_path / name).write_bytes(zf.read(name))
        assert digest((tmp_path / "menu_v07.py").read_bytes()) == EXPECTED_MENU_V07_SHA
        assert digest((tmp_path / "proposer_v08.py").read_bytes()) == EXPECTED_PROPOSER_V08_SHA

        for test_file in ("test_menu_v07.py", "test_proposer_v08.py"):
            proc = subprocess.run(
                [sys.executable, "-B", "-m", "unittest", str(tmp_path / test_file), "-v"],
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode != 0:
                raise RuntimeError(f"Frozen replay test failed ({test_file}):\n{proc.stdout}\n{proc.stderr}")

    print(f"Freeze directory: {FREEZE_DIR}")
    print(f"manifest.json SHA-256:  {digest(manifest_bytes)}")
    print(f"source.zip SHA-256:     {source_zip_sha}")
    print(f"receipts.zip SHA-256:   {receipts_zip_sha}")
    print(f"verifier SHA-256:       {actual_ver_sha}")
    print("Frozen archive isolated replay tests (test_menu_v07 4/4 + test_proposer_v08 12/12): PASSED")


if __name__ == "__main__":
    main()

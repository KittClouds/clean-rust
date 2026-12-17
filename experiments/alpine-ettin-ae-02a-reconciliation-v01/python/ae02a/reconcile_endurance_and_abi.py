"""Reconcile AE-01 Endurance Accounting (S3-SEAM EX3 = 15/24 -> 14/24) and Capsule ABI HMAC domain."""

from __future__ import annotations

import copy
import hashlib
import hmac
import json
import subprocess
from pathlib import Path
from typing import Any, Dict

from .common import AE01_BANK, AE01_ROOT, AE02A_ROOT, ensure_ae01_python_on_path, load_jsonl

ensure_ae01_python_on_path()
from ae01.capsule_io import DEFAULT_DEV_HMAC_KEY  # noqa: E402
from ae01.run_a4_a5_integrity_continuity import eval_single_query, load_trained_specimen  # noqa: E402


def reconcile_endurance() -> Dict[str, Any]:
    """Re-verify S3_SEAM EX3 deterministically and reconcile integer fractions across all A4 EX1..EX8 results."""
    a4 = json.loads((AE01_ROOT / "manifests" / "A4-EXPERIENCE-INTEGRITY-RESULTS.json").read_text(encoding="utf-8"))
    dev_eps = load_jsonl(AE01_BANK / "populations" / "ae_dev.jsonl")
    eval_eps = [e for e in dev_eps if len(e["support_events"]) >= 2][:48]
    ep_slice = eval_eps[:24]

    # Live replay of S3_SEAM EX3 from frozen checkpoint on CPU
    seam_id = "S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207"
    spec, _ = load_trained_specimen(seam_id, device="cpu")
    correct_by_h = {0: 0, 32: 0}
    first_flip = None
    for idx_e, ep in enumerate(ep_slice):
        spec.reset_episode(batch_size=1, device="cpu")
        for ev in ep["support_events"]:
            spec.observe(ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
        ok0, _ = eval_single_query(spec, ep)
        correct_by_h[0] += int(ok0)
        base_ev = ep["support_events"][0]
        for step in range(1, 33):
            ev_n = copy.deepcopy(base_ev)
            ev_n["event_id"] = f"{ep['episode_id']}:ex3_{step - 1}:v1"
            ev_n["source_authority"] = "NOISY_OBS"
            spec.observe(ev_n, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
        ok32, _ = eval_single_query(spec, ep)
        correct_by_h[32] += int(ok32)
        if ok0 and not ok32 and first_flip is None:
            first_flip = idx_e

    assert correct_by_h[0] == 15 and correct_by_h[32] == 14, (
        f"Expected S3_SEAM EX3 15/24 -> 14/24, got {correct_by_h}"
    )

    table = []
    for rid, ex_map in a4["endurance"].items():
        for ex_name, rows in ex_map.items():
            h0 = rows[0]
            h32 = rows[-1]
            n0 = round(h0["acc"] * 24)
            n32 = round(h32["acc"] * 24)
            table.append({
                "run_id": rid,
                "endurance_family": ex_name,
                "H0_correct": n0,
                "H32_correct": n32,
                "denominator": 24,
                "H0_acc": h0["acc"],
                "H32_acc": h32["acc"],
                "delta_correct": n32 - n0,
                "delta_pp": round((h32["acc"] - h0["acc"]) * 100.0, 2),
                "first_c_to_i_ep": h32["first_c_to_i_ep"],
            })

    out = {
        "schema": "ae02a.endurance_accounting_reconciliation/1",
        "s3_seam_ex3_live_replay": {
            "run_id": seam_id,
            "H0_fraction": f"{correct_by_h[0]}/24",
            "H32_fraction": f"{correct_by_h[32]}/24",
            "H0_rate": correct_by_h[0] / 24.0,
            "H32_rate": correct_by_h[32] / 24.0,
            "delta_pp": round((correct_by_h[32] - correct_by_h[0]) / 24.0 * 100.0, 2),
            "first_c_to_i_ep": first_flip,
        },
        "historical_misstatements_documented": [
            {
                "file": "reports/NEGATIVE-DATA-LEDGER.md",
                "line": 14,
                "historical_text": "S3_FPI and S3_SEAM degraded from 0.6667 (H=0) to 0.5833 (H=32) under noisy EX3 corroboration",
                "corrected_fact": "S3_FPI degraded 16/24 -> 14/24 (0.6667 -> 0.5833, -8.33 pp), whereas S3_SEAM degraded 15/24 -> 14/24 (0.6250 -> 0.5833, -4.17 pp, first_c_to_i_ep=13).",
            },
            {
                "file": "manifests/HYPOTHESIS-DISPOSITION.json",
                "line": 74,
                "historical_text": "EX3 noisy corroboration dropped S3_FPI/S3_SEAM by -8.3 to -4.2 pp (0.6667->0.5833)",
                "corrected_fact": "Parenthetical (0.6667->0.5833) applies only to S3_FPI (-8.33 pp); S3_SEAM baseline at H=0 was 0.6250 (15/24) -> 0.5833 (14/24, -4.17 pp).",
            },
        ],
        "full_endurance_integer_ledger": table,
    }
    (AE02A_ROOT / "manifests" / "ENDURANCE-ACCOUNTING-RECONCILIATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )
    return out


def reconcile_capsule_abi(custody_gate_exe: Path) -> Dict[str, Any]:
    """Verify actual HMAC-SHA256 message domain across stored AE-01 .aecap files via both Python & Rust."""
    caps = sorted((AE01_BANK / "capsules").glob("*.aecap"))
    # Select representative capsules across all families
    sample_caps = caps[:8]
    results = []
    for cp in sample_caps:
        raw = cp.read_bytes()
        body = raw[:-64]
        stored_sha = raw[-64:-32]
        stored_mac = raw[-32:]
        comp_sha = hashlib.sha256(body).digest()
        mac_over_sha = hmac.new(DEFAULT_DEV_HMAC_KEY, comp_sha, hashlib.sha256).digest()
        mac_over_raw = hmac.new(DEFAULT_DEV_HMAC_KEY, body, hashlib.sha256).digest()

        proc = subprocess.run(
            [str(custody_gate_exe), "verify-capsule-hmac-domain", "--capsule", str(cp)],
            capture_output=True,
            text=True,
            check=True,
        )
        rust_audit = json.loads(proc.stdout)
        assert comp_sha == stored_sha
        assert mac_over_sha == stored_mac
        assert mac_over_raw != stored_mac
        assert rust_audit["matches_sha256_digest_domain"] is True
        assert rust_audit["matches_raw_body_domain"] is False
        assert rust_audit["reserved_bytes_72_to_120_all_zero"] is True

        results.append({
            "capsule": cp.name,
            "bytes": len(raw),
            "reserved_72_120_all_zero": rust_audit["reserved_bytes_72_to_120_all_zero"],
            "matches_sha256_digest_domain": True,
            "matches_raw_body_domain": False,
        })

    out = {
        "schema": "ae02a.capsule_abi_reconciliation/1",
        "authoritative_v1_hmac_domain": "HMAC-SHA256(key = manifest_hmac_key, msg = SHA256(bytes[0 .. total_len - 64]))",
        "header_extension_reconciliation": "Fixed header is 120 bytes: bytes [0..72] fields + bytes [72..120] 48-byte zero-enforced reserved padding.",
        "historical_doc_discrepancies": [
            "AE-01 contracts/AE-CAPSULE-V1-ABI.md line 32 ambiguously stated 'Recompute SHA256 and HMAC-SHA256 over bytes [0 .. total_len - 64]', contradicting line 26 ('msg = payload_sha256') and both Rust/Python codecs.",
            "AE-01 contracts/INFORMATION-AUTHORITY-CONTRACT.md line 22 stated 'SHA-256 + HMAC-SHA256 verification over [0 .. len - 64]'.",
            "AE-01 contracts/AE-CAPSULE-V1-ABI.md lines 6-15 documented 72 header bytes without explicitly naming bytes [72..120] ([0u8; 48] checked in src/capsule.rs:310 & capsule_io.py:297).",
        ],
        "verified_capsules": results,
    }
    (AE02A_ROOT / "manifests" / "CAPSULE-ABI-RECONCILIATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )
    return out


def main() -> None:
    gate_exe = AE02A_ROOT / "target" / "release" / "ae02_custody_gate.exe"
    end = reconcile_endurance()
    abi = reconcile_capsule_abi(gate_exe)
    print("S3_SEAM EX3 live replay:", json.dumps(end["s3_seam_ex3_live_replay"], indent=2))
    print("ABI reconciled capsules verified:", len(abi["verified_capsules"]))


if __name__ == "__main__":
    main()

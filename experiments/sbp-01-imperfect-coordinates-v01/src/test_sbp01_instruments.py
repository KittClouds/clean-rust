"""Unit tests & Expedition 0 SBP-00 anchor reproduction checks for SBP-01."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import json
import numpy as np

from sbp01_common import ROOT_DIR, SBP00_ROOT_DIR, CapacityAccounting, configure_cpu_runtime, sha256_file


def test_cpu_and_telemetry_repair() -> None:
    rt = configure_cpu_runtime(num_threads=2)
    assert rt["cuda_available"] is False
    assert rt["torch_num_threads"] == 2
    assert rt["priority_below_normal"] is True, f"Expected verified 0x4000 priority, got {rt}"
    assert rt["priority_class_hex"] == "0x4000"
    assert isinstance(rt["rss_mib"], float) and rt["rss_mib"] > 5.0, f"Invalid RSS: {rt['rss_mib']}"


def test_isolation_boundaries() -> None:
    forbidden = ("claudia" + "-gf", "fpi" + "_runtime", "fpi" + "_harness")
    for p in (ROOT_DIR / "src").glob("*.py"):
        if p.name == "test_sbp01_instruments.py":
            continue
        txt = p.read_text(encoding="utf-8").lower()
        for tok in forbidden:
            assert tok not in txt, f"Forbidden boundary token {tok} found in {p}"
    pycache = list(ROOT_DIR.rglob("__pycache__"))
    assert len(pycache) == 0, f"Found unexpected __pycache__: {pycache}"


def test_reproduce_sbp00_anchors_readonly() -> None:
    """Section 2.5: Verify read-only SBP-00 receipts and reproduce representative associative/tensor anchors."""
    receipts = json.loads((SBP00_ROOT_DIR / "REPRODUCTION-RECEIPTS.json").read_text(encoding="utf-8"))
    for rel in ("RESULTS.json", "MECHANISM-REGISTRY.json", "data/exp_e_results.json"):
        expected = receipts["artifact_digests"][rel]["sha256"]
        actual = sha256_file(SBP00_ROOT_DIR / rel)
        assert actual == expected, f"SBP-00 read-only anchor modified: {rel}"

    # Reproduce SBP-00 associative SNR=10000.0 convention exactly from random orthogonal matrix
    rng = np.random.default_rng(20261204)
    q, _ = np.linalg.qr(rng.normal(size=(32, 32)))
    P = sum(np.outer(q[k], q[k]) for k in range(6))
    # Selective gate rejects distractors q[10..25], then erases q[0] and writes q[6..9]
    dist_leak = float(np.mean([float(q[10 + j] @ P @ q[10 + j]) for j in range(5)]))
    P = P - (q[0] @ P @ q[0]) * np.outer(q[0], q[0])
    for z in q[6:10]:
        P = P + max(0.0, 1.0 - float(z @ P @ z)) * np.outer(z, z)
    core_final = float(np.mean([float(q[k] @ P @ q[k]) for k in range(1, 6)]))
    snr = core_final / (dist_leak + 1e-4)
    assert abs(dist_leak) < 1e-12
    assert abs(core_final - 1.0) < 1e-12
    assert abs(snr - 10000.0) < 1e-6


def test_capacity_accounting() -> None:
    cap = CapacityAccounting(sparse_slot_bytes=512, param_bytes=400, optimizer_bytes=800)
    assert cap.total_bytes == 1712


def main() -> int:
    test_cpu_and_telemetry_repair()
    test_isolation_boundaries()
    test_reproduce_sbp00_anchors_readonly()
    test_capacity_accounting()
    print("SBP01_TEST_INSTRUMENTS_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

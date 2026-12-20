"""Independent unit tests for SBP-02 runtime isolation, pure-read invariance, & float64 reference parity."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import json
import numpy as np

from sbp02_common import ROOT_DIR, SBP00_ROOT_DIR, SBP01_ROOT_DIR, configure_cpu_runtime, sha256_file
from exp01_worlds_ab import exact_dual_direction


def test_runtime_and_isolation() -> None:
    rt = configure_cpu_runtime(num_threads=2, require_torch=True)
    assert rt["cuda_available"] is False
    assert rt["priority_below_normal"] is True
    assert rt["priority_class_hex"] == "0x4000"
    assert isinstance(rt["rss_mib"], float) and rt["rss_mib"] > 5.0
    assert len(list(ROOT_DIR.rglob("__pycache__"))) == 0

    forbidden = ("claudia" + "-gf", "fpi" + "_runtime", "fpi" + "_harness")
    for p in (ROOT_DIR / "src").glob("*.py"):
        if p.name == "test_sbp02_instruments.py":
            continue
        txt = p.read_text(encoding="utf-8").lower()
        for tok in forbidden:
            assert tok not in txt, f"Forbidden boundary token {tok} in {p}"


def test_float64_exact_dual_parity() -> None:
    # Two-address parity check at rho = 0.96 -> theoretical ||u|| = 1/sqrt(1 - 0.96^2) = 3.5714285714285716
    rho = 0.96
    k0 = np.array([1.0, 0.0, 0.0, 0.0], dtype=np.float64)
    k1 = np.array([rho, np.sqrt(1.0 - rho ** 2), 0.0, 0.0], dtype=np.float64)
    K = np.column_stack([k0, k1])
    res = exact_dual_direction(K, target_idx=0)
    assert res["feasible"] is True
    assert res["solver_residual"] <= 1e-12
    assert abs(res["u_norm"] - (1.0 / np.sqrt(1.0 - rho ** 2))) <= 1e-12

    # In-span impossibility check (low pairwise cos=0.50, 4 keys in R^4 vs target sum)
    K_span = np.column_stack([np.array([0.5, 0.5, 0.5, 0.5]), np.eye(4)])
    res2 = exact_dual_direction(K_span, target_idx=0)
    assert res2["feasible"] is False
    assert res2["r_norm"] <= 1e-12


def test_parent_repos_untouched() -> None:
    for p_root in (SBP00_ROOT_DIR, SBP01_ROOT_DIR):
        rec = json.loads((p_root / "REPRODUCTION-RECEIPTS.json").read_text(encoding="utf-8"))
        for rel, meta in rec["artifact_digests"].items():
            assert sha256_file(p_root / rel) == meta["sha256"], f"Parent modified: {p_root / rel}"


def main() -> int:
    test_runtime_and_isolation()
    test_float64_exact_dual_parity()
    test_parent_repos_untouched()
    print("SBP02_TEST_INSTRUMENTS_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

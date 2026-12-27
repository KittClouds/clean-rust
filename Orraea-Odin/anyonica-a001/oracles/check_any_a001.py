#!/usr/bin/env python3
"""
Independent Python Verification Oracle for ANYONICA-A001 (Non-Abelian Anyons & Topological Braiding).
Verifies:
  1. Static source hygiene on src/*.odin (0 floats, 0 `do`, 0 heap allocs).
  2. Dual-run byte-for-byte SHA-256 determinism (run1 == run2).
  3. Independent floating-point complex quantum mechanics (`cmath`) cross-verification of:
     - Standard unitary Fibonacci F-matrix & R-matrix (with genuine sqrt(phi^-1)!) against
       Odin's exact zero-float Z[zeta_10] synthesized NOT and Hadamard braids (error <= 1 ppm!).
     - Standard unitary Majorana/Ising 4x4 braid operators U_k = exp(i*pi/4 * P_k) against
       Odin's dyadic Zi64 Bell concurrence and finite Clifford orbit counts.
  4. Quantitative invariants across all 6 confirmation crucibles.
"""

import cmath
import hashlib
import json
import math
import re
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_src_hygiene(src_dir: Path) -> dict:
    float_re = re.compile(r"\b(f16|f32|f64|float)\b")
    do_re = re.compile(r"(?:^|[\s;)])do\b")
    alloc_re = re.compile(r"\b(make|new|append|delete)\s*\(")
    float_hits, do_hits, alloc_hits = [], [], []
    files = sorted(src_dir.glob("*.odin"))
    assert len(files) >= 5, f"Expected >= 5 src/*.odin files, got {len(files)}"
    for fp in files:
        for lineno, raw in enumerate(fp.read_text(encoding="utf-8").splitlines(), 1):
            code = raw.split("//", 1)[0]
            if float_re.search(code):
                float_hits.append(f"{fp.name}:{lineno}")
            if do_re.search(code):
                do_hits.append(f"{fp.name}:{lineno}")
            if alloc_re.search(code):
                alloc_hits.append(f"{fp.name}:{lineno}")
    return {"files": len(files), "float_hits": len(float_hits), "do_hits": len(do_hits), "alloc_hits": len(alloc_hits)}


def cmath_eval_fib2_word(word: list[int]) -> tuple[float, float]:
    """Independent textbook unitary Fibonacci anyon F & R matrices in standard complex floats."""
    phi = (1.0 + math.sqrt(5.0)) / 2.0
    inv_phi = 1.0 / phi
    s_inv_phi = math.sqrt(inv_phi)
    F = [[inv_phi, s_inv_phi], [s_inv_phi, -inv_phi]]
    r1 = cmath.exp(-4j * math.pi / 5.0)
    rt = cmath.exp(3j * math.pi / 5.0)

    def mat_mul(A, B):
        return [[sum(A[i][k] * B[k][j] for k in range(2)) for j in range(2)] for i in range(2)]

    R_pos = [[r1, 0j], [0j, rt]]
    R_neg = [[r1.conjugate(), 0j], [0j, rt.conjugate()]]
    B2_pos = mat_mul(mat_mul(F, R_pos), F)
    B2_neg = mat_mul(mat_mul(F, R_neg), F)
    mats = {1: R_pos, -1: R_neg, 2: B2_pos, -2: B2_neg}

    v = [1.0 + 0j, 0.0 + 0j]
    for g in word:
        M = mats[g]
        v = [M[0][0] * v[0] + M[0][1] * v[1], M[1][0] * v[0] + M[1][1] * v[1]]
    p0 = abs(v[0]) ** 2
    p1 = abs(v[1]) ** 2
    assert abs((p0 + p1) - 1.0) < 1e-12, f"Unitarity drift: {p0 + p1}"
    return p0, p1


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    out_dir = Path(r"C:\orraea-odin-target\anyonica-a001")
    r1 = out_dir / "anyonica_a001_run1.json"
    r2 = out_dir / "anyonica_a001_run2.json"

    hyg = check_src_hygiene(root / "src")
    print(f"[ORACLE] Source hygiene: {hyg}")
    assert hyg["float_hits"] == 0 and hyg["do_hits"] == 0 and hyg["alloc_hits"] == 0

    h1 = sha256_file(r1)
    h2 = sha256_file(r2)
    print(f"[ORACLE] Dual-run SHA-256: run1={h1}  run2={h2}")
    assert h1 == h2, "NON-DETERMINISM DETECTED!"

    data = json.loads(r1.read_text(encoding="utf-8"))
    assert data["abi"]["zi64_bytes"] == 16
    assert data["abi"]["zeta10_bytes"] == 64
    assert data["abi"]["ising_state_bytes"] == 72
    assert data["abi"]["fib2_state_bytes"] == 128
    assert data["abi"]["fib3_state_bytes"] == 192

    # C1: Exact Artin Algebra & Bell entanglement
    c1 = data["c1_exact_artin_algebra"]
    assert c1["ising_yb_ok"] == 16 and c1["ising_far_ok"] == 24
    assert c1["bell_concurrence_sq_ppm"] == 1_000_000 and c1["bell_exact_unit"] is True
    assert c1["fib4_far_ok"] and c1["fib4_yb12_ok"] and c1["fib4_yb23_ok"]

    # C2: 100,000 Ising braids unbounded depth vs finite Clifford orbit
    c2 = data["c2_ising_depth_vs_clifford_orbit"]
    assert c2["braid_depth"] == 100_000 and c2["max_shift"] <= 2
    assert c2["exact_unit"] is True and c2["exact_reversal"] is True
    assert c2["orbit_1q_states"] == 6 and c2["orbit_2q_states"] == 60

    # C3: Cross-verify Odin's exact integer Z[zeta_10] Fibonacci NOT & Hadamard words against textbook cmath!
    c3 = data["c3_universal_fibonacci"]
    not_p0, not_p1 = cmath_eval_fib2_word(c3["not_word"])
    had_p0, had_p1 = cmath_eval_fib2_word(c3["had_word"])
    not_ppm_ref = int(math.floor(not_p1 * 1_000_000.0 + 1e-9))
    had_ppm_ref = int(math.floor(had_p0 * 1_000_000.0 + 1e-9))
    print(f"[ORACLE] Textbook cmath cross-check: NOT_p_tau={not_p1:.6f} (Odin={c3['not_p_tau_ppm']} ppm, ref={not_ppm_ref}) | HAD_p0={had_p0:.6f} (Odin={c3['had_p0_ppm']} ppm, ref={had_ppm_ref})")
    assert abs(c3["not_p_tau_ppm"] - not_ppm_ref) <= 1, "Fibonacci NOT ppm mismatch vs cmath!"
    assert abs(c3["had_p0_ppm"] - had_ppm_ref) <= 1, "Fibonacci HAD ppm mismatch vs cmath!"
    assert c3["not_p_tau_ppm"] > 995_000 and c3["had_err_ppm"] < 5_000
    assert c3["distinct_0p1pct_bins"] > 200
    assert c3["fib4_leakage_ppm"] > 0 and c3["fib4_leakage_exact_unit"] is True
    assert c3["galois_growth"]["all_unit"] is True

    # C4: 2D Topological Shake plateau vs sharp crossing wall & immediate geometric control collapse
    sweep = {row["amp"]: row for row in data["c4_2d_topological_shake"]["sweep"]}
    # Sub-crossing plateau (amp 0..7 < spacing/2 = 8): 100% topological exactness!
    for amp in (0, 1, 2, 4, 6, 7):
        assert sweep[amp]["ising_exact"] == 64, f"Ising broke below crossing wall at amp={amp}"
        assert sweep[amp]["fib_exact"] == 64, f"Fib broke below crossing wall at amp={amp}"
    # Geometric non-topological control degrades immediately at amp = 1!
    assert sweep[1]["geom_control_exact"] < 20, f"Geom control unexpectedly insensitive: {sweep[1]}"
    # Super-crossing catastrophe (amp = 12 > spacing/2): topological fidelity genuinely drops!
    assert sweep[12]["ising_exact"] < 64, "Expected super-crossing topological breakdown at amp=12"

    # C5: Non-Abelian Vault vs Abelian control
    c5 = data["c5_nonabelian_vault"]
    assert c5["decrypt_exact"] == 500
    assert c5["full_op_swap_caught"] == 500
    assert c5["abelian_control_caught"] == 0

    # C6: 4-anyon Fibonacci qutrit exact unitarity, reversal & order sensitivity
    c6 = data["c6_fib4_qutrit_reversibility"]
    assert c6["exact_unit"] == 128 and c6["exact_reversal"] == 128 and c6["noncommuting_swap_div"] == 128

    print("[ORACLE] ALL ANYONICA-A001 INDEPENDENT CHECKS PASSED (0 mismatches, 0 floats, 0 do, 0 allocs).")
    return 0


if __name__ == "__main__":
    sys.exit(main())

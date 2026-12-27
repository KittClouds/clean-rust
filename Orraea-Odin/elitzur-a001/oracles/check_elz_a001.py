#!/usr/bin/env python3
"""
Independent Python Verification Oracle for ELITZUR-A001 (Interaction-Free Zeno Bomb Tester).
Verifies:
  1. Static source hygiene on src/*.odin (0 floats, 0 `do`, 0 heap allocs).
  2. Dual-run byte-for-byte SHA-256 determinism (run1 == run2).
  3. Independent floating-point analytical & wave-optics cross-verification of:
     - All 8 Pythagorean Zeno ladder entries (p^2+q^2==s^2, exact cos^{2N}(theta) IFM & sin^2(N*theta) Empty->B <= 2 ppm).
     - All 4 SLAZ Chained Zeno Counterfactual Communication scaling entries (<= 5 ppm).
     - All 7 Semi-Transparent Bomb opacity curve entries (<= 10 ppm).
  4. Quantitative invariants across all 6 confirmation crucibles, including the finite-N phase-jitter Goldilocks peak.
"""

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
    assert len(files) >= 4, f"Expected >= 4 src/*.odin files, got {len(files)}"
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


def ref_slaz(sp_m: dict, sp_n: dict, bob_blocks: bool):
    cm, sm = sp_m["p"] / sp_m["s"], sp_m["q"] / sp_m["s"]
    cn, sn = sp_n["p"] / sp_n["s"], sp_n["q"] / sp_n["s"]
    a, b, c, ab = 1.0, 0.0, 0.0, 0.0
    for _ in range(sp_m["N"]):
        a, b = cm * a - sm * b, sm * a + cm * b
        for _ in range(sp_n["N"]):
            b, c = cn * b - sn * c, sn * b + cn * c
            if bob_blocks:
                ab += c * c
                c = 0.0
        if not bob_blocks:
            ab += c * c
            c = 0.0
    return int(round(a * a * 1e6)), int(round(b * b * 1e6)), int(round(ab * 1e6))


def ref_semitransparent(sp: dict, opacity_ppm: int):
    cp, sp_s = sp["p"] / sp["s"], sp["q"] / sp["s"]
    t = math.sqrt(max(0.0, 1.0 - opacity_ppm / 1_000_000.0))
    a, b, boom = 1.0, 0.0, 0.0
    for _ in range(sp["N"]):
        a, b = cp * a - sp_s * b, sp_s * a + cp * b
        if opacity_ppm > 0:
            b2 = b * b
            b_new = b * t
            boom += b2 - b_new * b_new
            b = b_new
    return int(round(a * a * 1e6)), int(round(boom * 1e6)), int(round(b * b * 1e6))


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    out_dir = Path(r"C:\orraea-odin-target\elitzur-a001")
    r1 = out_dir / "elitzur_a001_run1.json"
    r2 = out_dir / "elitzur_a001_run2.json"

    hyg = check_src_hygiene(root / "src")
    print(f"[ORACLE] Source hygiene: {hyg}")
    assert hyg["float_hits"] == 0 and hyg["do_hits"] == 0 and hyg["alloc_hits"] == 0

    h1 = sha256_file(r1)
    h2 = sha256_file(r2)
    print(f"[ORACLE] Dual-run SHA-256: run1={h1}  run2={h2}")
    assert h1 == h2, "NON-DETERMINISM DETECTED!"

    data = json.loads(r1.read_text(encoding="utf-8"))

    # C1: Verify exact Pythagorean triples + floating-point cos^{2N} & sin^2(N*theta) cross-check!
    ev = data["c1_zeno_ladder"]["classic_ev1993"]
    assert abs(ev["bomb_ifm_ppm"] - 250_000) <= 2 and abs(ev["bomb_boom_ppm"] - 500_000) <= 2
    by_n = {}
    max_z_diff = 0
    for row in data["c1_zeno_ladder"]["kwiat_zeno"]:
        by_n[row["N"]] = row
        p, q, s, N = row["p"], row["q"], row["s"], row["N"]
        assert p * p + q * q == s * s, f"Not Pythagorean at N={N}"
        th = math.atan2(q, p)
        ref_emp = int(round((math.sin(N * th) ** 2) * 1e6))
        ref_ifm = int(round(((p / s) ** (2 * N)) * 1e6))
        max_z_diff = max(max_z_diff, abs(row["empty_b_ppm"] - ref_emp), abs(row["bomb_ifm_ppm"] - ref_ifm))
        assert abs(row["total_ppm"] - 1_000_000) <= 2
    assert max_z_diff <= 2, f"Zeno ladder float diff too large: {max_z_diff}"
    assert by_n[256]["bomb_ifm_ppm"] > 990_000 and by_n[256]["bomb_boom_ppm"] < 10_000

    # C2: Minefield sweep
    mf = {row["policy"]: row for row in data["c2_minefield_sweep_512"]}
    assert mf["classical_direct"]["bombs_detonated"] == 512 and mf["classical_direct"]["bombs_ifm"] == 0
    assert mf["zeno_N256"]["bombs_detonated"] <= 15 and mf["zeno_N256"]["bombs_ifm"] >= 497

    # C3: SLAZ Chained Zeno cross-check
    max_slaz_diff = 0
    for row in data["c3_slaz_counterfactual"]["scaling"]:
        a0, b0, ab0 = ref_slaz(by_n[row["M"]], by_n[row["N"]], False)
        a1, b1, ab1 = ref_slaz(by_n[row["M"]], by_n[row["N"]], True)
        max_slaz_diff = max(
            max_slaz_diff,
            abs(row["b0_a_ppm"] - a0), abs(row["b0_b_ppm"] - b0), abs(row["b0_abort_ppm"] - ab0),
            abs(row["b1_b_ppm"] - b1), abs(row["b1_a_ppm"] - a1), abs(row["b1_abort_ppm"] - ab1),
        )
    assert max_slaz_diff <= 5, f"SLAZ diff too large: {max_slaz_diff}"
    tx = data["c3_slaz_counterfactual"]["tx64"]
    assert tx["accepted_zero_particle"] == 64 and tx["bits_correct"] >= 63

    # C4: PHYSIS living gel scar reduction
    gel = {row["policy"]: row for row in data["c4_physis_living_gel_256"]}
    assert gel["classical_direct"]["hot_scarred"] == 128
    assert gel["zeno_N256"]["classified_ok"] == 256 and gel["zeno_N256"]["hot_scarred"] <= 5

    # C5: Semi-transparent bomb curve cross-check
    max_op_diff = 0
    for row in data["c5_semitransparent_bomb_N64"]:
        ra, rboom, rb = ref_semitransparent(by_n[64], row["opacity_ppm"])
        max_op_diff = max(max_op_diff, abs(row["p_ifm_a_ppm"] - ra), abs(row["p_boom_ppm"] - rboom), abs(row["p_empty_b_ppm"] - rb))
    assert max_op_diff <= 10, f"Semi-transparent diff too large: {max_op_diff}"

    # C6: Phase-decoherence Goldilocks peak strictly at intermediate N* (beats BOTH N=4 and N=256!)
    jg = {row["N"]: row["joint_score_ppm"] for row in data["c6_phase_decoherence_goldilocks"]}
    best_n = max(jg, key=lambda k: jg[k])
    assert 4 < best_n < 256, f"Expected intermediate Goldilocks peak N*, got N*={best_n}: {jg}"

    print(f"[ORACLE] Analytical float cross-check: max_zeno_diff={max_z_diff} ppm, max_slaz_diff={max_slaz_diff} ppm, max_opacity_diff={max_op_diff} ppm | Goldilocks jitter peak N*={best_n}")
    print("[ORACLE] ALL ELITZUR-A001 INDEPENDENT CHECKS PASSED (0 mismatches, 0 floats, 0 do, 0 allocs).")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""
Independent Python Verification Oracle for CHIRALIA-A001 (Discrete Floquet Chiral Edge Wire).
Verifies:
  1. Static source hygiene on src/*.odin (0 floats, 0 `do`, 0 heap allocs).
  2. Dual-run byte-for-byte SHA-256 determinism (run1 == run2).
  3. Independent Python complex floating-point (`cmath`) cross-verification of ALL 5 Chiral & Reciprocal
     Pythagorean wave regimes on the 16x24 5x6-cratered slab (verifying Q28 fixed-point accuracy <= 5 ppm!).
  4. Quantitative invariants across all 6 confirmation crucibles.
"""

import hashlib
import json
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


def cmath_wave_sim(p: int, q: int, s: int, reciprocal: bool) -> int:
    H, W = 16, 24
    dom = [[1] * W for _ in range(H)]
    for r in range(5):
        for c in range(9, 15):
            dom[r][c] = 0
    dirs = [(0, 1), (0, -1), (-1, 0), (1, 0)] if reciprocal else [(0, 1), (-1, 0), (0, -1), (1, 0)]
    c_re, s_im = p / s, (q / s) * 1j
    psi = [[0j] * W for _ in range(H)]
    psi[0][21] = 1.0 + 0j
    for _ in range(20):
        for ph in range(4):
            nxt = [row[:] for row in psi]
            dr, dc = dirs[ph]
            for r in range(H):
                for c in range(W):
                    if ((r + c) & 1) != 0 or dom[r][c] == 0:
                        continue
                    r2, c2 = r + dr, c + dc
                    if 0 <= r2 < H and 0 <= c2 < W and dom[r2][c2] == dom[r][c]:
                        a, b = psi[r][c], psi[r2][c2]
                        nxt[r][c] = c_re * a + s_im * b
                        nxt[r2][c2] = s_im * a + c_re * b
            psi = nxt
    past = sum(abs(psi[r][c]) ** 2 for r in range(H) for c in range(0, 9))
    return int(round(past * 1_000_000.0))


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    out_dir = Path(r"C:\orraea-odin-target\chiralia-a001")
    r1 = out_dir / "chiralia_a001_run1.json"
    r2 = out_dir / "chiralia_a001_run2.json"

    hyg = check_src_hygiene(root / "src")
    print(f"[ORACLE] Source hygiene: {hyg}")
    assert hyg["float_hits"] == 0 and hyg["do_hits"] == 0 and hyg["alloc_hits"] == 0

    h1 = sha256_file(r1)
    h2 = sha256_file(r2)
    print(f"[ORACLE] Dual-run SHA-256: run1={h1}  run2={h2}")
    assert h1 == h2, "NON-DETERMINISM DETECTED!"

    data = json.loads(r1.read_text(encoding="utf-8"))
    assert data["abi"]["domain_map_bytes"] == 1024
    assert data["abi"]["wire_grid64_bytes"] == 8192
    assert data["abi"]["wave_grid_bytes"] == 16384

    # C1: Multi-crater gauntlet (Chiral 16/16 on all 4; Reciprocal 0/16 on all 3 cratered gauntlets!)
    for row in data["c1_crater_packet_gauntlet"]:
        assert row["chiral_delivered"] == 16 and row["chiral_fifo_exact"] is True and row["chiral_backscattered"] == 0
        if row["name"] != "clean_32x32":
            assert row["reciprocal_delivered"] == 0

    # C2: Bulk shield, dual-crater full duplex & 1,000-cycle exact reversal
    c2 = data["c2_shield_duplex_reversibility"]
    assert c2["edge_leaks"] == 0 and c2["bulk_1cyc_return"] is True
    assert c2["duplex_top_ok"] == 16 and c2["duplex_bot_ok"] == 16 and c2["duplex_fifo_exact"] is True
    assert c2["rev1000_exact"] is True

    # C3: Programmable interior domain-wall superhighways
    c3 = data["c3_interior_domain_walls"]
    assert c3["crater_lane_pos_delivered"] == 16 and c3["crater_lane_neg_delivered"] == 16
    assert c3["sbend_lane_pos_delivered"] == 16 and c3["sbend_lane_neg_delivered"] == 16

    # C4: Percolation cutoff (d <= 14: 8/8 delivered; d == 16: 0/8 delivered & 8/8 U-turn backscatter!)
    perc = {row["depth"]: row for row in data["c4_percolation_cutoff_h16"]}
    for d in (0, 2, 4, 6, 8, 10, 12, 14):
        assert perc[d]["delivered"] == 8 and perc[d]["fifo_exact"] is True and perc[d]["uturn_backscattered"] == 0
    assert perc[16]["delivered"] == 0 and perc[16]["uturn_backscattered"] == 8

    # C5: Cross-verify ALL 5 Chiral + 5 Reciprocal Q28 wave regimes against textbook Python cmath!
    max_diff = 0
    for row in data["c5_pythagorean_wave_crater"]:
        ref_c = cmath_wave_sim(row["p"], row["q"], row["s"], False)
        ref_r = cmath_wave_sim(row["p"], row["q"], row["s"], True)
        dc = abs(row["chiral_past_ppm"] - ref_c)
        dr = abs(row["recip_past_ppm"] - ref_r)
        max_diff = max(max_diff, dc, dr)
        assert dc <= 5 and dr <= 5, f"Wave mismatch for {row['bond']}: dc={dc} dr={dr}"
        assert abs(row["chiral_norm_ppm"] - 1_000_000) <= 2
        assert abs(row["recip_norm_ppm"] - 1_000_000) <= 2
        if row["bond"] in ("0_1_1", "5_12_13", "3_4_5"):
            assert row["chiral_past_ppm"] > row["recip_past_ppm"]
    print(f"[ORACLE] Textbook cmath 10-regime wave cross-check: max_diff={max_diff} ppm (<= 5 ppm PASS!)")

    # C6: Z_4 Anderson disorder survival
    dis = {row["bond"]: row for row in data["c6_anderson_z4_disorder"]}
    assert dis["0_1_1"]["chiral_min_past_ppm"] == 1_000_000
    assert dis["5_12_13"]["chiral_mean_past_ppm"] > dis["5_12_13"]["recip_mean_past_ppm"]

    print("[ORACLE] ALL CHIRALIA-A001 INDEPENDENT CHECKS PASSED (0 mismatches, 0 floats, 0 do, 0 allocs).")
    return 0


if __name__ == "__main__":
    sys.exit(main())

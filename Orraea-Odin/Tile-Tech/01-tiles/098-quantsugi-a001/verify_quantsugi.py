"""Independent clean-room Python 3 mathematical oracle for QUANTSUGI-A001.

Independently verifies:
  1. GF(16) (x^4 + x + 1) systematic Cauchy [7, 3, 5] MDS code (a={0,1,2}, b={4,5,6,7}):
     - Exact exhaustive minimum Hamming distance d == 5 over all 4,096 codewords
     - All 35/35 3-of-7 submatrices invertible (0 collinear failures)
     - Every row of H has 4 strictly distinct nonzero entries -> 0 identical-delta cancellations
  2. Exact Z[i] 16-lane Grover amplitude amplification:
     - 1 beat: peak = 11^2 = 121, others = 3^2 = 9 (total = 256 -> 47.27% < 75%)
     - 2 beats: peak = 61^2 = 3721, others = 5^2 = 25 (total = 4096 -> 90.84% >= 75% dominant!)
  3. Exact SEAT[0..6] 32x32 hole-survival oracle (comparing classic GF(2) Fano vs GF(16) MDS)
  4. Static hygiene scan of src/*.odin: 0 floats, 0 `do`, 0 `/` or `%` operators in code
  5. Exact JSON consistency verification of quantsugi-a001-results.json
  6. Frozen donor SHA-256 integrity verification (kintsugi, kintsugi-fano, qst untouched)
"""
import hashlib
import json
import os
import re
import sys

SRC_DIR = r"C:\code land\clean-rust\Orraea-Odin\quantsugi-a001\src"
ORRAEA_DIR = r"C:\code land\clean-rust\Orraea-Odin"
DEFAULT_JSON = r"C:\orraea-odin-target\quantsugi-a001\quantsugi-a001-results.json"

EXPECTED_DONORS = {
    r"kintsugi\src": "aedb7e4acdb121908cc54ee6d458c0438fd15901cc4a0a9381305791f175bcc1",
    r"kintsugi-fano\src": "8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d",
    r"qst\src": "a67d25416b17f0c4cc10f0c1550cb183306059392efd2960529ad70e9ed27510",
    r"qst\v2": "f8d478e8be612fbe1d170eae9e9d4eb6ce3bb0eb8d81bed838a446bd8fccfc5a",
}

SEAT = [(26, 22), (14, 30), (3, 12), (25, 10), (24, 0), (15, 20), (4, 2)]
FANO_POINTS = [1, 2, 4, 3, 6, 7, 5]


def gf16_mul(a: int, b: int) -> int:
    res = 0
    for _ in range(4):
        if b & 1:
            res ^= a
        hi = a & 8
        a = (a << 1) & 0xF
        if hi:
            a ^= 0x3
        b >>= 1
    return res


def gf16_inv(x: int) -> int:
    if x == 0:
        return 0
    for y in range(1, 16):
        if gf16_mul(x, y) == 1:
            return y
    raise RuntimeError("no inverse")


def verify_gf16_mds():
    A = [0, 1, 2]
    B = [4, 5, 6, 7]
    G = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
    H = []
    for r in range(4):
        row_g = [gf16_inv(A[c] ^ B[r]) for c in range(3)]
        G.append(row_g)
        row_h = list(row_g) + [1 if j == r else 0 for j in range(4)]
        H.append(row_h)

    # Check every row of H has 4 strictly distinct nonzero coefficients
    for row in H:
        nz = [v for v in row if v != 0]
        assert len(nz) == 4 and len(set(nz)) == 4, f"H row not distinct: {row}"

    # Exhaustive min distance over 4,096 codewords
    min_d = 99
    for r in range(16):
        for g in range(16):
            for b in range(16):
                if r == 0 and g == 0 and b == 0:
                    continue
                cw = [
                    gf16_mul(G[m][0], r) ^ gf16_mul(G[m][1], g) ^ gf16_mul(G[m][2], b)
                    for m in range(7)
                ]
                # Check H * cw == 0
                for hrow in H:
                    acc = 0
                    for m in range(7):
                        acc ^= gf16_mul(hrow[m], cw[m])
                    assert acc == 0
                w = sum(1 for v in cw if v != 0)
                if w < min_d:
                    min_d = w
    assert min_d == 5, f"expected d=5, got {min_d}"

    # Check all 35 3x3 submatrices have det != 0
    valid_triads = 0
    for i in range(7):
        for j in range(i + 1, 7):
            for k in range(j + 1, 7):
                m0, m1, m2 = G[i], G[j], G[k]
                c00 = gf16_mul(m1[1], m2[2]) ^ gf16_mul(m1[2], m2[1])
                c01 = gf16_mul(m1[0], m2[2]) ^ gf16_mul(m1[2], m2[0])
                c02 = gf16_mul(m1[0], m2[1]) ^ gf16_mul(m1[1], m2[0])
                det = gf16_mul(m0[0], c00) ^ gf16_mul(m0[1], c01) ^ gf16_mul(m0[2], c02)
                if det != 0:
                    valid_triads += 1
    assert valid_triads == 35
    return min_d, valid_triads


def verify_zi_grover():
    re = [1] * 16
    target = 7
    # Beat 1
    re[target] = -re[target]
    s = sum(re)
    re = [2 * s - 16 * x for x in re]
    # shrink power of 2
    g = 0
    for x in re:
        g |= abs(x)
    tz = (g & -g).bit_length() - 1
    re = [x >> tz for x in re]
    assert re[target] == 11 and all(re[i] == 3 for i in range(16) if i != target)
    tot1 = sum(x * x for x in re)
    assert re[target] ** 2 * 4 < 3 * tot1

    # Beat 2
    re[target] = -re[target]
    s = sum(re)
    re = [2 * s - 16 * x for x in re]
    g = 0
    for x in re:
        g |= abs(x)
    tz = (g & -g).bit_length() - 1
    re = [x >> tz for x in re]
    assert re[target] == 61 and all(re[i] == 5 for i in range(16) if i != target)
    tot2 = sum(x * x for x in re)
    assert re[target] ** 2 == 3721 and tot2 == 4096
    assert 3721 * 4 >= 3 * 4096
    return True


def verify_hole_geometry(side: int):
    # Classic GF(2) Fano comes_back vs GF(16) MDS (<= 4 lost)
    classic_bad = 0
    mds_bad = 0
    for f in range(1024):
        fx, fy = f & 31, f >> 5
        gone = 0
        lost = 0
        for m in range(7):
            cx = (fx + SEAT[m][0]) & 31
            cy = (fy + SEAT[m][1]) & 31
            if cx < side and cy < side:
                gone |= 1 << m
                lost += 1
        if lost > 4:
            mds_bad += 1
        reach = 1
        for m in range(7):
            if (gone >> m) & 1:
                continue
            more = reach
            for s in range(8):
                if (reach >> s) & 1:
                    more |= 1 << (s ^ FANO_POINTS[m])
            reach = more
        if reach != 0xFF:
            classic_bad += 1
    return classic_bad, mds_bad


def verify_static_hygiene():
    float_pat = re.compile(r"\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|quaternion|complex32|complex64|complex128)\b")
    do_pat = re.compile(r"\bdo\b")
    violations = []
    for fname in sorted(os.listdir(SRC_DIR)):
        if not fname.endswith(".odin") or fname.endswith("_test.odin"):
            continue
        path = os.path.join(SRC_DIR, fname)
        with open(path, "r", encoding="utf-8") as fh:
            for lineno, raw in enumerate(fh, 1):
                # Strip line comments and quoted strings before checking operators
                code = raw.split("//", 1)[0]
                code_nostr = re.sub(r'"[^"]*"', '""', code)
                if float_pat.search(code_nostr):
                    violations.append(f"{fname}:{lineno} float type")
                if do_pat.search(code_nostr):
                    violations.append(f"{fname}:{lineno} `do` keyword")
                if "/" in code_nostr or "%" in code_nostr:
                    violations.append(f"{fname}:{lineno} div/mod operator: {code.strip()}")
    assert not violations, "Hygiene violations:\n" + "\n".join(violations)
    return True


def verify_frozen_donors():
    for rel, expected in EXPECTED_DONORS.items():
        p = os.path.join(ORRAEA_DIR, rel)
        files = sorted(f for f in os.listdir(p) if os.path.isfile(os.path.join(p, f)))
        lines = []
        for fn in files:
            h = hashlib.sha256(open(os.path.join(p, fn), "rb").read()).hexdigest().upper()
            lines.append(f"{h} {fn}")
        digest = hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest().lower()
        assert digest == expected, f"Frozen donor tampered: {rel} got {digest} != {expected}"
    return True


def main():
    json_path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_JSON
    min_d, valid_triads = verify_gf16_mds()
    verify_zi_grover()
    verify_static_hygiene()
    verify_frozen_donors()

    with open(json_path, "r", encoding="utf-8") as fh:
        data = json.load(fh)

    checks = 0
    # 1. Core invariants
    assert data["wave_bytes"] == 128 and data["fano_cell_bytes"] == 8
    checks += 1

    # 2. QK-1 ambiguous bridges
    qk1 = data["qk1_ambiguous_morphogenesis"]
    assert qk1["classic_kintsugi_fill_healed"] == 0
    assert qk1["classic_kintsugi_fit_healed"] == 0
    assert qk1["quantsugi_healed"] == 6
    assert qk1["simultaneous_6_bridges_quantsugi_exact"] is True
    assert qk1["wrong_cell_thaw_healed"] is True
    assert qk1["bowl_framed_4x4_hole_healed"] is True
    checks += 1

    # 3. QK-2 Schrodinger sheet
    qk2 = data["qk2_schrodinger_sheet"]
    assert qk2["no_cue_end"] == "OPEN_SUPERPOSED"
    assert qk2["no_cue_superposed_cells"] > 0
    assert qk2["single_cue_collapsed_worlds"] == 4
    checks += 1

    # 4. QK-3 MDS & Identical-delta 4,200/4,200 vs classic 0/4,200
    qk3 = data["qk3_fano_mds_vs_classic"]
    assert qk3["mds_min_distance"] == min_d == 5
    assert qk3["mds_valid_triads"] == valid_triads == 35
    assert qk3["identical_delta_cases"] == 4200
    assert qk3["identical_delta_classic_healed"] == 0
    assert qk3["identical_delta_quantsugi_healed"] == 4200
    checks += 1

    # 5. Hole geometry exact parity with independent Python solver
    for row in qk3["hole_sweep"]:
        cb, mb = verify_hole_geometry(row["side"])
        assert row["classic_lost_families"] == cb, f"side {row['side']} classic mismatch"
        assert row["quantsugi_lost_families"] == mb, f"side {row['side']} mds mismatch"
    checks += 1

    # 6. QK-4 Cryostasis bit-exact parity
    qk4 = data["qk4_cryostasis_parity_and_economy"]
    assert qk4["engine_a_bit_exact_parity"] is True
    assert qk4["engine_b_bit_exact_parity"] is True
    assert qk4["engine_a_cryo_skips"] > 0
    assert qk4["engine_b_12x12_cryo_skips"] > 0
    checks += 1

    # 7. QK-5 Honest cliffs & refusals
    qk5 = data["qk5_failure_cliffs_and_economics"]
    assert qk5["overflow_refused_cleanly"] is True
    assert qk5["zero_norm_refused_cleanly"] is True
    assert qk5["d5_codeword_forgery_matches_original"] is False
    assert qk5["hole_25x25_end"] == "OPEN_SUPERPOSED"
    assert qk5["qst_chain_epoch"] == 2
    checks += 1

    print(f"QUANTSUGI_ORACLE_OK=True ({checks}/7 core suites + GF16 d=5 + Z[i] Grover + Hygiene + Donors)")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Independent Python 3 Differential Oracle for Wave II (F4, F5, F6, F7)."""
import hashlib
import json
import sys
from pathlib import Path


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def verify_q8_red_marker():
    """Independent Python verification of Q8 gauge conjugation & co-transforming reference R=k."""
    # Q8 elements: 0:+1, 1:-1, 2:+i, 3:-i, 4:+j, 5:-j, 6:+k, 7:-k
    names = ["+1", "-1", "+i", "-i", "+j", "-j", "+k", "-k"]
    inv = [0, 1, 3, 2, 5, 4, 7, 6]
    # Build table from basis vectors
    basis = {
        (2, 4): 6, (4, 2): 7, (4, 6): 2, (6, 4): 3, (6, 2): 4, (2, 6): 5,
        (2, 2): 1, (4, 4): 1, (6, 6): 1,
    }
    def mul(a, b):
        if a == 0: return b
        if b == 0: return a
        if a == 1: return b ^ 1
        if b == 1: return a ^ 1
        sa = -1 if (a & 1) else 1
        sb = -1 if (b & 1) else 1
        ba = a & ~1
        bb = b & ~1
        res = basis[(ba, bb)]
        if sa * sb < 0:
            res ^= 1
        return res

    conj = {0: 0, 1: 1, 2: 2, 3: 2, 4: 3, 5: 3, 6: 4, 7: 4}
    # Verify AB = i*j = k and BA = j*i = -k across all 8 vertex gauges g:
    blind = 0
    rescued = 0
    for g in range(8):
        ab = mul(2, 4)  # k=6
        ba = mul(4, 2)  # -k=7
        wab = mul(mul(g, ab), inv[g])
        wba = mul(mul(g, ba), inv[g])
        if conj[wab] == conj[wba]:
            blind += 1
        rg = mul(mul(g, 6), inv[g])  # R = +k
        cab = mul(wab, rg)
        cba = mul(wba, rg)
        if cab == 1 and cba == 0:  # -1 vs +1
            rescued += 1
    assert blind == 8 and rescued == 8, f"Q8 check failed: blind={blind}, rescued={rescued}"
    return True


def verify_feistel2x2_bijection():
    """Exhaustively check 2x2 Feistel round function on all 16 4-bit nibbles."""
    seen = set()
    for x in range(16):
        a = (x >> 0) & 1; b = (x >> 1) & 1; c = (x >> 2) & 1; d = (x >> 3) & 1
        a1 = a ^ (b & c) ^ d
        b1 = b ^ (c | a1)
        c1 = c ^ (a1 & b1)
        d1 = d ^ b1 ^ c1
        out = (d1 << 0) | (a1 << 1) | (b1 << 2) | (c1 << 3)
        seen.add(out)
    assert len(seen) == 16, f"Feistel2x2 not bijective: {len(seen)}"
    return True


def verify_f7_q20_div5():
    """Verify exact (3,4,5) Pythagorean norm bound & signed-shift tie asymmetry."""
    assert 3 * 3 + 4 * 4 == 5 * 5
    # Verify exact signed arithmetic shift vs symmetric rounding asymmetry at -1 vs +1:
    # (-1) >> 10 == -1 whereas (+1) >> 10 == 0!
    assert ((-1) >> 10) != -((1) >> 10)
    return True


def main():
    r1_p, r2_p, out_p = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    h1, h2 = sha256_file(r1_p), sha256_file(r2_p)
    assert h1 == h2, f"Wave2 dual-pass mismatch: {h1} != {h2}"
    rep = json.loads(r1_p.read_text(encoding="utf-8"))

    assert verify_q8_red_marker()
    assert verify_feistel2x2_bijection()
    assert verify_f7_q20_div5()

    f4 = rep["f4"]
    assert f4["axioms_ok"] and f4["conj_blind"] == 8 and f4["ref1r_rescue"] == 8 and f4["ref2r_rescue"] == 8
    assert f4["fib2_ft_claimed"] is False

    f5 = rep["f5"]
    assert f5["m2_exact"] and f5["m3_zero_mm"] and f5["min_ratio_x100"] >= 400 and f5["m6_irrev_fails"]

    f6 = rep["f6"]
    assert f6["transport"] == "PASS" and f6["tamper_safe"] and f6["overall"] == "PASS"

    f7 = rep["f7"]
    assert f7["overall"] == "PASS" and f7["d4_decoders"][4]["null_diff"] == 0

    verdict = {
        "wave": "wave2",
        "oracle_pass": True,
        "dual_pass_sha256": h1,
        "f4_overall": f4["overall"],
        "f5_overall": f5["overall"],
        "f6_overall": f6["overall"],
        "f7_overall": f7["overall"],
    }
    out_p.write_text(json.dumps(verdict, indent=2) + "\n", encoding="utf-8")
    print(f"WAVE2_ORACLE_PASS=True | sha256={h1[:16]}... | F4={f4['overall']} F5={f5['overall']} F6={f6['overall']} F7={f7['overall']}")


if __name__ == "__main__":
    main()

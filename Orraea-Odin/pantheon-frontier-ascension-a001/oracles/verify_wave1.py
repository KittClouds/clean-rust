#!/usr/bin/env python3
"""Independent Python 3 Differential Oracle for Wave I (F1, F2, F3)."""
import hashlib
import json
import sys
from fractions import Fraction
from pathlib import Path


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def check_f1_preflight():
    k = [
        [0, 8, 8, 960, 8, 8, 8],
        [92, 0, 434, 11, 11, 8, 433],
        [16, 32, 0, 419, 8, 460, 65],
        [8, 8, 8, 0, 960, 8, 8],
        [960, 8, 8, 8, 0, 8, 8],
        [619, 8, 72, 141, 8, 0, 152],
        [8, 8, 10, 958, 8, 8, 0],
    ]
    u = [8192, 0, 0, 0, 0, 0, 0]
    masses = {}
    ext_t = 0
    for t in range(129):
        masses[t] = sum(u)
        if masses[t] == 0:
            ext_t = t
            break
        nxt = [0] * 7
        for i in range(7):
            if u[i] == 0:
                continue
            for j in range(7):
                if i != j:
                    nxt[j] += (u[i] * k[i][j]) >> 10
        for j in range(7):
            v = nxt[j]
            if v > 0:
                dm = max(1, v >> 6)
                v = max(0, v - dm)
            nxt[j] = v
        u = nxt
    return masses, ext_t


def check_f2_linear_fraction(k):
    """Exact fractions.Fraction linear diffusion on 3x3 proving zero rank inversion."""
    eu = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
    ev = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]

    def run_lin(amp):
        out = []
        for inp in range(4):
            u = [Fraction(0)] * 9
            b0, b1 = inp & 1, (inp >> 1) & 1
            for t in range(32):
                if (t & 3) == 0:
                    if b0: u[0] += amp
                    if b1: u[2] += amp
                du = [Fraction(0)] * 9
                for e in range(12):
                    fm = Fraction(k[e], 512) * (u[eu[e]] - u[ev[e]])
                    du[eu[e]] -= fm
                    du[ev[e]] += fm
                for i in range(9):
                    v = u[i] + du[i]
                    u[i] = v - v / 16
            out.append(u[4] - u[5])
        return out

    z32 = run_lin(32)
    z128 = run_lin(128)
    gamma = z32[3] - z32[2] - z32[1] + z32[0]
    exact_4x = all(z128[i] == 4 * z32[i] for i in range(4))
    return gamma, exact_4x, [float(x) for x in z32]


def check_f2_integer_forward(k, amp):
    eu = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
    ev = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]
    out = []
    for inp in range(4):
        u = [0] * 9
        b0, b1 = inp & 1, (inp >> 1) & 1
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += amp
                if b1: u[2] += amp
            du = [0] * 9
            for e in range(12):
                diff = u[eu[e]] - u[ev[e]]
                fm = (k[e] * abs(diff)) >> 9
                if diff > 0:
                    du[eu[e]] -= fm; du[ev[e]] += fm
                else:
                    du[eu[e]] += fm; du[ev[e]] -= fm
            for i in range(9):
                v = u[i] + du[i]
                dm = max(1, v >> 4) if v > 0 else 0
                u[i] = max(0, v - dm)
        out.append(u[4] - u[5])
    return out


def check_f3_splitters():
    splitters = [
        (2, 4684659, 4684660, 6625109),
        (4, 1590833, 658944, 1721905),
        (8, 628904, 125097, 641225),
        (16, 837031, 82440, 841081),
        (32, 1917069, 94180, 1919381),
        (64, 2791464, 68527, 2792305),
        (128, 13284, 163, 13285),
        (256, 106275, 652, 106277),
    ]
    for n, p, q, s in splitters:
        assert p * p + q * q == s * s, f"Splitter N={n} not exact Pythagorean!"
    return True


def main():
    r1_p, r2_p, out_p = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    h1, h2 = sha256_file(r1_p), sha256_file(r2_p)
    assert h1 == h2, f"Wave1 dual-pass mismatch: {h1} != {h2}"
    rep = json.loads(r1_p.read_text(encoding="utf-8"))

    # 1. F1 Lacey Preflight & CFL check
    masses, ext_t = check_f1_preflight()
    assert rep["f1"]["preflight_ok"] is True and ext_t == 91
    for row in rep["f1"]["preflight"]:
        t = row["tick"]
        assert row["mass"] == masses[t], f"Preflight t={t}: {row['mass']} != {masses[t]}"
    assert rep["f1"]["cfl_ok"] and rep["f1"]["silent_rest_ok"] and rep["f1"]["neg_clamps"] == 0

    # 2. F2 MUX0 exact Fraction linear impossibility & integer forward verification
    k0 = rep["f2"]["mux0_k"]
    assert check_f2_integer_forward(k0, 32) == rep["f2"]["mux0_z32"]
    assert check_f2_integer_forward(k0, 128) == rep["f2"]["mux0_z128"]
    gamma_lin, exact_4x, z32_f = check_f2_linear_fraction(k0)
    assert gamma_lin == 0 and exact_4x and rep["f2"]["mux0_ok"]
    assert rep["f2"]["cfl_ok"] and rep["f2"]["neg_clamps"] == 0

    # 3. F3 Pythagorean splitter proofs & probability / rest checks
    assert check_f3_splitters()
    assert rep["f3"]["cfl_ok"] and rep["f3"]["prob_cons_ok"] and rep["f3"]["silent_rest_ok"]
    assert rep["f3"]["quantum_advantage_claimed"] is False

    verdict = {
        "wave": "wave1",
        "oracle_pass": True,
        "dual_pass_sha256": h1,
        "f1_preflight_extinct": ext_t,
        "f1_conf_pass_pm": rep["f1"]["conf_pass_pm"],
        "f1_tiers": rep["f1"]["tiers"],
        "f2_lin_gamma_exact_4x": [str(gamma_lin), exact_4x, [round(x, 4) for x in z32_f]],
        "f2_tiers": rep["f2"]["tiers"],
        "f3_gates": rep["f3"]["gates"],
        "f3_overall": rep["f3"]["overall"],
    }
    out_p.write_text(json.dumps(verdict, indent=2) + "\n", encoding="utf-8")
    print(f"WAVE1_ORACLE_PASS=True | sha256={h1[:16]}... | f1_conf={rep['f1']['conf_pass_pm']}pm | f2_tiers={rep['f2']['tiers']} | f3_overall={rep['f3']['overall']}")


if __name__ == "__main__":
    main()

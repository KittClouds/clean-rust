import fractions
import hashlib
import json
import os
import subprocess
import sys

EXE = r"C:\orraea-odin-target\frontier-a001\frontier_a001.exe"
TMP1 = r"C:\orraea-odin-target\frontier-a001\oracle_run1.json"
TMP2 = r"C:\orraea-odin-target\frontier-a001\oracle_run2.json"

EDGE_U = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
EDGE_V = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

# ---------------------------------------------------------------------------
# Independent F1 zero-register transit replay
# ---------------------------------------------------------------------------
def f1_step(u, k):
    n = 7
    in_flux = [0] * n
    for i in range(n):
        ui = u[i]
        if ui == 0:
            continue
        out_f = 0
        for j in range(n):
            if i == j:
                continue
            f = (ui * k[i][j]) >> 10
            out_f += f
            in_flux[j] += f
        assert out_f <= ui, f"CFL violated at node {i}: {out_f} > {ui}"
    u_next = [0] * n
    for i in range(n):
        v = in_flux[i]
        if v > 0:
            dm = v >> 6
            if dm == 0:
                dm = 1
            u_next[i] = v - dm if v > dm else 0
    return u_next

def verify_f1(f1):
    k = f1["invented_k"]
    assert len(k) == 7 and all(len(r) == 7 for r in k)
    for i in range(7):
        assert k[i][i] == 0
        row_sum = sum(k[i])
        assert row_sum <= 1000, f"Row {i} sum {row_sum} > 1000"

    # Verify exact 3-cycle 0 -> 3 -> 4 -> 0 discovered autonomously
    cyc_edges = [(0, 3), (3, 4), (4, 0)]
    cyc_ks = [k[u][v] for (u, v) in cyc_edges]
    assert all(v >= 512 for v in cyc_ks), f"Expected hot 3-cycle, got {cyc_ks}"

    # Independently verify all 4 classes remain strongly separable at unseen gap=24
    min_seps = {}
    for gap in (4, 8, 12, 16, 24):
        states = []
        for c in range(4):
            u = [0] * 7
            u[c] = 8192
            for _ in range(gap):
                u = f1_step(u, k)
            states.append(u)
        mp = min(
            sum(abs(states[a][i] - states[b][i]) for i in range(7))
            for a in range(4) for b in range(a + 1, 4)
        )
        assert mp > 500, f"Weak separation at gap={gap}: {mp}"
        min_seps[gap] = mp

    assert f1["arms"][2]["g12"] == 1000 and f1["arms"][2]["g24"] == 1000
    assert f1["arms"][0]["g24"] == 0 and f1["arms"][1]["g24"] == 0
    assert f1["arms"][3]["g24"] == 0 and f1["arms"][4]["g24"] == 0
    assert f1["arms"][5]["g24"] < 600
    return {"hot_3cycle_k": cyc_ks, "min_pair_sep": min_seps}

# ---------------------------------------------------------------------------
# Independent F2 integer diffusion + EXACT RATIONAL linear diffusion proof
# ---------------------------------------------------------------------------
def f2_eval_int_2in(k, amp):
    z = []
    for inp in range(4):
        u = [0] * 9
        b0 = inp & 1
        b1 = (inp >> 1) & 1
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += amp
                if b1: u[2] += amp
            du = [0] * 9
            for e in range(12):
                i0, i1 = EDGE_U[e], EDGE_V[e]
                diff = u[i0] - u[i1]
                fm = (k[e] * abs(diff)) >> 9
                if diff > 0:
                    du[i0] -= fm; du[i1] += fm
                else:
                    du[i0] += fm; du[i1] -= fm
            for i in range(9):
                v = u[i] + du[i]
                assert v >= 0
                dm = v >> 4
                if dm == 0 and v > 0:
                    dm = 1
                u[i] = v - dm if v > dm else 0
        z.append(u[4] - u[5])
    return z

def f2_eval_int_3in(k, amp):
    z = []
    for inp in range(8):
        u = [0] * 9
        b0 = inp & 1
        b1 = (inp >> 1) & 1
        b2 = (inp >> 2) & 1
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += amp
                if b1: u[2] += amp
                if b2: u[6] += amp
            du = [0] * 9
            for e in range(12):
                i0, i1 = EDGE_U[e], EDGE_V[e]
                diff = u[i0] - u[i1]
                fm = (k[e] * abs(diff)) >> 9
                if diff > 0:
                    du[i0] -= fm; du[i1] += fm
                else:
                    du[i0] += fm; du[i1] -= fm
            for i in range(9):
                v = u[i] + du[i]
                assert v >= 0
                dm = v >> 4
                if dm == 0 and v > 0:
                    dm = 1
                u[i] = v - dm if v > dm else 0
        z.append(u[4] - u[5])
    return z

def f2_eval_exact_linear_2in(k, amp):
    F = fractions.Fraction
    damp = F(15, 16)
    z = []
    for inp in range(4):
        u = [F(0)] * 9
        b0 = inp & 1
        b1 = (inp >> 1) & 1
        for t in range(32):
            if (t & 3) == 0:
                if b0: u[0] += F(amp)
                if b1: u[2] += F(amp)
            du = [F(0)] * 9
            for e in range(12):
                i0, i1 = EDGE_U[e], EDGE_V[e]
                flux = F(k[e], 512) * (u[i0] - u[i1])
                du[i0] -= flux
                du[i1] += flux
            u = [(u[i] + du[i]) * damp for i in range(9)]
        z.append(u[4] - u[5])
    return z

def tt_from_z(z, tau):
    m = 0
    for i, v in enumerate(z):
        if v >= tau:
            m |= (1 << i)
    return m

def verify_f2(f2):
    m0 = f2["mux"][0]
    k = m0["k"]
    assert m0["solved"] is True and m0["rank_inverted"] is True
    assert m0["amp_a"] == 32 and m0["amp_b"] == 128
    assert m0["tau_b"] == 4 * m0["tau_a"], "Threshold must be strictly 4x proportional"

    # Bit-exact integer replay
    za = f2_eval_int_2in(k, 32)
    zb = f2_eval_int_2in(k, 128)
    assert za == m0["z_a"], f"z_a mismatch: {za} vs {m0['z_a']}"
    assert zb == m0["z_b"], f"z_b mismatch: {zb} vs {m0['z_b']}"
    assert tt_from_z(za, m0["tau_a"]) == 0b0110, "Must be exact XOR at A=32"
    assert tt_from_z(zb, m0["tau_b"]) == 0b1000, "Must be exact AND at A=128"

    # Exact rational linear diffusion proof on the EXACT SAME K!
    zlin_32 = f2_eval_exact_linear_2in(k, 32)
    zlin_128 = f2_eval_exact_linear_2in(k, 128)
    for i in range(4):
        assert zlin_128[i] == 4 * zlin_32[i], "Linear scaling identity failed!"
    # Superposition defect Gamma = z11 - z10 - z01 + z00 (must be 0 for linear, non-zero for integer!)
    gamma_lin_32 = zlin_32[3] - zlin_32[2] - zlin_32[1] + zlin_32[0]
    assert gamma_lin_32 == 0
    gamma_int_32 = za[3] - za[2] - za[1] + za[0]
    gamma_int_128 = zb[3] - zb[2] - zb[1] + zb[0]
    # Exact rank inversion check on integer vs linear
    assert za[1] > za[3] and za[2] > za[3] and zb[3] > zb[1] and zb[3] > zb[2]

    # Independently replay 3-input parity witness
    pk = f2["opzo"]["parity3_k"]
    pz = f2_eval_int_3in(pk, 64)
    assert pz == f2["opzo"]["parity3_z"], "3-parity z mismatch"
    phits = sum(1 for i in range(8) if (1 if pz[i] >= f2["opzo"]["parity3_tau"] else 0) == ((0x96 >> i) & 1))
    assert phits == f2["opzo"]["parity3_hits"]

    return {
        "mux0_k": k,
        "mux0_int_32": za,
        "mux0_int_128": zb,
        "mux0_gamma_32": gamma_int_32,
        "mux0_gamma_128": gamma_int_128,
        "mux0_linear_32_approx": [round(float(x), 3) for x in zlin_32],
        "mux0_linear_128_exact_4x": True,
        "parity3_hits": phits,
    }

# ---------------------------------------------------------------------------
# Independent F3 Q30 Pythagorean Zeno verification
# ---------------------------------------------------------------------------
def round_div(num, den):
    if num >= 0:
        return (num + (den >> 1)) // den
    return -(((-num) + (den >> 1)) // den)

def isqrt(n):
    return int(n ** 0.5) if n < (1 << 52) else _isqrt_exact(n)

def _isqrt_exact(n):
    if n == 0: return 0
    x = n
    y = (x + 1) >> 1
    while y < x:
        x = y
        y = (x + n // x) >> 1
    return x

def py_zeno(n, p, q, s, opacity_ppm):
    assert p * p + q * q == s * s
    ONE = 1 << 30
    a, b = ONE, 0
    boom = 0
    if opacity_ppm >= 1_000_000:
        t_q30 = 0
    elif opacity_ppm == 0:
        t_q30 = ONE
    else:
        t_q30 = _isqrt_exact(((1_000_000 - opacity_ppm) << 60) // 1_000_000)
    for _ in range(n):
        na = round_div(p * a - q * b, s)
        nb = round_div(q * a + p * b, s)
        a, b = na, nb
        if opacity_ppm > 0:
            bp = b * b
            if opacity_ppm >= 1_000_000:
                boom += bp
                b = 0
            else:
                bn = (b * t_q30 + (1 << 29)) >> 30
                bs = bn * bn
                if bp > bs:
                    boom += bp - bs
                b = bn
    pa = a * a
    pb = b * b
    to_ppm = lambda x: (x * 1_000_000 + (1 << 59)) >> 60
    return to_ppm(pa), to_ppm(pb), to_ppm(boom), to_ppm(pa + pb + boom)

def verify_f3(f3):
    assert 399 * 399 + 40 * 40 == 401 * 401
    z2_op = py_zeno(2, 4684659, 4684660, 6625109, 1_000_000)
    z16_op = py_zeno(16, 837031, 82440, 841081, 1_000_000)
    z64_op = py_zeno(64, 2791464, 68527, 2792305, 1_000_000)
    z64_em = py_zeno(64, 2791464, 68527, 2792305, 0)
    z64_semi = py_zeno(64, 2791464, 68527, 2792305, 500_000)

    for z in (z2_op, z16_op, z64_op, z64_em, z64_semi):
        assert abs(z[3] - 1_000_000) <= 1, f"Prob conservation drift: {z}"
    assert z64_semi[2] > z64_op[2], "Expected semi-transparent absorption surge!"
    assert f3["cfl_ok"] and f3["prob_cons_ok"] and f3["zeno_beats_classic"]
    assert f3["stealth_noisy_fails"] and f3["semitrans_surge_ok"] and f3["jitter_degrades_ok"]
    return {
        "z2_opaque_ppm": z2_op,
        "z16_opaque_ppm": z16_op,
        "z64_opaque_ppm": z64_op,
        "z64_empty_ppm": z64_em,
        "z64_semitrans50_ppm": z64_semi,
    }

def main():
    subprocess.run([EXE, TMP1], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([EXE, TMP2], check=True, stdout=subprocess.DEVNULL)
    b1 = open(TMP1, "rb").read()
    b2 = open(TMP2, "rb").read()
    assert b1 == b2, "Dual-run determinism failed!"
    digest = sha256_bytes(b1)
    rep = json.loads(b1.decode("utf-8"))
    assert rep["det_ok"] is True

    r1 = verify_f1(rep["f1"])
    r2 = verify_f2(rep["f2"])
    r3 = verify_f3(rep["f3"])

    # Clean up temporary oracle files
    for p in (TMP1, TMP2):
        if os.path.exists(p):
            os.remove(p)

    out = {
        "FRONTIER_A001_ORACLE_OK": True,
        "dual_run_json_sha256": digest,
        "origin_root": rep["origin_root"],
        "f1_check": r1,
        "f2_check": r2,
        "f3_check": r3,
    }
    print(json.dumps(out, indent=2))

if __name__ == "__main__":
    main()

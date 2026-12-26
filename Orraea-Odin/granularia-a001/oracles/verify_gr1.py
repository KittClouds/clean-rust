from fractions import Fraction
import json, sys

EDGE_U = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
EDGE_V = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]

def eval_int_scalar(k, amp, ticks=32, op=4, om=5):
    z = []
    for inp in range(4):
        u = [0] * 9
        b0, b1 = inp & 1, (inp >> 1) & 1
        for t in range(ticks):
            if (t & 3) == 0:
                if b0: u[0] += amp
                if b1: u[2] += amp
            du = [0] * 9
            for e in range(12):
                i0, i1 = EDGE_U[e], EDGE_V[e]
                diff = u[i0] - u[i1]
                ad = -diff if diff < 0 else diff
                fm = (k[e] * ad) >> 9
                if diff > 0: du[i0] -= fm; du[i1] += fm
                else:        du[i0] += fm; du[i1] -= fm
            for i in range(9):
                uv = max(0, u[i] + du[i])
                dm = uv >> 4
                if dm == 0 and uv > 0: dm = 1
                u[i] = uv - dm if uv > dm else 0
        z.append(u[op] - u[om])
    return z

def eval_exact_rational(k, amp, ticks=32, op=4, om=5):
    z = []
    for inp in range(4):
        u = [Fraction(0)] * 9
        b0, b1 = inp & 1, (inp >> 1) & 1
        for t in range(ticks):
            if (t & 3) == 0:
                if b0: u[0] += amp
                if b1: u[2] += amp
            du = [Fraction(0)] * 9
            for e in range(12):
                i0, i1 = EDGE_U[e], EDGE_V[e]
                fm = Fraction(k[e], 512) * (u[i0] - u[i1])
                du[i0] -= fm; du[i1] += fm
            for i in range(9):
                u[i] = (u[i] + du[i]) * Fraction(15, 16)
        z.append(u[op] - u[om])
    return z

def main():
    d = json.load(open(sys.argv[1]))
    assert d["determinism_ok"] is True
    assert d["neg_clamps"] == 0

    # 1. Independently verify G1 robust XOR witness in scalar Python + exact rational linearity check!
    r = d["g1_robust"]
    z_py = eval_int_scalar(r["k"], r["best_amp"], 32, 4, 5)
    assert z_py == r["z"], f"Scalar mismatch on G1 witness: py={z_py} odin={r['z']}"
    tt = sum((1 << i) for i in range(4) if z_py[i] >= r["tau"])
    assert tt == 0b0110, f"G1 witness not XOR: tt={bin(tt)}"
    zr = eval_exact_rational(r["k"], r["best_amp"], 32, 4, 5)
    gamma_rat = zr[3] - zr[2] - zr[1] + zr[0]
    assert gamma_rat == 0, f"Exact rational not linear! gamma={gamma_rat}"
    gamma_int = z_py[3] - z_py[2] - z_py[1] + z_py[0]
    assert gamma_int < 0

    # 2. Independently verify G2 acquired XOR witness in scalar Python + H3 & Prediction #6!
    g2e = d["g2_elig"]
    g2h = d["g2_hebb"]
    assert g2e["xor"] is True and g2e["learned"] > g2h["learned"], f"G2 acquisition failed: elig={g2e} hebb={g2h}"
    z_acq = eval_int_scalar(g2e["xor_k"], 64, 32, 4, 5)
    assert z_acq == g2e["xor_z"], f"Scalar mismatch on G2 acquired XOR: py={z_acq} odin={g2e['xor_z']}"
    assert sum((1 << i) for i in range(4) if z_acq[i] >= 1) == 0b0110
    assert g2e["xor_s16"] is False, "Expected acquired XOR to extinguish at S=16 precision upgrade!"

    # 3. Verify Prediction #6: conflicting acquisition keeps M(0) >= original while dropping Acc(XOR) below quiet decay!
    c = d["g2_conflict"]
    assert c["m0_f2"] >= c["m0_f1"] and c["acc_f1_f2"] < c["acc_f1_f1"] and c["m0_q"] < c["m0_f1"]

    # 4. Verify Goldilocks non-monotonicity in G0 (peak enum_vocab > A=4 AND > A=1024)
    g0 = d["g0_resolution"]
    peak_v = max(p["enum_vocab"] for p in g0)
    assert peak_v > g0[0]["enum_vocab"] and peak_v > g0[-1]["enum_vocab"], f"Goldilocks curve failed: {g0}"

    print(f"INDEPENDENT SCALAR + RATIONAL VERIFICATION PASSED!")
    print(f"  G0 Goldilocks: A=4 -> {g0[0]['enum_vocab']}/16, peak -> {peak_v}/16, A=1024 -> {g0[-1]['enum_vocab']}/16")
    print(f"  G1 Robust XOR: amp=[{r['amp_min']}..{r['amp_max']}] (w={r['amp_width']}), time=[{r['time_min']}..{r['time_max']}] (w={r['time_width']}), z={z_py}, Gamma_int={gamma_int}, Gamma_rat={gamma_rat}")
    print(f"  G2 Acquired XOR: z={z_acq} (fixed tau=1), learned={g2e['learned']}/16 vs Hebb={g2h['learned']}/16, S16_surv={g2e['s16_surv']}/{g2e['learned']} (XOR_S16={g2e['xor_s16']})")
    print(f"  G2 Conflict (#6): M(0) {c['m0_f1']}->{c['m0_f2']} (Acc {c['acc_f1_f1']}->{c['acc_f1_f2']}) vs Quiet M(0) {c['m0_q']} (Acc {c['acc_f1_q']})")
    print("GRANULARIA_A001_ORACLE_OK=True")

if __name__ == "__main__":
    main()

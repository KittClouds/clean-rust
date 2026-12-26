"""CREDIT (Tile 08) · Python Frontier Hillclimbing Crucible (zero-float, zero-div core)."""
import ast, random, time

def clamp(v, lo, hi):
    return lo if v < lo else (hi if v > hi else v)

def rshift_sym(val, shift):
    if shift <= 0: return val
    h = 1 << (shift - 1)
    return ((val + h) >> shift) if val >= 0 else -(((-val) + h) >> shift)

def sgn(v):
    return 1 if v > 0 else (-1 if v < 0 else 0)

def vdc_bits(t, k):
    r = 0
    for i in range(k):
        if (t >> i) & 1:
            r |= 1 << (k - 1 - i)
    return r

INV_RSQRT_LUT_Q15 = (
    32268, 31332, 30474, 29682, 28949, 28268, 27632, 27038,
    26481, 25956, 25462, 24994, 24552, 24132, 23733, 23354,
    22817, 22155, 21548, 20988, 20470, 19988, 19539, 19119,
    18725, 18354, 18004, 17674, 17361, 17064, 16782, 16514,
)

def rmsnorm_unit_q6(vec, log2_d):
    sq = sum(v * v for v in vec)
    if sq == 0: return [0] * len(vec)
    m = (sq >> log2_d) + 1
    e = m.bit_length() - 1
    q = e >> 1; p = e & 1; two_q = q << 1
    u_q14 = (m << (14 - two_q)) if two_q <= 14 else (m >> (two_q - 14))
    idx = ((u_q14 >> 10) & 15) if p == 0 else (16 + ((u_q14 >> 11) & 15))
    y = INV_RSQRT_LUT_Q15[idx]
    for _ in range(2):
        y2 = (y * y + 16384) >> 15
        uy2 = (u_q14 * y2 + 8192) >> 14
        y = (y * (98304 - uy2) + 32768) >> 16
    sh = q + 9
    return [rshift_sym(v * y, sh) for v in vec]

def qu(w, m, dm, st, t_hi, t_lo, m_cap, clk):
    if dm == 0: return w, m
    sh = st >> 2
    if sh > 0:
        mag = dm if dm > 0 else -dm
        step = (mag + vdc_bits(clk & ((1 << sh) - 1), sh)) >> sh
        eff = step if dm > 0 else -step
    else:
        eff = dm
    if eff == 0: return w, m
    nm = clamp(m + eff, -m_cap, m_cap)
    nw = w
    if nw == 0:
        if nm >= t_hi: nw = 1
        elif nm <= -t_hi: nw = -1
    elif nw == 1 and nm <= t_lo: nw = 0
    elif nw == -1 and nm >= -t_lo: nw = 0
    return nw, nm

def make_double_xor(r, n):
    out = []
    for _ in range(n):
        a, b, c, d = r.choice((-1,1)), r.choice((-1,1)), r.choice((-1,1)), r.choice((-1,1))
        y = (1 if a != b else 0) + (2 if c != d else 0)
        x = [a, a, b, b, c, c, d, d] + [r.choice((-1, 1)) for _ in range(4)]
        out.append((x, y))
    return out

def fwd2(x, W1, b1, W2, b2):
    h = [max(0, b1[i] + sum(W1[i][j]*x[j] for j in range(len(x)))) for i in range(len(W1))]
    z = [b2[k] + sum(W2[k][i]*h[i] for i in range(len(h))) for k in range(len(W2))]
    return h, z

def fwd3(x, W1, b1, W2, b2, W3, b3):
    h1 = [max(0, b1[i] + sum(W1[i][j]*x[j] for j in range(len(x)))) for i in range(len(W1))]
    h2 = [max(0, b2[i] + sum(W2[i][j]*h1[j] for j in range(len(h1)))) for i in range(len(W2))]
    z  = [b3[k] + sum(W3[k][i]*h2[i] for i in range(len(h2))) for k in range(len(W3))]
    return h1, h2, z

# ==== HILLCLIMB 1: Ternary iDFA (baseline vs margin/H/B_fb) + DEEP 3-Layer iDFA (12->48->24->4) ====
print("=== HC1: TERNARY iDFA (2-layer + DEEP 3-layer!) ===")
rng0 = random.Random(20261222)
tr_dx, te_dx = make_double_xor(rng0, 256), make_double_xor(rng0, 256)

def hc_idfa2(H, margin, t_hi, t_lo, m_cap, epochs, noise_pct=0, seed=42):
    r = random.Random(seed); D, C = 12, 4
    M1 = [[r.randint(-t_hi, t_hi) for _ in range(D)] for _ in range(H)]
    W1 = [[1 if m >= t_hi else (-1 if m <= -t_hi else 0) for m in row] for row in M1]
    M2 = [[0]*H for _ in range(C)]; W2 = [[0]*H for _ in range(C)]
    b1, mb1 = [0]*H, [0]*H; b2, mb2 = [0]*C, [0]*C
    B = [[0]*C for _ in range(H)]
    for i in range(H):
        B[i][i % C] = 1; B[i][(i + 1 + (i // C) % (C - 1)) % C] = -1
    last_u = 0
    for ep in range(epochs):
        u = 0; idxs = list(range(len(tr_dx))); r.shuffle(idxs)
        for ii in idxs:
            x, y = tr_dx[ii]
            yo = (y + r.randint(1, 3)) % 4 if (noise_pct > 0 and r.randrange(100) < noise_pct) else y
            h, z = fwd2(x, W1, b1, W2, b2)
            kr = max((k for k in range(C) if k != yo), key=lambda k: z[k])
            if z[yo] - z[kr] >= margin: continue
            u += 1
            for k, ek in ((yo, 1), (kr, -1)):
                mb2[k] = clamp(mb2[k] + ek, -m_cap, m_cap); b2[k] = rshift_sym(mb2[k], 3)
                for i in range(H):
                    if h[i] > 0: W2[k][i], M2[k][i] = qu(W2[k][i], M2[k][i], ek * h[i], 0, t_hi, t_lo, m_cap, 0)
            for i in range(H):
                if h[i] <= 0: continue
                sd = sgn(B[i][yo] - B[i][kr])
                if sd == 0: continue
                mb1[i] = clamp(mb1[i] + sd, -32, 32); b1[i] = clamp(rshift_sym(mb1[i], 3), -4, 4)
                for j in range(D):
                    W1[i][j], M1[i][j] = qu(W1[i][j], M1[i][j], sd * x[j] * 2, 0, t_hi, t_lo, m_cap, 0)
        last_u = u
    ok = sum(1 for x, y in te_dx if max(range(C), key=lambda k: fwd2(x, W1, b1, W2, b2)[1][k]) == y)
    return ok, last_u

for lbl, H, mg, thi, tlo, mc, ep, npct in [
    ("Base H=48 m=12 th=24/12 n=0%",   48, 12, 24, 12, 64, 40, 0),
    ("HC-a H=64 m=16 th=24/12 n=0%",   64, 16, 24, 12, 64, 40, 0),
    ("HC-b H=64 m=20 th=28/14 n=0%",   64, 20, 28, 14, 72, 40, 0),
    ("HC-b H=64 m=20 th=28/14 n=10%",  64, 20, 28, 14, 72, 40, 10),
    ("HC-c H=64 m=24 th=32/16 n=0%",   64, 24, 32, 16, 80, 45, 0),
]:
    ok, lu = hc_idfa2(H, mg, thi, tlo, mc, ep, npct)
    print(f"  {lbl:34s}: Test={ok:3d}/256 ({100*ok/256:5.1f}%) | LastSkip={100*(256-lu)/256:5.1f}%")

def hc_idfa_deep3(seed=42):
    r = random.Random(seed); D, H1, H2, C = 12, 48, 32, 4
    th, tl, mc = 24, 12, 64
    M1 = [[r.randint(-th, th) for _ in range(D)] for _ in range(H1)]
    W1 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M1]
    M2 = [[r.randint(-th, th) for _ in range(H1)] for _ in range(H2)]
    W2 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M2]
    M3 = [[0]*H2 for _ in range(C)]; W3 = [[0]*H2 for _ in range(C)]
    b1, mb1 = [0]*H1, [0]*H1; b2, mb2 = [0]*H2, [0]*H2; b3, mb3 = [0]*C, [0]*C
    B1 = [[0]*C for _ in range(H1)]
    for i in range(H1): B1[i][i % C] = 1; B1[i][(i + 1 + (i // C) % (C - 1)) % C] = -1
    B2 = [[0]*C for _ in range(H2)]
    for i in range(H2): B2[i][i % C] = 1; B2[i][(i + 1 + (i // C) % (C - 1)) % C] = -1
    for _ in range(45):
        idxs = list(range(len(tr_dx))); r.shuffle(idxs)
        for ii in idxs:
            x, y = tr_dx[ii]
            h1, h2, z = fwd3(x, W1, b1, W2, b2, W3, b3)
            kr = max((k for k in range(C) if k != y), key=lambda k: z[k])
            if z[y] - z[kr] >= 32: continue
            for k, ek in ((y, 1), (kr, -1)):
                mb3[k] = clamp(mb3[k] + ek, -mc, mc); b3[k] = rshift_sym(mb3[k], 2)
                for i in range(H2):
                    if h2[i] > 0: W3[k][i], M3[k][i] = qu(W3[k][i], M3[k][i], ek * h2[i], 0, th, tl, mc, 0)
            for i in range(H2):
                if h2[i] <= 0: continue
                sd = sgn(B2[i][y] - B2[i][kr])
                if sd == 0: continue
                mb2[i] = clamp(mb2[i] + sd, -32, 32); b2[i] = clamp(rshift_sym(mb2[i], 3), -4, 4)
                for j in range(H1):
                    if h1[j] > 0: W2[i][j], M2[i][j] = qu(W2[i][j], M2[i][j], sd * h1[j], 0, th, tl, mc, 0)
            for i in range(H1):
                if h1[i] <= 0: continue
                sd = sgn(B1[i][y] - B1[i][kr])
                if sd == 0: continue
                mb1[i] = clamp(mb1[i] + sd, -32, 32); b1[i] = clamp(rshift_sym(mb1[i], 3), -4, 4)
                for j in range(D):
                    W1[i][j], M1[i][j] = qu(W1[i][j], M1[i][j], sd * x[j] * 2, 0, th, tl, mc, 0)
    ok = sum(1 for x, y in te_dx if max(range(C), key=lambda k: fwd3(x, W1, b1, W2, b2, W3, b3)[2][k]) == y)
    print(f"  DEEP 3-Layer iDFA (12->48->32->4) : Test={ok:3d}/256 ({100*ok/256:5.1f}%)")

hc_idfa_deep3()

# ==== HILLCLIMB 2: iFF with Hard-Negative Mining (argmax wrong class!) ====
print("\n=== HC2: iFF HARD-NEGATIVE MINING + Q6->Q3 RMSNorm ===")
def hc_iff(hard_neg, H=64, epochs=35, seed=7):
    r = random.Random(seed); D_in = 16; th, tl, mc = 20, 10, 64
    M1 = [[r.randint(-th, th) for _ in range(D_in)] for _ in range(H)]
    W1 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M1]
    M2 = [[r.randint(-th, th) for _ in range(H)] for _ in range(H)]
    W2 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M2]
    b1, mb1 = [0]*H, [0]*H; b2, mb2 = [0]*H, [0]*H
    def enc(x, c): return x + [2 if k == c else -2 for k in range(4)]
    def fw(x, W, b):
        h = [0]*len(W); g = 0
        for i, row in enumerate(W):
            acc = b[i]
            for j, w in enumerate(row):
                if w == 1: acc += x[j]
                elif w == -1: acc -= x[j]
            hv = acc if acc > 0 else 0; h[i] = hv; g += hv * hv
        return h, g
    def st(x, is_pos, W, M, b, mb, theta, margin, xsh, bcap):
        h, g = fw(x, W, b)
        if is_pos and g >= theta + margin: return h
        if (not is_pos) and g <= theta - margin: return h
        ds = 1 if is_pos else -1
        for i in range(len(W)):
            hi = h[i]
            if hi <= 0: continue
            hs = rshift_sym(hi, xsh)
            if hs == 0: hs = 1
            mb[i] = clamp(mb[i] + ds * hs, -32, 32); b[i] = clamp(rshift_sym(mb[i], 3), -bcap, bcap)
            for j, xj in enumerate(x):
                if xj == 0: continue
                dm = ds * rshift_sym(hs * xj, xsh)
                if dm == 0: dm = ds * sgn(xj)
                W[i][j], M[i][j] = qu(W[i][j], M[i][j], dm, 0, th, tl, mc, 0)
        return h
    for _ in range(epochs):
        idxs = list(range(len(tr_dx))); r.shuffle(idxs)
        for ii in idxs:
            x, y = tr_dx[ii]
            if hard_neg:
                # Pick highest-goodness WRONG class!
                yn = max((c for c in range(4) if c != y), key=lambda c: fw(enc(x, c), W1, b1)[1])
            else:
                yn = (y + 1 + r.randrange(3)) % 4
            for ip, lb in ((True, y), (False, yn)):
                h1 = st(enc(x, lb), ip, W1, M1, b1, mb1, 900, 150, 1, 4)
                h1n = [rshift_sym(v, 3) for v in rmsnorm_unit_q6(h1, 6)]
                st(h1n, ip, W2, M2, b2, mb2, 40000, 6000, 4, 16)
    ok_j = ok_l2 = 0
    for x, y in te_dx:
        bj = (-1, -1); bl = (-1, -1)
        for c in range(4):
            h1, g1 = fw(enc(x, c), W1, b1)
            h1n = [rshift_sym(v, 3) for v in rmsnorm_unit_q6(h1, 6)]
            _, g2 = fw(h1n, W2, b2)
            sc = (g1 << 5) + g2
            if sc > bj[0]: bj = (sc, c)
            if g2 > bl[0]: bl = (g2, c)
        ok_j += (bj[1] == y); ok_l2 += (bl[1] == y)
    print(f"  iFF hard_neg={str(hard_neg):5s}: Joint={ok_j:3d}/256 ({100*ok_j/256:5.1f}%) | L2_Dir={ok_l2:3d}/256 ({100*ok_l2/256:5.1f}%)")

hc_iff(False)
hc_iff(True)

# ==== HILLCLIMB 3: Gauss-Seidel iPC (step-shift sh vs aggressive max(1, sh-1) + T=10) ====
print("\n=== HC3: GAUSS-SEIDEL iPC STEP-SIZE & MONOTONICITY CHECK ===")
def hc_ipc(aggressive_shift=False, t_relax=6, seed=99):
    r = random.Random(seed); D2, D1, D0 = 8, 12, 16
    W2t = [[r.choice((-1,0,1)) for _ in range(D2)] for _ in range(D1)]
    W1t = [[r.choice((-1,0,1)) for _ in range(D1)] for _ in range(D0)]
    pairs = []
    for _ in range(48):
        z2 = [r.choice((-3, 3)) for _ in range(D2)]
        x1t = [sum(W2t[i][k]*z2[k] for k in range(D2)) for i in range(D1)]
        x0t = [sum(W1t[j][i]*x1t[i] for i in range(D1)) for j in range(D0)]
        pairs.append((z2, x0t))
    th, tl, mc = 24, 12, 64
    M2 = [[r.randint(-th, th) for _ in range(D2)] for _ in range(D1)]
    W2 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M2]
    M1 = [[r.randint(-th, th) for _ in range(D1)] for _ in range(D0)]
    W1 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M1]
    mono_viol = 0; es = ee = 0
    for ep in range(60):
        ep_e = 0
        for z2, x0 in pairs:
            p1 = [sum(W2[i][k]*z2[k] for k in range(D2)) for i in range(D1)]
            x1 = p1[:]
            e0 = [x0[j] - sum(W1[j][i]*x1[i] for i in range(D1)) for j in range(D0)]
            init_e = sum(abs(v) for v in e0); ep_e += init_e
            for _ in range(t_relax):
                for i in range(D1):
                    E_pre = sum(v*v for v in e0) + sum((x1[q]-p1[q])**2 for q in range(D1))
                    bu = 0; nnz = 0
                    for j in range(D0):
                        w = W1[j][i]
                        if w == 1: bu += e0[j]; nnz += 1
                        elif w == -1: bu -= e0[j]; nnz += 1
                    sh = (nnz + 1).bit_length()
                    if aggressive_shift and sh > 1: sh -= 1
                    dx = rshift_sym(bu - (x1[i] - p1[i]), sh)
                    if dx == 0: continue
                    nx = clamp(x1[i] + dx, -32, 32); adx = nx - x1[i]
                    if adx != 0:
                        x1[i] = nx
                        for j in range(D0):
                            w = W1[j][i]
                            if w == 1: e0[j] -= adx
                            elif w == -1: e0[j] += adx
                        E_post = sum(v*v for v in e0) + sum((x1[q]-p1[q])**2 for q in range(D1))
                        if E_post > E_pre: mono_viol += 1
            if init_e > 4:
                for j in range(D0):
                    if e0[j] == 0: continue
                    for i in range(D1):
                        if x1[i] != 0: W1[j][i], M1[j][i] = qu(W1[j][i], M1[j][i], clamp(rshift_sym(e0[j]*x1[i], 3), -8, 8), 0, th, tl, mc, 0)
                for i in range(D1):
                    ei = x1[i] - p1[i]
                    if ei == 0: continue
                    for k in range(D2):
                        W2[i][k], M2[i][k] = qu(W2[i][k], M2[i][k], clamp(rshift_sym(ei*z2[k], 3), -8, 8), 0, th, tl, mc, 0)
        if ep == 0: es = ep_e
        if ep == 59: ee = ep_e
    print(f"  GS agg={str(aggressive_shift):5s} T={t_relax:2d}: Err {es:5d} -> {ee:5d} ({100*(es-ee)/es:+.1f}%) | mono_viols={mono_viol}")

hc_ipc(False, 6)
hc_ipc(True, 6)
hc_ipc(False, 12)

# ==== HILLCLIMB 4: Hard Shared-Input A->B->C Metaplasticity (pushing A retention > 82.9%!) ====
print("\n=== HC4: HARD SHARED-INPUT A->B->C METAPLASTICITY (8 seeds, NO oracle) ===")
def mk_shared(pair_a, pair_b, n, r):
    out = []
    for _ in range(n):
        x = [r.choice((-1, 1)) for _ in range(12)]
        a, b = r.choice((-1, 1)), r.choice((-1, 1))
        x[pair_a] = a; x[pair_a + 1] = a; x[pair_b] = b; x[pair_b + 1] = b
        out.append((x, 1 if a != b else 0))
    return out

def hc_lc4(calm_thr, res_max, st_cap, seeds=8):
    a1_s = a2_s = b2_s = c3_s = 0
    for sd in range(seeds):
        r = random.Random(700 + sd)
        tAtr, tAte = mk_shared(0,2,128,r), mk_shared(0,2,128,r)
        tBtr, tBte = mk_shared(4,6,128,r), mk_shared(4,6,128,r)
        tCtr, tCte = mk_shared(8,10,128,r), mk_shared(8,10,128,r)
        D, H, C = 12, 48, 2; th, tl, mc = 20, 10, 64
        M1 = [[r.randint(-th, th) for _ in range(D)] for _ in range(H)]
        W1 = [[1 if m >= th else (-1 if m <= -th else 0) for m in row] for row in M1]
        M2 = [[0]*H for _ in range(C)]; W2 = [[0]*H for _ in range(C)]
        b1, mb1, sb1 = [0]*H, [0]*H, [0]*H; b2, mb2, sb2 = [0]*C, [0]*C, [0]*C
        st1 = [[0]*D for _ in range(H)]; st2 = [[0]*H for _ in range(C)]; ust = [0]*H
        B = [[1,-1] if (i&1)==0 else [-1,1] for i in range(H)]
        clk = calm = 0
        def run_ph(ds, eps):
            nonlocal clk, calm
            for _ in range(eps):
                idx = list(range(len(ds))); r.shuffle(idx)
                for ii in idx:
                    x, y = ds[ii]; h, z = fwd2(x, W1, b1, W2, b2); riv = 1 - y
                    if z[y] - z[riv] >= 10:
                        calm += 1
                        if calm >= calm_thr and (calm & 3) == 0:
                            ns = sum(1 for u in ust if u >= 8)
                            for i in range(H):
                                if h[i] >= 3 and W2[y][i] > 0 and (ust[i] >= 8 or ns < res_max):
                                    if ust[i] < 8: ns += 1
                                    if ust[i] < st_cap: ust[i] += 1
                                    if st2[y][i] < st_cap: st2[y][i] += 1
                                    if st2[riv][i] < st_cap: st2[riv][i] += 1
                                    if sb1[i] < st_cap: sb1[i] += 1
                                    for j in range(D):
                                        if x[j] != 0 and W1[i][j] != 0 and st1[i][j] < st_cap: st1[i][j] += 1
                            if sb2[y] < st_cap: sb2[y] += 1
                        continue
                    calm = 0; clk += 1
                    for k, ek in ((y, 1), (riv, -1)):
                        _, mb2[k] = qu(0, mb2[k], ek*2, sb2[k], 1, 0, mc, clk); b2[k] = clamp(rshift_sym(mb2[k], 3), -12, 12)
                        for i in range(H):
                            if h[i] > 0: W2[k][i], M2[k][i] = qu(W2[k][i], M2[k][i], ek*h[i], st2[k][i], th, tl, mc, clk)
                    for i in range(H):
                        if h[i] <= 0: continue
                        sd1 = sgn(B[i][y] - B[i][riv])
                        if sd1 == 0: continue
                        _, mb1[i] = qu(0, mb1[i], sd1*2, sb1[i], 1, 0, 32, clk); b1[i] = clamp(rshift_sym(mb1[i], 3), -4, 4)
                        for j in range(D):
                            W1[i][j], M1[i][j] = qu(W1[i][j], M1[i][j], sd1*x[j]*2, st1[i][j], th, tl, mc, clk)
        ev = lambda ds: sum(1 for x, y in ds if (1 if fwd2(x, W1, b1, W2, b2)[1][1] > fwd2(x, W1, b1, W2, b2)[1][0] else 0) == y)
        run_ph(tAtr, 35); a1_s += ev(tAte)
        run_ph(tBtr, 35); a2_s += ev(tAte); b2_s += ev(tBte)
        run_ph(tCtr, 35); c3_s += ev(tCte)
    tot = seeds * 128
    print(f"  calm={calm_thr:2d} res={res_max:2d} cap={st_cap:2d}: A {100*a1_s/tot:5.1f}%->{100*a2_s/tot:5.1f}% | B={100*b2_s/tot:5.1f}% | C={100*c3_s/tot:5.1f}%")

hc_lc4(16, 26, 12)
hc_lc4(12, 28, 15)
hc_lc4(8,  30, 15)

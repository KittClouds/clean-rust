import hashlib, json, os, random, struct

OUT_DIR = os.path.dirname(os.path.abspath(__file__))

def clamp(v, lo, hi):
    return lo if v < lo else (hi if v > hi else v)

def rshift_sym(val, shift):
    if shift <= 0: return val
    h = 1 << (shift - 1)
    return ((val + h) >> shift) if val >= 0 else -(((-val) + h) >> shift)

def sgn(v):
    return 1 if v > 0 else (-1 if v < 0 else 0)

def qu(w, m, dm, t_hi, t_lo, m_cap):
    if dm == 0: return w, m
    nm = clamp(m + dm, -m_cap, m_cap)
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

def fwd3(x, W1, b1, W2, b2, W3, b3):
    h1 = [max(0, b1[i] + sum(W1[i][j]*x[j] for j in range(len(x)))) for i in range(len(W1))]
    h2 = [max(0, b2[i] + sum(W2[i][j]*h1[j] for j in range(len(h1)))) for i in range(len(W2))]
    z  = [b3[k] + sum(W3[k][i]*h2[i] for i in range(len(h2))) for k in range(len(W3))]
    return h1, h2, z

def mix64(h, x):
    z = (h ^ ((x & 0xFFFFFFFFFFFFFFFF) + 0x9e3779b97f4a7c15 + ((h << 6) & 0xFFFFFFFFFFFFFFFF) + (h >> 2))) & 0xFFFFFFFFFFFFFFFF
    z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & 0xFFFFFFFFFFFFFFFF
    z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & 0xFFFFFFFFFFFFFFFF
    return (z ^ (z >> 31)) & 0xFFFFFFFFFFFFFFFF

def hash_i32_list(vals):
    h = 0xCBF29CE484222325
    for v in vals:
        h = mix64(h, v & 0xFFFFFFFF)
    return h

def hash_state(h1, h2, z, kr, M3, W3, M2, W2, M1, W1, b1, b2, b3):
    flat_w1 = [v for r in W1 for v in r]
    flat_m1 = [v for r in M1 for v in r]
    flat_w2 = [v for r in W2 for v in r]
    flat_m2 = [v for r in M2 for v in r]
    flat_w3 = [v for r in W3 for v in r]
    flat_m3 = [v for r in M3 for v in r]
    return [
        hash_i32_list(h1), hash_i32_list(h2), hash_i32_list(z), kr,
        hash_i32_list(flat_m3), hash_i32_list(flat_w3),
        hash_i32_list(flat_m2), hash_i32_list(flat_w2),
        hash_i32_list(flat_m1), hash_i32_list(flat_w1),
        hash_i32_list(b1), hash_i32_list(b2), hash_i32_list(b3),
    ]

def run_py_deep3(tr_dx, te_dx, seed, record_fixture=False):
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

    init_M1 = [v for row in M1 for v in row]
    init_M2 = [v for row in M2 for v in row]
    all_orders = []
    ep_digests = []
    ep0_samples = []

    for ep in range(45):
        idxs = list(range(len(tr_dx))); r.shuffle(idxs)
        all_orders.append(idxs[:])
        for si, ii in enumerate(idxs):
            x, y = tr_dx[ii]
            h1, h2, z = fwd3(x, W1, b1, W2, b2, W3, b3)
            kr = max((k for k in range(C) if k != y), key=lambda k: z[k])
            if z[y] - z[kr] < 32:
                for k, ek in ((y, 1), (kr, -1)):
                    mb3[k] = clamp(mb3[k] + ek, -mc, mc); b3[k] = rshift_sym(mb3[k], 2)
                    for i in range(H2):
                        if h2[i] > 0: W3[k][i], M3[k][i] = qu(W3[k][i], M3[k][i], ek * h2[i], th, tl, mc)
                for i in range(H2):
                    if h2[i] <= 0: continue
                    sd = sgn(B2[i][y] - B2[i][kr])
                    if sd == 0: continue
                    mb2[i] = clamp(mb2[i] + sd, -32, 32); b2[i] = clamp(rshift_sym(mb2[i], 3), -4, 4)
                    for j in range(H1):
                        if h1[j] > 0: W2[i][j], M2[i][j] = qu(W2[i][j], M2[i][j], sd * h1[j], th, tl, mc)
                for i in range(H1):
                    if h1[i] <= 0: continue
                    sd = sgn(B1[i][y] - B1[i][kr])
                    if sd == 0: continue
                    mb1[i] = clamp(mb1[i] + sd, -32, 32); b1[i] = clamp(rshift_sym(mb1[i], 3), -4, 4)
                    for j in range(D):
                        W1[i][j], M1[i][j] = qu(W1[i][j], M1[i][j], sd * x[j] * 2, th, tl, mc)
            if record_fixture and ep == 0 and si < 4:
                ep0_samples.append({
                    "si": si, "ii": ii, "y": y, "kr": kr,
                    "h1_0": h1[:6], "h2_0": h2[:6], "z": z[:],
                    "digests": [f"{v:016x}" if idx != 3 else str(v) for idx, v in enumerate(hash_state(h1, h2, z, kr, M3, W3, M2, W2, M1, W1, b1, b2, b3))],
                })
        if record_fixture:
            ep_digests.append(hash_state(h1, h2, z, kr, M3, W3, M2, W2, M1, W1, b1, b2, b3))

    preds = [max(range(C), key=lambda k: fwd3(x, W1, b1, W2, b2, W3, b3)[2][k]) for x, _ in te_dx]
    ok = sum(1 for p, (_, y) in zip(preds, te_dx) if p == y)
    if record_fixture:
        fx_path = os.path.join(OUT_DIR, "hc1_fixture.bin")
        with open(fx_path, "wb") as f:
            # tr_x (256*12 i8), tr_y (256 i8), te_x (256*12 i8), te_y (256 i8)
            for x, _ in tr_dx: f.write(struct.pack("12b", *x))
            f.write(struct.pack("256b", *(y for _, y in tr_dx)))
            for x, _ in te_dx: f.write(struct.pack("12b", *x))
            f.write(struct.pack("256b", *(y for _, y in te_dx)))
            # init_M1 (48*12 i8), init_M2 (32*48 i8)
            f.write(struct.pack(f"{len(init_M1)}b", *init_M1))
            f.write(struct.pack(f"{len(init_M2)}b", *init_M2))
            # orders (45*256 u16)
            for ord_ep in all_orders:
                f.write(struct.pack("256H", *ord_ep))
            # final M3/W3/M2/W2/M1/W1 (i8) + b1/b2/b3 (i32) + preds (256 u8)
            for mat in (M3, W3, M2, W2, M1, W1):
                flat = [v for row in mat for v in row]
                f.write(struct.pack(f"{len(flat)}b", *flat))
            f.write(struct.pack(f"{H1}i", *b1))
            f.write(struct.pack(f"{H2}i", *b2))
            f.write(struct.pack(f"{C}i", *b3))
            f.write(struct.pack("256B", *preds))
            # epoch 0..44 final state digests (45 * 13 u64)
            for dg in ep_digests:
                f.write(struct.pack("13Q", *dg))
        meta = {
            "seed_data": 20261222, "seed_model": seed, "py_test_ok": ok,
            "fixture_bytes": os.path.getsize(fx_path),
            "fixture_sha256": hashlib.sha256(open(fx_path, "rb").read()).hexdigest(),
            "ep0_samples": ep0_samples,
            "final_w3_sha": f"{hash_i32_list([v for r in W3 for v in r]):016x}",
            "final_w2_sha": f"{hash_i32_list([v for r in W2 for v in r]):016x}",
            "final_w1_sha": f"{hash_i32_list([v for r in W1 for v in r]):016x}",
        }
        with open(os.path.join(OUT_DIR, "hc1_py_ref.json"), "w", encoding="utf-8") as f:
            json.dump(meta, f, indent=2)
    return ok

rng0 = random.Random(20261222)
tr_dx, te_dx = make_double_xor(rng0, 256), make_double_xor(rng0, 256)
ref_ok = run_py_deep3(tr_dx, te_dx, 42, record_fixture=True)
sweep = [run_py_deep3(tr_dx, te_dx, s) for s in range(1, 17)]
print(f"PY_REF seed=42: {ref_ok}/256")
print(f"PY_16SEED_SWEEP: min={min(sweep)} mean={sum(sweep)/len(sweep):.2f} max={max(sweep)} vals={sweep}")

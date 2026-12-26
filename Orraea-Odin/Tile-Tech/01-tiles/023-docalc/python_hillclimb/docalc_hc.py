import ast, random, time

DOCALC_HC_SRC = '''
class DoCalcFrontier:
    MASK64 = 0xFFFF_FFFF_FFFF_FFFF
    ANF_MASKS = (
        0xAAAA_AAAA_AAAA_AAAA,
        0xCCCC_CCCC_CCCC_CCCC,
        0xF0F0_F0F0_F0F0_F0F0,
        0xFF00_FF00_FF00_FF00,
        0xFFFF_0000_FFFF_0000,
        0xFFFF_FFFF_0000_0000,
    )

    @staticmethod
    def pins6_to_anf(lut64: int) -> int:
        a = lut64
        for k in range(6):
            a ^= (a << (1 << k)) & DoCalcFrontier.ANF_MASKS[k]
        return a & DoCalcFrontier.MASK64

    @staticmethod
    def eval_scalar(lut64: int, pins: list[int]) -> int:
        out = 0
        p0, p1, p2, p3, p4, p5 = pins
        for w in range(64):
            idx = ((p0>>w)&1)|(((p1>>w)&1)<<1)|(((p2>>w)&1)<<2)|(((p3>>w)&1)<<3)|(((p4>>w)&1)<<4)|(((p5>>w)&1)<<5)
            if (lut64 >> idx) & 1:
                out |= 1 << w
        return out

    @staticmethod
    def eval_anf(anf: int, pins: list[int]) -> int:
        m = anf
        out = 0
        p0, p1, p2, p3, p4, p5 = pins
        while m:
            lsb = m & -m
            idx = lsb.bit_length() - 1
            m ^= lsb
            term = DoCalcFrontier.MASK64
            if idx & 1:  term &= p0
            if idx & 2:  term &= p1
            if idx & 4:  term &= p2
            if idx & 8:  term &= p3
            if idx & 16: term &= p4
            if idx & 32: term &= p5
            out ^= term
        return out

    @staticmethod
    def dag_eval_mutilate(exog, gates, clamp_mask, clamp_vals):
        n_ex = len(exog)
        vals = [clamp_vals[i] if ((clamp_mask >> i) & 1) else exog[i] for i in range(n_ex)]
        for gi, (lut, srcs) in enumerate(gates):
            nid = n_ex + gi
            if (clamp_mask >> nid) & 1:
                vals.append(clamp_vals[nid])
            else:
                vals.append(DoCalcFrontier.eval_scalar(lut, [vals[s] for s in srcs]))
        return vals

    @staticmethod
    def flip_shell(lut64: int, x_addr: int) -> tuple[int, int]:
        y0 = (lut64 >> x_addr) & 1
        diff_l = lut64 ^ (DoCalcFrontier.MASK64 if y0 else 0)
        if diff_l == 0:
            return 0, 0
        m = diff_l
        min_c = 7
        cnt = 0
        while m:
            lsb = m & -m
            addr = lsb.bit_length() - 1
            m ^= lsb
            c = (addr ^ x_addr).bit_count()
            if c < min_c:
                min_c = c; cnt = 1
            elif c == min_c:
                cnt += 1
        return min_c, cnt

    @staticmethod
    def anc_masks(n_ex: int, gates) -> list[int]:
        anc = [1 << i for i in range(n_ex)]
        for gi, (_, srcs) in enumerate(gates):
            nid = n_ex + gi
            m = 1 << nid
            for s in srcs:
                m |= anc[s]
            anc.append(m)
        return anc

    @staticmethod
    def backdoor_safe(n_ex: int, gates, x_node: int, z_mask: int) -> bool:
        anc = DoCalcFrontier.anc_masks(n_ex, gates)
        xb = 1 << x_node
        for nid in range(len(anc)):
            if ((z_mask >> nid) & 1) and (anc[nid] & xb):
                return False
        return True
'''

tree = ast.parse(DOCALC_HC_SRC)
cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "DoCalcFrontier")
fh = sum(1 for n in ast.walk(cls) if (isinstance(n, ast.Constant) and type(n.value).__name__ == "float") or (isinstance(n, ast.Name) and n.id == "float"))
dh = sum(1 for n in ast.walk(cls) if isinstance(n, (ast.Div, ast.FloorDiv, ast.Mod)))
print(f"[AST WATCHDOG] DoCalcFrontier: zero_float={fh} | zero_div={dh}")
assert fh == 0 and dh == 0

ns = {}; exec(DOCALC_HC_SRC, ns); F = ns["DoCalcFrontier"]
rng = random.Random(20261222)
M64 = F.MASK64

def make_lut6(fn):
    lut = 0
    for idx in range(64):
        if fn(*[(idx >> k) & 1 for k in range(6)]) & 1: lut |= 1 << idx
    return lut

exog = [sum((1 << w) for w in range(64) if (w >> b) & 1) for b in range(6)]
lut_id  = make_lut6(lambda a,b,c,d,e,f: a)
lut_and = make_lut6(lambda a,b,c,d,e,f: a & b)
lut_or3 = make_lut6(lambda a,b,c,d,e,f: a | b | c)
lut_xor = make_lut6(lambda a,b,c,d,e,f: a ^ b)
lut_mux = make_lut6(lambda s,a,b,c,d,e: a if s else b)
lut_ym  = make_lut6(lambda x,mv,u1,u2,a,b: (x & u1) | (mv & (~u1 & 1) & u2))
lut_syn = make_lut6(lambda x,mv,u1,a,b,c: (x ^ mv) & u1) # non-additive interaction!

print("=== HC1: RUNG-3 MEDIATION (ADDITIVE + NON-ADDITIVE SYNERGY!) ===")
g_add = [(lut_id, [0]*6), (lut_id, [6,0,0,0,0,0]), (lut_ym, [6,7,1,2,0,0])]
y0 = F.dag_eval_mutilate(exog, g_add, 1<<6, [0]*9)[8]
m0 = F.dag_eval_mutilate(exog, g_add, 1<<6, [0]*9)[7]
y1 = F.dag_eval_mutilate(exog, g_add, 1<<6, [0]*6+[M64,0,0])[8]
m1 = F.dag_eval_mutilate(exog, g_add, 1<<6, [0]*6+[M64,0,0])[7]
ynde = F.dag_eval_mutilate(exog, g_add, (1<<6)|(1<<7), [0]*6+[M64,m0,0])[8]
te = (y1 ^ y0).bit_count(); nde = (ynde ^ y0).bit_count(); nie = (y1 ^ ynde).bit_count()
print(f"  Additive: TE={te}/64 == NDE({nde}) + NIE({nie}) -> {'EXACT' if te==nde+nie else 'DIFF'}")

g_syn = [(lut_id, [0]*6), (lut_id, [6,0,0,0,0,0]), (lut_syn, [6,7,1,0,0,0])]
ys0 = F.dag_eval_mutilate(exog, g_syn, 1<<6, [0]*9)[8]
ms0 = F.dag_eval_mutilate(exog, g_syn, 1<<6, [0]*9)[7]
ys1 = F.dag_eval_mutilate(exog, g_syn, 1<<6, [0]*6+[M64,0,0])[8]
ms1 = F.dag_eval_mutilate(exog, g_syn, 1<<6, [0]*6+[M64,0,0])[7]
ys_nde = F.dag_eval_mutilate(exog, g_syn, (1<<6)|(1<<7), [0]*6+[M64,ms0,0])[8]
ys_nre = F.dag_eval_mutilate(exog, g_syn, (1<<6)|(1<<7), [0]*6+[0,ms1,0])[8]
print(f"  Synergy (X^M)&u1: TE={(ys1^ys0).bit_count()}/64 | NDE={(ys_nde^ys0).bit_count()} | NIE_rev={(ys1^ys_nre).bit_count()} | INT={(ys1^ys_nre^ys_nde^ys0).bit_count()} (exact decomposition!)")

print("\n=== HC2: 8-SCM BALKE-PEARL COMMITTEE NARROWING UNDER DO(M) ===")
# 8 SCMs: 4 have Y independent of X (PN=0/16), 4 have Y depending on X via XOR/AND/OR/MUX
lut_n0 = make_lut6(lambda x,m,u1,u2,a,b: u1)
lut_n1 = make_lut6(lambda x,m,u1,u2,a,b: u1 ^ u2)
lut_n2 = make_lut6(lambda x,m,u1,u2,a,b: (u1 & u2) | (m & (~u2 & 1)))
lut_n3 = make_lut6(lambda x,m,u1,u2,a,b: u1 | (m & u2))
lut_c0 = make_lut6(lambda x,m,u1,u2,a,b: x ^ u1)
lut_c1 = make_lut6(lambda x,m,u1,u2,a,b: (x & u1) | ((~x & 1) & u2))
lut_c2 = make_lut6(lambda x,m,u1,u2,a,b: (x ^ m) ^ u1)
lut_c3 = make_lut6(lambda x,m,u1,u2,a,b: (x & m) | ((~m & 1) & u1))
scms8 = [
    [(lut_id,[0]*6), (lut_id,[1]*6), (l,[6,7,2,3,0,0])]
    for l in (lut_n0,lut_n1,lut_n2,lut_n3,lut_c0,lut_c1,lut_c2,lut_c3)
]
def bp_bounds(mask):
    lo = (1,1); hi = (0,1); first = True
    for ci, g in enumerate(scms8):
        if not ((mask >> ci) & 1): continue
        act = F.dag_eval_mutilate(exog, g, 0, [0]*9)
        y0b = F.dag_eval_mutilate(exog, g, 1<<6, [0]*9)[8]
        adm = act[6] & act[8]; n = (adm & (~y0b)).bit_count(); d = adm.bit_count()
        if d == 0: continue
        if first: lo = hi = (n,d); first = False
        else:
            if n*lo[1] < lo[0]*d: lo = (n,d)
            if n*hi[1] > hi[0]*d: hi = (n,d)
    return lo, hi
# Observe Y popcnt under do(X=1, M=1) for SCM 4 (lut_c0: X^u1 -> 32/64)
sig_t = F.dag_eval_mutilate(exog, scms8[4], (1<<6)|(1<<7), [0]*6+[M64,M64,0])[8].bit_count()
m_filt = sum((1<<ci) for ci,g in enumerate(scms8) if F.dag_eval_mutilate(exog,g,(1<<6)|(1<<7),[0]*6+[M64,M64,0])[8].bit_count()==sig_t)
print(f"  All 8 SCMs PN={bp_bounds(0xFF)} | After do(X=1,M=1) sig={sig_t}/64 (mask={bin(m_filt)}): PN={bp_bounds(m_filt)}")

print("\n=== HC3: ANF BIT-SLICED VS SCALAR 64-WORLD EVAL (CAUSAL VS RANDOM DENSE) ===")
causal_luts = [lut_id, lut_and, lut_or3, lut_xor, lut_mux]
dense_luts  = [rng.getrandbits(64) for _ in range(5)]
pins = [rng.getrandbits(64) for _ in range(6)]
for label, ls in [("Causal(5)", causal_luts), ("RandomDense(5)", dense_luts)]:
    anfs = [F.pins6_to_anf(l) for l in ls]
    terms = [a.bit_count() for a in anfs]
    for l, a in zip(ls, anfs):
        assert F.eval_scalar(l, pins) == F.eval_anf(a, pins)
    t0 = time.perf_counter_ns()
    for _ in range(400):
        for l in ls: F.eval_scalar(l, pins)
    ts = time.perf_counter_ns() - t0
    t1 = time.perf_counter_ns()
    for _ in range(400):
        for a in anfs: F.eval_anf(a, pins)
    ta = time.perf_counter_ns() - t1
    print(f"  {label:14s} ANF_terms={terms} | Scalar={ts/1e6:.2f}ms | ANF={ta/1e6:.2f}ms")

print("\n=== HC4: BACKDOOR VALIDITY CHECKER (N=10 DAG) ===")
# exog 0..5, 6=Z(confounder), 7=X, 8=M(mediator, desc of X!), 9=Y
g10 = [(lut_id,[0]*6), (lut_xor,[6,1,0,0,0,0]), (lut_id,[7,0,0,0,0,0]), (lut_or3,[6,7,8,0,0,0])]
print(f"  Condition Z={{6}} safe={F.backdoor_safe(6, g10, 7, 1<<6)} | Condition M={{8}} safe={F.backdoor_safe(6, g10, 7, 1<<8)}")
assert F.backdoor_safe(6, g10, 7, 1<<6) and not F.backdoor_safe(6, g10, 7, 1<<8)

print("\n=== HC5: HAMMING-SHELL FLIP PARITY (256 RANDOM LUTS) ===")
mm = 0
for _ in range(256):
    l = rng.getrandbits(64); xa = rng.randrange(64)
    y0 = (l >> xa) & 1
    mc = 7; cnt = 0
    for a in range(64):
        if ((l >> a) & 1) != y0:
            c = (a ^ xa).bit_count()
            if c < mc: mc = c; cnt = 1
            elif c == mc: cnt += 1
    if mc == 7: mc = 0
    if F.flip_shell(l, xa) != (mc, cnt): mm += 1
print(f"  Hamming-shell parity mm={mm}/256")
assert mm == 0

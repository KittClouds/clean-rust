"""Pure-Python reference for arc_hybrid_v2_rs (exact Zhang-Nivre 2011 features + Goldberg-Nivre 2012 dynamic oracle)."""
import zlib
from collections import defaultdict
import ah_v2_bridge as B

BL = 0xFFFFFFF0
M64 = 0xFFFFFFFFFFFFFFFF
def mix(x):
    x &= M64; x ^= x >> 33; x = (x * 0xff51afd7ed558ccd) & M64; x ^= x >> 33; x = (x * 0xc4ceb9fe1a85ec53) & M64
    return (x ^ (x >> 33)) & M64
def hf(t, a, b): return mix(mix(((t * 0x9E3779B97F4A7C15) & M64) ^ a) ^ ((b * 0xC2B2AE3D27D4EB4F) & M64))
def hf3(t, a, b, c): return hf(hf(t, a, b), c, 0x517cc1b727220a95)
def bk(n): return 0 if n == 0 else 1 if n == 1 else 2 if n == 2 else 3 if n <= 4 else 4

def enc_sent(s, rid):
    return ([zlib.crc32(f.encode("utf-8")) for f in s.forms],
            [B.UID.get(t, B.UID["X"]) for t in s.upos],
            list(s.heads),
            [rid.get(r, 0) for r in s.rels])

def child_info(p, arcs, idx):
    if idx < 0: return (0, 0, BL, BL, BL, BL, BL, BL)
    lv = rv = 0; l1 = l2 = r1 = r2 = None
    for hh, d, rl in arcs:
        if hh == idx:
            if d < idx:
                lv += 1
                if l1 is None or d < l1[0]: l2 = l1[0] if l1 else None; l1 = (d, rl)
                elif l2 is None or d < l2: l2 = d
            elif d > idx:
                rv += 1
                if r1 is None or d > r1[0]: r2 = r1[0] if r1 else None; r1 = (d, rl)
                elif r2 is None or d > r2: r2 = d
    return (bk(lv), bk(rv), p[l1[0]] if l1 else BL, l1[1] if l1 else BL, p[r1[0]] if r1 else BL, r1[1] if r1 else BL, p[l2] if l2 is not None else BL, p[r2] if r2 is not None else BL)

def feats(w, p, st, b, arcs):
    n = len(w); ss = st[-3:]
    s0 = ss[-1] if ss else -1; s1 = ss[-2] if len(ss) > 1 else -1; s2 = ss[-3] if len(ss) > 2 else -1
    b0 = b if b < n else -1; b1 = b + 1 if b + 1 < n else -1; b2 = b + 2 if b + 2 < n else -1
    vw = lambda i: w[i] if i >= 0 else BL
    vp = lambda i: p[i] if i >= 0 else BL
    o = [hf(0, 0, 0)]
    for k, i in enumerate((s0, s1, s2, b0, b1, b2)):
        o.append(hf(10 + k, vw(i), 0)); o.append(hf(20 + k, vp(i), 0)); o.append(hf(30 + k, vw(i), vp(i)))
    for k, (x, y) in enumerate(((s0, b0), (s1, b0), (s0, b1), (s0, s1), (b0, b1))):
        o.append(hf(40 + k, vw(x), vw(y))); o.append(hf(50 + k, vp(x), vp(y))); o.append(hf(60 + k, vw(x), vp(y))); o.append(hf(70 + k, vp(x), vw(y)))
    o.append(hf3(80, vp(s0), vp(s1), vp(b0))); o.append(hf3(81, vp(s0), vp(b0), vp(b1))); o.append(hf3(82, vp(s2), vp(s1), vp(s0)))
    if s0 >= 0 and b0 >= 0:
        d = bk(b0 - s0); o.append(hf(90, d, 0)); o.append(hf3(91, d, vp(s0), vp(b0)))
    cs0, cs1, cb0 = child_info(p, arcs, s0), child_info(p, arcs, s1), child_info(p, arcs, b0)
    for k, c in enumerate((cs0, cs1, cb0)):
        o.append(hf(100 + k * 8, c[0], c[1])); o.append(hf(101 + k * 8, c[2], c[3])); o.append(hf(102 + k * 8, c[4], c[5])); o.append(hf(103 + k * 8, c[6], c[7]))
    o.append(hf3(130, vp(s0), vp(b0), cs0[2])); o.append(hf3(131, vp(s0), vp(b0), cs0[4])); o.append(hf3(132, vp(s0), vp(b0), cb0[2]))
    o.append(hf3(133, vp(s1), vp(s0), cs1[4])); o.append(hf3(134, vp(s1), vp(s0), cs0[2])); o.append(hf3(135, vp(s0), cs0[0], cs0[1]))
    return o

class Avg:
    def __init__(self): self.w = {}; self.tot = {}; self.last = {}; self.avg = {}; self.step = 0
    def raw(self, f, l): return sum(self.w.get((x, l), 0) for x in f)
    def avs(self, f, l): return sum(self.avg.get((x, l), 0.0) for x in f)
    def add(self, k, d): self.tot[k] = self.tot.get(k, 0) + (self.step - self.last.get(k, 0)) * self.w.get(k, 0); self.last[k] = self.step; self.w[k] = self.w.get(k, 0) + d
    def update(self, f, tr, pr):
        self.step += 1
        if tr == pr: return
        for x in f: self.add((x, tr), 1); self.add((x, pr), -1)
    def finalize(self):
        st = max(1, self.step)
        self.avg = {k: (self.tot.get(k, 0) + (self.step - self.last.get(k, 0)) * v) / st for k, v in self.w.items() if v or self.last.get(k, 0)}

class PyV2:
    def __init__(self, rels, rel_pair):
        self.rels = rels; self.rid = {r: i for i, r in enumerate(rels)}; self.t = Avg(); self.r = Avg()
        self.pair = {(B.UID.get(hp, B.UID["X"]), B.UID.get(dp, B.UID["X"]), 0 if k == "LA" else 1): [self.rid[x] for x in ls] for (hp, dp, k), ls in rel_pair.items()}
        self.log = []; self.rng = 0x9e3779b97f4a7c15

    def next_rand(self):
        x = self.rng; x ^= (x << 13) & M64; x ^= (x >> 7); x ^= (x << 17) & M64; self.rng = x; return x

    def rfeats(self, w, p, hh, d, kind, f):
        return f + [hf(210, kind, 0), hf(211, p[hh], p[d]), hf(212, w[hh], w[d]), hf(213, bk(abs(hh - d)), 0)]

    def dyn_loss(self, h, n, st, b, act):
        top = st[-1]
        if act == 2: return sum(1 for k in st if k != 0 and h[k] == b)
        hh = b if act == 0 else st[-2]; loss = 0; gh = h[top]
        if gh != hh and ((b <= gh < n) or gh in st[:-1]): loss += 1
        loss += sum(1 for k in range(b, n) if h[k] == top)
        loss += sum(1 for k in st[:-1] if k != 0 and h[k] == top)
        return loss

    def train_sent(self, s, explore_pct=0):
        w, p, h, r = enc_sent(s, self.rid); n = len(w); st = [0]; b = 1; arcs = []
        while b < n or len(st) > 1:
            top = st[-1]; valid = []
            if b < n and top != 0: valid.append(0)
            if len(st) > 1: valid.append(1)
            if b < n: valid.append(2)
            gold = min(valid, key=lambda a: (self.dyn_loss(h, n, st, b, a), a))
            f = feats(w, p, st, b, arcs)
            pred = max(valid, key=lambda l: (self.t.raw(f, l), l))
            self.t.update(f, gold, pred); self.log.append((0 << 30) | (gold << 15) | pred)
            take = pred if (explore_pct > 0 and (self.next_rand() % 100) < explore_pct) else gold
            if take in (0, 1):
                hh = b if take == 0 else st[-2]; d = top; rf = self.rfeats(w, p, hh, d, take, f); lab = r[d]
                rp = max(range(len(self.rels)), key=lambda l: (self.r.raw(rf, l), l))
                if h[d] == hh: self.r.update(rf, lab, rp); self.log.append((1 << 30) | (lab << 15) | rp)
                arcs.append((hh, d, lab if h[d] == hh else rp)); st.pop()
            else: st.append(b); b += 1

    def parse(self, s, beam=8):
        w, p, _, _ = enc_sent(s, self.rid); n = len(w); bm = [([0], 1, [], 0.0)]
        for _ in range(2 * max(0, n - 1) + 1):
            ex = []
            for st, b, arcs, sc in bm:
                if b >= n and len(st) == 1: ex.append((st, b, arcs, sc)); continue
                f = feats(w, p, st, b, arcs)
                if b < n: ex.append((st + [b], b + 1, arcs, sc + self.t.avs(f, 2)))
                if b < n and st[-1] != 0:
                    d = st[-1]; rf = self.rfeats(w, p, b, d, 0, f)
                    labs = self.pair.get((p[b], p[d], 0)) or list(range(len(self.rels)))
                    lab = max(labs, key=lambda l: (self.r.avs(rf, l), l)); rs = self.r.avs(rf, lab)
                    ex.append((st[:-1], b, arcs + [(b, d, lab)], sc + self.t.avs(f, 0) + rs))
                if len(st) > 1:
                    hh, d = st[-2], st[-1]; rf = self.rfeats(w, p, hh, d, 1, f)
                    labs = self.pair.get((p[hh], p[d], 1)) or list(range(len(self.rels)))
                    lab = max(labs, key=lambda l: (self.r.avs(rf, l), l)); rs = self.r.avs(rf, lab)
                    ex.append((st[:-1], b, arcs + [(hh, d, lab)], sc + self.t.avs(f, 1) + rs))
            ex.sort(key=lambda x: (x[3], len(x[2]), x[0], x[1]), reverse=True); bm = ex[:beam]
        cp = [x for x in bm if x[1] == n and x[0] == [0] and len(x[2]) == n - 1]
        if not cp: return False, None, set(), set()
        best = cp[0]; margin = (best[3] - cp[1][3]) if len(cp) > 1 else None
        rob = set(best[2])
        for x in cp[1:]: rob &= set(x[2])
        return True, margin, set(best[2]), rob

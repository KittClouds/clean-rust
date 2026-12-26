"""Independent second opinion on native outputs: every rule is written again here from its description, with
ordinary Python integers and remainders. Usage: oracle.py native-fixtures.json"""
import json, sys
d = json.load(open(sys.argv[1]))
bad = {}
def check(name, ok):
    n = bad.setdefault(name, [0, 0]); n[0] += 1; n[1] += not ok

def tri(x):
    x %= 256
    return x if x < 64 else 128 - x if x < 192 else x - 256
def V(x):  # doubled trapezoid sum of the wave
    return sum(tri(k) + tri(k + 1) for k in range(x % 256))
def rs(z, s):
    a = (abs(z) + ((1 << s) >> 1)) >> s
    return a if z >= 0 else -a
check("triangle", d["triangle"] == [tri(x) for x in range(256)])
check("potential", d["potential"] == [V(x) for x in range(256)])

for c in d["network"]:
    n = len(c["start"]); E = c["edges"]
    check("energy", c["energy"] == sum(w * V(c["start"][u] - c["start"][v]) for u, v, w in E))
    deg = [0] * n; cnt = [0] * n
    for u, v, w in E: deg[u] += abs(w); deg[v] += abs(w); cnt[u] += 1; cnt[v] += 1
    check("local gain", c["shift"] == [2 + x.bit_length() for x in deg])
    check("edge gain", c["edge_shift"] == [max(4, max(cnt[u], cnt[v]).bit_length() + abs(w).bit_length()) for u, v, w in E])
    p, res = c["start"][:], [0] * n
    tot, er = c["start"][:], [0] * len(E)
    for _ in range(100):
        f = [0] * n
        for u, v, w in E: f[u] += w * tri(p[v] - p[u]); f[v] += w * tri(p[u] - p[v])
        for i in range(n):
            z = res[i] + f[i] - c["pin_k"] * tri(2 * p[i]); q = rs(z, c["shift"][i]); res[i] = z - (q << c["shift"][i]); f[i] = q
        p = [(a + b + w) % 256 for a, b, w in zip(p, f, c["freq"])]
        g = [0] * n
        for k, (u, v, w) in enumerate(E):
            z = er[k] + w * tri(tot[v] - tot[u]); q = rs(z, c["edge_shift"][k]); er[k] = z - (q << c["edge_shift"][k]); g[u] += q; g[v] -= q
        tot = [a + b for a, b in zip(tot, g)]
    check("oscillators", p == c["end"] and res == c["res"])
    check("conservative exchange", tot == c["total"] and er == c["edge_res"] and sum(tot) == sum(c["start"]))

for c in d["algebra"]:
    val = []
    for op, a, b, x, y, z in c["nodes"]:
        if op == "ATOM": v = [t % x == y for t in range(700)]
        elif op == "WINDOW": v = [(t - y) % x < z for t in range(700)]
        elif op == "NOT": v = [not q for q in val[a]]
        elif op == "OR": v = [q or r for q, r in zip(val[a], val[b])]
        elif op == "SEQUENCE":
            v, armed = [], False
            for q, r in zip(val[a], val[b]):
                v.append(armed and r); armed = q or (armed and not v[-1])
        else: v = [q and r for q, r in zip(val[a], val[b])]
        val.append(v)
    check("temporal algebra", [t for t in range(700) if val[c["root"]][t]] == c["fires"])

# rhythm finder, straight from the written rules, with dictionaries instead of packed tables
LO, HI, UP, DOWN, BAR, DENSE, KEEP, GAIN, LOSS, DRIFT, SLEEP, CAP = 5, 48, 3, 4, 12, 6, 12, 3, 4, 1, 256, 16
class Finder:
    def __init__(s):
        s.pred = [None] * 4; s.score = {q: [0] * q for q in range(LO, HI + 1)}; s.ph = {q: 0 for q in range(LO, HI + 1)}
        s.dens = s.odd = s.quiet = s.prior = s.work = 0; s.asleep = False
    def predict(s): return [k for k, p in enumerate(s.pred) if p and p["down"] == 0]
    def grid(s, q, now, half):
        if 2 * q > HI: return True
        n = now[2 * q]; h = s.score[2 * q]
        return h[n] >= half and h[(n + q) % (2 * q)] >= half
    def observe(s, fired, x):
        s.dens += (65536 >> 6 if x else 0) - (s.dens >> 6); explained = False
        for k, p in enumerate(s.pred):
            if not p: continue
            s.work += 1; hit = k in fired
            if hit:
                b = p["beat"] % 2; p["beat"] += 1; h = p["half"]
                h[b] = min(h[b] + 1, 8) if x else max(h[b] - 1, 0)
                if h[b] == 0 and h[1 - b] >= 4 and 2 * p["per"] <= HI:
                    if s.prior == p["per"]: s.prior = 0
                    s.pred[k] = None; continue
                if x: p["conf"] = min(p["conf"] + GAIN, CAP); p["votes"] = p["missed"] = 0; explained = True
                elif p["early"]: p["votes"] = min(p["votes"], 0) - 1
                else:
                    p["missed"] = 1
                    if p["conf"] < KEEP: s.prior = p["per"]
                    if p["conf"] <= LOSS:
                        if abs(h[0] - h[1]) >= 3: s.prior = 0
                        s.pred[k] = None; continue
                    p["conf"] -= LOSS
                p["early"] = 0; p["down"] = p["per"]
            elif x:
                if p["down"] == 1: p["early"] = 1
                if p["missed"] and p["down"] == p["per"] - 1:
                    p["votes"] = max(p["votes"], 0) + 1; p["conf"] = min(p["conf"] + LOSS, CAP); explained = True
            if not hit: p["missed"] = 0
            p["down"] -= 1
            if abs(p["votes"]) >= DRIFT:
                if p["votes"] > 0: p["down"] = (p["down"] + 1) % p["per"]
                elif p["down"] > 0: p["down"] -= 1
                p["votes"] = 0
        odd = x and not explained
        s.odd += (65536 >> 6 if odd else 0) - (s.odd >> 6)
        s.quiet = 0 if odd else min(s.quiet + 1, 65535)
        if s.asleep:
            if s.odd < 1400: return
            s.asleep = False; s.quiet = 0
            for q in s.score: s.score[q] = [0] * q; s.ph[q] = 0
        elif s.quiet >= SLEEP: s.asleep = True; return
        bar = BAR + DENSE * ((s.dens > 6144) + (s.dens > 12288) + 2 * (s.dens > 18432))
        now = dict(s.ph); crossed = []
        for q in s.score:
            if not (x and explained):
                h = s.score[q]; c = now[q]
                if odd:
                    h[c] = min(h[c] + UP, 200)
                    if s.dens <= 24576 and h[c] >= (bar >> 1 if q == s.prior else bar): crossed.append(q)
                else: h[c] = max(h[c] - DOWN, 0)
            s.ph[q] = (now[q] + 1) % q
        s.work += HI - LO + 1
        best = next((q for q in crossed if s.grid(q, now, bar >> 2 if q == s.prior else bar >> 1)), None)
        if best is None or None not in s.pred: return
        if best == s.prior: s.prior = 0
        s.pred[s.pred.index(None)] = dict(per=best, down=best - 1, conf=KEEP, votes=0, missed=0, early=0, beat=0, half=[4, 4])
        m = best  # the new forecaster owns its own cell and all matching cells of its multiples
        while m <= HI:
            for j in range(m):
                if (j - (s.ph[m] + best - 1)) % best == 0: s.score[m][j] = 0
            m += best
for c in d["entrainment"]:
    f, ok = Finder(), True
    for t, ch in enumerate(c["pulses"]):
        fired = f.predict()
        if sum(1 << k for k in fired) != c["forecast"][t]: ok = False; break
        f.observe(fired, ch == "1")
    check("rhythm forecasts", ok and f.work == c["work"])

def crc(b):
    c = 0x5A
    for x in b:
        c ^= x
        for _ in range(8): c = ((c << 1) ^ (0x2F if c & 128 else 0)) & 255
    return c
for per, due, task, fl, ep, *b in d["orders"]:
    w = [per & 255, per >> 8 | (due >> 8) << 4, due & 255, task | fl << 4, ep]
    check("orders", b == w + [crc(w)])
print(json.dumps({"checks": {k: {"cases": v[0], "mismatches": v[1]} for k, v in bad.items()}, "verdict": "PASS" if not any(v[1] for v in bad.values()) else "FAIL"}, indent=1))
sys.exit(any(v[1] for v in bad.values()))

"""Answers the native program's problems again with separate, plain code: lists of states and dictionaries, no
shared tables. Also checks the two-state no-go fixture with exact numbers. Usage: oracle.py native-fixtures.json"""
import heapq, itertools, json, sys
from fractions import Fraction as Fr
D = json.load(open(sys.argv[1], encoding="utf-8"))
par = lambda v: bin(v).count("1") & 1
bad, done = {}, {}
def check(name, ok, info=""):
    done[name] = done.get(name, 0) + 1
    if not ok: bad.setdefault(name, []).append(str(info)[:300])

def worlds(n, obs, k):
    for x in range(1 << n):
        if len({d for m, p, d in obs if par(m & x) != p}) <= k: yield x
def verdict(answers):
    a = set(answers)
    return ("INCONSISTENT", None) if not a else ("RESOLVED", a.pop()) if len(a) == 1 else ("AMBIGUOUS", None)
agree = lambda got, want: got[0] == want[0] and (want[1] is None or got[1] == want[1])

for c in D["linear"]:
    n, q, obs = c["n"], c["q"], c["obs"]
    check("linear decisions", agree(c["plain"], verdict(par(q & x) for x in worlds(n, obs, 0))), c)
    # A decision outside the observed span stays open even if the fault budget left one world standing
    check("decisions with faults", agree(c["within_k"], verdict(par(q & x) for x in worlds(n, obs, c["k"]))), c)
    if c["plain"][0] == "RESOLVED":
        m = v = 0
        for i, (a, p, _) in enumerate(obs):
            if c["support"] >> i & 1: m ^= a; v ^= p
        check("support certificates", m == q and v == c["plain"][1], c)
    elif c["plain"][0] == "AMBIGUOUS":
        check("null witnesses", par(q & c["witness"]) == 1 and all(par(a & c["witness"]) == 0 for a, _, _ in obs), c)
    check("distances", c["distance"] == min(len({d for a, _, d in obs if par(a & h)}) for h in range(1 << n) if par(q & h)), c)

def quotient(rows, v):  # canonical remainder of v modulo the span of rows
    basis = []
    for r in rows:
        for b in basis: r = min(r, r ^ b)
        if r: basis.append(r)
    basis.sort(reverse=True)
    for b in basis: v = min(v, v ^ b)
    return v
def cheapest(rows, q, menu):
    best, heap = {0: 0}, [(0, 0)]; goal = quotient(rows, q)
    while heap:
        d, v = heapq.heappop(heap)
        if v == goal: return d
        if d > best[v]: continue
        for m, cost, *_ in menu:
            z = quotient(rows, v ^ m)
            if d + cost < best.get(z, 1 << 60): best[z] = d + cost; heapq.heappush(heap, (d + cost, z))
for c in D["plans"]:
    rows, menu = [o[0] for o in c["obs"]], c["menu"]
    d = cheapest(rows, c["q"], [m for m in menu if m[3] & 3 == 3])
    if d is not None: want = "ACQUIRABLE" if d else "RESOLVED"
    elif cheapest(rows, c["q"], [m for m in menu if m[3] & 1]) is not None: want = "AUTHORITY_DENIED"
    elif cheapest(rows, c["q"], menu) is not None: want = "INSTRUMENT_UNAVAILABLE"
    else: want = "STRUCTURALLY_UNOBSERVABLE"
    check("cheapest probe sets", c["outcome"] == want and (want != "ACQUIRABLE" or c["cost"] == d), (want, d, c))
    if want == "STRUCTURALLY_UNOBSERVABLE":
        check("menu-blind witnesses", par(c["q"] & c["witness"]) == 1 and not any(par(m & c["witness"]) for m in rows + [m[0] for m in menu]), c)
for c in D["fortify"]:
    best = None
    flips = [h for h in range(1 << c["n"]) if par(c["q"] & h)]
    for s in range(1 << len(c["menu"])):
        cost = sum(m[1] for i, m in enumerate(c["menu"]) if s >> i & 1)
        if best is not None and cost >= best: continue
        if all(len({m[2] for i, m in enumerate(c["menu"]) if s >> i & 1 and par(m[0] & h)}) > 2 * c["k"] for h in flips): best = cost
    check("fortified probe sets", (c["outcome"] == "ACQUIRABLE") == (best is not None) and (best is None or best == c["cost"]), (best, c))

def run(program, x):
    v = []
    for op, a, b, c, m in program:
        v.append({"INPUT": lambda: x >> a & 1, "CONST": lambda: a, "NOT": lambda: 1 - v[a], "AND": lambda: v[a] & v[b], "OR": lambda: v[a] | v[b], "XOR": lambda: v[a] ^ v[b],
                  "MUX": lambda: v[c] if v[a] else v[b], "ATLEAST": lambda: int(bin(m & x).count("1") >= a), "PARITY": lambda: par(m & x)}[op]())
    return v[-1]
for c in D["nonlinear"]:
    f = [run(c["program"], x) for x in range(64)]
    check("truth tables", sum(b << i for i, b in enumerate(f)) == c["table"], c)
    left = [x for x in range(64) if all(par(m & x) == par(m & c["state"]) for m in c["masks"])]
    check("nonlinear decisions", agree([c["outcome"], c["value"]], verdict(f[x] for x in left)), c)
    if c["outcome"] == "AMBIGUOUS":
        best = Fr(0); pick = {}
        for m in range(1, 64):
            if m & ~c["granted"] or bin(m).count("1") > 3: continue
            pairs = sum(1 for u in left for v in left if f[u] and not f[v] and par(m & (u ^ v)))
            pick[m] = Fr(pairs, 2 + bin(m).count("1")); best = max(best, pick[m])
        check("designed probes", (c["probe"][0] == "ACQUIRABLE") == (best > 0) and (best == 0 or pick[c["probe"][1]] == best), c)
for c in D["calibration"]:
    fit = [(a, b) for a in range(16) for b in (0, 1) if sum((par(a & m & 15) ^ b) != p for m, p, _ in c["obs"]) <= 1]
    if not fit: check("calibration", c["outcome"] == "INCONSISTENT", c); continue
    known = sum(1 << i for i in range(5) if len({(a | b << 4) >> i & 1 for a, b in fit}) == 1)
    a, b = fit[0]
    check("calibration", c["known"] == known and c["mask"] == a & known and (not known >> 4 or c["offset"] == b) and c["outcome"] == ("RESOLVED" if known == 31 else "AMBIGUOUS"), (fit, c))
for c in D["equivalence"]:
    x, y = c["x"], c["y"]; seen = {(0, c["b"]): 0}; todo = [(0, c["b"])]; first = None
    for s, t in todo:
        if any(x["out"][u][s] != y["out"][u][t] for u in (0, 1)): first = seen[s, t] + 1; break
        for u in (0, 1):
            z = (x["next"][u][s], y["next"][u][t])
            if z not in seen: seen[z] = seen[s, t] + 1; todo.append(z)
    check("machine comparisons", (c["outcome"] == "RESOLVED") == (first is None) and (first is None or first == len(c["word"])), c)
    if first:
        s, t = 0, c["b"]; diff = []
        for u in c["word"]: diff.append(x["out"][u][s] != y["out"][u][t]); s, t = x["next"][u][s], y["next"][u][t]
        check("separating words replayed", diff[-1] and not any(diff[:-1]), c)
for c in D["adaptive"]:
    def cost(left):
        if len({c["label"][i] for i in left}) == 1: return 0
        best = 1 << 30
        for price, reads in c["tests"]:
            parts = [tuple(i for i in left if reads[i] == v) for v in (0, 1)]
            if all(parts): best = min(best, price + max(map(cost, parts)))
        return best
    d = cost(tuple(range(6)))
    check("adaptive plans", c["cost"] == (-1 if d >= 1 << 30 else d), (d, c))
for c in D["belief"]:
    ms = c["machines"]; now = {(m, s, 0, 0, 0) for m in range(3) for s in range(16)}
    for act, mask, seen, inst in c["events"]:
        mid = set()
        for m, s, f, k, j in now:
            o, t = (par(mask & s), s) if act < 0 else (ms[m]["out"][act][s], ms[m]["next"][act][s])
            if o == seen or j == inst: mid.add((m, t, f, k, j)); continue
            if f < c["faults"]: mid.add((m, t, f + 1, k, j))
            if j == 0 and c["breakable"] >> (inst - 1) & 1: mid.add((m, t, f, k, inst))
        now = set(mid)
        for m, s, f, k, j in mid:
            if k >= c["shifts"]: continue
            now |= {(m, t, f, k + 1, j) for t in (range(16) if c["anywhere"] else [s ^ p for p in c["patterns"]])}
            now |= {(z, s, f, k + 1, j) for z in range(3) if c["switches"][m] >> z & 1}
    states = [sum(1 << s for s in {p[1] for p in now if p[0] == m}) for m in range(3)]
    check("moving beliefs", states == c["states"], (states, c))
    fates = set()
    for m in range(3):
        for s in range(16):
            if not states[m] >> s & 1: continue
            t, used, ok = s, 0, True
            for u in c["deed"]: used += ms[m]["toll"][u][t]; t = ms[m]["next"][u][t]; ok &= not c["forbidden"] >> t & 1
            fates.add(ok and bool(c["goal"] >> t & 1) and used <= c["limit"])
    check("rulings on deeds", c["ruling"] == ("NONE" if not fates else "UNRESOLVED" if len(fates) == 2 else "CERTIFIED" if True in fates else "REJECTED"), (fates, c))
c = D["circuits"]; rows = 255
size = {sum(1 << x for x in range(8) if x >> i & 1): 0 for i in range(3)} | {0: 0, rows: 0}
for z in range(1, c["gates"] + 1):
    new = {~t & rows for t, k in size.items() if k == z - 1}
    for a, ka in size.items():
        for b, kb in size.items():
            if ka + kb == z - 1: new |= {a & b, a | b, a ^ b}
    for t in new: size.setdefault(t, z)
check("circuit grammar", size == dict(zip(c["tables"], c["sizes"])), (len(size), len(c["tables"])))
for c in D["laws"]:
    fits = set()
    law = {"XOR": lambda s, v: s ^ v, "ADD": lambda s, v: s + v & 15, "AND": lambda s, v: s & v, "ROTATE": lambda s, v: (s << v | s >> 4 - v) & 15, "SET": lambda s, v: v}
    for m in c["machines"]:
        for u in range(3):
            for f in law:
                for v in range(1, 4) if f == "ROTATE" else range(1 if f == "ADD" else 0, 16):
                    for mask in range(16):
                        for flip in (0, 1):
                            nx, out = list(m["next"]), list(m["out"])
                            nx[u], out[u] = [law[f](s, v) for s in range(16)], [par(mask & s) ^ flip for s in range(16)]
                            left = set(range(16))
                            for act, probe, seen in c["events"]:
                                left = {s for s in left if par(probe & s) == seen} if act < 0 else {nx[act][s] for s in left if out[act][s] == seen}
                                if not left: break
                            if left: fits.add((tuple(map(tuple, nx)), tuple(map(tuple, out))))
    n = len(fits)
    check("law searches", c["outcome"] == ("UNSUPPORTED" if n == 0 else "RESOLVED" if n == 1 else "AMBIGUOUS" if n <= 16 else "CAPACITY_EXCEEDED") and c["kept"] == min(n, 16), (n, c["kept"], c["outcome"]))

# --- the no-go fixture, in exact numbers a + b*sqrt(3) + i*(c + d*sqrt(3)) ---
class Z:
    def __init__(s, a=0, b=0, c=0, d=0): s.v = tuple(map(Fr, (a, b, c, d)))
    def __add__(s, o): return Z(*(x + y for x, y in zip(s.v, o.v)))
    def __mul__(s, o):
        (a, b, c, d), (e, f, g, h) = s.v, o.v
        return Z(a*e + 3*b*f - c*g - 3*d*h, a*f + b*e - c*h - d*g, a*g + 3*b*h + c*e + 3*d*f, a*h + b*g + c*f + d*e)
    def __eq__(s, o): return s.v == o.v
    __hash__ = None
half, h = Z(Fr(1, 2)), Fr(1, 2)
rho = {"+": [[half, Z(c=-h)], [Z(c=h), half]], "-": [[half, Z(c=h)], [Z(c=-h), half]]}
weight = lambda r, m: sum((r[i][j] * m[j][i] for i in (0, 1) for j in (0, 1)), Z())
root = lambda a, b: Z(Fr(a), Fr(b))
P = lambda a, off: [[root(a, 0), off], [off, root(1 - a, 0)]]
web = [P(1, root(0, 0)), P(Fr(1, 4), root(0, Fr(1, 4))), P(Fr(1, 4), root(0, Fr(-1, 4)))]  # the record projector turned by 0, +120, -120 degrees
web += [P(1 - m[0][0].v[0], Z(*(-x for x in m[0][1].v))) for m in web]                   # and the companions
for m in web:
    prod = [[m[i][0] * m[0][j] + m[i][1] * m[1][j] for j in (0, 1)] for i in (0, 1)]
    check("no-go: real contexts are projectors", all(prod[i][j] == m[i][j] for i in (0, 1) for j in (0, 1)))
    check("no-go: real contexts weigh both states 1/2", weight(rho["+"], m) == half and weight(rho["-"], m) == half)
for a, b in itertools.product(range(-6, 7), range(-6, 7)):  # any real symmetric matrix of trace one
    m = P(Fr(a, 3), root(Fr(b, 5), Fr(a - b, 7)))
    check("no-go: every real symmetric trace-one matrix does", weight(rho["+"], m) == half and weight(rho["-"], m) == half)
Y = rho["+"]
check("no-go: the Pauli-Y context separates them", weight(rho["+"], Y) == Z(1) and weight(rho["-"], Y) == Z(0))
check("no-go: native answers", [c["outcome"] for c in D["no_go"]] == ["STRUCTURALLY_UNOBSERVABLE", "INSTRUMENT_UNAVAILABLE", "AUTHORITY_DENIED", "ACQUIRABLE"], D["no_go"])

print(json.dumps({"verdict": "FAIL" if bad else "PASS", "comparisons": done, "total": sum(done.values()), "disagreements": {k: [len(v), v[:2]] for k, v in bad.items()},
    "note": "arithmetic on two fixed two-by-two matrices; no physical system, no tomography"}, indent=1))
sys.exit(bool(bad))

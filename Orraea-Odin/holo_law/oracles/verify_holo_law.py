"""Works out every number of a holo-law-a001 run again and compares, receipts and file included.

Usage: python -I -B verify_holo_law.py RUN_DIR

Written from the rules, not from the Odin source, and by other means where there are any: vectors are single large
integers, a majority is a union of intersections, a relation is found from what it does to a law, separate origins are
counted over all subsets, the best probe over the whole domain, and the cascade works on sets. Same author as the
library, so a misreading of the rules would be shared.
"""
import hashlib, json, random, struct, sys
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from functools import lru_cache, reduce
from itertools import combinations
from pathlib import Path

M = (1 << 64) - 1
OK, INDEP, DERIVED, UNMASKED, CERTIFIED, AMBIGUOUS, PLURALITY, SHARED, TIE, ORPHAN, CIRCULAR, GRAMMAR, DOMAIN, VACUOUS, INACTIVE, NON_DISCRIM, CONTRADICTION, EQUIVALENT, CROSS = range(19)
BELNAP = {**dict.fromkeys((OK, INDEP, DERIVED, UNMASKED, CERTIFIED), 1), **dict.fromkeys((CIRCULAR, GRAMMAR, DOMAIN, CONTRADICTION, CROSS), 2),
          **dict.fromkeys((AMBIGUOUS, PLURALITY, SHARED, TIE, NON_DISCRIM, EQUIVALENT), 3), **dict.fromkeys((ORPHAN, VACUOUS, INACTIVE), 0)}


def mix(x):
    x = (x + 0x9E3779B97F4A7C15) & M
    x = (x ^ x >> 30) * 0xBF58476D1CE4E5B9 & M
    x = (x ^ x >> 27) * 0x94D049BB133111EB & M
    return x ^ x >> 31
def fold(h, words):
    for w in words: h = mix(h ^ (w & M))
    return h


# Laws are (gram, feat, a, b, c, d); relations are (gram, flip, (p0..p4)).
def valid(l):
    g, f, a, b, c, d = l
    if f not in (0, 1): return False
    line = abs(c) <= 32 and abs(d) <= 64 and (c, d) != (0, 0)
    if g == 0: return a in (0, 1) and abs(b) <= 16 and line
    if g == 1: return -16 <= a < b <= 16 and 0 < abs(c) <= 64 and d == 0
    return g == 2 and 1 <= a <= 15 and b in (0, 1) and line
def value(l, x0, x1, ctx):
    g, f, a, b, c, d = l
    x = (x0, x1)[f]
    if g == 1: return c if x in range(a, b) else 0
    on = (x < b if a else x >= b) if g == 0 else bin(ctx & a).count("1") % 2 == b
    return c * x + d if on else 0
def pack(l): return int.from_bytes(struct.pack("<BB4b2x", *l), "little")

XOR = {0: (0, 1), 1: (0,), 2: (0, 1, 2)}
def act(m, v):
    """What a relation does to any five numbers, whether they make a law or not."""
    g, flip, p = m
    return tuple(x ^ y if k in XOR[g] else (-x if flip and k > 2 else x) + y for k, (x, y) in enumerate(zip(v, p)))
def solve(gram, flip, v, w):
    """The relation with this flip that carries v to w: try nothing, see what is missing."""
    got = act((gram, flip, (0,) * 5), v)
    return gram, flip, tuple(x ^ y if k in XOR[gram] else y - x for k, (x, y) in enumerate(zip(got, w)))
def both(a, b): return [solve(a[0], f, a[1:], b[1:]) for f in (0, 1)]
def compact(a, b): return min(both(a, b), key=lambda m: (abs(m[2][3]) + abs(m[2][4]) + m[1], m[1]))
def carry(l, m):
    if not valid(l): return None, DOMAIN
    if l[0] != m[0]: return None, GRAMMAR
    d = (l[0],) + act(m, l[1:])
    return (d, OK) if valid(d) else (None, DOMAIN)
ZERO = (0,) * 5
def inverse(m): return solve(m[0], m[1], act(m, ZERO), ZERO)
def after(m1, m2): return m1[0], m1[1] ^ m2[1], act(m2, act(m1, ZERO))
def pack_relation(m):
    g, flip, p = m
    return g | flip << 8 | p[0] << 9 | (p[1] & 255) << 16 | (p[2] & 255) << 24 | (p[3] & 65535) << 32 | (p[4] & 65535) << 48


@lru_cache(None)
def vector(seed, words):
    v = 0
    for i in range(words):
        seed = mix(seed)
        v |= seed << 64 * i
    return v
def turned(v, words): return (v << 64 | v >> 64 * (words - 1)) & (1 << 64 * words) - 1
def majority(vecs, tie):
    def at_least(k):
        got = 0
        for some in combinations(vecs, k):
            common = -1
            for v in some: common &= v
            got |= common
        return got
    n = len(vecs)
    return at_least(n // 2 + 1) | (at_least(n // 2) & tie if n % 2 == 0 else 0)
LIMITS = {8: (108, 36), 16: (152, 52), 32: (204, 72)}


class Memory:
    def __init__(self, words, n_banks, nodes, names, edges):
        self.words, self.n, self.nodes, self.names = words, n_banks, nodes, names
        put = [[] for _ in range(n_banks)]
        for s, d, m in edges: put[(3 * d + s) % n_banks].append(self.key(s, d) ^ names[m])
        self.banks = [majority(v, vector(0x484F4C330001 + b, words)) if v else vector(0x484F4C339000 + b, words) for b, v in enumerate(put)]
    def key(self, s, d): return self.nodes[s] ^ turned(self.nodes[d], self.words)
    def ask(self, s, d):
        seen = self.banks[(3 * d + s) % self.n] ^ self.key(s, d)
        dots = [64 * self.words - 2 * (seen ^ v).bit_count() for v in self.names]
        order = sorted(dots, reverse=True) + [-100000]
        good = order[0] >= LIMITS[self.words][0] and order[0] - order[1] >= LIMITS[self.words][1]
        return (dots.index(order[0]) if good else None), order[0], order[0] - order[1]
    def flipped(self, n, seed):
        out = object.__new__(Memory)
        out.__dict__.update(self.__dict__)
        out.banks = []
        for b, v in enumerate(self.banks):
            hits = 0
            for i in random.Random(seed + b * 131).sample(range(64 * self.words), n): hits |= 1 << i
            out.banks.append(v ^ hits)
        return out
    def digest(self): return fold(0, [v >> 64 * i & M for v in self.banks for i in range(self.words)])


class Net:
    """edges: (src, dst, relation)"""
    def __init__(self, n, edges, node_seed, name_seed, salt=0):
        self.n, self.book = n, []
        for _, _, m in edges:
            if m not in self.book: self.book.append(m)
        self.no = {(s, d): i for i, (s, d, _) in enumerate(edges)}
        self.mem = Memory(32, 16, [vector(salt ^ node_seed + i, 32) for i in range(n)], [vector(salt ^ name_seed + i, 32) for i in range(len(self.book))],
                          [(s, d, self.book.index(m)) for s, d, m in edges])
        self.heard = {}
    def with_memory(self, mem):
        out = object.__new__(Net)
        out.__dict__.update(self.__dict__, mem=mem, heard={})
        return out
    def ask(self, s, d):
        if (s, d) not in self.heard: self.heard[s, d] = self.mem.ask(s, d)[0]
        return self.heard[s, d]


def separate(masks):
    masks = [m for m in masks if m]
    for k in range(len(masks), 0, -1):
        for some in combinations(masks, k):
            if sum(some) == reduce(int.__or__, some): return k
    return 0
def bits(ids): return sum(1 << i for i in ids)


def judge(net, records, target):
    """records: id -> (law, roots, edges, tier). Returns status, tier, law, roots, edges, agree, accused, support, valid, flags."""
    votes, circle, flags = {}, False, 0
    for s, (law, roots, edges, tier) in sorted(records.items()):
        if s == target: continue
        if roots >> target & 1 or any(edges >> e & 1 for (a, _), e in net.no.items() if a == target): circle = True; continue
        m = net.ask(s, target)
        if m is None or (s, target) not in net.no: continue
        got, st = carry(law, net.book[m])
        if st != OK: continue
        if not roots: flags |= 1; continue
        votes[s] = got, roots, edges | 1 << net.no[s, target]
    out = lambda st, tier=0, law=None, roots=0, edges=0, agree=frozenset(), accused=frozenset(), support=0, extra=0: dict(
        status=st, tier=tier, law=law, roots=roots, edges=edges, agree=set(agree), accused=set(accused), support=support, valid=len(votes), flags=flags | extra)
    if not votes: return out(CIRCULAR if circle else ORPHAN)
    count = Counter(v[0] for v in votes.values()).most_common()
    top, n = count[0]
    if n < 2 or 2 * n <= len(votes): return out(TIE if len(count) > 1 and count[1][1] == n else PLURALITY)
    pro, con = ({s for s, v in votes.items() if (v[0] == top) == side} for side in (True, False))
    roots, edges = 0, 0
    for s in pro: roots |= votes[s][1]; edges |= votes[s][2]
    for_it, against = separate([votes[s][1] for s in pro]), separate([votes[s][1] for s in con])
    # Two separate witnesses share neither an origin nor, therefore, a relation: no common root or edge is left.
    if for_it >= 2 and for_it > against: return out(UNMASKED if con else INDEP, 2, top, roots, edges, pro, con, for_it, 2 if con else 0)
    if con or roots.bit_count() < 2: return out(SHARED, support=for_it)
    return out(DERIVED, 1, top, roots, edges, pro, (), for_it)


def cascade(net, first, waves=6):
    """first: id -> law. The rules in the order the library states them."""
    known = {i: (l, 1 << i, 0, 2) for i, l in first.items()}
    r = dict(waves=0, settled=0, burned=net.n - len(first), unmasked=set(), cured=set(), acquitted=set(), withdrawn=set(), blamed_edges=set())
    accusers = {i: set() for i in range(net.n)}
    def drop(w, t):
        if t not in accusers[w]: return
        accusers[w].discard(t)
        if accusers[w]: return
        r["unmasked"].discard(w); r["cured"].discard(w); r["acquitted"].add(w)
        if w not in known and w in first: known[w] = (first[w], 1 << w, 0, 2)
    leaving = lambda w: bits(e for (s, _), e in net.no.items() if s == w)
    for wave in range(1, waves + 1):
        said = {t: judge(net, known, t) for t in range(net.n) if t not in known or known[t][2]}
        standing = {t for t in said if t in known}
        before = {t: set(v["agree"]) for t, v in said.items()}
        for t, v in said.items():
            for w in sorted(v["accused"]):
                backs = lambda u: w in before[u] or u == w and w in standing and said[u]["law"] == known[u][0]
                if any(u != t and said[u]["tier"] == 2 and backs(u) and separate([known[s][1] for s in before[u] - {w, t}]) >= 2 for u in said):
                    v["accused"].discard(w)
                    r["blamed_edges"].add(net.no[w, t])
                    drop(w, t)
        void = set()
        for t, v in said.items():
            for u, x in said.items():
                if x["accused"] & v["agree"]:
                    if x["support"] >= v["support"]: void.add(t)
                    if v["support"] >= x["support"]: void.add(u)
        fallen = {t for t in standing if t in void or BELNAP[said[t]["status"]] == 3 or said[t]["tier"] and said[t]["law"] != known[t][0]}
        while True:
            guilty = set().union(*[v["accused"] for t, v in said.items() if t not in void])
            tainted = 0
            for w in guilty | fallen: tainted |= leaving(w)
            more = {t for t, v in said.items() if v["edges"] & tainted} - void
            if not more: break
            void |= more
        for t in range(net.n):
            if t not in guilty | fallen and not (t in known and known[t][2] & tainted): continue
            known.pop(t, None)
            r["cured"].discard(t)
            if t not in guilty: r["withdrawn"].add(t)
            for w in accusers: drop(w, t)
        for w in guilty:
            accusers[w] |= {t for t, v in said.items() if t not in void and w in v["accused"]}
            r["unmasked"].add(w); r["acquitted"].discard(w)
        progress = bool(guilty | fallen)
        for t, v in said.items():
            if not v["tier"] or t in void or t in known: continue
            if t in r["unmasked"]: r["cured"].add(t)
            r["withdrawn"].discard(t)
            known[t] = v["law"], v["roots"], v["edges"], v["tier"]
            progress = True
        if not progress: r["settled"] = 1; break
        r["waves"] = wave
    return {k: v if isinstance(v, int) else bits(v) for k, v in r.items()}, known


def check_probes(law, probes, rivals=()):
    if not valid(law): return DOMAIN
    if not probes: return VACUOUS
    if any(value(law, *p[:3]) != p[3] for p in probes): return CONTRADICTION
    spoken = {p[:3] if law[0] == 1 else p[law[1]] for p in probes if p[3]}
    if len(spoken) < 2: return INACTIVE
    if any(r != law and all(value(r, *p[:3]) == p[3] for p in probes) for r in rivals): return NON_DISCRIM
    return OK
def best_probe(a, b, ctxs):
    places = [(x0, x1, c) for x0 in range(-8, 9) for x1 in range(-8, 9) for c in ctxs]
    gaps = [abs(value(a, *p) - value(b, *p)) for p in places]
    top = max(gaps)
    return places[gaps.index(top)], top, OK if top else EQUIVALENT
def analogy(a, b, c, probes):
    if not (valid(a) and valid(b) and valid(c)): return DOMAIN, 0, []
    if a[0] != b[0] or c[0] != a[0]: return GRAMMAR, 0, []
    cands = list(dict.fromkeys(d for d, st in (carry(c, m) for m in both(a, b)) if st == OK))
    if not cands: return DOMAIN, 0, []
    if not probes: return AMBIGUOUS if len(cands) > 1 else VACUOUS, 0, cands
    fit = [d for d in cands if all(value(d, *p[:3]) == p[3] for p in probes)]
    if len(fit) != 1: return AMBIGUOUS if fit else CONTRADICTION, 0, fit
    st = check_probes(fit[0], probes, [d for d in cands if d not in fit])
    return (CERTIFIED, 3, fit) if st == OK else (st, 0, fit)


def draw(r, g):
    f = r.randint(0, 1)
    if g == 0: return g, f, r.randint(0, 1), r.randint(-4, 4), r.choice([-4, -3, -2, -1, 1, 2, 3, 4]), r.randint(-6, 6)
    if g == 1:
        lo = r.randint(-5, 1)
        return g, f, lo, r.randint(lo + 2, 6), r.choice([-9, -7, -5, -3, 3, 5, 7, 9]), 0
    return g, f, r.randint(1, 15), r.randint(0, 1), r.choice([-3, -2, -1, 1, 2, 3]), r.randint(-5, 5)
def draw_other(r, than):
    while (l := draw(r, than[0])) == than: pass
    return l
def trial(r, g):
    laws, perm = [draw(r, g) for _ in range(8)], list(range(8))
    r.shuffle(perm)
    return laws, perm[:4], perm[4:], [(w, b) for b in perm[4:] for w in r.sample(perm[:4], 3)]

def H(f, a, b, c, d): return 0, f, a, b, c, d
def I(f, a, b, c): return 1, f, a, b, c, 0
LAWS = [H(0, 0, -2, 2, 1), H(0, 0, 0, 3, 4), H(0, 0, 2, -2, 5), H(0, 0, 1, 4, -3), H(1, 0, -1, 1, 6), H(1, 0, 3, -3, 2), H(0, 1, 0, 2, -4), H(1, 1, 2, -1, 3)]
NODES = 0xA3000001
def net_of(edges, seed, n=8): return Net(n, [(e[0], e[1], e[2] if len(e) > 2 else compact(LAWS[e[0]], LAWS[e[1]])) for e in edges], NODES, seed)
TRIPLE = [(s, t) for t in range(3, 8) for s in range(3)] + [(0, 1), (2, 1), (3, 1)]
POISONED = {0: LAWS[0], 1: H(0, 0, 0, 3, 11), 2: LAWS[2]}


# Parts that run side by side.
def triple_seeds(some):
    net = net_of(TRIPLE, 0xC3100001)
    out = Counter()
    for s in some:
        r, known = cascade(net.with_memory(net.mem.flipped(717, 100_000 + s * 10_000)), POISONED)
        n = sum(known.get(i, (0,))[0] == l for i, l in enumerate(LAWS))
        out.update(all_back=n == 8, laws_back=n, wrong_laws=len(known) - n, innocent_accused=r["unmasked"] & ~2 != 0, liar_caught=r["unmasked"] == 2)
    return out
def sweep(job):
    dim, banks, size = job
    w = dim // 64
    nodes, names = [vector(0x91000000 + dim * 100 + i, w) for i in range(40)], [vector(0x92000000 + dim * 100 + size * 10 + i, w) for i in range(size)]
    r, edges = random.Random(202600 + dim + banks * 7 + size), {}
    while len(edges) < 16:
        s, d = r.randrange(16), r.randrange(16)
        if s != d and (s, d) not in edges: edges[s, d] = r.randrange(size)
    mem = Memory(w, banks, nodes, names, [(*e, m) for e, m in edges.items()])
    out = {"hologram": mem.digest(), "false_snaps": sum(mem.ask(s, d)[0] is not None for s, d in [(s, d) for s in range(16, 36) for d in range(16, 36) if s != d][:200])}
    shown = None
    for pct in (0, 15, 25, 35, 45, 50):
        hurt = mem.flipped(dim * pct // 100, 55000 + pct + dim + banks + size)
        got = [hurt.ask(*e) for e in edges]
        out[f"hits{pct}"] = sum(g[0] == m for g, m in zip(got, edges.values()))
        out[f"wrong{pct}"] = sum(g[0] not in (None, m) for g, m in zip(got, edges.values()))
        if pct == 35: shown = got[0]
    return out, shown, list(edges.values())
def small_net(r, g):
    laws, alive, _, edges = trial(r, g)
    return laws, alive, alive[:2], edges
def deep_net(r, g):
    laws = [draw(r, g) for _ in range(16)]
    edges = [(w, t) for t in range(6, 16) for w in r.sample(range(t), 3)]
    edges += [(w, t) for t in range(6) for w in r.sample(range(6, 16), 2)]
    return laws, range(6), r.sample(range(6), 2), edges
def each_net(drawn, base, some, use):
    """Calls use(kind of fault, net, laws handed in, who lies, true laws) for every net and kind."""
    for net_no in some:
        for g in range(3):
            r = random.Random((base + net_no) * 10 + g)
            laws, alive, liars, edges = drawn(r, g)
            one = {i: laws[i] for i in alive}
            two, concert = dict(one), dict(one)
            one[liars[0]] = two[liars[0]] = draw_other(r, laws[liars[0]])
            two[liars[1]] = draw_other(r, laws[liars[1]])
            pair, victim = (edges[0][0], edges[1][0]), edges[0][1]
            for _ in range(200):
                lie = draw_other(r, laws[victim])
                made = [carry(lie, inverse(compact(laws[w], laws[victim])))[0] for w in pair]
                if None not in made: break
            bad = r.randrange(len(edges))
            bad_to = draw_other(r, laws[edges[bad][1]])
            tie = lambda to: Net(len(laws), [(s, d, compact(laws[s], to if i == bad and to else laws[d])) for i, (s, d) in enumerate(edges)], 0xAA550001, 0x55AA0001, net_no)
            sound, broken = tie(None), tie(bad_to)
            concert.update(zip(pair, made))
            honest = {i: laws[i] for i in alive}
            for k, (net, given, who) in enumerate(((sound, honest, ()), (sound, one, liars[:1]), (sound, two, liars), (sound, concert, pair), (broken, honest, ()))):
                if k != 3 or None not in made: use(k, net, given, who, laws)
def fresh(job):
    drawn, base, some = job
    out = [Counter() for _ in range(5)]
    def use(k, net, given, who, laws):
        c, known = cascade(net, given)
        right = [r[0] == laws[i] for i, r in known.items() if i not in given]
        out[k].update(nets=1, laws=sum(right), wrong=len(right) - sum(right), innocent=(c["unmasked"] & ~bits(who)).bit_count(),
                      liars=(c["unmasked"] & bits(who)).bit_count(), blamed=c["blamed_edges"].bit_count(), unsettled=1 - c["settled"])
    each_net(drawn, base, some, use)
    return out


def main(run):
    want, receipts = {}, []
    names = ("result", "aux", "metric_a", "metric_b", "status", "belnap", "tier", "organ", "gram", "flags", "ops")
    def receipt(organ, status, result=0, aux=0, a=0, b=0, tier=0, gram=0, flags=0, ops=0): receipts.append((result & M, aux, a, b, status, BELNAP[status], tier, organ, gram, flags, ops))
    def verdict(name, v):
        for k, x in dict(status=v["status"], belnap=BELNAP[v["status"]], tier=v["tier"], law=pack(v["law"]) if v["law"] else 0, roots=v["roots"], edges=v["edges"], accused=bits(v["accused"]), valid=v["valid"]).items(): want[f"{name}.{k}"] = x
        receipt(2, v["status"], mix(pack(v["law"])) if v["tier"] else 0, v["edges"], v["support"], len(v["accused"]), v["tier"], v["law"][0] if v["law"] else 0, v["flags"], v["valid"])
        return v
    def full(name, net, first):
        r, known = cascade(net, first)
        words = []
        for i in range(net.n):
            k = known.get(i)
            words += [pack(k[0]), k[1], k[2], k[3]] if k else [0] * 4
        want.update({f"{name}.{k}": x for k, x in r.items()} | {f"{name}.active": bits(known), f"{name}.records": fold(0, words), f"{name}.hologram": net.mem.digest()})
        tiers = [k[3] for k in known.values()]
        st = ORPHAN if len(known) < net.n else UNMASKED if r["unmasked"] else DERIVED if 1 in tiers else INDEP
        receipt(3, st, bits(known), r["unmasked"], r["burned"], r["waves"], min(tiers), 0, (8 if r["blamed_edges"] else 0) | (16 if r["withdrawn"] | r["acquitted"] else 0) | (0 if r["settled"] else 32), len(net.no))
        return known
    own = lambda ids: {i: (LAWS[i], 1 << i, 0, 2) for i in ids}

    pool = ProcessPoolExecutor(8)
    shapes = [(d, b, v) for d in (512, 1024, 2048) for b in (4, 8, 16) for v in (16, 32, 64)]
    later_triples = [pool.submit(triple_seeds, range(i, 200, 6)) for i in range(6)]
    later_sweep = [pool.submit(sweep, s) for s in shapes]
    later_fresh = [[pool.submit(fresh, (drawn, base, range(i, 200, 10))) for i in range(10)] for drawn, base in ((small_net, 700_000), (deep_net, 800_000))]

    want.update({"g0.warm_allocs": 0, "g0.receipt_bytes": 64, "g0.good_answers": 2 * 10_000 + 3 * len(range(0, 10_000, 16))})
    net = Net(8, [(i, 5, (0, 0, ZERO)) for i in range(5)], NODES, 0xB3000001)
    five = [H(0, 0, 0, 2, 1), H(0, 0, 0, 2, 1), H(0, 0, 0, 3, 5), H(0, 0, 0, -4, 2), H(0, 0, 0, 1, -7)]
    for name, laws in (("split", five), ("majority", five[:2] + five[:1] + five[3:]), ("tie", five[:3] + five[2:3])):
        verdict(f"g1.{name}", judge(net, {i: (l, 1 << i, 0, 2) for i, l in enumerate(laws)}, 5))

    full("g2.burned75", net_of([(0, 2), (1, 2), (0, 3), (1, 3), (0, 4), (2, 4), (3, 4), (1, 5), (2, 5), (3, 5), (2, 6), (4, 6), (5, 6), (3, 7), (4, 7), (5, 7)], 0xC3000001), {0: LAWS[0], 1: LAWS[1]})
    net = net_of(TRIPLE, 0xC3100001)
    full("g2.triple", net.with_memory(net.mem.flipped(717, 35)), POISONED)

    to = lambda l, s, d: carry(l, compact(LAWS[s], LAWS[d]))[0]
    back = lambda l, s, d: carry(l, inverse(compact(LAWS[s], LAWS[d])))[0]
    child2, child3 = (to(H(0, 0, -2, 2, 9), 0, d) for d in (2, 3))
    net = net_of([(2, 4), (3, 4), (1, 4)], 0xD3000001)
    pair = {2: (child2, 1, 1 << 10, 1), 3: (child3, 1, 1 << 11, 1)}
    verdict("g3.shared", judge(net, own([1]) | pair, 4))
    verdict("g3.single_root", judge(net, pair, 4))
    verdict("g3.no_origin", judge(net, {i: (l, 0, e, t) for i, (l, _, e, t) in pair.items()}, 4))
    verdict("g3.circular", judge(net_of([(2, 0), (3, 0)], 0xE3000001), {2: (child2, 0b100001, 1 << 20, 1), 3: (child3, 0b1000001, 1 << 21, 1)}, 0))
    bad1, bad2 = compact(LAWS[1], H(0, 0, 1, 4, 15)), compact(LAWS[2], H(0, 0, 1, -2, 7))
    verdict("g3.bad_edges", judge(net_of([(0, 3), (1, 3, bad1), (2, 3, bad2)], 0xF3000001), own(range(3)), 3))
    net = net_of([(0, 3), (1, 3), (2, 3)], 0xF3100001)
    more = lambda l: l[:5] + (l[5] + 8,)
    verdict("g3.naive_lie", judge(net, own([1]) | {i: (more(LAWS[i]), 1 << i, 0, 2) for i in (0, 2)}, 3))
    lie = H(0, 0, 1, 4, 11)
    fooled = verdict("g3.concerted_lie", judge(net, own([1]) | {i: (back(lie, i, 3), 1 << i, 0, 2) for i in (0, 2)}, 3))
    outside = [(x, 0, 0, value(LAWS[3], x, 0, 0)) for x in (-2, 1, 4, 7)]
    st = want["g3.concerted_lie.probes"] = check_probes(fooled["law"], outside)
    receipt(4, st, mix(pack(fooled["law"])), a=4, ops=4)
    want["g3.true_law.probes"] = check_probes(LAWS[3], outside, [fooled["law"]])
    net = net_of([(0, 5), (1, 5)] + [(i, 6) for i in range(5)], 0xF3200001, 7)
    lie = H(1, 0, 3, -3, 9)
    first = {0: back(lie, 0, 5), 1: back(lie, 1, 5), 2: LAWS[2], 3: LAWS[3], 4: LAWS[4]}
    full("g3.liars_vouch", net, first)
    verdict("g3.liars_vouch.alone", judge(net, {i: (l, 1 << i, 0, 2) for i, l in first.items()}, 5))
    full("g3.one_bad_edge", net_of([(0, 3), (1, 3, bad1), (2, 3), (0, 4), (1, 4), (2, 4)], 0xF3300001, 5), dict(enumerate(LAWS[:3])))

    law, rival = H(0, 0, 2, 3, 1), H(0, 0, 1, 3, 1)
    for name, l, probes, rivals in (("empty", law, [], []), ("inactive", law, [(x, 0, 0, 0) for x in (-5, -3, -1, 1)], []), ("one_place", law, [(2, k, 0, 7) for k in range(3)], []),
                                    ("one_point_c1", I(0, -2, 3, 5), [(0, 0, 0, 5)] * 2, []), ("rival_left", law, [(2, 0, 0, 7), (3, 0, 0, 10)], [rival]), ("contradiction", law, [(2, 0, 0, 7), (3, 0, 0, 11)], []),
                                    ("bad_law", I(0, 3, 3, 5), [(2, 0, 0, 7)], []), ("good", law, [(2, 0, 0, 7), (3, 0, 0, 10), (1, 0, 0, 0)], [rival])):
        st = check_probes(l, probes, rivals)
        want.update({f"g4.{name}": st, f"g4.{name}.tier": 3 if st == OK else 0})
        receipt(4, st, mix(pack(l)), a=len(probes), tier=3 if st == OK else 0, gram=l[0], ops=len(probes))

    for name, a, b, ctxs in (("reflection", I(0, -2, 3, 8), I(0, -2, 3, -2), [0]), ("same_on_domain", H(0, 0, -8, 2, 1), H(0, 0, -10, 2, 1), range(16)), ("two_axes", I(1, 1, 5, 9), H(0, 0, 3, -1, -4), range(16))):
        at, gap, st = best_probe(a, b, ctxs)
        want.update({f"g5.{name}.gap": gap, f"g5.{name}.status": st} | {f"g5.{name}.at{k}": v for k, v in enumerate(at)})
        receipt(5, st, at[0] & 65535 | (at[1] & 65535) << 16 | at[2] << 32, mix(pack(a)) ^ mix(pack(b)), gap, gram=a[0])
    r, h, total, same = random.Random(5), 0, 0, 0
    for _ in range(300):
        a = draw(r, r.randint(0, 2))
        b = draw(r, r.randint(0, 2))
        at, gap, st = best_probe(a, b, range(16))
        h, total, same = fold(h, (at[0] + 8, at[1] + 8, at[2], gap)), total + gap, same + (st == EQUIVALENT)
    want.update({"g5.pairs.gap_sum": total, "g5.pairs.equivalent": same, "g5.pairs.digest": h})

    for name, l, m in (("cross_grammar", law, (1, 0, (0, 2, 3, 5, 0))), ("interval_emptied", I(0, 0, 3, 5), (1, 0, (0, 4, 0, 0, 0)))):
        want[f"g6.{name}"] = st = carry(l, m)[1]
        receipt(0, st, aux=pack_relation(m), gram=l[0], ops=5)
    h, bad, swaps = 0, 0, 0
    for g in range(3):
        r = random.Random(606 + g)
        for _ in range(3000):
            a, b, c = draw(r, g), draw(r, g), draw(r, g)
            m1 = both(a, b)[r.randint(0, 1)]
            m2 = both(b, c)[r.randint(0, 1)]
            inv, m12 = inverse(m1), after(m1, m2)
            bad += carry(a, m1)[0] != b or carry(b, inv)[0] != a or carry(a, m12)[0] != c or after(m1, inv) != (g, 0, ZERO)
            swaps += after(m2, m1) != m12
            for m in (m1, inv, m12): h = fold(h, (m[1],) + m[2])
    want.update({"g6.identity_failures": bad, "g6.order_matters": swaps, "g6.identity_digest": h})

    def axioms(things, op, unit):
        """Bits: associative, left unit, right unit, inverse, commutative, idempotent."""
        pairs = [(a, b) for a in things for b in things]
        return sum(int(ok) << k for k, ok in enumerate((all(op(op(a, b), c) == op(a, op(b, c)) for a, b in pairs for c in things), all(op(unit, a) == a for a in things), all(op(a, unit) == a for a in things),
                   all(any(op(a, b) == unit == op(b, a) for b in things) for a in things), all(op(a, b) == op(b, a) for a, b in pairs), all(op(a, a) == a for a in things))))
    group = axioms([(0, 1, 2), (0, 2, 1), (1, 0, 2), (1, 2, 0), (2, 0, 1), (2, 1, 0)], lambda a, b: tuple(b[i] for i in a), (0, 1, 2))
    lists = axioms([format(i, "b")[1:] for i in range(1, 32)], lambda a, b: a + b, "")
    want.update({"g6.group_axioms": group, "g6.list_axioms": lists})
    for name, needs, has in (("w01_group", 7, group), ("w01_lists", 7, lists), ("w_cancel_group", 11, group), ("w_cancel_lists", 11, lists), ("nothing_declared", 0, lists)):
        want[f"g6.{name}"] = st = OK if needs and needs & has == needs else CROSS
        receipt(7, st, needs, has, needs & ~has)

    two, three, seven = (I(0, -2, 3, c) for c in (2, 3, 7))
    def tell(name, probes):
        st, tier, fit = analogy(two, three, seven, probes)
        want.update({f"g7.{name}.status": st, f"g7.{name}.tier": tier, f"g7.{name}.n": len(fit)} | {f"g7.{name}.law{k}": pack(fit[k]) if k < len(fit) else 0 for k in (0, 1)})
        receipt(6, st, *[mix(pack(l)) for l in fit] + [0] * (2 - len(fit)), len(fit), tier=tier, gram=fit[0][0] if fit else 0)
        return fit
    a, b = tell("open", [])
    tell("silent", [(x, 0, 0, 0) for x in (-5, 5, 6)])
    at = best_probe(a, b, [0])[0]
    tell("one_probe", [(*at, -2)])
    tell("resolved", [(*at, -2), (at[0] + 1, *at[1:], -2)])
    r, seen, certified = random.Random(707), Counter(), 0
    for i in range(100):
        a, b, c = (draw(r, i % 3) for _ in range(3))
        cands = analogy(a, b, c, [])[2]
        stranger, probes = draw_other(r, c), []
        for _ in range(400):
            p = r.randint(-8, 8), r.randint(-8, 8), r.randint(0, 15)
            if len(probes) == 4 or i % 5 == 0 or not cands: break
            said = value(cands[0], *p)
            if i % 5 == 1 and not said: probes.append((*p, 0))
            if i % 5 == 2 and said: probes = [(*p, said)] * 4
            if i % 5 == 3: probes.append((*p, r.randint(-40, 40)))
            if i % 5 == 4: probes.append((*p, value(stranger, *p) + 1))
        st, tier, _ = analogy(a, b, c, probes)
        seen[st] += 1
        certified += tier > 0
    want.update({"g7.bogus.certified": certified} | {f"g7.bogus.status{st}": n for st, n in seen.items()})

    false = wrong = right = 0
    for shape, later in zip(shapes, later_sweep):
        out, shown, stored = later.result()
        want.update({"g8.%d.%d.%d.%s" % (*shape, k): v for k, v in out.items()})
        false += out["false_snaps"]
        wrong += sum(v for k, v in out.items() if k.startswith("wrong"))
        right += sum(v for k, v in out.items() if k.startswith("hits"))
        if shape == (2048, 16, 32):
            receipt(1, ORPHAN if shown[0] is None else OK, -1 if shown[0] is None else shown[0], a=shown[1], b=shown[2], ops=32 * 32)
            table = stored
    receipt(8, OK, false, right, wrong, ops=27 * 200)
    for pct in (0, 15, 25, 35, 45, 50):
        ones = [[0] * 8 for _ in range(16)]
        for i in range(16):
            block = bytearray(table * 16)
            for hit in random.Random(55000 + pct + 2048 + 16 + 32 + i * 131).sample(range(2048), 2048 * pct // 100): block[hit // 8] ^= 1 << hit % 8
            for at, v in enumerate(block):
                for k in range(8): ones[at % 16][k] += v >> k & 1
        read = [None if any(abs(2 * n - 256) < 48 for n in o) else sum((n > 128) << k for k, n in enumerate(o)) for o in ones]
        got = []
        for i, t in enumerate(table):
            hits = sum(1 << b for b in random.Random(55000 + pct + 2048 + 16 + 32 + i * 131).sample(range(2048), 2048 * pct // 100))
            dots = {m: 2048 - 2 * (vector(0x92000000 + 2048 * 100 + 32 * 10 + t, 32) ^ hits ^ vector(0x92000000 + 2048 * 100 + 32 * 10 + m, 32)).bit_count() for m in range(32)}
            first, second = sorted(dots, key=dots.get, reverse=True)[:2]
            got.append(first if dots[first] >= 204 and dots[first] - dots[second] >= 72 else None)
        want[f"g8.slots.hits{pct}"] = sum(v == t for v, t in zip(got, table))
        want[f"g8.slots.wrong{pct}"] = sum(v not in (None, t) for v, t in zip(got, table))
        want[f"g8.copies.hits{pct}"] = sum(v == t for v, t in zip(read, table))
        want[f"g8.copies.wrong{pct}"] = sum(v not in (None, t) for v, t in zip(read, table))

    clean_ok = poison_ok = 0
    for k in range(6):
        seed = 2026122601 + k
        r = random.Random(seed)
        for g in range(3):
            laws, alive, burned, edges = trial(r, g)
            net = Net(8, [(s, d, compact(laws[s], laws[d])) for s, d in edges], 0xAA550001, 0x55AA0001, seed)
            net = net.with_memory(net.mem.flipped(512, seed + 25))
            first = {i: laws[i] for i in alive}
            at = f"g9.sealed{k + 1}.c{g}"
            known = full(f"{at}.clean", net, first)
            clean_ok += all(i in known and known[i][0] == l for i, l in enumerate(laws))
            first[alive[0]] = draw_other(r, laws[alive[0]])
            known = full(f"{at}.poisoned", net, first)
            poison_ok += sum(i in known and known[i][0] == l for i, l in enumerate(laws)) == 7 and want[f"{at}.poisoned.unmasked"] == (1 << alive[0] if any(s == alive[0] for s, _ in edges) else 0)
    want.update({"g9.clean_ok": clean_ok, "g9.poison_ok": poison_ok})
    for size, parts in zip(("small", "deep"), later_fresh):
        for k in range(5):
            whole = sum((later.result()[k] for later in parts), Counter())
            want.update({f"g9.{size}{k}.{key}": whole[key] for key in ("nets", "laws", "wrong", "innocent", "liars", "blamed", "unsettled")})
    whole = sum((later.result() for later in later_triples), Counter())
    want.update({f"g2.triple_seeds.{key}": whole[key] for key in ("all_back", "laws_back", "wrong_laws", "innocent_accused", "liar_caught")})
    pool.shutdown()
    for n, anchors, edges, book, banks in ((8, 2, 16, 16, 16), (64, 8, 192, 32, 16), (512, 32, 1536, 64, 32)):
        s = dict(anchors=8 * anchors, hologram=banks * 2048 // 8, morphisms=8 * book, identifiers=8 + n + 8 + book, provenance=16 * n)
        s["holo_total"] = sum(s.values())
        s.update(explicit_1x=8 * n, explicit_3x=24 * n, delta_code=8 + 6 * (n - 1), exact_graph=8 * anchors + 4 * edges + 8 * book + 16 * n,
                 edge_numbers=edges * (2 if n <= 256 else 4), exact_provenance=8 * n * (-(-n // 64) - (-edges // 64)))
        want.update({f"g9.storage{n}.{k}": v for k, v in s.items()})
        receipt(9, OK, s["holo_total"], s["exact_graph"], s["explicit_1x"], s["explicit_3x"])

    said = json.loads((run / "holo_law_run_raw.json").read_text())
    head = {k: said.pop(k) for k in ("package", "authority", "qualification", "gates_failed", "checks", "records", "chain_head")}
    bad = [f"{k}: run {said.get(k)}, checker {want.get(k)}" for k in sorted(said.keys() | want.keys()) if said.get(k) != want.get(k)]
    data = (run / "holo_law_snapshot.bin").read_bytes()
    magic, version, n, root = struct.unpack_from("<IHHQ", data)
    body = 16 + 64 * n
    file_ok = magic == 0x53414C48 and version == 1 and len(data) == body + 32 and hashlib.sha256(data[:body]).digest() == data[body:]
    h, fields = 0x484FA00100000001, 0
    for i in range(n):
        words = struct.unpack_from("<8Q", data, 16 + 64 * i)
        h = fold(h, words[:5] + words[6:])
        file_ok &= words[5] == h and words[4] == i + 1
        result, aux, a, b, _, _, status, belnap, tier, organ, gram, spare, flags, ops, tag = struct.unpack_from("<QQqqQQBBBBBBHII", data, 16 + 64 * i)
        file_ok &= tag == 0x484F4C31 and spare == 0
        for name, g, w in zip(names, (result, aux, a, b, status, belnap, tier, organ, gram, flags, ops), receipts[i] if i < len(receipts) else (None,) * 11):
            fields += 1
            if g != w: bad.append(f"receipt {i} {name}: run {g}, checker {w}")
    file_ok &= n == len(receipts) == head["records"] and root == h and head["chain_head"] == f"{h:016x}"
    if not file_ok: bad.append("the snapshot file or its chain")
    if head["gates_failed"]: bad.append("the run says a gate failed")
    for line in bad[:40]: print("MISMATCH", line)
    print(f"CHECKER VALUES={len(want)} RECEIPTS={n} RECEIPT_FIELDS={fields} MISMATCHES={len(bad)}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))

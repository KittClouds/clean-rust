"""Creative Eye population comparison. Run: python -I -B creative_eye.py <out json>.

Rebuilds the Pass I specification as recorded in the pinned R02 note (64 systems, 6 worlds, 3 actions, binary
required answer, opaque / random-binary / full-successor receipts, 4 binary probes, all 203 partitions) and the
population the LE04 Rust code actually generated. The original script is not on this host, so its RNG draw order
is unknown; `search` looks for an order that reproduces the note's published statistics exactly.
"""
import itertools, json, random, sys
from pathlib import Path

W, A, NS, DEPTH = 6, 3, 64, 4
PAIRS = list(itertools.combinations(range(W), 2))
NOTE = dict(mean_conflicts={"opaque": [7.1875, 12.6875, 13.9375, 14.109375, 14.109375],
                            "partial": [7.1875, 10.4375, 11.421875, 11.65625, 11.6875],
                            "full": [7.1875] * 5},
            extra_after_d1={"opaque": 45, "partial": 42, "full": 0},
            present_suffices_d4={"opaque": 3, "partial": 5, "full": 64},
            menu_insufficient_d4={"opaque": 30, "partial": 19, "full": 0},
            min_alphabet_d4={"opaque": 5.59375, "partial": 4.3125, "full": 1.96875},
            checks=dict(pair_horizon=14400, partition=194880, probe_subset=15360))


def conflicts(T, g, R):
    c = [{(u, v) for u, v in PAIRS if g[u] != g[v]}]
    for _ in range(DEPTH):
        cur = c[-1]
        nxt = set(cur)
        for u, v in PAIRS:
            for a in range(A):
                x, y = T[a][u], T[a][v]
                if R[a][u] == R[a][v] and x != y and (min(x, y), max(x, y)) in cur:
                    nxt.add((u, v))
                    break
        c.append(nxt)
    return c


def receipts(regime, T, g, bits, partial_is_successor_answer):
    if regime == "opaque":
        return [[0] * W for _ in range(A)]
    if regime == "full":
        return [list(T[a]) for a in range(A)]
    if partial_is_successor_answer:  # what le04_creative_eye.rs does
        return [[g[T[a][w]] for w in range(W)] for a in range(A)]
    return bits


def chromatic(edges):
    for k in range(1, W + 1):
        col = [0] * W

        def go(i):
            if i == W:
                return True
            for c in range(min(k, i + 1)):
                if all(col[j] != c for j in range(i) if (j, i) in edges):
                    col[i] = c
                    if go(i + 1):
                        return True
            return False
        if go(0):
            return k


def stats(pop, successor_answer_partial=False, full_checks=False):
    out = {k: {} for k in ("mean_conflicts", "extra_after_d1", "present_suffices_d4", "menu_insufficient_d4", "min_alphabet_d4")}
    for regime in ("opaque", "partial", "full"):
        sums, extra, present, menu, alpha = [0] * 5, 0, 0, 0, 0
        for T, g, probes, bits in pop:
            c = conflicts(T, g, receipts(regime, T, g, bits, successor_answer_partial))
            for d in range(5):
                sums[d] += len(c[d])
            extra += len(c[4]) > len(c[1])
            present += all(g[u] != g[v] for u, v in c[4])
            sig = lambda w: (g[w],) + tuple(p[w] for p in probes)
            menu += any(sig(u) == sig(v) for u, v in c[4])
            alpha += chromatic(c[4])
        out["mean_conflicts"][regime] = [s / NS for s in sums]
        out["extra_after_d1"][regime] = extra
        out["present_suffices_d4"][regime] = present
        out["menu_insufficient_d4"][regime] = menu
        out["min_alphabet_d4"][regime] = alpha / NS
    return out


def exhaustive_checks(pop):
    """Independent oracle: enumerate every action word, compare receipt traces and required outputs."""
    partitions = []

    def rec(p, m):
        if len(p) == W:
            partitions.append(tuple(p))
            return
        for l in range(m + 1):
            rec(p + [l], max(m, l + 1))
    rec([], 0)
    n = dict(pair_horizon=0, partition=0, probe_subset=0, mismatches=0, partitions=len(partitions))
    for T, g, probes, bits in pop:
        for regime in ("opaque", "partial", "full"):
            R = receipts(regime, T, g, bits, False)
            c = conflicts(T, g, R)
            traces = []
            for w in range(W):
                t = {}
                for L in range(DEPTH + 1):
                    for word in itertools.product(range(A), repeat=L):
                        x, rc = w, []
                        for a in word:
                            rc.append(R[a][x])
                            x = T[a][x]
                        t[word] = (tuple(rc), g[x])
                traces.append(t)
            for d in range(5):
                brute = {(u, v) for u, v in PAIRS
                         if any(len(word) <= d and traces[u][word][0] == traces[v][word][0] and traces[u][word][1] != traces[v][word][1]
                                for word in traces[u])}
                for pair in PAIRS:
                    n["pair_horizon"] += 1
                    n["mismatches"] += (pair in brute) != (pair in c[d])
                for p in partitions:
                    n["partition"] += 1
                    n["mismatches"] += all(p[u] != p[v] for u, v in c[d]) != all(p[u] != p[v] for u, v in brute)
                for mask in range(16):
                    sig = lambda w: (g[w],) + tuple(probes[i][w] for i in range(4) if mask >> i & 1)
                    n["probe_subset"] += 1
                    n["mismatches"] += all(sig(u) != sig(v) for u, v in c[d]) != all(sig(u) != sig(v) for u, v in brute)
    return n


def draw(seed, order, style):
    r = random.Random(seed)
    f = {"randrange": lambda n: r.randrange(n), "randint": lambda n: r.randint(0, n - 1),
         "choice": lambda n: r.choice(range(n))}[style]
    pop = []
    for _ in range(NS):
        parts = {}
        for name in order:
            if name == "T":
                parts[name] = [[f(W) for _ in range(W)] for _ in range(A)]
            elif name == "g":
                parts[name] = [f(2) for _ in range(W)]
            elif name == "P":
                parts[name] = [[f(2) for _ in range(W)] for _ in range(4)]
            else:
                parts[name] = [[f(2) for _ in range(W)] for _ in range(A)]
        pop.append((parts["T"], parts["g"], parts["P"], parts["R"]))
    return pop


def flat(s):
    return (s["mean_conflicts"], s["extra_after_d1"], s["present_suffices_d4"], s["menu_insufficient_d4"], s["min_alphabet_d4"])


res = {"note": NOTE}
matches, tried = [], 0
for order in itertools.permutations("TgPR"):
    for style in ("randrange", "randint", "choice"):
        tried += 1
        pop = draw(20261213, order, style)
        if sum(len(conflicts(T, g, [[0] * W] * A)[0]) for T, g, _, _ in pop) != 460:  # note: 7.1875 * 64
            continue
        if flat(stats(pop)) == flat(NOTE):
            matches.append(("".join(order), style))
res["draw_order_search"] = dict(tried=tried, exact_matches=matches)
pop = draw(20261213, matches[0][0], matches[0][1]) if matches else draw(20261213, "TgPR", "randrange")
res["population_used"] = "exact reconstruction" if matches else "same specification, different draws"
res["rebuilt_binary_spec"] = stats(pop)
res["rebuilt_exhaustive_checks"] = exhaustive_checks(pop)
many = [stats(draw(s, "TgPR", "randrange")) for s in range(200)]
rng_of = lambda f: [min(map(f, many)), max(map(f, many))]
res["spec_range_over_200_seeds"] = {
    "mean_conflicts_d0": rng_of(lambda s: s["mean_conflicts"]["opaque"][0]),
    "mean_conflicts_d4_opaque": rng_of(lambda s: s["mean_conflicts"]["opaque"][4]),
    "mean_conflicts_d4_partial": rng_of(lambda s: s["mean_conflicts"]["partial"][4]),
    **{f"extra_after_d1_{r}": rng_of(lambda s: s["extra_after_d1"][r]) for r in ("opaque", "partial")},
    **{f"menu_insufficient_{r}": rng_of(lambda s: s["menu_insufficient_d4"][r]) for r in ("opaque", "partial")}}
# LE04's partial receipt is the successor's required answer: show it can never add a conflict
v = 0
for s in range(200):
    for T, g, _, bits in draw(s, "TgPR", "randrange"):
        c = conflicts(T, g, receipts("partial", T, g, bits, True))
        v += c[4] != c[0]
res["le04_partial_regime"] = dict(systems_tested=200 * NS, systems_where_depth_adds_a_conflict=v)
Path(sys.argv[1]).write_text(json.dumps(res, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in res.items() if k != "note"}))

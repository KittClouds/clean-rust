"""Independent check of echomantia-a001. Reads the raw run and the snapshot, rebuilds every world, and works each
answer out again by another route: whole-number walk counts, breadth-first search, bridge removal, plain division.
Usage: python -I -B verify_echo.py RUN_DIR [RUN_DIR...]"""
import hashlib, itertools, json, pathlib, struct, sys

BAD = []
CHECKS = 0
M64 = (1 << 64) - 1
BIG = (1 << 61) - 1


def check(good, what):
    global CHECKS
    CHECKS += 1
    if not good:
        BAD.append(what)


# ---- worlds ----
def from_masks(masks):
    return [{v for v in range(64) if m >> v & 1} for m in masks]


def box(*size, wrap):
    points = list(itertools.product(*map(range, size)))
    index = {p: i for i, p in enumerate(points)}
    g = [set() for _ in points]
    for p in points:
        for axis, n in enumerate(size):
            q = p[axis] + 1
            if q == n and not wrap:
                continue
            other = index[p[:axis] + (q % n,) + p[axis + 1:]]
            if other != index[p]:
                g[index[p]].add(other)
                g[other].add(index[p])
    return g


def from_edges(n, edges):
    g = [set() for _ in range(n)]
    for a, b in edges:
        g[a].add(b)
        g[b].add(a)
    return g


def tree(n):
    return from_edges(n, [(u, (u - 1) // 2) for u in range(1, n)])


def cube(k):
    return from_edges(1 << k, [(u, u ^ 1 << i) for u in range(1 << k) for i in range(k)])


ROOK = from_edges(16, [(a, b) for a in range(16) for b in range(a) if a // 4 == b // 4 or a % 4 == b % 4])
SHRI = from_edges(16, [(4 * x + y, 4 * ((x + i) % 4) + (y + j) % 4) for x in range(4) for y in range(4) for i, j in ((0, 1), (1, 0), (1, 1))])
KNOWN = {
    "rook_4x4": ROOK, "cube_6": cube(6), "ring_16": box(16, wrap=True), "ring_18": box(18, wrap=True),
    "torus_2x4x8": box(2, 4, 8, wrap=True), "grid_4x4x4": box(4, 4, 4, wrap=False), "torus_4x4x4": box(4, 4, 4, wrap=True),
    "torus_4x8": box(4, 8, wrap=True), "torus_4x4": box(4, 4, wrap=True), "tree_31": tree(31), "tree_64": tree(64),
    "k_2_3": from_edges(5, [(a, 2 + b) for a in range(2) for b in range(3)]),
    "k_32_32": from_edges(64, [(a, 32 + b) for a in range(32) for b in range(32)]),
    "two_separate_lines": from_edges(8, [(0, 1), (1, 2), (2, 3), (4, 5), (5, 6), (6, 7)]),
}
_two = box(4, 4, wrap=True)
KNOWN["two_rooms_32"] = from_edges(32, [(a + k, b + k) for k in (0, 16) for a in range(16) for b in _two[a]] + [(0, 16)])


def bfs(g, start):
    dist = {start: 0}
    queue = [start]
    for u in queue:
        for v in g[u]:
            if v not in dist:
                dist[v] = dist[u] + 1
                queue.append(v)
    return dist


def fingerprint(g):
    """Same for any renaming of the ports; tells rook and Shrikhande apart through the triangles around a port."""
    rows = []
    for u in range(len(g)):
        d = list(bfs(g, u).values())
        around = sorted(len(g[v] & g[u]) for v in g[u])
        fours = sum(len(g[a] & g[b] & g[u]) for a in g[u] for b in g[u] & g[a])
        rows.append((tuple(d.count(k) for k in range(max(d) + 1)), tuple(around), fours))
    return sorted(rows)


def sound(g):
    return all(u not in g[u] and all(v < len(g) and u in g[v] for v in g[u]) for u in range(len(g)))


def same_world(g, name, what):
    check(sound(g), what + ": not a simple graph")
    check(fingerprint(g) == fingerprint(KNOWN[name]), what + ": wrong world")


# ---- walks and recurrences ----
def walks(g, source, receiver, count):
    """Exact numbers of walks of length 0, 1, 2, ..."""
    level, out = {source: 1}, []
    for _ in range(count):
        out.append(level.get(receiver, 0))
        up = {}
        for u, c in level.items():
            for v in g[u]:
                up[v] = up.get(v, 0) + c
        level = up
    return out


def rank(rows, p):
    rows, r = [list(row) for row in rows], 0
    for col in range(len(rows[0])):
        k = next((i for i in range(r, len(rows)) if rows[i][col] % p), None)
        if k is None:
            continue
        rows[r], rows[k] = rows[k], rows[r]
        inv = pow(rows[r][col], -1, p)
        for i in range(r + 1, len(rows)):
            f = rows[i][col] * inv % p
            if f:
                rows[i] = [(a - f * b) % p for a, b in zip(rows[i], rows[r])]
        r += 1
    return r


def hankel_rank(s, p):
    k = (len(s) + 1) // 2
    return rank([[s[i + j] % p for j in range(k)] for i in range(k)], p)


def follows(poly, s, p):
    return all(sum(c * s[t - i] for i, c in enumerate(poly)) % p == 0 for t in range(len(poly) - 1, len(s)))


# ---- random numbers, as documented in the world ----
def mix(z):
    z = ((z ^ z >> 30) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ z >> 27) * 0x94D049BB133111EB) & M64
    return z ^ z >> 31


class Rng:
    def __init__(self, seed):
        self.state = seed

    def below(self, n):
        self.state = (self.state + 0x9E3779B97F4A7C15) & M64
        return (mix(self.state) >> 32) * n >> 32


# ---- gates ----
def gate_0(d):
    check(d["mod257_errors"] == d["mod263_errors"] == d["inverse_errors"] == d["hot_allocations"] == 0, "g0 counts")
    check(d["hot_rounds"] >= 10000 and d["receipt_bytes"] == 64 and d["chart_bytes"] == 1216, "g0 sizes")


def chips():
    bits = [1, 0, 0, 0, 0]
    while len(bits) < 31:
        bits.append(bits[-5] ^ bits[-3])
    return [1 if b else -1 for b in bits]


def simulate(neighbours, spec, start, ticks, pad):
    """Rounded leapfrog on any graph, one dictionary per time level."""
    deg_shift, c_shift, damp = spec
    now = {u: 0 for u in neighbours}
    now[start] = 1024
    old, out = dict(now), [1024]
    for _ in range(1, ticks):
        out.append(now[start])
        new = {}
        for u, around in neighbours.items():
            lap = (sum(now[v] for v in around) + pad(u) * now[u]) // 2 ** deg_shift - now[u]
            speed = now[u] - old[u]
            drag = 0
            if damp:
                drag = (abs(speed) + 2 ** (damp - 1)) // 2 ** damp * (1 if speed >= 0 else -1)
            new[u] = max(-32768, min(32767, 2 * now[u] - old[u] + lap // 2 ** c_shift - drag))
        old, now = now, new
    return out


def gate_1(d):
    check([r["d"] for r in d["ranging"]] == [4, 7, 11], "ranging cases")
    for r in d["ranging"]:
        # method of images: a pulse on a line with a mirror of opposite sign at the wall
        heard, wall = {}, r["origin"] + r["d"]
        for t in range(1, 64):
            here = -sum(512 for s in (-t, t) if 2 * wall - (r["origin"] + s) == r["origin"])
            if here:
                heard[t] = here
        first = min(heard)
        check((r["tick"], r["amp"], r["wake"], r["line"]) == (first, heard[first], 0, wall) and first == 2 * r["d"], f"ranging {r['d']}")
    c = chips()
    check(d["chips"] == c, "chips")
    check(d["autocorrelation"] == [31] + [-1] * 30, "autocorrelation")
    arms = {}
    for arm in d["noise"]:
        rng, one, coded = Rng(d["noise_seed"]), 0, 0
        for _ in range(d["noise_trials"]):
            if arm["bell"]:
                noise = [sum(rng.below(347) - 173 for _ in range(12)) for _ in range(31)]
            else:
                noise = [rng.below(1201) - 600 for _ in range(31)]
            spike = [x + (arm["dirac_peak"] // 2 if t == 12 else 0) for t, x in enumerate(noise)]
            one += spike.index(max(spike)) == 12
            rx = [x + arm["mls_peak"] // 2 * c[t - 12] for t, x in enumerate(noise)]
            score = [sum(rx[(i + k) % 31] * c[i] for i in range(31)) for k in range(31)]
            coded += score.index(max(score)) == 12
        check((one, coded) == (arm["dirac_hits"], arm["mls_hits"]), "noise " + arm["arm"])
        arms[arm["arm"]] = (one, coded)
    check(d["noise_trials"] == 500 and arms["equal_peak_512"][1] >= 475 and 90 <= arms["equal_peak_512"][0] <= 160, "equal peak")
    for name, dirac, mls in (("equal_energy_262k", 512, 92), ("equal_energy_8126k", 2850, 512)):
        check(arms[name][0] >= arms[name][1] and abs(dirac ** 2 - 31 * mls ** 2) * 1000 < dirac ** 2, name)
    x, w = d["wht_in"], d["wht_out"]
    check(w == [sum(-v if bin(i & k).count("1") & 1 else v for i, v in enumerate(x)) for k in range(64)], "wht")
    check(sum(v * v for v in w) == 64 * sum(v * v for v in x) and d["parseval_errors"] == 0, "parseval")
    check([l["dims"] for l in d["lattices"]] == [2, 3], "lattice cases")
    for l in d["lattices"]:
        k = l["dims"]
        points = set(itertools.product(range(9), repeat=k))
        near = {p: [q for a in range(k) for s in (-1, 1) if (q := p[:a] + (p[a] + s,) + p[a + 1:]) in points] for p in points}
        check(l["rounded"] == simulate(near, (k, 0, 0), (4,) * k, 10, lambda u: 2 ** k - 2 * k), f"lattice {k} rounded")
        # unrounded: ticks before the wall matters depend only on the number of walks, tick t scaled by 2^(kt)
        counts, spread = [], {(0,) * k: 1}
        for _ in range(10):
            counts.append(spread.get((0,) * k, 0))
            up = {}
            for p, n in spread.items():
                for a in range(k):
                    for s in (-1, 1):
                        q = p[:a] + (p[a] + s,) + p[a + 1:]
                        up[q] = up.get(q, 0) + n
            spread = up
        size = 2 ** k
        polys = [[1], [size]]
        while len(polys) < 10:
            a, b = polys[-1] + [0], polys[-2] + [0, 0]
            polys.append([(2 * size - 2 * k) * a[i] - size ** 2 * b[i] + (a[i - 1] if i else 0) for i in range(len(a))])
        check(l["unrounded"] == [sum(c * counts[i] for i, c in enumerate(p)) for p in polys], f"lattice {k} unrounded")
        check(l["wake"] == sum(v != 0 for v in l["rounded"][3:]) >= 3 and l["wake_unrounded"] == sum(v != 0 for v in l["unrounded"][3:]) >= 3, f"lattice {k} wake")


def gate_2(d):
    want = [("rook_4x4", 16, 3), ("cube_6", 16, 7), ("ring_16", 16, 0), ("ring_16", 24, 9), ("ring_18", 16, 0), ("ring_18", 24, 10),
            ("torus_2x4x8", 16, 0), ("torus_2x4x8", 24, 0), ("torus_2x4x8", 32, 14)]
    check([(m["name"], m["samples"]) for m in d["moments"]] == [w[:2] for w in want], "moment cases")
    for m, (name, n, order) in zip(d["moments"], want):
        what = f"moments {name} {n}"
        g = from_masks(m["adj"])
        same_world(g, name, what)
        exact = walks(g, m["origin"], m["origin"], 200)
        check(m["m257"] == [x % 257 for x in exact[:n]] and m["m263"] == [x % 263 for x in exact[:n]], what + " values")
        true_order = hankel_rank(exact[:129], BIG)  # the recurrence of the real numbers, in a field too big to hide it
        check(m["rank"] == hankel_rank(m["m257"], 257), what + " rank")
        if order:
            check(true_order == order == m["order"] and m["status"] == "OK_EXACT" and m["rollout_hits"] == 8 and 2 * order + 1 <= n, what)
            check(len(m["poly"]) == order + 1 and m["poly"][0] == 1 and follows(m["poly"], exact, 257), what + " recurrence")
        else:
            check(2 * true_order + 1 > n and m["status"] == "REFUSED_INSUFFICIENT_LEN" and 2 * m["order"] + 1 > n, what)
    rook = d["moments"][0]["poly"]
    check(rook == [1, -6 % 257, -4 % 257, 24], "rook polynomial")

    check([w["name"] for w in d["waves"]] == ["exact_line_8", "rounded_torus_4x4", "rounded_damped_torus_4x4"], "wave cases")
    for w in d["waves"]:
        g, s = from_masks(w["adj"]), w["echo"]
        true_rank = hankel_rank(s, BIG)
        check(w["rank"] == hankel_rank(s, 257) and w["order"] >= w["rank"], w["name"] + " rank")
        if w["law"] == "EXACT_SPLIT":
            # a line with silent ends is a ring of twice the length holding the pulse and its negative image
            ring = 2 * (len(g) + 1)
            level = {1: 1024, ring - 1: -1024}
            images = [sum(level.get((1 + s_) % ring, 0) for s_ in (-t, t)) // 2 for t in range(len(s))]
            check(s == images, w["name"] + " echo")
            check(w["cert"] and w["status"] == "OK_EXACT" and w["order"] == true_rank <= 2 * len(g), w["name"])
        else:
            near = {u: g[u] for u in range(len(g))}
            check(s == simulate(near, (w["deg_shift"], w["c_shift"], w["damp_shift"]), 0, len(s), lambda u: 0), w["name"] + " echo")
            # more independent rows than any linear world of this size can produce
            check(true_rank > 2 * len(g) and not w["cert"] and w["status"] == "REFUSED_NON_LINEAR_DRIFT", w["name"])

    rook, shri = from_masks(d["rook"]["adj"]), from_masks(d["shrikhande"]["adj"])
    same_world(rook, "rook_4x4", "rook")
    check(sound(shri) and fingerprint(shri) == fingerprint(SHRI) != fingerprint(ROOK), "shrikhande")
    kinds = ["LIN_1PT", "LIN_2PT", "NONLIN_1PT_SQ", "ZENO_UNIFORM", "ZENO_LOCALIZED", "HADAMARD_2PT"]
    check([a["kind"] for a in d["apertures"]] == kinds, "aperture cases")
    for a in d["apertures"]:
        for g, u, key in ((rook, d["rook_origin"], "rook"), (shri, d["shrikhande_origin"], "shrikhande")):
            v, lit = min(g[u]), g[u]
            shell = [g[x] & lit if x in lit else set() for x in range(len(g))]
            if a["kind"] == "LIN_1PT":
                want = [x % 257 for x in walks(g, u, u, 16)]
            elif a["kind"] == "LIN_2PT":
                want = [x % 257 for x in walks(g, u, v, 16)]
            elif a["kind"] == "NONLIN_1PT_SQ":
                want, x = [], [int(i == u) for i in range(16)]
                for _ in range(16):
                    want.append(x[u])
                    x = [sum(x[j] for j in g[i]) ** 2 % 257 for i in range(16)]
            elif a["kind"] == "ZENO_UNIFORM":
                want = [sum(walks(shell, p, q, 4)[t] for p in lit for q in lit) for t in range(4)]
            elif a["kind"] == "ZENO_LOCALIZED":
                edges = sum(len(shell[p]) for p in lit)
                triangles = sum(q in g[p] and r in g[q] and p in g[r] for p, q, r in itertools.permutations(sorted(lit), 3))
                want = [len(lit), 0, edges, triangles]
            else:
                both = g[u] & g[v]
                want = [len(both), sum(q in g[p] for p in both for q in both)]
            check(a[key] == want, f"aperture {a['kind']} {key}")
        check(a["differ"] == (a["rook"] != a["shrikhande"]) == (kinds.index(a["kind"]) >= 4), "aperture " + a["kind"])
    check(d["apertures"][4]["rook"][3] == 12 and d["apertures"][4]["shrikhande"][3] == 0, "trace")
    check(d["apertures"][5]["rook"] == [2, 2] and d["apertures"][5]["shrikhande"] == [2, 0], "coincidence")
    check(d["told_apart_by"] == "ZENO_LOCALIZED", "told apart")


def cube_verdict(g):
    """Winkler: a connected two-colourable graph fits in a cube exactly when 'parallel' is transitive on its edges."""
    n = len(g)
    if len(bfs(g, 0)) < n:
        return "REFUSED_NON_PARTIAL_CUBE", 0
    dist = [bfs(g, u) for u in range(n)]
    if any(dist[0][u] % 2 == dist[0][v] % 2 for u in range(n) for v in g[u]):
        return "REFUSED_ODD_CYCLE", 0
    edges = [(u, v) for u in range(n) for v in g[u] if u < v]
    if len({frozenset(w for w in range(n) if dist[v][w] < dist[u][w]) for a, b in edges for u, v in [(a, b) if dist[0][a] < dist[0][b] else (b, a)]}) > 64:
        return "REFUSED_DIM_OVERFLOW", 0
    classes = {}
    for u, v in edges:
        row = frozenset(i for i, (x, y) in enumerate(edges) if dist[x][u] + dist[y][v] != dist[x][v] + dist[y][u])
        classes.setdefault(row, 0)
        classes[row] += 1
    if any(len(row) != count for row, count in classes.items()):
        return "REFUSED_NON_PARTIAL_CUBE", 0
    return "OK_EXACT", len(classes)


def component(g, start, without=()):
    seen, stack = {start}, [start]
    while stack:
        u = stack.pop()
        for v in g[u]:
            if v not in seen and {u, v} != set(without):
                seen.add(v)
                stack.append(v)
    return seen


def gate_3(d):
    want = {"grid_4x4x4": 9, "torus_4x4x4": 6, "cube_6": 6, "torus_4x8": 6, "tree_31": 30, "tree_64": 63, "two_rooms_32": 9,
            "k_2_3": "REFUSED_NON_PARTIAL_CUBE", "rook_4x4": "REFUSED_ODD_CYCLE", "k_32_32": "REFUSED_DIM_OVERFLOW",
            "two_separate_lines": "REFUSED_NON_PARTIAL_CUBE"}
    check([c["name"] for c in d["charts"]] == list(want), "chart cases")
    for c in d["charts"]:
        g, name = from_masks(c["adj"]), c["name"]
        same_world(g, name, "chart " + name)
        verdict, dim = cube_verdict(g)
        check((c["status"], c["dim"]) == (verdict, dim) and want[name] == (dim or verdict), "chart verdict " + name)
        check(c["billed"] == len(g) + 1, "chart bill " + name)
        n, x = len(g), c["coords"]
        if verdict != "OK_EXACT":
            check(not any(x) and c["routed"] == c["isometric"] == 0, "chart refusal " + name)
            continue
        dist = [bfs(g, u) for u in range(n)]
        check(all(bin(x[u] ^ x[v]).count("1") == dist[u][v] for u in range(n) for v in range(n)), "isometry " + name)
        check(c["routed"] == c["isometric"] == n * n, "routing " + name)
    check(d["over_64_ports"] == "REFUSED_DIM_OVERFLOW", "over 64")
    t = d["torus_against_cube"]
    check(t["status"] == "REFUSED_AMBIGUOUS_LABEL" and t["proved_same"], "torus against cube")
    pair = {}  # an explicit renaming: a 4-ring is a square, so each axis becomes two bits
    for i, p in enumerate(itertools.product(range(4), repeat=3)):
        pair[i] = sum((v ^ v >> 1) << 2 * k for k, v in enumerate(p))
    torus, six = KNOWN["torus_4x4x4"], KNOWN["cube_6"]
    check(all({pair[v] for v in torus[u]} == six[pair[u]] for u in range(64)), "torus is the cube")

    sizes = {"tori_32_32": (32, 32), "grids_15_15": (15, 15), "tori_16_32": (16, 32), "open_grids_32_32": (32, 32)}
    check([b["name"] for b in d["bottlenecks"]] == list(sizes), "bottleneck cases")
    for b in d["bottlenecks"]:
        found = 0
        for i, trial in enumerate(b["trials"]):
            g, what = from_masks(trial["adj"]), f"bottleneck {b['name']} {i}"
            n = len(g)
            bridges = [(u, v) for u in range(n) for v in g[u] if u < v and len(component(g, u, (u, v))) < n]
            check(sound(g) and len(bridges) == 1, what + " bridges")
            rooms = component(g, bridges[0][0], bridges[0]), component(g, bridges[0][1], bridges[0])
            check(sorted(map(len, rooms)) == sorted(sizes[b["name"]]), what + " rooms")
            side = {u for u in range(n) if trial["side"] >> u & 1}
            ends = sum(len(g[u]) for u in side)
            check(trial["cut"] == sum(v not in side for u in side for v in g[u]) and trial["bal"] == min(ends, sum(map(len, g)) - ends), what + " cut")
            hit = side in rooms and {trial["u"], trial["v"]} == set(bridges[0])
            check(hit or not b["gated"], what)
            found += hit
        check(found == b["found"] and len(b["trials"]) == 50 and b["gated"] == (b["name"] != "open_grids_32_32"), b["name"] + " count")


def heal(before, after, origin):
    """What the described procedure must do: one launch, then flashes from the audible shell inward."""
    heard = walks(after, origin, origin, 16)
    chart, bill, asked = [set(s) for s in before], 1, set()
    while True:
        said = walks(chart, origin, origin, 16)
        wrong = next((t for t in range(16) if any((heard[t] - said[t]) % p for p in (257, 263))), None)
        exact = next((t for t in range(16) if heard[t] != said[t]), None)
        check(wrong == exact, "the two primes hid a difference")
        if wrong is None:
            return chart, bill
        dist = bfs(chart, origin)
        for u in sorted((u for u in dist if dist[u] <= (wrong - 1) // 2 and u not in asked), key=lambda u: (-dist[u], u)):
            asked.add(u)
            bill += 1
            if chart[u] != after[u]:
                for v in chart[u] ^ after[u]:
                    chart[v] ^= {u}
                chart[u] = set(after[u])
                break
        else:
            return None, bill


def toggled(g, edits):
    g = [set(s) for s in g]
    for a, b in edits:
        if a != b:
            g[a] ^= {b}
            g[b] ^= {a}
    return g


def gate_4(d):
    check([w["name"] for w in d["worlds"]] == ["torus_4x4", "torus_4x8", "cube_6", "tree_31"], "g4 worlds")
    limits = {"random_two_cuts": 8, "random_one_added": 6}
    for w in d["worlds"]:
        g, name, origin = from_masks(w["adj"]), w["name"], w["origin"]
        same_world(g, name, "g4 " + name)
        n = len(g)
        edges = [(u, v) for u in range(n) for v in range(u) if v in g[u]]
        gaps = [(u, v) for u in range(n) for v in range(u) if v not in g[u]]
        whole = {
            "no_change": [()], "every_single_cut": [(e,) for e in edges], "all_two_cuts": list(itertools.combinations(edges, 2)),
            "all_one_added": [(e,) for e in gaps], "all_one_cut_one_added": list(itertools.product(edges, gaps)),
        }
        names = ["no_change", "every_single_cut", "random_two_cuts", "random_one_added", "all_two_cuts", "all_one_added", "all_one_cut_one_added"]
        check([s["name"] for s in w["sets"]] == (names if name == "torus_4x4" else names[:2]), f"g4 {name} sets")
        for s in w["sets"]:
            what = f"g4 {name} {s['name']}"
            listed = [((t[0], t[1]), (t[2], t[3])) for t in s["trials"]]
            trials = whole.get(s["name"], listed)
            check(len(trials) == s["count"] and s["unnoticed"] == 0, what + " count")
            check(s["repaired"] == (0 if s["name"] == "no_change" else s["count"]), what + " repaired")
            total = 0
            for i, edits in enumerate(trials):
                after = toggled(g, edits)
                chart, bill = heal(g, after, origin)
                check(chart == after, f"{what} {i}")
                total += bill
            check(total == s["probes"], what + " probes")
            for i, t in enumerate(s["trials"]):
                after = toggled(g, listed[i])
                check(t[4] == heal(g, after, origin)[1] and t[6] == 1 and t[5] == (1 if after == g else 3), f"{what} trial {i}")
            if s["name"] in limits:
                real = [[e for e in t if e[0] != e[1]] for t in listed]
                pool, k = (edges, 2) if s["name"] == "random_two_cuts" else (gaps, 1)
                check(len(real) == 30 and all(len(set(t)) == k and set(t) <= set(pool) for t in real), what + " edits")
                check(s["probes"] < limits[s["name"]] * 30, what + " mean")
            if name == "torus_4x4" and s["name"] == "every_single_cut":
                check(s["count"] == 32 and s["probes"] * 2 < 11 * 32, what + " mean")

    want = {"same_spectrum_swap": False, "leaf_moved_to_a_twin": False, "cut_beyond_seven_steps": False, "cut_at_seven_steps": True}
    check([b["name"] for b in d["blind_spots"]] == list(want), "blind cases")
    for b in d["blind_spots"]:
        before, after = from_masks(b["before"]), from_masks(b["after"])
        unheard = walks(before, b["origin"], b["origin"], 16) == walks(after, b["origin"], b["origin"], 16)
        check(before != after and unheard != want[b["name"]] == b["chart_right"], "blind " + b["name"])
        check(b["probes"] == heal(before, after, b["origin"])[1] and b["status"] == ("OK_EXACT" if unheard else "OK_REVISED"), "blind bill " + b["name"])


# ---- snapshot ----
def absorb(h, word):
    return mix(((h ^ word) + 0x9E3779B97F4A7C15) & M64)


def snapshot(data):
    magic, version, n_charts, n_receipts, zero = struct.unpack_from("<8s4I", data)
    check((magic, version, zero) == (b"ECHOMNT1", 1, 0) and len(data) == 24 + 1216 * n_charts + 64 * n_receipts + 32, "snapshot head")
    check(hashlib.sha256(data[:-32]).digest() == data[-32:], "snapshot seal")
    root, receipts, stages = 0, [], set()
    for i in range(n_receipts):
        raw = data[24 + 1216 * n_charts + 64 * i:][:64]
        words = struct.unpack("<8Q", raw)
        for k, word in enumerate(words):
            if k != 2:
                root = absorb(root, word)
        check(words[2] == root and words[0] == i + 1, f"receipt {i} chain")
        stage, kind, status, flags = raw[24:28]
        check(stage <= 4 and kind <= 8 and 1 <= status <= 10, f"receipt {i} codes")
        receipts.append(raw)
        stages.add(stage)
    check(stages == {0, 1, 2, 3, 4} and n_charts == 4, "snapshot covers every stage")
    for i in range(n_charts):
        raw = data[24 + 1216 * i:][:1216]
        n, dim, origin, is_cube = struct.unpack_from("<HHBB", raw, 1088)
        g = from_masks(struct.unpack_from(f"<{n}Q", raw))
        coords = struct.unpack_from(f"<{n}Q", raw, 512)
        exact = walks(g, origin, origin, 16)
        check(sound(g) and struct.unpack_from("<32H", raw, 1024) == tuple([x % 257 for x in exact] + [x % 263 for x in exact]), f"chart {i} moments")
        check(raw[1152:] in receipts, f"chart {i} receipt")
        h = absorb(0, 144)
        for word in struct.unpack_from("<144Q", raw):
            h = absorb(h, word)
        check(struct.unpack_from("<Q", raw, 1208)[0] == h, f"chart {i} digest")
        verdict, want = cube_verdict(g)
        check((is_cube, dim) == (int(verdict == "OK_EXACT"), want), f"chart {i} dimension")
        if is_cube:
            dist = [bfs(g, u) for u in range(n)]
            check(all(bin(coords[u] ^ coords[v]).count("1") == dist[u][v] for u in range(n) for v in range(n)), f"chart {i} labels")


def main():
    folders = [pathlib.Path(p) for p in sys.argv[1:]]
    if not folders:
        sys.exit(__doc__)
    raws = [((f / "echomantia_run_raw.json").read_bytes(), (f / "echomantia.snapshot").read_bytes()) for f in folders]
    check(all(r == raws[0] for r in raws), "runs differ")
    run = json.loads(raws[0][0])
    check(run["pass"] == [True] * 5, "the run itself reports a failure")
    for name, gate in (("g0", gate_0), ("g1", gate_1), ("g2", gate_2), ("g3", gate_3), ("g4", gate_4)):
        gate(run[name])
    snapshot(raws[0][1])
    for what in BAD[:20]:
        print("MISMATCH", what)
    print(f"ORACLE_CHECKS={CHECKS} MISMATCHES={len(BAD)}")
    sys.exit(1 if BAD else 0)


main()

"""Checks a kintsugi run without its code.

The rules are written again from their description, with plain lists of places instead of bit sets. All holes are done at
once: one whole number of 2^cells bits says for every hole whether a cell is alive.
Usage: python -I -B verify_kintsugi.py RUN_DIR [quick]"""
import collections, concurrent.futures, hashlib, itertools, json, math, pathlib, struct, sys

AROUND = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]
SEED = 0x6B1D7500


class Picture:
    def __init__(self, rows, states):
        """rows of letters; states: clay, gold, frame"""
        self.cell = {(x, y): ord(c) - 64 for y, r in enumerate(rows) for x, c in enumerate(r) if c != "."}
        self.w, self.h, self.states, self.visible = len(rows[0]), len(rows), sum(states), states[0] + states[1] if states[2] else sum(states)
        self.order = sorted(self.cell, key=lambda p: (p[1], p[0]))
        near = {(x + dx, y + dy) for x, y in self.cell for dx, dy in AROUND} | set(self.cell)
        self.views = [(tuple(self.cell.get((x + dx, y + dy), 0) for dx, dy in AROUND), self.cell.get((x, y), 0)) for x, y in sorted(near)]
        self.known = {}

    def fit(self, own, around):
        """what agrees with most of the neighbours; the own state only decides between equals"""
        key = own, around
        if key not in self.known:
            seen = [(d, s) for d, s in enumerate(around) if s]
            best, labels = 0, set()
            for view, label in self.views:
                n = sum(view[d] == s for d, s in seen)
                if n > best: best, labels = n, set()
                if n == best and n: labels.add(label)
            self.known[key] = own if not seen or own and own in labels else labels.pop() if len(labels) == 1 else 0
        return self.known[key]

    def heal(self, world, limit=300):
        """(is it the picture, steps)"""
        world = {p: v for p, v in world.items() if v}
        todo = {(x + dx, y + dy) for x, y in world for dx, dy in AROUND} | set(world)
        for t in range(limit):
            new = {}
            for x, y in todo:
                own = world.get((x, y), 0)
                v = self.fit(own, tuple(world.get((x + dx, y + dy), 0) for dx, dy in AROUND))
                if v != own: new[x, y] = v
            if not new: return world == self.cell, t
            for p, v in new.items():
                if v: world[p] = v
                else: world.pop(p, None)
            if any(not -11 <= c <= 30 for p in new for c in p): return False, t
            todo = {(x + dx, y + dy) for x, y in new for dx, dy in AROUND} | set(new)
        return False, limit


def load(design): return Picture(design["rows"].split("/"), design["states"])


def squares(p, n): return [(x, y) for y in range(p.h - n + 1) for x in range(p.w - n + 1)]


def every_hole(p, by_arrows=None):
    """[healed, all, steps, any so many may go], healed by number of cells lost"""
    n, everything = len(p.order), (1 << (1 << len(p.order))) - 1
    alive = []
    for b in range(n):  # bit m of alive[b] is bit b of m
        pattern, have = ((1 << (1 << b)) - 1) << (1 << b), 2 << b
        while have < 1 << n: pattern |= pattern << have; have *= 2
        alive.append(pattern)
    number, needs = {c: i for i, c in enumerate(p.order)}, []
    for x, y in p.order:
        around = [(d, number[x + dx, y + dy]) for d, (dx, dy) in enumerate(AROUND) if (x + dx, y + dy) in number]
        if by_arrows is not None: needs.append([[k] for d, k in around if (p.order[k], (x, y)) in by_arrows]); continue
        enough = []
        for size in range(1, len(around) + 1):
            for some in itertools.combinations(around, size):
                have = {k for _, k in some}
                if any(set(e) <= have for e in enough): continue
                if {label for view, label in p.views if all(view[d] == p.cell[p.order[k]] for d, k in some)} == {p.cell[x, y]}: enough.append(sorted(have))
        needs.append(enough)
    lost, steps, now, whole_at = None, 0, alive[:], []
    while True:
        whole = everything
        for a in now: whole &= a
        whole_at.append(whole)
        new = []
        for a, enough in zip(now, needs):
            for e in enough:
                v = now[e[0]]
                for k in e[1:]: v &= now[k]
                a |= v
            new.append(a)
        if new == now: break
        now, steps = new, steps + 1
    whole = whole_at[-1]
    data = whole.to_bytes((1 << n) // 8, "little")
    counts = [0] * (n + 1)
    ones = [bin(i).count("1") for i in range(256)]
    split = [[sum(1 for b in range(8) if v >> b & 1 and ones[b] == k) for k in range(4)] for v in range(256)]
    groups = collections.defaultdict(collections.Counter)
    size = 4096  # holes with the same upper bits lie together
    for at in range(0, len(data), size):
        up = bin(at).count("1")
        chunk = data[at:at + size]
        if chunk == b"\xff" * size: groups[up]["full"] += 1; continue
        for i, v in enumerate(chunk):
            if v: groups[up + ones[i & 255] + ones[i >> 8]][v] += 1
    for up, c in groups.items():
        for v, many in c.items():
            if v == "full":
                for k in range(16): counts[n - up - k] += many * math.comb(15, k) if k <= 15 else 0
            else:
                for k in range(4): counts[n - up - k] += many * split[v][k]
    safe = 0
    while safe < n and counts[safe + 1] == math.comb(n, safe + 1): safe += 1
    return [whole.bit_count() - 1, (1 << n) - 2, steps, safe], counts


def tour_arrows(p):
    """the round trip the run takes: first one found going N, NE, E, ... from the first cell"""
    path, tries = [p.order[0]], [0]
    while path:
        x, y = path[-1]
        while tries[-1] < 8:
            dx, dy = AROUND[tries[-1]]; tries[-1] += 1
            to = x + dx, y + dy
            if len(path) == len(p.cell):
                if to == path[0]: return set(zip(path, path[1:] + path[:1]))
            elif to in p.cell and to not in path: path.append(to); tries.append(0); break
        else: path.pop(); tries.pop()


def grows(design):
    p = load(design)
    ok, steps = p.heal({tuple(design["seed"]): p.cell[tuple(design["seed"])]})
    side = 0
    for n in range(1, min(p.w, p.h)):
        if not all(p.heal({c: v for c, v in p.cell.items() if not (x <= c[0] < x + n and y <= c[1] < y + n)})[0] for x, y in squares(p, n)): break
        side = n
    return [p.states, len(p.cell), steps if ok else -1, side]


def wrong(design, size, edge, part, parts):
    p, tried, bad, most = load(design), 0, 0, 0
    patches = [[(x + b % size, y + b // size) for b in range(size * size)] for y in range(-1, p.h + 2 - size) for x in range(-1, p.w + 2 - size)]
    patches = [q for q in patches if all(0 < p.cell.get(c, 0) <= p.visible for c in q) != edge]
    for q in patches[part::parts]:
        for content in itertools.product(range(p.states + 1), repeat=size * size):
            ok, t = p.heal({**p.cell, **dict(zip(q, content))})
            tried += 1; bad += not ok; most = max(most, t if ok else 0)
    return tried, bad, most


def splitmix(s):
    def rand(n):
        nonlocal s
        s = s + 0x9E3779B97F4A7C15 & 2**64 - 1
        z = (s ^ s >> 30) * 0xBF58476D1CE4E5B9 & 2**64 - 1
        z = (z ^ z >> 27) * 0x94D049BB133111EB & 2**64 - 1
        return ((z ^ z >> 31) >> 32) * n >> 32
    return rand


def both(design, wrongs, rounds):
    p, rand, whole = load(design), splitmix(SEED + 1000 + wrongs), 0
    for _ in range(rounds):
        x, y = rand(p.w - 3), rand(p.h - 3)
        world = {c: v for c, v in p.cell.items() if not (x <= c[0] < x + 4 and y <= c[1] < y + 4)}
        k = 0
        while k < wrongs:
            c = p.order[rand(len(p.order))]
            if p.cell[c] > p.visible: continue
            world[c] = rand(p.states) + 1
            k += 1
        whole += p.heal(world)[0]
    return whole


def at_random(design, pct, rounds):
    p, rand, whole = load(design), splitmix(SEED + pct), 0
    for _ in range(rounds): whole += p.heal({c: p.cell[c] for c in p.order if not rand(100) < pct})[0]
    return whole


def snapshot(designs):
    M = 2**64 - 1
    def mix(h, v):
        x = (h ^ v & M) * 0x9E3779B97F4A7C15 & M
        x = (x ^ x >> 32) * 0xD6E8FEB86659FD93 & M
        return x ^ x >> 29
    magic, root, body = int.from_bytes(b"KNTSUG01", "little"), 0, b""
    root = mix(magic, 1)
    for n, d in enumerate(designs, 1):
        p = load(d)
        cells = bytes(p.cell.get((x, y), 0) for y in range(p.h) for x in range(p.w)).ljust(400, b"\0")
        fields = [p.w, p.h, *d["seed"], *d["states"], d["hole"], d["wrong"], 0, 0, 0]
        h = mix(root, n)
        for v in [*fields, 0x3147534B, *cells, *bytes(16)]: h = mix(h, v)
        root = h
        body += struct.pack("<QQI12B", n, root, 0x3147534B, *fields) + cells + bytes(16)
    image = struct.pack("<4Q", magic, 1, len(designs), root) + body
    image += hashlib.sha256(image).digest()
    s = 0
    for b in image: s = mix(s, b)
    return [len(image)] + [v - 2**64 if v >> 63 else v for v in (root, s)]


def few_states():
    """nine cells: with two equal ones, a lone survivor cannot know which of them it is, so never all nine heal"""
    kept = tried = 0
    def give(n, used, cells):
        nonlocal kept, tried
        if n == 9:
            if used == 9: return
            tried += 1
            p = Picture(["".join(chr(65 + v) for v in cells[i:i + 3]) for i in (0, 3, 6)], [used, 0, 0])
            kept += all(p.heal({c: v})[0] for c, v in p.cell.items())
            return
        for s in range(used + 1): give(n + 1, max(used, s + 1), cells + [s])
    give(0, 0, [])
    return [tried, kept]


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "kintsugi_run_raw.json").read_text(encoding="utf8"))
    quick, facts, designs = "quick" in sys.argv[2:], run["facts"], {d["name"]: d for d in run["designs"]}
    checked = bad = 0
    seen = set()
    def same(name, got):
        nonlocal checked, bad
        seen.add(name); checked += 1
        if list(got) != facts.get(name): bad += 1; print("MISMATCH", name, "got", got, "want", facts.get(name))
    with concurrent.futures.ProcessPoolExecutor(12) as pool:
        square = Picture(["ABCDE", "FGHIJ", "KLMNO", "PQRST", "UVWXY"], [25, 0, 0])
        arrows = tour_arrows(square)
        same("arrows.square25", [len(arrows)])
        same("snapshot", snapshot(run["designs"]))
        holes = {} if quick else {"square25": pool.submit(every_hole, square), "square25.arrows": pool.submit(every_hole, square, arrows), "cup4": pool.submit(every_hole, load(designs["cup4"]))}
        few = pool.submit(few_states)
        growth = {n: pool.submit(grows, d) for n, d in designs.items()}
        patches = {}
        for n, d in designs.items():
            for size, edge in ((1, False), (1, True), (2, False)):
                if size == 2 and (quick or n == "bowl6"): continue
                patches[f"wrong{size}.{'edge' if edge else 'inside'}.{n}"] = [pool.submit(wrong, d, size, edge, i, 12 if size == 2 else 1) for i in range(12 if size == 2 else 1)]
        lost = {(n, pct): pool.submit(at_random, d, pct, 100 if quick else 2000) for n, d in designs.items() for pct in ((90,) if quick else range(10, 100, 10) if n != "bowl6" else (70, 80, 90))}
        mixed = {n: [pool.submit(both, d, k, 100 if quick else 2000) for k in range(1, 7)] for n, d in designs.items() if not quick or n == "cup5"}
        for n, f in holes.items():
            all_of_it, by_size = f.result()
            same(f"holes.{n}", all_of_it); same(f"holes.{n}.by_size", by_size)
        same("fewer.square3.block1.states8", few.result())
        for n, f in growth.items(): same(f"grows.{n}", f.result())
        for n, parts in patches.items():
            got = [f.result() for f in parts]
            same(n, [sum(g[0] for g in got), sum(g[1] for g in got), max(g[2] for g in got)])
        for n, parts in mixed.items(): same(f"hole_and_wrong.{n}", [f.result() for f in parts])
        for (n, pct), f in lost.items():
            checked += 1; seen.add(f"lost_at_random.{n}")
            if f.result() != facts[f"lost_at_random.{n}"][pct // 10 - 1]: bad += 1; print("MISMATCH lost", n, pct, f.result())
    for d in designs.values():  # what the README promises
        checked += 2
        bad += facts[f"grows.{d['name']}"][3] < d["hole"]
        bad += any(facts.get(f"wrong{k}.inside.{d['name']}", [1, 0])[1] for k in range(1, d["wrong"] + 1))
    for g in run["gates"]: checked += 1; bad += g["failures"] != 0 or g["checks"] == 0
    left = sorted(set(facts) - seen)
    print(f"CHECKED={checked} MISMATCHES={bad} FACTS_REPEATED={len(seen)}/{len(facts)} NOT_COVERED={', '.join(left)}")
    sys.exit(0 if bad == 0 and checked > (20 if quick else 50) else 1)


if __name__ == "__main__": main()

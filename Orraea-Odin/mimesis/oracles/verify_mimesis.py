"""Independent checker for mimesis. Usage: python -I -B verify_mimesis.py RUN_DIR [FOLDER OF THE TILES]

Shares no code with the library. It has its own versions of sixteen of the tiles, its own way from a known tile to its mask (no
poking: products from truth tables, tables by merging equal states, adding memories by elimination), and draws the random tiles from
their seeds by itself. The masks and faces must be the same, bit for bit.
"""
import hashlib, json, math, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
M32, M64 = 0xFFFFFFFF, (1 << 64) - 1
bad, counts = [], {}
def same(what, a, b):
    counts[what] = counts.get(what, 0) + 1
    if a != b: bad.append(f"{what}: {str(a)[:80]} and {str(b)[:80]}")

# ---- dice and faces ----
def stir(x):
    z = (x + 0x9E3779B9) & M32
    z = (z ^ z >> 16) * 0x85EBCA6B & M32
    z = (z ^ z >> 13) * 0xC2B2AE35 & M32
    return z ^ z >> 16
class Dice:
    def __init__(s, seed):
        s.s = [stir(seed), stir(seed ^ 0x9E3779B9), seed, 1]
        for _ in range(15): s.roll()
    def roll(s):
        a, b, c, n = s.s
        x = (a + b + n) & M32
        s.s = [b ^ b >> 9, (c + (c << 3)) & M32, ((c << 21 | c >> 11) + x) & M32, n + 1]
        return x
    def r64(s): return s.roll() << 32 | s.roll()
    def below(s, n): return s.roll() * n >> 32
def fold(h, v):
    z = (h ^ v) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
    return z ^ z >> 31
low = lambda n: (1 << n) - 1
odd = lambda x: x.bit_count() & 1

def face(ins, outs, kind, sure, body):
    h = fold(fold(fold(0x4D494D4553495301, ins), outs), sure)
    h = fold(h, kind)
    for v in body: h = fold(h, v)
    return h
def formulas_face(ins, terms, sure):
    body = []
    for w, t in enumerate(terms):
        if sure >> w & 1: body += [len(t), *t]
    return face(ins, len(terms), 0, sure, body)

# ---- masks as the library wrote them ----
class Mask: pass
def read_masks(path):
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        head, *rest = line.split()
        if head == "TILE":
            m = Mask()
            m.i, m.ins, m.outs, m.kind = map(int, rest[:4])
            m.sure, m.face, m.name = int(rest[4], 16), int(rest[5], 16), " ".join(rest[6:])
            m.terms, m.reads, m.passes, m.turn, m.feeds, m.rows, m.laws, m.start = [], [], [], [], [], [], [], 0
            out.append(m)
        elif head == "W": m.terms.append([int(t, 16) for t in rest])
        elif head == "M": m.memory, m.start = int(rest[0]), int(rest[1], 16)
        elif head == "R": m.reads.append(int(rest[0], 16)); m.passes.append(int(rest[1], 16))
        elif head == "T": m.turn.append(int(rest[0], 16))
        elif head == "F": m.feeds.append(int(rest[0], 16))
        elif head == "S": m.states, m.letters = map(int, rest)
        elif head == "Q": m.rows.append([(int(a), int(b, 16)) for a, b in (r.split(":") for r in rest)])
        elif head == "L": m.laws.append(tuple(map(int, rest)))
        elif head == "A": m.answers = [tuple(int(v, 16) for v in p.split(":")) for p in rest]
    return out
def law_value(law, x):
    grammar, code, mask, m, lo, hi, b = law
    n = [(x & 31) - 16, (x >> 5 & 31) - 16]
    ctx, var, flag = x >> 10 & 15, code & 1, code >> 4
    v = n[var]
    if grammar == 0: return m * v + b if (v < lo if flag == 1 else v >= lo) else 0
    if grammar == 1: return b if lo <= v < hi else 0
    if grammar == 2: return m * v + b if odd(ctx & mask) == flag else 0
    return (m * n[0] * n[1]) >> flag if n[0] >= lo else 0
def answer(m, z, x):
    if m.kind == 0: return sum((sum(t & x == t for t in ts) & 1) << w for w, ts in enumerate(m.terms)), z
    if m.kind == 1:
        y = sum((odd(m.reads[w] & z) ^ odd(m.passes[w] & x)) << w for w in range(m.outs))
        n = 0
        for i, t in enumerate(m.turn): n ^= t if z >> i & 1 else 0
        for i, t in enumerate(m.feeds): n ^= t if x >> i & 1 else 0
        return y, n
    if m.kind == 2:
        to, y = m.rows[z][x]
        return y, to
    return sum(law_value(l, x) for l in m.laws) & low(m.outs), z

# ---- the tiles, once more ----
def sheet(v):
    rows = [v]
    for _ in range(7):
        r = rows[-1]
        rows.append(sum((r >> c & 1 ^ r >> (c - 1) % 8 & 1 ^ r >> (c + 1) % 8 & 1) << c for c in range(8)))
    return rows
def sow(v): return sum(r << 8 * i for i, r in enumerate(sheet(v)))
def inspect(x):
    g = [[x >> (c + 8 * r) & 1 for c in range(8)] for r in range(8)]
    return sum((g[r][c - 1] ^ g[r][c] ^ g[r][(c + 1) % 8] ^ g[(r + 1) % 8][c]) << (c + 8 * r) for r in range(8) for c in range(8))
def field_times(n, poly):
    def f(x):
        a, b, y = x & low(n), x >> n, 0
        for i in range(n):
            if b >> i & 1: y ^= a << i
        for i in range(2 * n - 2, n - 1, -1):
            if y >> i & 1: y ^= poly << (i - n)
        return y
    return f
def body(v): return sum(r << 8 * i for i, r in enumerate(sheet(v)[:4]))
def twin_write(x):
    a, b, c = x & 1, x >> 1 & 1, x >> 2 & 1
    return x | (a ^ b) << 3 | (a ^ c) << 4 | (b ^ c) << 5
def twin_heal(x): # the nearest word it could have written
    near = sorted(((twin_write(v) ^ x).bit_count(), v) for v in range(8))
    if near[0][0] == 0: return near[0][1]
    if near[0][0] == 1: return near[0][1] | 1 << 3
    return x & 7 | 2 << 3
def fano(gone): # lost members come back while a line misses only one
    lines = [{l, (l + 1) % 7, (l + 3) % 7} for l in range(7)]
    lost = {i for i in range(7) if gone >> i & 1}
    while any(len(l & lost) == 1 for l in lines): lost -= next(l & lost for l in lines if len(l & lost) == 1)
    return int(not lost)
def copies_read(x):
    n = [sum(x >> (i + 8 * k) & 1 for k in range(4)) for i in range(8)]
    return 256 if 2 in n else sum((c > 2) << i for i, c in enumerate(n))
PLAIN_TILES = {
    0: sow, 1: sow, 2: inspect, 3: inspect, 9: field_times(6, 0x43), 10: field_times(6, 0x43), 11: field_times(9, 0x211), 12: field_times(4, 0x13),
    14: lambda x: (x & 255) + (x >> 8) & 255, 15: int.bit_count, 16: int.bit_count, 17: body, 18: lambda x: x * 0x01010101, 19: copies_read,
    21: twin_write, 22: twin_heal, 23: lambda x: (x & 255 & x >> 8) | (x & 255 & x >> 16) | (x >> 8 & 255 & x >> 16), 24: fano,
    25: lambda x: (x >> 1 ^ x >> 4 ^ x >> 6) & 1, 26: stir, 38: lambda x: x, 39: lambda x: x * 0x0101010101010101, 40: lambda x: x, 41: lambda x: x ^ x >> 1}
# with memory: start, step(state, input) -> state, output
def listener(z, x):
    a, b = z # known letters since A, and since A and B; 9 is never
    if x == 0 or x > 3: return z, 0
    a, b = min(a + 1, 9), min(b + 1, 9)
    if x == 1: return (0, b), 0
    if x == 2: return ((a, 0) if a <= 3 else (a, b)), 0
    return (a, b), int(b <= 3)
def utf8(z, x):
    if z: n = 0 if z == 1 else 1 if z <= 4 else 2
    else: n = 0 if x < 0x80 else 1 if x < 0xE0 else 3 if x == 0xE0 else 4 if x == 0xED else 2 if x < 0xF0 else 6 if x == 0xF0 else 7 if x == 0xF4 else 5
    return n, n
def tip_with(length_shown):
    def step(z, x):
        size, cap, mood = z # 0 grows, 2 shrinks
        rescued = 0
        if x == 3: cap, mood = 0, 2
        elif mood != 2 and x == 1: size, cap, mood = min(size + 2, 63), min(cap + 3, 15), 0
        elif mood != 2:
            cap = max(cap - (3 if x == 2 else 1), 0)
            if cap == 0: mood = 2
        elif x == 1: cap, mood, rescued = 6, 0, 1
        else: size = max(size, 8) - 6
        return (size, cap, mood), mood | rescued << 2 | (size << 3 if length_shown else 0)
    return step
MEMORY_TILES = {29: ((9, 9), listener), 30: ((9, 9), listener), 31: (0, utf8), 35: ((2, 6, 0), tip_with(False)), 36: ((2, 6, 0), tip_with(True)),
    42: (0, lambda z, x: ((z + x) % 5,) * 2), 32: (0, lambda z, x: (z ^ x, sow(z ^ x))), 33: (0, lambda z, x: (z ^ x, sow(z ^ x))),
    34: (0, lambda z, x: (x, x ^ ((z << 13 | z >> 51) & M64)))}

# ---- from a known tile to its mask, without a poke ----
def products(f, ins, w):
    """The terms of one output wire, from its truth table; only for few inputs."""
    t = [f(x) >> w & 1 for x in range(1 << ins)]
    for j in range(ins):
        for x in range(1 << ins):
            if x >> j & 1: t[x] ^= t[x ^ 1 << j]
    return [x for x in range(1 << ins) if t[x]]
def smallest(start, step, letters):
    """All reachable states, equal ones merged, numbered as they are first reached."""
    index, line, rows = {start: 0}, [start], []
    for z in line:
        row = []
        for x in range(letters):
            n, y = step(z, x)
            if n not in index: index[n] = len(line); line.append(n)
            row.append((index[n], y))
        rows.append(row)
    part = [0] * len(rows)
    kinds = 1
    while True:
        names, new = {}, []
        for q, row in enumerate(rows): new.append(names.setdefault((part[q], tuple((part[n], y) for n, y in row)), len(names)))
        part = new
        if len(names) == kinds: break
        kinds = len(names)
    number, order, out = {part[0]: 0}, [0], []
    for q in order:
        row = []
        for n, y in rows[q]:
            if part[n] not in number: number[part[n]] = len(order); order.append(n)
            row.append((number[part[n]], y))
        out.append(row)
    return out
def table_face(ins, outs, rows): return face(ins, outs, 2, low(outs), [len(rows)] + [v for row in rows for n, y in row for v in (n, y)])

def adding(ins, outs, start, reads, passes, turn, feeds):
    """The reduced basis of all futures, by elimination over whole numbers used as bit rows."""
    size = len(turn)
    def push(z): return sum1(turn, z)
    def sum1(rows, z):
        n = 0
        for i, r in enumerate(rows):
            if z >> i & 1: n ^= r
        return n
    def future(z):
        f = 0
        for t in range(size + 1):
            f |= sum(odd(r & z) << w for w, r in enumerate(reads)) << t * outs
            z = push(z)
        return f
    reach, line = {}, [start, *feeds]
    while line: # every state that can be reached is a sum of these
        z = v = line.pop()
        while v and v.bit_length() in reach: v ^= reach[v.bit_length()]
        if v: reach[v.bit_length()] = v; line.append(push(z))
    rows = []
    for z in reach.values():
        f = future(z)
        for p, g, y in rows:
            if f & p: f ^= g; z ^= y
        if not f: continue
        p = f & -f
        rows = [(q, g ^ f, y ^ z) if g & p else (q, g, y) for q, g, y in rows] + [(p, f, z)]
    rows.sort()
    def place(z):
        f, at = future(z), 0
        for i, (p, g, _) in enumerate(rows):
            if f & p: at |= 1 << i
        return at
    k = len(rows)
    new_reads = [sum((g >> w & 1) << i for i, (_, g, _) in enumerate(rows)) for w in range(outs)]
    return k, place(start), new_reads, passes, [place(push(z)) for _, _, z in rows], [place(f) for f in feeds]
def adding_face(ins, outs, a):
    k, start, reads, passes, turn, feeds = a
    return face(ins, outs, 1, low(outs), [k, start] + [v for w in range(outs) for v in (reads[w], passes[w])] + turn + feeds)

# ---- the random tiles, drawn again ----
def some(d, n, count):
    x = 0
    while x.bit_count() < count: x |= 1 << d.below(n)
    return x
def draw_formula(d, n, kind):
    t = set()
    if d.below(2) == 1: t ^= {0}
    if kind == 0:
        x = d.r64() & low(n)
        t ^= {1 << j for j in range(n) if x >> j & 1}
    elif kind == 1:
        wires = some(d, n, 2 + d.below(5))
        s = wires - 1 & wires
        while s:
            if d.below(2) == 1: t ^= {s}
            s = s - 1 & wires
        t ^= {wires}
    else:
        for _ in range(12 + d.below(40)): t ^= {some(d, n, 2)}
        for _ in range(d.below(6)): t ^= {some(d, n, 1)}
    return sorted(t)
def wild(kind, seed):
    """Every face the mask of this tile may have. A drawn table or memory can turn out to be simpler than it was drawn."""
    d = Dice(seed)
    if kind <= 2:
        n, k = 12 + d.below(53), 1 + d.below(64)
        if kind: k = 1 + d.below(16)
        return {formulas_face(n, [draw_formula(d, n, kind) for _ in range(k)], low(k))}
    if kind == 3:
        n, k, size = 1 + d.below(16), 1 + d.below(16), 1 + d.below(24)
        start = d.r64() & low(size)
        rp = [(d.r64() & low(size), d.r64() & low(n)) for _ in range(k)]
        turn = [d.r64() & low(size) for _ in range(size)]
        feeds = [d.r64() & low(size) for _ in range(n)]
        a = adding(n, k, start, [r for r, _ in rp], [p for _, p in rp], turn, feeds)
        faces = {adding_face(n, k, a)}
        # No memory at all: no input reaches it and it stays as it is.
        if not any(a[5]) and all(odd(r & a[1]) == odd(r & sum_of(a[4], a[1])) for r in a[2]) and a[0] <= 1:
            faces.add(formulas_face(n, [([0] if odd(a[2][w] & a[1]) else []) + [1 << j for j in range(n) if a[3][w] >> j & 1] for w in range(k)], low(k)))
        return faces
    n, k, states = 1 + d.below(3), 1 + d.below(3), 2 + d.below(63)
    cells = []
    for _ in range(states << n): cells.append((d.below(states), d.below(1 << k)))
    rows = smallest(0, lambda z, x: cells[z << n | x], 1 << n)
    if len(rows) == 1: return {formulas_face(n, [products(lambda x: rows[0][x][1], n, w) for w in range(k)], low(k))}
    return {table_face(n, k, rows)} | table_that_adds(n, k, rows)
def sum_of(rows, z):
    n = 0
    for i, r in enumerate(rows): n ^= r if z >> i & 1 else 0
    return n
def table_that_adds(n, k, rows):
    """A table can also be a memory that only adds. Then the library writes it as one."""
    import itertools
    def run(word):
        q, y = 0, []
        for x in word: q, v = rows[q][x]; y.append(v)
        return y
    d = Dice(77)
    for _ in range(200):
        u, v = [d.below(1 << n) for _ in range(12)], [d.below(1 << n) for _ in range(12)]
        if any(a ^ b ^ c ^ e for a, b, c, e in zip(run(u), run(v), run([0] * 12), run([p ^ q for p, q in zip(u, v)]))): return set()
    # state = one bit per state of the table; start and feeds as sums of single states
    size = len(rows)
    reads = [sum((rows[q][0][1] >> w & 1) << q for q in range(size)) for w in range(k)]
    turn = [1 << rows[q][0][0] for q in range(size)]
    passes = [sum(((rows[0][1 << j][1] ^ rows[0][0][1]) >> w & 1) << j for j in range(n)) for w in range(k)]
    feeds = [1 << rows[0][1 << j][0] ^ 1 << rows[0][0][0] for j in range(n)]
    return {adding_face(n, k, adding(n, k, 1, reads, passes, turn, feeds))}
def wild_one(job): return wild(*job)

def main():
    run = Path(sys.argv[1])
    house = Path(sys.argv[2]) if len(sys.argv) > 2 else HERE.parent
    raw = json.loads((run / "mimesis_run_raw.json").read_text(encoding="utf-8"))
    same("dice", [Dice(1).roll()], [769555353])

    data = (run / "mimesis_snapshot.bin").read_bytes()
    n = struct.unpack_from("<H", data, 6)[0]
    same("sealed file", (data[:4], len(data), hashlib.sha256(data[:-32]).digest()), (b"MISA", 48 + 64 * n, data[-32:]))
    def mix64(x):
        z = (x + 0x9E3779B97F4A7C15) & M64
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31
    root = 0x4D494D4553495331
    records = []
    for i in range(n):
        words = struct.unpack_from("<8Q", data, 16 + 64 * i)
        for w in words[:7]: root = mix64(root ^ w)
        same("receipts", (root, struct.unpack_from("<I", data, 16 + 64 * i)[0], words[6] & M32), (words[7], 0x31494D31, i + 1))
        records.append(struct.unpack_from("<IBBBBQIIIIIIQ", data, 16 + 64 * i))
    same("sealed file", (f"{root:016x}", n, struct.unpack_from("<Q", data, 8)[0]), (raw["chain_head"], raw["records"], root))

    # The tiles of the house
    masks = read_masks(run / "mimesis_masks.txt")
    dice = Dice(4242)
    for m in masks:
        r = raw[f"tile.{m.i}"]
        body = [v for w, t in enumerate(m.terms) if m.sure >> w & 1 for v in (len(t), *t)] if m.kind == 0 else \
            [m.memory, m.start] + [v for p in zip(m.reads, m.passes) for v in p] + m.turn + m.feeds if m.kind == 1 else \
            [m.states] + [v for row in m.rows for p in row for v in p] if m.kind == 2 else \
            [answer(m, 0, x)[0] & m.sure for x in range(1 << m.ins)]
        same("faces", (face(m.ins, m.outs, m.kind, m.sure, body), f"{m.face:016x}", r[3]), (m.face, r[11], m.sure.bit_count()))
        z = m.start if m.kind == 1 else 0
        if m.kind != 2 or m.sure:
            for x, y in m.answers:
                got, z = answer(m, z, x)
                same("answers of the tiles", got & m.sure, y & m.sure)
        if m.i in PLAIN_TILES:
            f = PLAIN_TILES[m.i]
            for x, y in m.answers: same("own tiles", f(x) & low(m.outs), y)
            for _ in range(200):
                x = dice.r64() & low(m.ins)
                same("own tiles", answer(m, 0, x)[0] & m.sure, f(x) & m.sure)
            if m.ins <= 9: same("masks made without poking", [products(f, m.ins, w) for w in range(m.outs)], m.terms)
            elif all(len(t) and max(v.bit_count() for v in t) <= 2 for w, t in enumerate(m.terms) if m.sure >> w & 1): # from the values at few lit wires
                at0, at = f(0), [f(1 << i) for i in range(m.ins)]
                for w in range(m.outs):
                    if not m.sure >> w & 1: continue
                    terms = [0] if at0 >> w & 1 else []
                    terms += [1 << i for i in range(m.ins) if (at[i] ^ at0) >> w & 1]
                    terms += [1 << i | 1 << j for i in range(m.ins) for j in range(i) if (f(1 << i | 1 << j) ^ at[i] ^ at[j] ^ at0) >> w & 1] if m.ins <= 24 else []
                    same("masks made without poking", sorted(terms), m.terms[w])
        elif m.i in MEMORY_TILES:
            start, step = MEMORY_TILES[m.i]
            z = start
            for x, y in m.answers:
                z, got = step(z, x)
                same("own tiles", got & low(m.outs), y)
            if m.kind == 2: same("masks made without poking", smallest(start, step, m.letters), m.rows)
            elif m.i in (32, 33): # memory: the byte, as its first row shows it
                same("masks made without poking", adding(8, 64, 0, [sum((sow(1 << j) >> w & 1) << j for j in range(8)) for w in range(64)],
                    [sum((sow(1 << j) >> w & 1) << j for j in range(8)) for w in range(64)], [1 << j for j in range(8)], [1 << j for j in range(8)]),
                    (m.memory, m.start, m.reads, m.passes, m.turn, m.feeds))
            else:
                same("masks made without poking", adding(32, 64, 0, [(1 << (w - 13) % 64) if (w - 13) % 64 < 32 else 0 for w in range(64)], [1 << w if w < 32 else 0 for w in range(64)],
                    [0] * 32, [1 << j for j in range(32)]), (m.memory, m.start, m.reads, m.passes, m.turn, m.feeds))
    # Twins, and the tile that is in the house twice
    for a, b in ((0, 1), (2, 3), (6, 7), (9, 10), (15, 16), (29, 30), (32, 33)): same("twins", masks[a].face, masks[b].face)
    def patterns(path, name):
        text = (house / path).read_text(encoding="utf-8")
        return [int(v, 16) for v in re.findall(r"0x([0-9a-fA-F]{16})", text[text.index(name + " := "):])[:13]]
    ours, theirs = patterns("paladin/src/bch64.odin", "BCH64_MASKS"), patterns("exuvia/src/exuvia_dark_ebch.odin", "EBCH_MASKS")
    for i, p in ((6, ours), (8, theirs)): same("error checkers", masks[i].terms, [[1 << j for j in range(64) if q >> j & 1] for q in p] + [[]] * 3)
    same("error checkers", f"g2.alike.6.8" in raw, masks[6].face == masks[8].face)

    # The random tiles: faces from the seeds alone
    jobs, want = [], []
    for kind, name in enumerate(("ODD_EVEN", "FEW_WIRES", "PAIRS", "ADDING_MEMORY", "MACHINE")):
        rows = raw["wild." + name]
        for at in range(0, len(rows), 4):
            jobs.append((kind, rows[at]))
            want.append(int(rows[at + 3], 16))
    with ProcessPoolExecutor(4) as pool:
        for job, faces, w in zip(jobs, pool.map(wild_one, jobs, chunksize=20), want): same("random tiles", w in faces, True)
    rows = raw["wild.SCRAMBLER"]
    for at in range(0, len(rows), 4): same("random tiles", (rows[at + 1], int(rows[at + 3], 16)), (0, face(64, 64, 0, 0, [])))

    # Kinship, from the masks: exact spaces instead of samples
    def spaces(m): # the words its answers are made of
        if m.kind == 0: return [sum((1 << j in t) << w for w, t in enumerate(m.terms)) for j in range(m.ins)]
        return [sum((r >> j & 1) << w for w, r in enumerate(m.reads)) for j in range(m.memory)] + [sum((p >> j & 1) << w for w, p in enumerate(m.passes)) for j in range(m.ins)]
    def rank(words):
        rows = []
        for v in words:
            for r in rows: v = min(v, v ^ r)
            if v: rows.append(v)
        return len(rows)
    a, b = spaces(masks[0]), spaces(masks[32])
    laws = 64 - rank(a + b)
    same("kinship", raw["kin.0.32"][1:3], [laws, laws * (64 + laws - (64 - rank(a)) - (64 - rank(b)))])
    telling = lambda m: {tuple(t) for t in m.terms if len(t) > 1}
    same("kinship", raw["kin.0.17"][0], sum(tuple(t) in telling(masks[0]) for t in masks[17].terms))
    same("kinship", raw["kin.6.8"][0], len(set(map(tuple, masks[6].terms[:13])) & set(map(tuple, masks[8].terms[:13]))))
    same("kinship", (raw["kin.2.0"][3], {inspect(sow(v)) for v in range(256)}), (64, {0}))

    # How often it may be fooled: at most as if every poke were a fresh random one, at least as if only a third were
    for k in range(4, 17):
        fooled, pokes = raw[f"g4.fooled.{k}"], raw[f"g4.pokes.{k}"]
        many, few = (200 * (1 - 2.0 ** -k) ** p for p in (pokes, pokes / 3))
        same("fooled as often as chance says", many - 4 * math.sqrt(many + 1) <= fooled <= few + 4 * math.sqrt(few + 1), True)

    # Families, summed up again
    g, sums = raw["g5"], [raw[f"g5.sum.{i}"] for i in range(10)]
    rows = [g[i:i + 9] for i in range(0, len(g), 9)]
    mid = lambda v: sorted(v)[len(v) // 2]
    near = [r for r in rows if r[0] <= 4]
    few = [r for r in rows if r[0] <= 14]
    same("families", sums[:9], [mid([r[1] for r in near]), mid([r[2] for r in near]), mid([r[4] for r in rows]), mid([r[5] for r in rows]),
        sum(r[3] >= 2 for r in few), len(few), sum(r[6] >= 2 for r in rows), sum(r[7] >= 20 for r in rows), sum(r[8] >= 20 for r in rows)])
    for r in rows: same("families", r[3] >= 20 - r[0], True)

    for line in bad[:20]: print("  DIFFERENT", line)
    print("CHECKED " + ", ".join(f"{k} {v}" for k, v in counts.items()))
    print(f"CHECKS={sum(counts.values())} MISMATCHES={len(bad)}")
    return 0 if not bad else 1

if __name__ == "__main__": sys.exit(main())

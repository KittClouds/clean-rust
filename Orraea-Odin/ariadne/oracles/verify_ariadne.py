"""Independent checker for ariadne. Usage: python -I -B verify_ariadne.py RUN_DIR

Shares no code with the library. It assembles the rules from their text by itself, carries out the sixteen instructions in its own
machine, and has its own description of what a healthy waking comes to, without instructions. With these it lives through worlds
of the run from their seeds and compares every word at the end.
"""
import hashlib, json, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
M = 0xFFFFFFFF
OPS = "rest set inc get put look turn add sub and or xor shr less jz jnz".split()

def mix(x):
    z = (x + 0x9E3779B9) & M
    z = (z ^ z >> 16) * 0x85EBCA6B & M
    z = (z ^ z >> 13) * 0xC2B2AE35 & M
    return z ^ z >> 16

def assemble(name):
    names, labels, lines = {}, {}, []
    for raw in (HERE / "rules" / name).read_text(encoding="utf-8").splitlines():
        s = raw.split("#")[0].strip()
        if m := re.fullmatch(r"(\w+)\s*=\s*r(\d+)", s): names[m[1]] = int(m[2]); continue
        if m := re.match(r"(\w+):", s): labels[m[1]] = len(lines); s = s[m.end():].strip()
        if s: lines.append(s.split())
    body = []
    for at, (op, *a) in enumerate(lines):
        code = OPS.index(op) << 12
        if op in ("look", "turn"): code |= names[a[0]] << 8
        elif op in ("set", "inc"): code |= names[a[0]] << 8 | int(a[1]) & 255
        elif op in ("jz", "jnz"): code |= names[a[0]] << 8 | labels[a[1]] - at - 1 & 255
        elif op != "rest": code |= names[a[0]] << 8 | names[a[1]] << 4 | names[a[2]]
        body.append(code)
    size = len(body)
    around = [(-1, 1), (1, 1), (1, -1), (-1, -1), (0, 1), (1, 0), (0, -1), (-1, 0)]
    return body + [0] * (115 - size) + [(y & 15) << 4 | x & 15 for y, x in around] + [63] * 4 + [0], size

class World:
    def __init__(w, d, body, seed, enemy, rates, fast, tied=False):
        w.d, w.body, w.enemy, w.fast, w.tied = d, body, enemy, fast, tied
        w.cell, w.look, w.tile, w.wire = rates
        w.damage = [set(), set()]
        w.places = [(i, j) for i in range(d + 1) for j in range(d + 1)
                    if (0 < i < d and 0 < j < d) or (0 < i < d if (i + j) % 2 == 0 else 0 < j < d)]
        w.mem = {p: list(body) for p in w.places}
        w.ill = set() # places whose first 123 words are not those of the rule
        w.s = [mix(seed), mix(seed ^ 0x9E3779B9), seed, 1]
        for _ in range(15): w.roll()
    def roll(w):
        a, b, c, n = w.s
        x = (a + b + n) & M
        w.s = [b ^ b >> 9, (c + (c << 3)) & M, ((c << 21 | c >> 11) + x) & M, n + 1]
        return x
    def below(w, n): return w.roll() * n >> 32
    def chance(w, rate): return w.roll() * 1000000 >> 32 < rate
    def cells_of(w, i, j): return {(dy, dx): (i + (dy - 1) // 2, j + (dx - 1) // 2) for dy in (-1, 1) for dx in (-1, 1)
                                   if 0 <= i + (dy - 1) // 2 < w.d and 0 <= j + (dx - 1) // 2 < w.d}
    def odd(w, i, j): return sum(c in w.damage[(i + j) % 2] for c in w.cells_of(i, j).values()) % 2
    def stone(w, i, j, dy, dx, word): return 0 if word >= 123 and (dy, dx) in w.cells_of(i, j) else 0xFFFF
    def hurt(w):
        if w.chance(w.cell):
            c, letter = divmod(w.below(w.d * w.d), w.d), w.below(3)
            if letter != 2: w.damage[0] ^= {c}
            if letter != 0: w.damage[1] ^= {c}
    def wake(w):
        p = w.places[w.below(len(w.places))]
        w.hurt()
        if w.chance(w.tile):
            w.mem[p] = [w.roll() >> 16 for _ in range(128)] if w.enemy is None else list(w.enemy)
            w.judge(p)
        dice, wrong, lies = w.roll() >> 16, w.chance(w.look), w.roll()
        bad = [(b // 3 - 1, b % 3 - 1) for b in range(9) if b != 4 and w.chance(w.wire)] if w.wire else []
        near = [(p[0] + dy, p[1] + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1)]
        if w.fast and not bad and not any(q in w.ill for q in near): w.meaning(p, dice, wrong)
        else: w.machine(p, dice, wrong, lies, bad)
    def judge(w, p):
        if w.mem[p][:123] == w.body[:123]: w.ill.discard(p)
        else: w.ill.add(p)
    def meaning(w, p, dice, wrong):
        """Quarter q lies between the slanting directions q and q + 1; each of the two tiles there tells its number for q."""
        i, j = p
        slant = [(-1, 1), (1, 1), (1, -1), (-1, -1)]
        me, best, way = w.mem[p], 90, None
        for q in [(n + dice) % 4 for n in (3, 2, 1, 0)]:
            heard = []
            for side in (0, 1):
                dy, dx = slant[(q + side) % 4]
                other = w.mem.get((i + dy, j + dx))
                heard.append((other[123 + q] if other else w.stone(i, j, dy, dx, 123 + q), (dy, dx)))
            if dice >> 4 & 1 == 0: heard.reverse()
            far, to = min(heard, key=lambda h: h[0]) # the first one asked wins a tie
            if far >= 62: far, to = 62, None
            me[123 + q] = far + 1
            if far + 1 < best: best, way = far + 1, to
        age = (me[127] + 1) % 65536 if w.odd(i, j) != wrong else 0
        if age > 2 * best:
            if way and way in w.cells_of(i, j): w.damage[(i + j) % 2] ^= {w.cells_of(i, j)[way]}
            age = 0
        me[127] = age
        if age: me[123:127] = [0] * 4
    def machine(w, p, dice, wrong, lies, bad):
        i, j = p
        r = [0] * 15 + [dice]
        me, pc, turned, hand = w.mem[p], 0, False, None
        def lie(word):
            x = mix(lies ^ word)
            return x >> 16 if x & 1 else 0
        def side(who):
            y, x = ((who >> 4 & 15) ^ 8) - 8, ((who & 15) ^ 8) - 8
            return (y, x) if who < 256 and abs(y) < 2 and abs(x) < 2 else None
        for _ in range(6000):
            if pc > 127: break
            code = me[pc]
            pc += 1
            op, a, b, c, low = code >> 12, code >> 8 & 15, code >> 4 & 15, code & 15, code & 255
            jump = (low ^ 128) - 128
            if op == 0: break
            elif op == 1: r[a] = low
            elif op == 2: r[a] = r[a] + jump & 65535
            elif op == 3:
                word, to = r[b], side(r[c])
                if word > 127 or to is None: r[a] = 65535
                elif to == (0, 0): r[a] = me[word]
                elif to in bad: r[a] = lie(word)
                else:
                    other = w.mem.get((i + to[0], j + to[1]))
                    r[a] = other[word] if other else w.stone(i, j, *to, word)
            elif op == 4:
                word, to = r[b], side(r[c])
                if word > 127 or to is None: continue
                q = (i + to[0], j + to[1])
                if q not in w.mem: continue
                value = r[a]
                if q != p:
                    if w.tied or hand not in (None, q): continue
                    hand = q
                    if to in bad: value = lie(word)
                w.mem[q][word] = value
                if word < 123 and (q in w.ill or value != w.body[word]): w.judge(q)
            elif op == 5: r[a] = int(w.odd(i, j) != wrong)
            elif op == 6:
                to = side(r[a])
                if turned or to is None: continue
                turned = True
                if to in w.cells_of(i, j): w.damage[(i + j) % 2] ^= {w.cells_of(i, j)[to]}
            elif op == 7: r[a] = r[b] + r[c] & 65535
            elif op == 8: r[a] = r[b] - r[c] & 65535
            elif op == 9: r[a] = r[b] & r[c]
            elif op == 10: r[a] = r[b] | r[c]
            elif op == 11: r[a] = r[b] ^ r[c]
            elif op == 12: r[a] = r[b] >> (r[c] & 15)
            elif op == 13: r[a] = int(r[b] < r[c])
            elif op == 14: pc = pc if r[a] else pc + jump & 127
            else: pc = pc + jump & 127 if r[a] else pc
    def moment(w):
        for _ in w.places: w.wake()
    def digest(w):
        h = 0
        for p in w.places:
            for v in w.mem[p]: h = mix(h ^ v)
        for kind in w.damage:
            for r in range(w.d):
                for c in range(w.d): h = mix(h ^ ((r, c) in kind))
        return mix(h ^ w.s[0])
    def finish(w):
        w.cell = w.look = w.tile = w.wire = 0
        for _ in range(1000):
            if not any(w.odd(*p) for p in w.places):
                # all dark: every row must agree about the flips, every column about the phases
                rows = {sum((r, c) in w.damage[0] for c in range(w.d)) % 2 for r in range(w.d)}
                columns = {sum((r, c) in w.damage[1] for r in range(w.d)) % 2 for c in range(w.d)}
                assert len(rows) == len(columns) == 1
                return int(1 in rows or 1 in columns)
            w.moment()
        return 2

HEALERS, ENEMIES = ("HEALER", "TIED", "HASTY", "ASLEEP"), ("BLANK", "JUNK", "MAD", "CANCER")
def enemy_of(name): return [0] * 128 if name == "BLANK" else None if name == "JUNK" else assemble(name.lower() + ".rule")[0]
def seed_of(base, gate, healer, enemy, d, start, rates, shot):
    h = mix(base + gate)
    for v in (HEALERS.index(healer), ENEMIES.index(enemy), d, start, *rates, shot): h = mix(h ^ v)
    return h

def replay(job):
    """One shot of a trial, or one world for the page. Returns what did not agree."""
    kind, base, name, shot, want = job
    m = re.fullmatch(r"g(\d+)\.(\w+)\.(\w+)\.d(\d+)\.s(\d+)\.r(\d+)-(\d+)-(\d+)-(\d+)\.T(\d+)(\.slow)?", name)
    gate, healer, enemy, d, start = int(m[1]), m[2], m[3], int(m[4]), int(m[5])
    rates, moments = [int(m[k]) for k in range(6, 10)], int(m[10])
    body = assemble("hasty.rule" if healer == "HASTY" else "healer.rule")[0]
    seed = seed_of(base, gate, healer, enemy, d, start, rates, shot)
    w = World(d, body, seed, enemy_of(enemy), rates, not m[11] and healer != "HASTY", healer == "TIED")
    if start:
        for r in range(d):
            for c in range(d):
                if w.chance(start): w.damage[0].add((r, c))
    if kind == "page":
        got = [seed]
        for _ in range(3):
            for _ in range(10): w.moment()
            got.append(w.digest())
        got += [w.finish(), w.digest()]
        return (name, shot, len(got), sum(a != b for a, b in zip(got, want)))
    if healer == "ASLEEP":
        for _ in range(moments * len(w.places)): w.hurt()
    else:
        for _ in range(moments): w.moment()
    digest = w.digest()
    return (name, shot, 2, (digest != want[1]) + (w.finish() != want[0]))

def chain(run, j):
    data = (run / "ariadne_snapshot.bin").read_bytes()
    bad, M64 = [], 2**64 - 1
    def mix64(x):
        z = (x + 0x9E3779B97F4A7C15) & M64
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31
    magic, version, n, head = struct.unpack_from("<IHHQ", data)
    if (magic, version, len(data)) != (0x41534941, 1, 48 + 64 * n) or hashlib.sha256(data[:-32]).digest() != data[-32:]: bad.append("file")
    root, trials = 0x41524941444E4531, []
    for k in range(n):
        words = struct.unpack_from("<8Q", data, 16 + 64 * k)
        for v in words[:7]: root = mix64(root ^ v)
        if root != words[7] or words[6] >> 32 != k + 1: bad.append(f"record {k}")
        trials.append(struct.unpack_from("<I4B12I", data, 16 + 64 * k))
    if root != head or f"{root:016x}" != j["chain_head"] or n != j["records"]: bad.append("chain head")
    listed = [(k, v) for k, v in j.items() if re.match(r"g\d+\.[A-Z]+\.", k)]
    sealed = [t for t in trials if t[1] in (1, 3, 4, 5, 6, 7)]
    if len(listed) != len(sealed): bad.append("number of trials")
    for (name, v), t in zip(listed, sealed):
        if (t[6], t[11], t[12], t[13], t[15]) != (v[0], v[1], v[2], v[3], v[6]): bad.append(name)
    for name, v in listed:
        ends = v[7::2]
        if v[0] <= 8 and [ends.count(1), ends.count(2)] != v[1:3]: bad.append(name + " counts")
    return bad, n

def main():
    run = Path(sys.argv[1])
    j = json.loads((run / "ariadne_run_raw.json").read_text(encoding="utf-8"))
    bad, n = chain(run, j)
    body, size = assemble("healer.rule")
    if body != j["healer"] or size != j["g0.instructions"] or j["g0.bytes"] != 256: bad.append("the rule")
    if j["gates_failed"] or j["g0.allocations"]: bad.append("gates")
    jobs = []
    for name, v in j.items():
        if not re.match(r"g\d+\.[A-Z]+\.", name): continue
        m = re.match(r"g(\d+)\.(\w+)\.\w+\.d(\d+)", name)
        gate, healer, d = int(m[1]), m[2], int(m[3])
        shots = {1: 0 if name.endswith("slow") else 8 if d < 13 else 3, 3: 8, 4: 4 if d == 5 else 1 if d == 9 else 0, 5: 4 if healer == "ASLEEP" else 0 if healer in ("HASTY", "TIED") else 1, 6: 4 if d < 17 else 2, 7: 0}[gate]
        jobs += [("trial", j["seed"], name, s, v[7 + 2 * s:9 + 2 * s]) for s in range(shots)]
        if gate == 1 and name.endswith("slow") and d == 5: jobs.append(("trial", j["seed"], name, 0, v[7:9]))
    for enemy in ENEMIES:
        v = j[f"page.{enemy}"]
        for shot in (0, 3):
            d, *want = v[7 * shot:7 * shot + 7]
            jobs.append(("page", j["seed"], f"g9.HEALER.{enemy}.d{d}.s20000.r3000-3000-3000-3000.T0", shot, want))
    jobs.sort(key=lambda q: -int(re.search(r"T(\d+)", q[2])[1]) * int(re.search(r"\.d(\d+)", q[2])[1]) ** 2)
    with ProcessPoolExecutor(6) as pool: done = list(pool.map(replay, jobs, chunksize=1))
    values = sum(q[2] for q in done)
    wrong = [f"{q[0]} shot {q[1]}" for q in done if q[3]]
    for w in (bad + wrong)[:10]: print("MISMATCH", w)
    print(f"CHECKED receipts={n} worlds={len(done)} values={values} MISMATCHES={len(bad) + len(wrong)}")
    return 1 if bad or wrong else 0

if __name__ == "__main__":
    sys.exit(main())

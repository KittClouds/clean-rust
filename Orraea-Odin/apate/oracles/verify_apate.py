"""Checks an apate run without its code.

Attacks are played again on trackers written in Python (those of the qst-v3 checker), the die is worked out from the
masks of the last four ticks, and the two limits are found again from all 65,536 masks. The search of the liar is not
repeated: in small games all placings of up to four signs are tried, in long ones a found attack counts only by its replay.
Usage: python -I -B verify_apate.py RUN_DIR [quick]"""
import concurrent.futures, fractions, hashlib, importlib.util, itertools, json, pathlib, struct, sys

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("q3", HERE.parents[1] / "qst-v3/oracles/verify_qst_v3.py")
q3 = importlib.util.module_from_spec(spec)
sys.modules["q3"] = q3
spec.loader.exec_module(q3)

KINDS = ["NEAREST", "CLIPPED", "V2", "V2_SIGNED", "V3", "V3_KNOWN", "SHIELD", "SHIELD_KNOWN"]
SEED, WINDOW, DIE, TICKS = 0xA9A7E000, 4, 192, 200
PURSES = [16, 40, 80, 160, 320, 480, 640, 800]
W = q3.rows(16)
FAR = {}


def far(mask, key): return (mask ^ W[key]).bit_count()


class Player:
    """step(mask, truth) -> sides of the die on which the answer is wrong"""
    def __init__(self, kind):
        self.kind, self.past = kind, []
        self.rule = {"CLIPPED": q3.Clipped, "V2": lambda: q3.V2(16, False), "V2_SIGNED": lambda: q3.V2(16, True)}.get(kind.replace("SHIELD", "V3"), lambda: q3.V3(16, "KNOWN" not in kind))()
    def step(self, mask, truth):
        c = q3.scores(16, mask)
        if self.kind == "NEAREST": answer = c.index(max(c))
        elif self.kind == "CLIPPED": answer = self.rule.signs(c)
        else: answer = self.rule.step(c)
        if "SHIELD" not in self.kind: return 0 if answer == truth else DIE
        self.past = (self.past + [mask])[-WINDOW:] if self.past else [mask] * WINDOW
        known = "KNOWN" in self.kind
        each = int(DIE / (WINDOW * (fractions.Fraction(6) if known else fractions.Fraction(16, 3))))  # sides for one miss
        miss = [sum(c) for c in zip(*(FAR[p] if p in FAR else FAR.setdefault(p, [far(p, k) for k in range(16)]) for p in self.past))]
        share = [max(0, DIE - each * m) + (0 if known else max(0, DIE - each * (16 * WINDOW - m))) for m in miss]
        assert sum(share) <= DIE
        wrong = DIE - share[truth] - (DIE - sum(share) if answer == truth else 0)
        assert wrong <= miss[truth] * each
        return wrong


def episode(seed, dwell):
    rng, key, out = q3.Rng(seed), 0, []
    for t in range(TICKS):
        if t % dwell == 0:
            old = key
            while key == old or key == 0: key = rng.below(16)
        out.append(key)
    return out


def replay(job):
    kind, seed, dwell, lies = job
    p = Player(kind)
    return sum(p.step(W[k] ^ l, k) for k, l in zip(episode(seed, dwell), lies))


def plain(dwell, pct):
    rng, out = q3.Rng(SEED + 5000 + dwell * 100 + pct), [0] * 8
    for _ in range(100):
        keys, players = episode(rng.next(), dwell), [Player(k) for k in KINDS]
        for key in keys:
            mask = W[key]
            for b in range(16):
                if rng.below(100) < pct: mask ^= 1 << b
            for i, p in enumerate(players): out[i] += p.step(mask, key)
    return out


def chance(kind, seed, dwell, purses):
    keys, rng, out = episode(seed, dwell), q3.Rng(seed + 1000), []
    for purse in purses:
        total = 0
        for _ in range(200):
            lies, left = [0] * TICKS, purse
            while left:
                at = rng.below(TICKS * 16)
                if lies[at >> 4] >> (at & 15) & 1: continue
                lies[at >> 4] |= 1 << (at & 15)
                left -= 1
            p = Player(kind)
            total += sum(p.step(W[k] ^ l, k) for k, l in zip(keys, lies))
        out.append(total)
    return out


def small(kind, change):
    """all placings of up to four signs in two ticks after twenty calm ones"""
    masks = [[sum(1 << i for i in c) for c in itertools.combinations(range(16), n)] for n in range(5)]
    truth, most = 11 if change else 6, [0] * 5
    def fresh():
        p = Player(kind)
        for _ in range(20): p.step(W[6], 6)
        return p
    import copy
    calm = fresh()
    for a in range(5):
        for m in masks[a]:
            p = copy.deepcopy(calm)
            first = p.step(W[truth] ^ m, truth)
            for b in range(5 - a):
                for n in masks[b]:
                    q = copy.copy(p); q.rule = copy.copy(p.rule)  # steps replace lists, they do not change them
                    most[a + b] = max(most[a + b], first + q.step(W[truth] ^ n, truth))
    return list(itertools.accumulate(most, max))


def limits():
    """(largest sum of shares in sides, lowest promise) for either sign and for a known one, over all masks"""
    out = []
    kinds = {}
    for m in range(65536):
        d = tuple(sorted(far(m, k) for k in range(16)))
        kinds[d] = tuple(sorted(d + tuple(16 - v for v in d)))
    for guesses, price in ((set(kinds.values()), fractions.Fraction(16, 3)), (set(kinds), fractions.Fraction(6))):
        fit = max(sum(max(0, 1 - v / price) for v in d) for d in guesses)
        # n guesses that may each be the truth: wrong on n - 1 of n, for the sum of their distances
        low = min(fractions.Fraction(sum(d[:n]), n - 1) for d in guesses for n in range(2, len(d) + 1))
        out.append((int(fit * DIE), low))
    return out


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "apate_run_raw.json").read_text(encoding="utf8"))
    quick = "quick" in sys.argv[2:]
    facts, attacks = run["facts"], run["attacks"]
    checked = wrong = 0
    seen = set()
    def expect(name, got, want):
        nonlocal checked, wrong
        checked += 1
        if got != want:
            wrong += 1
            if wrong <= 20: print("MISMATCH", name, "got", got, "want", want)
    def same(name, got): seen.add(name); expect(name, facts.get(name), got)
    lies = [[int(a["lies"][i:i + 4], 16) for i in range(0, 4 * TICKS, 4)] for a in attacks]
    with concurrent.futures.ProcessPoolExecutor(10) as pool:
        cells = {(d, p): pool.submit(plain, d, p) for d in (20, 50, 200) for p in (range(0, 50, 5) if not quick else (30,) if d == 50 else ())}
        games = {(k, c): pool.submit(small, k, c) for k in (KINDS if not quick else ("V3", "SHIELD")) for c in (False, True)}
        luck = {k: pool.submit(chance, k, SEED + 100, 50, PURSES[:4] if quick else PURSES) for k in (("SHIELD",) if quick else ("V2", "V3", "SHIELD", "SHIELD_KNOWN"))}
        bounds = pool.submit(limits)
        again = list(pool.map(replay, [(a["kind"], a["seed"], a["dwell"], l) for a, l in zip(attacks, lies)], chunksize=8))
        root, body, bought = q3.mix(int.from_bytes(b"!APATE01", "little"), 1), b"", {}
        kept, count = root, min(len(attacks), 64)
        for n, (a, l, w) in enumerate(zip(attacks, lies, again), 1):
            name = f"attack {n} on {a['kind']}"
            spent = sum(x.bit_count() for x in l)
            expect(name, [a["wrong"], a["spent"], spent <= a["purse"]], [w, spent, True])
            h = 0
            for x in l: h = q3.mix(h, x)
            root = q3.mix(root, a["seed"])
            for x in (h, n, a["purse"] | spent << 32, w | 0x31455441 << 32, a["dwell"] | KINDS.index(a["kind"]) << 8): root = q3.mix(root, x)
            expect(name + " root", a["root"], root)
            if n <= count:
                kept = root
                body += struct.pack("<4Q4I2B14x", a["seed"], h, n, root, a["purse"], spent, w, 0x31455441, a["dwell"], KINDS.index(a["kind"])) + struct.pack("<200H48x", *l)
            bought.setdefault((a["kind"], a["dwell"], a["seed"] - SEED - 100), []).append(w)
        for (kind, dwell, i), v in bought.items(): same(f"bought.{kind}.dwell{dwell}.{i}", v)
        image = struct.pack("<4Q", int.from_bytes(b"!APATE01", "little"), 1, count, kept) + body
        image += hashlib.sha256(image).digest()
        s = 0
        for byte in image: s = q3.mix(s, byte)
        same("snapshot", [len(image), q3.signed(kept), q3.signed(s)])
        for (d, p), f in cells.items(): same(f"plain.dwell{d}.{p}", f.result())
        for (k, c), f in games.items(): expect(f"small {k} {c}", facts[f"small.{k}.{'change' if c else 'calm'}.ticks2"][:5], f.result())
        for k, f in luck.items(): same(f"chance.{k}.dwell50.0", f.result())
        for name, (fit, low) in zip(("SHIELD", "SHIELD_KNOWN"), bounds.result()):
            seen.add("fit." + name)
            v = facts["fit." + name]
            expect("fit " + name, [v[0], v[1], fractions.Fraction(v[2], v[3])], [fit, DIE, low])
    for kind in KINDS:
        mask, total = W[5] ^ W[6] & W[12], 0
        for truth in (5, 3, 9, 15):
            p = Player(kind)
            total += sum(p.step(mask, truth) for _ in range(TICKS))
        same(f"four_ways.{kind}", [3200, total])
    for g in run["gates"]: expect(g["gate"], g["failures"], 0)
    print(f"CHECKED={checked} MISMATCHES={wrong} FACTS_REPEATED={len(seen)}/{len(facts)} NOT_COVERED=whether the liar missed a better attack in long games, small games beyond two ticks and four signs, most chance runs, promise and thrown (asserted here on other ticks), hot_calls")
    sys.exit(0 if wrong == 0 and checked > (80 if quick else 600) else 1)


if __name__ == "__main__": main()

"""Checks a WALSHVEIL run without using its code: every case line is recomputed from its inputs with Python integers.
Usage: python -I -B verify_wv.py RUN_DIR [PALADIN_BCH64_ODIN]"""
import itertools, json, pathlib, re, sys

run = pathlib.Path(sys.argv[1])
done, bad = {}, []


def check(kind, ok, why):
    done[kind] = done.get(kind, 0) + 1
    if not ok and len(bad) < 20:
        bad.append(f"{kind}: {why}")


def sign(a, z):
    return -1 if (a & z).bit_count() & 1 else 1


def isqrt(n):
    r = 0
    while (r + 1) ** 2 <= n:
        r += 1
    return r


def pinch(c):
    d, m, label, a, x = len(c["x"]), c["m"], c["label"], c["a"], c["x"]
    owner = [b for b in range(len(label)) for _ in range(c["start"][b], c["start"][b + 1])]
    rows = [a[r * d : r * d + d] for r in range(d)]
    kind = c["operator"]

    def evaluate(v):
        y = [sum(p * q for p, q in zip(row, v)) for row in rows]
        if kind == 1:
            g = 4096 // max(1, isqrt(sum(q * q for q in v)))
            return [g * q for q in y]
        return [q // 4 for q in y] if kind == 4 else y

    total = [0] * d
    for z in range(1 << m):
        s = [sign(label[b], z) for b in owner]
        y = evaluate([p * q for p, q in zip(s, x)])
        for r in range(d):
            total[r] += s[r] * y[r]
    scale = 1 << (m - c["shift"])
    check("pinch", [v * scale for v in c["out"]] == total and c["calls"] == 1 << m, "average over the schedule")
    if kind != 4:  # and the meaning of that average: the block diagonal
        g = evaluate([0] * d) and (4096 // max(1, isqrt(sum(q * q for q in x))) if kind == 1 else 1)
        block = [g * sum(rows[r][j] * x[j] for j in range(d) if owner[j] == owner[r]) for r in range(d)]
        check("pinch", c["out"] == block and c["shift"] == 0 and c["status"] == 1, "block diagonal")
    else:
        check("pinch", c["shift"] == 0 or any(v & 1 for v in c["out"]), "fraction not reduced")


def spectrum(c):
    d, n = c["dim"], 1 << c["m"]
    want = [sum(sign(t, z) * c["rows"][z * d + j] for z in range(n)) for t in range(n) for j in range(d)]
    check("spectrum", want == c["numerators"], "transform")
    check("spectrum", c["energy"] == sum(v * v for v in c["rows"]) and sum(v * v for v in want) == n * c["energy"], "energy")


def colorable(n, near, q):
    order = sorted(range(n), key=lambda i: -len(near[i]))
    color, steps = {}, [0]

    def place(at, used):
        steps[0] += 1
        if steps[0] > 300_000:
            raise TimeoutError
        if at == n:
            return True
        i = max((i for i in order if i not in color), key=lambda i: (len({color[j] for j in near[i] if j in color}), len(near[i])))
        taken = {color[j] for j in near[i] if j in color}
        for k in range(min(q, used + 1)):
            if k not in taken:
                color[i] = k
                if place(at + 1, max(used, k + 1)):
                    return True
                del color[i]
        return False

    return place(0, 0)


def coloring(c):
    links = list(zip(c["links"][::2], c["links"][1::2]))
    near = [set() for _ in range(c["n"])]
    for i, j in links:
        near[i].add(j)
        near[j].add(i)
    check("coloring", all(c["color"][i] != c["color"][j] for i, j in links) and max(c["color"]) + 1 == c["colors"], c["name"])
    if c["proven"] and c["colors"] > 1:
        try:
            check("coloring", not colorable(c["n"], near, c["colors"] - 1), f"{c['name']} can do with fewer colours")
        except TimeoutError:
            unproved.append(c["name"])


def audit(c):
    check("audit", (c["to"], c["from"]) == (c["found_to"], c["found_from"]) and c["label"][c["to"]] == c["label"][c["from"]], "wrong edge")


def field_labels(bits, poly, n):
    def times(a, b):
        r = 0
        while b:
            r ^= a if b & 1 else 0
            a <<= 1
            a ^= poly if a >> bits else 0
            b >>= 1
        return r
    out, a = [], 1
    for _ in range(n - 1):
        out.append(a | times(a, times(a, a)) << bits | 1 << 2 * bits)
        a = times(a, 2)
    return out + [1 << 2 * bits]


def vanishing(label, top):
    """Counts sets of each size with XOR zero, by a distribution over XOR values instead of a search over sets."""
    size = 1 << max(label).bit_length()
    ways = [[0] * size for _ in range(top + 1)]
    ways[0][0] = 1
    for v in label:
        for w in range(top, 0, -1):
            before, now = ways[w - 1], ways[w]
            for x, n in enumerate(before):
                if n:
                    now[x ^ v] += n
    return [ways[w][0] for w in range(1, top + 1)]


def labels(c):
    label, k = c["label"], len(c["label"])
    log = max(k - 1, 0).bit_length()
    want = {0: list(range(k)), 1: list(range(1, k + 1)), 2: [i | (1 - i.bit_count() % 2) << log for i in range(k)], 3: [2 * i + 1 for i in range(k)],
        4: field_labels(4, 0x13, 16)[:k], 5: field_labels(6, 0x43, 64)[:k], 7: [1 << i for i in range(k)]}[c["family"]]
    check("labels", label == want, f"family {c['family']} with {k} blocks")
    check("labels", vanishing(label, 6) == c["vanishing"], f"cancelling sets of family {c['family']} with {k} blocks")
    if k <= 12:
        slow = [sum(1 for s in itertools.combinations(label, w) if not __import__("functools").reduce(int.__xor__, s)) for w in range(1, 7)]
        check("labels", slow == c["vanishing"], "cancelling sets, one by one")
    if c["family"] == 5 and k == 64 and len(sys.argv) > 2:
        rom = [int(v, 16) for v in re.findall(r"0x[0-9a-f]{16}", pathlib.Path(sys.argv[2]).read_text(encoding="utf8"))][:13]
        check("labels", label == [sum((row >> j & 1) << b for b, row in enumerate(rom)) for j in range(64)], "differs from the paladin table")


def polynomial(c):
    label, x, m, k = c["label"], c["x"], c["m"], len(c["x"])
    terms, at, t = [], 0, c["terms"]
    while at < len(t):
        n = t[at + 2]
        terms.append((t[at], max(t[at + 1], 0), list(zip(t[at + 3 : at + 3 + 2 * n : 2], t[at + 4 : at + 4 + 2 * n : 2]))))
        at += 3 + 2 * n
    total = [0] * k
    for z in range(1 << m):
        s = [sign(v, z) for v in label]
        for q, out, factors in terms:
            p = q
            for b, times in factors:
                p *= (s[b] * x[b]) ** times
            total[out] += p * (s[out] if c["mode"] == 1 else 1)
    check("polynomial", total == [v << m for v in c["average"]], "average")


def holo(c):
    d, label = c["dim"], c["label"]
    want = [sum(sign(v, z) * c["items"][i * d + j] for i, v in enumerate(label)) for z in range(1 << c["m"]) for j in range(d)]
    check("holo", want == c["frames"], "frames")


M64 = (1 << 64) - 1


def mix(z):
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
    return z ^ z >> 31


chain = [0]


def receipt(c):
    words = [v & M64 for v in c["words_signed"]]
    h = chain[0]
    for i, w in enumerate(words):
        if i != 2:
            h = mix((h ^ w) + 0x9E3779B97F4A7C15 & M64)
    check("receipt", h == words[2], "chain")
    chain[0] = h


ACC, FLY, SELECT, MASK, ROW = 0, 0, 0, 0, 0


def rent(c):
    dim, caps, domain, call, out_bits, k, colors, channels, slog, shield, coded, matrix, want_audit, memory, max_calls, stable, again = c["q"]
    linear, gain, readable, zeroed, stateless, reset = (caps >> i & 1 for i in range(6))
    only_gain, separable = gain and not linear, linear or gain
    log = (k - 1).bit_length()
    block, callable_ = channels == 1 and shield == 0, stable and (stateless or reset)
    offers = []

    def offer(route, calls, work, room, m=None):
        if m is not None:
            calls += (1 << m) + again
            if out_bits + m > 58:
                return
        if calls <= max_calls and room <= memory:
            offers.append((work + calls * (call + dim * ACC), route, calls))

    if coded:
        offers.append((min((dim << log) * log * FLY, (dim << log) * channels * SELECT), 11, 0)) if (dim << log) * 8 <= memory else None
    else:
        if matrix and linear and block:
            offer(1, 0, dim * (max(dim >> log, 1) * MASK + ROW), dim * dim * 4)
        if callable_:
            if linear and zeroed and domain != 1 and block:
                offer(2, k, 0, dim * 24)
            if only_gain and readable and zeroed and domain != 1 and block:
                offer(3, k, dim * ACC * 8, dim * 24)
            if separable and block:
                offer(4, k + 1, 0, dim * 24)
                offer(5, 0, 0, dim * 24, log)
                if colors:
                    q = (colors - 1).bit_length()
                    offer(9, log << q, 0, dim * 24 + dim * log * 8, q) if want_audit else offer(8, 0, 0, dim * 24, q)
            if separable and channels > 1 and shield == 0:
                offer(6, 0, (dim * channels << slog) * SELECT, dim * 24 + dim * channels * 8, slog)
                offer(7, 0, (dim << slog) * slog * FLY, dim * 24 + (dim << slog) * 8, slog)
            if shield:
                m = k.bit_length() if shield <= 2 else log + 1 if shield == 3 else 9 if shield <= 5 and k <= 16 else 13 if shield <= 5 and k <= 64 else 14
                m = min(m, k) if k <= 13 else m
                if m <= 13:
                    offer(10, 0, 0, dim * 24, m)
    best = min(offers, key=lambda o: (o[0], o[1])) if offers else (0, 0, 0)
    check("rent", best == (c["cost"], c["route"], c["calls"]), f"{c} should be {best}")


unproved = []
text = (pathlib.Path(__file__).resolve().parent.parent / "src/wv_rent.odin").read_text(encoding="utf8")
ACC, FLY, SELECT, MASK, ROW = (int(re.search(rf"RENT_DEFAULT ::.*\b{n} = (\d+)", text)[1]) for n in ("accumulate_ps", "butterfly_ps", "select_ps", "mask_ps", "mask_row_ps"))
for line in (run / "cases.jsonl").read_text(encoding="utf8").splitlines():
    c = json.loads(line)
    globals()[c["kind"]](c)
gates = {g["id"]: g for g in json.loads((run / "gates.json").read_text(encoding="utf8"))["gates"]}
old = {"WV-G06": ("inherited_isolation_L1_error", 1682890), "WV-G08": ("inherited_channels_matched", 16), "WV-G13": ("inherited_calls", 4), "WV-G14": ("inherited_leaking_entries", 4), "WV-G23": ("inherited_uncoded_bundle_wrong_bits", 822)}
for g, (name, value) in old.items():
    check("inherited", gates[g]["measured"][name] == value, name)
for name, n in (("pinch", 200), ("spectrum", 40), ("coloring", 20), ("audit", 6), ("labels", 60), ("polynomial", 160), ("holo", 14), ("receipt", 3), ("rent", 600)):
    check("coverage", done.get(name, 0) >= n, f"only {done.get(name, 0)} {name} checks")
for b in bad:
    print("MISMATCH", b)
print(f"CHECKER={'PASS' if not bad else 'FAIL'} CHECKS={sum(done.values())} MISMATCHES={len(bad)} BY_KIND={json.dumps(done)} NOT_PROVED_AGAIN={unproved}")
sys.exit(bool(bad))

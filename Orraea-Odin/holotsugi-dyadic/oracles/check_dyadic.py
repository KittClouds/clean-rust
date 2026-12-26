"""Independent check of holotsugi-dyadic. Usage: python -I check_dyadic.py <results dir> [workers]

Other methods than the Odin program throughout:
- free bits by polynomial greatest common divisors, and legal sheets from a basis built here by another elimination;
- the doubling laws derived here by squaring x^-1 + 1 + x as a polynomial, then confirmed on the basis built here;
- weights of all sheets for every size with at most 18 free bits;
- every stuck loss in the results checked against every law;
- the smallest stuck loss cell by cell, with another order of choices: for the doubling laws on sheets of up to 64 cells
  (distance up to 24), for the T law up to 48 cells (distance up to 16);
- the T law's smallest stuck loss compared with the sealed holotsugi-scale receipts, where both are decided;
- regrowth by repeated sweeps over all laws, and whether a loss can be known at all by the rank of what is left;
- the vote on the wrong cells alone (it is linear: what it does depends only on which cells are wrong), with numpy;
- two-span distances for 8 x 4 and 16 x 8 by numpy over all sheets; the lightest 32 x 16 sheet checked as a certificate.
"""
import json, sys, pathlib
from multiprocessing import Pool
import numpy as np

HERE = pathlib.Path(__file__).resolve().parent
DONOR = HERE.parent.parent / "holotsugi-scale" / "receipts" / "codes.json"


# ---- polynomials over 0 and 1, rows as numbers ----

def pmod(a, b):
    while a and a.bit_length() >= b.bit_length():
        a ^= b << (a.bit_length() - b.bit_length())
    return a


def pgcd(a, b):
    while b:
        a, b = b, pmod(a, b)
    return a


def rot(r, s, w):
    s %= w
    return ((r << s) | (r >> (w - s))) & ((1 << w) - 1) if s else r


def mul_ring(a, b, w):  # in GF(2)[x] / (x^w + 1)
    r = 0
    for i in range(w):
        if b >> i & 1:
            r ^= rot(a, i, w)
    return r


def free_bits(w, h):
    R = 1 | 2 | 1 << (w - 1)
    p = 1
    for _ in range(h):
        p = mul_ring(p, R, w)
    return pgcd((1 << w) | 1, p ^ 1).bit_length() - 1


def basis(w, h):
    """First rows that come back after h rows, by elimination on the map r -> R^h r + r, then their sheets as numbers."""
    R = 1 | 2 | 1 << (w - 1)
    Rh = 1
    for _ in range(h):
        Rh = mul_ring(Rh, R, w)
    cols = [(mul_ring(1 << i, Rh, w) ^ (1 << i), 1 << i) for i in range(w)]
    kernel, piv = [], {}
    for img, comb in cols:
        while img:
            top = img.bit_length() - 1
            if top not in piv:
                piv[top] = (img, comb)
                break
            img, comb = img ^ piv[top][0], comb ^ piv[top][1]
        if not img:
            kernel.append(comb)
    sheets = []
    for first in kernel:
        r, s = first, 0
        for y in range(h):
            s |= r << (w * y)
            r = mul_ring(r, R, w)
        assert r == first
        sheets.append(s)
    return sheets


def doubling_laws(w, h):
    """(x^-1 + 1 + x) squared j times, as a polynomial in x and x^-1 with exponents kept whole, gives its terms; the row
    2^j down is that sum. Each term is taken round the sheet and terms that meet twice cancel."""
    laws = set()
    poly = {-1: 1, 0: 1, 1: 1}
    for j in range(64):
        s = 1 << j
        terms = [e for e, c in poly.items() if c % 2]
        for y in range(h):
            for x in range(w):
                cells = {}
                for e in terms:
                    c = (x + e) % w + w * y
                    cells[c] = cells.get(c, 0) ^ 1
                c = x + w * ((y + s) % h)
                cells[c] = cells.get(c, 0) ^ 1
                law = tuple(sorted(c for c, v in cells.items() if v))
                if law:
                    laws.add(law)
        sq = {}
        for e1, c1 in poly.items():
            for e2, c2 in poly.items():
                sq[e1 + e2] = sq.get(e1 + e2, 0) + c1 * c2
        poly = {e: c % 2 for e, c in sq.items() if c % 2}
        assert len(poly) == 3, "the square of x^-1 + 1 + x has three terms"
    return sorted(laws)


def t_laws(w, h):
    return sorted({tuple(sorted({(x - 1) % w + w * y, x + w * y, (x + 1) % w + w * y, x + w * ((y + 1) % h)})) for y in range(h) for x in range(w)})


def even_on(laws, sheets):
    return all(bin(s & sum(1 << c for c in law)).count("1") % 2 == 0 for law in laws for s in sheets)


def weights(sheets, n):
    k = len(sheets)
    out = [0] * (n + 1)
    s = 0
    out[0] += 1
    for i in range(1, 1 << k):
        b = (i & -i).bit_length() - 1
        s ^= sheets[b]
        out[bin(s).count("1")] += 1
    return out


def reach(w, h, laws):
    m = 0
    for law in laws:
        for a in law:
            for b in law:
                dx, dy = abs(a % w - b % w), abs(a // w - b // w)
                m = max(m, min(dx, w - dx), min(dy, h - dy))
    return m


def is_stuck(laws, cells):
    cells = set(cells)
    return all(sum(c in cells for c in law) != 1 for law in laws)


def sweep_peel(laws, lost):
    lost = set(lost)
    changed = True
    while changed:
        changed = False
        for law in laws:
            miss = [c for c in law if c in lost]
            if len(miss) == 1:
                lost.discard(miss[0])
                changed = True
    return lost


def knowable(sheets, k, n, lost):
    """The known cells fix the sheet if their columns in the k x n basis have rank k."""
    piv = {}
    rank = 0
    for c in range(n):
        if c in lost:
            continue
        v = sum(((s >> c) & 1) << j for j, s in enumerate(sheets))
        while v:
            top = v.bit_length() - 1
            if top not in piv:
                piv[top] = v
                rank += 1
                break
            v ^= piv[top]
    return rank == k


def smallest_stuck_cells(n, laws, limit, budget=4_000_000):
    """Cell by cell, another order: of the laws with exactly one lost cell, the last one with fewest free cells, branching on
    its free cells from the highest. Returns (the smallest found up to limit, or None; whether that is decided)."""
    of = [[] for _ in range(n)]
    for i, law in enumerate(laws):
        for c in law:
            of[c].append(i)
    most = max(len(o) for o in of)
    cnt = [0] * len(laws)
    ins = [False] * n
    banned = [False] * n
    alone = [0]
    looks = [0]
    got = [0]

    def add(c, d):
        ins[c] = d > 0
        for i in of[c]:
            if d > 0:
                cnt[i] += 1
                alone[0] += 1 if cnt[i] == 1 else -1 if cnt[i] == 2 else 0
            else:
                alone[0] -= 1 if cnt[i] == 1 else -1 if cnt[i] == 2 else 0
                cnt[i] -= 1

    def go(size, lim):
        looks[0] += 1
        if looks[0] > budget:
            return 2
        if alone[0] == 0:
            got[0] = size
            return 1
        if size + (alone[0] + most - 1) // most > lim:
            return 0
        best, room = None, 9
        for i in range(len(laws) - 1, -1, -1):
            if cnt[i] == 1:
                free = [c for c in laws[i] if not ins[c] and not banned[c]]
                if len(free) < room:
                    best, room = free, len(free)
                if room == 0:
                    return 0
        res, here = 0, []
        for c in reversed(best):
            add(c, 1)
            r = go(size + 1, lim)
            add(c, -1)
            if r:
                res = r
                break
            banned[c] = True
            here.append(c)
        for c in here:
            banned[c] = False
        return res

    found, lim = None, limit
    while lim >= 1:
        add(0, 1)
        r = go(1, lim)
        add(0, -1)
        if r == 2:
            return found, False
        if r == 0:
            return found, True
        found = got[0]
        lim = found - 1
    return found, True


def check_code(args):
    c, donor = args
    w, h, n = c["w"], c["h"], c["n"]
    out, checks = [], 0
    confirmed = []

    def ok(cond, what):
        nonlocal checks
        checks += 1
        if not cond:
            out.append(f"{w}x{h}: {what}")

    ok(free_bits(w, h) == c["k"], "free bits")
    sheets = basis(w, h)
    ok(len(sheets) == c["k"], "basis size")
    D = doubling_laws(w, h)
    T = t_laws(w, h)
    ok(even_on(D, sheets), "a derived doubling law is not a law")
    ok(len(D) == c["laws"], f"laws {len(D)} vs {c['laws']}")
    per = [0] * n
    for law in D:
        for x in law:
            per[x] += 1
    ok(max(per) == c["laws_per_cell"], "laws per cell")
    ok(reach(w, h, D) == c["reach"], "reach")
    if c["k"] <= 18:
        wt = weights(sheets, n)
        d = next(i for i in range(1, n + 1) if wt[i])
        ok(d == c["d"] and wt[d] == c["min_words"], f"distance {d} vs {c['d']}")
        ok([[i, x] for i, x in enumerate(wt) if x] == c["weights"], "weights")
    # certificates
    if c["smallest"] < c["d"]:
        ok(len(c["cells"]) == c["smallest"] and is_stuck(D, c["cells"]), "doubling stuck loss")
    if c["t_smallest"] < c["d"]:
        ok(len(c["t_cells"]) == c["t_smallest"] and is_stuck(T, c["t_cells"]), "T stuck loss")
        ok(len(sweep_peel(D, c["t_cells"])) == c["t_left_by_doubling"], "what the doubling laws leave of the T stuck loss")
    if c["shrunk"] <= n:
        ok(len(c["shrunk_cells"]) == c["shrunk"] and is_stuck(D, c["shrunk_cells"]), "shrunk loss")
    if c["known"] <= n:
        ok(len(c["known_cells"]) == c["known"] and is_stuck(D, c["known_cells"]) and knowable(sheets, c["k"], n, set(c["known_cells"])), "knowable stuck loss")
    ok(c["floor"] < c["smallest"] and (not c["decided"] or c["floor"] == c["smallest"] - 1), "floor")
    ok(c["smallest"] >= c["t_smallest"] or not c["t_decided"], "doubling below T")
    if c["cell_found"]:
        ok(is_stuck(D, c["cell_found"]) and len(c["cell_found"]) > c["floor"], "cell search's loss")
    # exact, another way
    # the doubling laws on sheets of up to 64 cells; the T law, slower to search and checked in holotsugi-scale, up to 48
    for laws, key, dec, most_n, most_d in ((D, "smallest", "decided", 64, 24), (T, "t_smallest", "t_decided", 48, 16)):
        if n <= most_n and c["d"] <= most_d:
            f, decided = smallest_stuck_cells(n, laws, c["d"] - 1)
            if decided:
                mine = f if f is not None else c["d"]
                ok(not c[dec] or mine == c[key], f"{key}: Python {mine}, Odin {c[key]}")
                if c[dec]:
                    confirmed.append(f"{w}x{h}:{key}")
    if donor is not None:
        ok(donor["d"] == c["d"], "distance differs from holotsugi-scale")
        if donor["decided"] and c["t_decided"]:
            ok(donor["smallest_stuck"] == c["t_smallest"], f"T stuck {c['t_smallest']} vs holotsugi-scale {donor['smallest_stuck']}")
        if donor["decided"]:
            ok(c["t_smallest"] >= donor["smallest_stuck"], "a T stuck loss below holotsugi-scale's proved smallest")
    return out, checks, confirmed


# ---- the vote, by numpy ----

def law_array(laws, n):
    A = np.full((len(laws), 4), n, dtype=np.int64)  # n: a cell that is always 0
    for i, law in enumerate(laws):
        A[i, :len(law)] = law
    return A


def vote(A, deg, n, wrong, rounds=100):
    e = np.zeros(n + 1, dtype=np.uint8)
    e[list(wrong)] = 1
    for r in range(rounds):
        syn = np.bitwise_xor.reduce(e[A], axis=1)
        if not syn.any():
            return (0 if not e.any() else 1), r
        v = np.bincount(A[syn == 1].ravel(), minlength=n + 1)[:n]
        maj = 2 * v > deg
        hit = maj if maj.any() else v == v.max()
        e[:n] ^= hit.astype(np.uint8)
    return 2, rounds


def doubling_laws_fast(w, h):
    laws = set()
    for j in range(16):
        s = 1 << j
        u, v = s % w, s % h
        for y in range(h):
            for x in range(w):
                cells = {}
                for c in ((x - u) % w + w * y, x + w * y, (x + u) % w + w * y, x + w * ((y + v) % h)):
                    cells[c] = cells.get(c, 0) ^ 1
                law = tuple(sorted(c for c, b in cells.items() if b))
                if law:
                    laws.add(law)
    return sorted(laws)


def check_votes(args):
    name, cases = args
    w, h = map(int, name.split("x"))
    n = w * h
    D = doubling_laws_fast(w, h)
    if n <= 1024:
        assert D == doubling_laws(w, h)
    T = t_laws(w, h)
    out, checks = [], 0
    for laws, key in ((D, "doubling_vote"), (T, "t_vote")):
        A = law_array(laws, n)
        deg = np.bincount(A.ravel(), minlength=n + 1)[:n]
        for cs in cases:
            if key not in cs:
                continue
            res, rounds = vote(A, deg, n, cs["wrong"])
            checks += 1
            if res != cs[key] or (key == "doubling_vote" and rounds != cs["rounds"]):
                out.append(f"{name} {key}: {len(cs['wrong'])} wrong, Python {res}/{rounds}, Odin {cs[key]}/{cs.get('rounds')}")
    return out, checks


def check_loss(args):
    name, cases = args
    w, h = map(int, name.split("x"))
    n = w * h
    D, T = doubling_laws(w, h), t_laws(w, h)
    sheets = basis(w, h)
    out, checks = [], 0
    for cs in cases:
        lt, ld = len(sweep_peel(T, cs["lost"])), len(sweep_peel(D, cs["lost"]))
        kn = knowable(sheets, len(sheets), n, set(cs["lost"]))
        checks += 1
        if (lt, ld, kn) != (cs["left_t"], cs["left_doubling"], cs["knowable"]):
            out.append(f"{name} loss {len(cs['lost'])}: Python {lt}/{ld}/{kn}, Odin {cs['left_t']}/{cs['left_doubling']}/{cs['knowable']}")
    return out, checks


def check_spans(spans):
    out, checks = [], 0
    for s in spans:
        w, h, sp = s["w"], s["h"], s["span"]
        n = w * h
        first = s["lightest_first_row"]
        rows, r = [], first
        for y in range(h):
            rows.append(r)
            k = 1 if y % 2 == 0 else sp
            r = rot(r, k, w) ^ r ^ rot(r, -k, w)
        checks += 1
        if r != first or sum(bin(x).count("1") for x in rows) != s["d"]:
            out.append(f"two-span {w}x{h} span {sp}: the lightest sheet is not legal or not that light")
        two = 2 * sp % w
        checks += 1
        if s["reach"] != max(min(sp, w - sp), min(two, w - two), 2):
            out.append(f"two-span {w}x{h} span {sp}: reach")
        if w <= 16:
            firsts = ((np.arange(2 ** w)[:, None] >> np.arange(w)) & 1).astype(np.uint8)
            cur, total = firsts, firsts.sum(1).astype(np.int64)
            for y in range(h - 1):
                k = 1 if y % 2 == 0 else sp
                cur = cur ^ np.roll(cur, k, 1) ^ np.roll(cur, -k, 1)
                total += cur.sum(1).astype(np.int64)
            checks += 1
            if total[1:].min() != s["d"]:
                out.append(f"two-span {w}x{h} span {sp}: distance {total[1:].min()} vs {s['d']}")
    return out, checks


def check_curves(V, codes):
    out, checks = [], 0

    def ok(cond, what):
        nonlocal checks
        checks += 1
        if not cond:
            out.append(what)

    for c in V["lost"]:
        tr = c["trials"]
        for lost, ht, hd, hs, poss in c["steps"]:
            ok(ht <= hd <= (hs if hs >= 0 else hd) <= poss <= tr, f"{c['creature']} loss {lost}: the lines are out of order")
        ok(c["steps"][0][1:] == [tr, tr, tr if c["short_laws"] >= 0 else -1, tr], f"{c['creature']}: nothing lost, not all healed")
    for c in V["wrong"]:
        tr = c["trials"]
        for st in c["steps"]:
            for arm in ("t_doubt", "t_vote", "doubling_vote", "nearest"):
                if arm in st:
                    ok(sum(st[arm]) == tr, f"{c['creature']} {arm}: trials")
        ok(c["steps"][0]["doubling_vote"][0] == tr, f"{c['creature']}: a sound sheet was changed")
    d_of = {f"{c['w']}x{c['h']}": c["d"] for c in codes}
    seed = {"8x4": 12, "16x8": 40, "32x16": 128, "64x32": 416, "128x64": 1344}
    a = [4, 12]  # 4 x 2 and 8 x 4; then a(m) = 2 a(m-1) + 4 a(m-2), which is 2^(m-1) F(m+1)
    while len(a) < 6:
        a.append(2 * a[-1] + 4 * a[-2])
    ok(list(seed.values()) == a[1:], "the seed weights follow the doubling recurrence")
    for p in V["placed"]:
        ok(p["seed_weight"] == seed[p["creature"]], f"{p['creature']}: seed weight")
        if p["creature"] in d_of:
            ok(p["seed_weight"] == d_of[p["creature"]], f"{p['creature']}: the seed sheet is not the lightest")
        ok(sum(p["placed"]) == sum(p["random"]), "placed and random trials")
    for f in V["fewest_placed_that_beat_the_vote"]:
        ok(0 < f["fewest"] <= f["seed_weight"] // 2 + 1, f"{f['creature']}: fewest placed")
    return out, checks


def main():
    D = sys.argv[1]
    workers = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    codes = json.load(open(f"{D}/codes.json", encoding="utf-8"))["codes"]
    donor = {}
    if DONOR.exists():
        for c in json.load(open(DONOR, encoding="utf-8"))["codes"]:
            donor[(c["w"], c["h"])] = c
    V = json.load(open(f"{D}/curves.json", encoding="utf-8"))
    cases = json.load(open(f"{D}/cases.json", encoding="utf-8"))
    by_loss, by_wrong = {}, {}
    for cs in cases["lost"]:
        by_loss.setdefault(cs["creature"], []).append(cs)
    for cs in cases["wrong"]:
        by_wrong.setdefault(cs["creature"], []).append(cs)
    problems, checks, confirmed = [], 0, []
    with Pool(workers) as pool:
        for o, n, conf in pool.imap(check_code, [(c, donor.get((c["w"], c["h"]))) for c in codes]):
            problems += o
            checks += n
            confirmed += conf
        for o, n in pool.imap(check_loss, list(by_loss.items())):
            problems += o
            checks += n
        for o, n in pool.imap(check_votes, list(by_wrong.items())):
            problems += o
            checks += n
    o, n = check_spans(json.load(open(f"{D}/spans.json", encoding="utf-8"))["spans"])
    problems += o
    checks += n
    o, n = check_curves(V, codes)
    problems += o
    checks += n
    print(f"PYTHON_CHECKS={checks} MISMATCHES={len(problems)} CONFIRMED_EXACT={len(confirmed)} DONOR_SIZES={len(donor)}")
    for p in problems[:40]:
        print("  " + p)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()

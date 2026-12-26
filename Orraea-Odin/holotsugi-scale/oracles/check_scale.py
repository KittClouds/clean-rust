"""Independent check of holotsugi-scale. Usage: python -I check_scale.py <results dir> [workers]

Other methods than the Odin program throughout:
- free bits by polynomial greatest common divisors instead of elimination;
- legal sheets from a basis built here, by another elimination;
- weights of all sheets for every size with at most 18 free bits;
- laws of two, three and four cells by trying all small sets (sheets of up to 48 cells);
- the smallest stuck loss cell by cell, with another order of choices (sheets of up to 64 cells, d up to 24);
- every stuck loss in the results checked against every T;
- regrowth by repeated sweeps over all Ts, and whether a loss can be known at all by the rank of what is left;
- the doubt rule on the wrong cells alone (both rules are linear, so the true sheet does not matter).
"""
import json, sys, itertools
from multiprocessing import Pool


def pmod(a, b):
    while a and a.bit_length() >= b.bit_length():
        a ^= b << (a.bit_length() - b.bit_length())
    return a


def pgcd(a, b):
    while b:
        a, b = b, pmod(a, b)
    return a


def mulmod(a, b, w):  # in GF(2)[x] / (x^w + 1)
    r = 0
    for i in range(w):
        if b >> i & 1:
            r ^= ((a << i) | (a >> (w - i))) & ((1 << w) - 1)
    return r


def free_bits(w, h):
    R = 1 | 2 | 1 << (w - 1)  # x^-1 + 1 + x
    p = 1
    for _ in range(h):
        p = mulmod(p, R, w)
    q = p ^ 1
    return w if q == 0 else pgcd((1 << w) | 1, q).bit_length() - 1


class Sheet:
    def __init__(s, w, h):
        s.w, s.h, s.n = w, h, w * h
        s.T = [[(x - 1) % w + w * y, x + w * y, (x + 1) % w + w * y, x + w * ((y + 1) % h)] for y in range(h) for x in range(w)]
        s.of = [[] for _ in range(s.n)]
        for i, t in enumerate(s.T):
            for c in t:
                s.of[c].append(i)
        # basis: unit first rows pushed through R^h, null space by elimination on columns kept as rows
        M = (1 << w) - 1
        step = lambda r: ((r << 1 | r >> (w - 1)) & M) ^ r ^ (r >> 1 | (r & 1) << (w - 1))
        A = []
        for i in range(w):
            r = 1 << i
            for _ in range(h):
                r = step(r)
            A.append(r ^ (1 << i))  # column i of R^h + 1
        # solve A^T: find combinations c with sum_i c_i A[i] = 0, by reduced elimination over rows of (A[i] | e_i)
        rows = [(A[i], 1 << i) for i in range(w)]
        basis, used = [], []
        for img, comb in rows:
            for pimg, pcomb in used:
                if img ^ pimg < img:
                    img, comb = img ^ pimg, comb ^ pcomb
            if img == 0:
                basis.append(comb)
            else:
                used.append((img, comb))
                used.sort(key=lambda t: -t[0])
        s.k = len(basis)
        s.sheets = []
        for a in basis:
            v, r = 0, a
            for y in range(h):
                v |= r << (w * y)
                r = step(r)
            assert r == a
            s.sheets.append(v)
        s.sig = [sum((v >> c & 1) << j for j, v in enumerate(s.sheets)) for c in range(s.n)]
        for v in s.sheets:
            assert all(sum(v >> c & 1 for c in t) % 2 == 0 for t in s.T)

    def stuck(s, cells):
        return all(sum(1 for c in t if c in cells) != 1 for t in s.T)

    def regrow(s, lost):  # sweeps until nothing changes
        lost = set(lost)
        changed = True
        while changed and lost:
            changed = False
            for t in s.T:
                m = [c for c in t if c in lost]
                if len(m) == 1:
                    lost.discard(m[0])
                    changed = True
        return lost

    def knowable(s, lost):
        rows = [s.sig[c] for c in range(s.n) if c not in lost]
        rank = 0
        piv = {}
        for v in rows:
            while v:
                b = v.bit_length() - 1
                if b in piv:
                    v ^= piv[b]
                else:
                    piv[b] = v
                    rank += 1
                    break
        return rank == s.k

    def regrow_values(s, val, lost):  # val: dict cell->bit for known cells
        lost = set(lost)
        val = dict(val)
        changed = True
        while changed and lost:
            changed = False
            for t in s.T:
                m = [c for c in t if c in lost]
                if len(m) == 1:
                    val[m[0]] = sum(val[c] for c in t if c != m[0]) % 2
                    lost.discard(m[0])
                    changed = True
        return val, lost

    def doubt_zero(s, wrong):  # the doubt rule on a sheet that should be all zero
        val = {c: (1 if c in wrong else 0) for c in range(s.n)}
        broken = [sum(val[c] for c in t) % 2 for t in s.T]
        if not any(broken):
            return not wrong
        for level in (4, 3, 2):
            lost = {c for c in range(s.n) if sum(broken[i] for i in s.of[c]) >= level}
            if not lost:
                continue
            known = {c: v for c, v in val.items() if c not in lost}
            got, left = s.regrow_values(known, lost)
            if left:
                continue
            if all(sum(got[c] for c in t) % 2 == 0 for t in s.T):
                return all(v == 0 for v in got.values())
        return False


def weights(sh):
    out = {}
    v = 0
    for i in range(1, 1 << sh.k):
        v ^= sh.sheets[(i & -i).bit_length() - 1]
        c = v.bit_count()
        out[c] = out.get(c, 0) + 1
    out[0] = 1
    return out


def small_laws(sh):
    two = sum(1 for a, b in itertools.combinations(range(sh.n), 2) if sh.sig[a] == sh.sig[b])
    three = sum(1 for a, b, c in itertools.combinations(range(sh.n), 3) if sh.sig[a] ^ sh.sig[b] ^ sh.sig[c] == 0)
    four = 0
    for a, b, c in itertools.combinations(range(sh.n), 3):
        x = sh.sig[a] ^ sh.sig[b] ^ sh.sig[c]
        four += sum(1 for d in range(c + 1, sh.n) if sh.sig[d] == x)
    return two, three, four


def smallest_stuck_cells(sh, limit, budget=4_000_000):
    """Cell by cell; contains cell 0; choose the lowest-numbered T with one lost cell; counts kept per T."""
    cnt = [0] * sh.n
    inS = [False] * sh.n
    ban = [False] * sh.n
    state = {"lone": 0, "size": 0, "looked": 0}

    def add(c, d):
        inS[c] = d > 0
        state["size"] += d
        for i in sh.of[c]:
            before = cnt[i]
            cnt[i] += d
            state["lone"] += (cnt[i] == 1) - (before == 1)

    def go(lim):
        state["looked"] += 1
        if state["looked"] > budget:
            raise TimeoutError
        if state["lone"] == 0:
            return [c for c in range(sh.n) if inS[c]]
        if state["size"] + (state["lone"] + 3) // 4 > lim:
            return None
        i = cnt.index(1)
        tried = []
        got = None
        for c in sh.T[i]:
            if inS[c] or ban[c]:
                continue
            add(c, 1)
            got = go(lim)
            add(c, -1)
            if got is not None:
                break
            ban[c] = True
            tried.append(c)
        for c in tried:
            ban[c] = False
        return got

    best = None
    lim = limit
    while lim >= 1:
        add(0, 1)
        got = go(lim)
        add(0, -1)
        if got is None:
            break
        best = got
        lim = len(got) - 1
    return best, state["looked"]


CONFIRMED = []


def check_code(c):
    CONFIRMED.clear()
    out = []
    sh = Sheet(c["w"], c["h"])
    if sh.k != c["k"]:
        out.append(f'{c["w"]}x{c["h"]}: free bits {sh.k} vs {c["k"]}')
        return out, 0, []
    n = 1
    if sh.k <= 18:
        wt = weights(sh)
        theirs = {a: b for a, b in c["weights"]}
        if wt != theirs:
            out.append(f'{c["w"]}x{c["h"]}: weights differ')
        d = min(x for x in wt if x > 0)
        if d != c["d"] or wt[d] != c["min_words"]:
            out.append(f'{c["w"]}x{c["h"]}: distance {d} vs {c["d"]}')
        n += 1
    # Griesmer
    dd = 1
    while sum(-(-(dd + 1) // (1 << i)) for i in range(sh.k)) <= sh.n:
        dd += 1
    if dd != c["griesmer"]:
        out.append(f'{c["w"]}x{c["h"]}: griesmer {dd} vs {c["griesmer"]}')
    n += 1
    if sh.n <= 48 and c["twins"] >= 0:
        if small_laws(sh) != (c["twins"], c["threes"], c["fours"]):
            out.append(f'{c["w"]}x{c["h"]}: small laws {small_laws(sh)} vs {(c["twins"], c["threes"], c["fours"])}')
        n += 1
    for key in ("smallest_cells", "cell_found", "shrunk_cells"):
        cells = set(c[key])
        if cells:
            if not sh.stuck(cells):
                out.append(f'{c["w"]}x{c["h"]}: {key} is not stuck')
            n += 1
    if c["smallest_cells"] and len(c["smallest_cells"]) != c["smallest_stuck"]:
        out.append(f'{c["w"]}x{c["h"]}: smallest_cells has {len(c["smallest_cells"])} cells, not {c["smallest_stuck"]}')
    if c["shrunk_cells"] and len(c["shrunk_cells"]) != c["shrunk"]:
        out.append(f'{c["w"]}x{c["h"]}: shrunk_cells size')
    if sh.n <= 64 and c["d"] <= 24 and c["decided"]:
        try:
            got, _ = smallest_stuck_cells(sh, c["d"] - 1)
            mine = len(got) if got else c["d"]
            if mine != c["smallest_stuck"]:
                out.append(f'{c["w"]}x{c["h"]}: smallest stuck {mine} vs {c["smallest_stuck"]}')
            n += 1
            CONFIRMED.append(f'{c["w"]}x{c["h"]}')
        except TimeoutError:
            pass
    return out, n, list(CONFIRMED)


def check_creature(c):
    out, n = [], 0
    sh = Sheet(c["w"], c["h"])
    for case in c["loss_cases"]:
        per = [set() for _ in range(c["copies"])]
        for x in case["lost"]:
            per[x // sh.n].add(x % sh.n)
        healed = all(not sh.regrow(p) for p in per)
        can = all(sh.knowable(p) for p in per)
        if healed != case["healed"] or can != case["possible"]:
            out.append(f'{c["name"]}: loss case {healed},{can} vs {case["healed"]},{case["possible"]}')
        n += 1
    for case in c["wrong_cases"]:
        per = [set() for _ in range(c["copies"])]
        for x in case["wrong"]:
            per[x // sh.n].add(x % sh.n)
        mended = all(sh.doubt_zero(p) for p in per)
        if mended != case["mended"]:
            out.append(f'{c["name"]}: wrong case {mended} vs {case["mended"]}')
        n += 1
    return out, n


def main():
    d = sys.argv[1]
    workers = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    bad, n = [], 0
    sizes = json.load(open(f"{d}/sizes.json"))
    for i, w in enumerate(range(3, 33)):
        for j, h in enumerate(range(2, 33)):
            n += 1
            if free_bits(w, h) != sizes["free_bits"][i][j]:
                bad.append(f"{w}x{h}: free bits")
    codes = json.load(open(f"{d}/codes.json"))["codes"]
    with Pool(workers) as p:
        confirmed = []
        for o, m, conf in p.imap_unordered(check_code, codes, chunksize=4):
            bad += o
            n += m
            confirmed += conf
        cr = json.load(open(f"{d}/cases.json"))["creatures"]
        for o, m in p.imap_unordered(check_creature, cr):
            bad += o
            n += m
    curves = json.load(open(f"{d}/curves.json"))["creatures"]
    for c in curves:
        n += 1
        if any(a > b for a, b in zip(c["healed"], c["possible"])) or any(a > b for a, b in zip(c["healed"], c["healed_all_laws"]) if c["short_laws"]):
            bad.append(f'{c["name"]}: curves out of order')
    print(f"PYTHON_CHECKS={n} MISMATCHES={len(bad)} STUCK_CONFIRMED={len(confirmed)} ({' '.join(sorted(confirmed))})")
    for b in bad[:20]:
        print(" ", b)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()

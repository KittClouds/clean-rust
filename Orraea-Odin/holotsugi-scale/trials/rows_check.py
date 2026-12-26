"""A second, separately written search row by row for the smallest stuck loss. usage: rows_check.py w h limit

Same idea as src/rows.odin, written again from the description: every row allows a set of next rows (a cell under none of
three lost cells must stay, under exactly one must be lost, under two or three may be either); a stuck loss is a closed walk
of h rows; its lightest row is put first, so every other row is at least as heavy. Unlike the Odin search, it keeps every
turn of the first row (no mirror images or turns are skipped) and tries the next rows in a table built beforehand.
"""
import sys
import time


def main():
    w, h, limit = map(int, sys.argv[1:4])
    M = (1 << w) - 1
    rotl = lambda r: ((r << 1) | (r >> (w - 1))) & M
    rotr = lambda r: (r >> 1) | ((r & 1) << (w - 1))
    looks = 0
    best = None
    t0 = time.time()

    def allowed(prev):
        a, b, c = rotl(prev), prev, rotr(prev)
        one = (a ^ b ^ c) & ~(a & b & c) & M
        free = ((a & b) | (b & c) | (a & c)) & M
        return one, free

    def subsets_by_weight(free, lo, hi):
        bitsl = [i for i in range(w) if free >> i & 1]
        from itertools import combinations
        for j in range(lo, min(hi, len(bitsl)) + 1):
            for comb in combinations(bitsl, j):
                yield sum(1 << i for i in comb), j

    def walk(first, m, y, prev, total, path):
        nonlocal looks
        looks += 1
        one, free = allowed(prev)
        if y == h:
            if first & ~(one | free) & M == 0 and one & ~first == 0:
                return list(path)
            return None
        base = bin(one).count("1")
        room = limit - total - (h - y - 1) * m
        if max(base, m) > room:
            return None
        for sub, j in subsets_by_weight(free, max(0, m - base), room - base):
            row = one | sub
            path.append(row)
            got = walk(first, m, y + 1, row, total + base + j, path)
            path.pop()
            if got is not None:
                return got
        return None

    m = 1
    while m * h <= limit and m <= w:
        from itertools import combinations
        for comb in combinations(range(w), m):
            if comb[0] != 0:  # every turn is kept except those not lighting cell 0: turning a row moves its lowest cell to 0
                continue
            r = sum(1 << i for i in comb)
            got = walk(r, m, 1, r, m, [r])
            if got is not None:
                best = got
                break
        if best:
            break
        m += 1
    size = sum(bin(r).count("1") for r in best) if best else None
    print(f"ROWS_CHECK {w}x{h} up to {limit}: {'found ' + str(size) if best else 'none'}, {looks} looks, {time.time() - t0:.0f} s")
    if best:
        for r in best:
            print("".join("#" if r >> x & 1 else "." for x in range(w)))


if __name__ == "__main__":
    main()

"""python no_mistakes.py said.txt : judges what the library said, from the definitions alone.
Homes: the nearest of the eight words, by counting differing bits. Sleepers: can the ring of 63 bring them back, found with plain sets. Dreams: compared as fractions."""
import sys
from fractions import Fraction as F
CODE = [v | (v ^ v >> 1) % 2 << 3 | (v ^ v >> 2) % 2 << 4 | (v >> 1 ^ v >> 2) % 2 << 5 for v in range(8)]
T, N, SIDE = [0, 1, 2, 3, 4, 6, 8], 63, 8
CHECKS = [[(T.index(t - d), p), (T.index(t + d), p)] + [(m, (p + q) % N) for q in (d, -d, d * SIDE, -d * SIDE)] for m, t in enumerate(T) for d in (1, 2, 4) if t - d in T and t + d in T for p in range(N)]
def wakes(who):
    lost = {(r, p) for p in who for r in range(len(T))}
    while lost:
        back = {m[0] for c in CHECKS if len(m := [x for x in c if x in lost]) == 1}
        if not back: return False
        lost -= back
    return True
wrong = lines = 0; kept = {}; end = {}
def bad(l, why):
    global wrong; wrong += 1; print('WRONG', l.strip(), why)
for l in open(sys.argv[1]):
    what, *v = l.split(); v = [int(x) for x in v]; lines += 1
    if what == 'home':
        x, word, sure, five, own = v; far = [bin(c ^ x & 63).count('1') for c in CODE]; doubt = x >> 6
        if sure != (min(far) < 2) or sure and far[word] != min(far): bad(l, far)
        def told(news):
            if sure and news == word: return CODE[word]
            if doubt >= 2: return CODE[news]
            return (CODE[word] if sure else x & 63) | doubt + 1 << 6
        if (five, own) != (told(5), told(word)): bad(l, (told(5), told(word)))
    if what == 'sleep':
        life, night, asleep, lo, hi, _ = v; who = [i for i in range(64) if (hi << 32 | lo) >> i & 1]
        if len(who) != asleep or 63 in who or asleep > (10 if life < 2 else 28) or life % 2 == 0 and asleep != (10 if life < 2 else 28) or not wakes(who): bad(l, who)
    if what == 'wake':
        life, night, whole, good, bound, ticks, least, home, after, broken = v
        if not whole or broken: bad(l, 'not whole')
        if life in kept:
            b0, s0 = kept[life]; u, s = F(bound, b0), F(ticks, least) / s0
            if good != (u <= F(101, 100) and s <= F(101, 100) and u + s <= F(198, 100)): bad(l, (float(u), float(s)))
        if good: kept[life] = bound, F(ticks, least)
    if what == 'end' and v[2] != 4 * 63 * 63: bad(l, 'matter')
print(f'no_mistakes: {lines} lines, {wrong} wrong'); sys.exit(wrong > 0)

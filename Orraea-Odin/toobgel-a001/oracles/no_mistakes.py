"""Looks for flips that the shadows could mistake for others. All flips of one moment, both halves, every place: nothing is sampled.
python no_mistakes.py E1 E2 E3 E4   (exponents of the four eyes)"""
import sys
import numpy as np
eyes = [int(x) for x in sys.argv[1:]]
n = 4095
exp, v = [0] * n, 1
for i in range(n):
    exp[i] = v; v <<= 1
    if v >> 12: v ^= 0x1053
exp = np.array(exp, dtype=np.uint64)
i = np.arange(n)
cols = [np.concatenate([exp[e * i % n] << np.uint64(12), exp[e * i % n]]) for e in eyes] # first halves, then second halves
def word(use): # up to 64 bits of the shadows of every single flip
    w = np.zeros(2 * n, dtype=np.uint64)
    for e in use: w = (w << np.uint64(24)) ^ cols[e] # the first eye loses its upper bits when there are more than two
    return w
def mixed(use): # all bits count: a linear squeeze into 64 bits keeps every relation, and may only add some
    w = np.zeros(2 * n, dtype=np.uint64)
    for k, e in enumerate(use): w ^= (cols[e] << np.uint64(20 * k)) if k < 3 else (cols[e] << np.uint64(7)) ^ (cols[e] << np.uint64(33))
    return w
first, second = np.triu_indices(2 * n, 1)
def relations(use, most):
    """smallest number of flips, at most `most`, whose shadows add up to nothing (0: there are none)"""
    w = mixed(use)
    if len(np.unique(w)) < 2 * n: return 2
    for f in (0, n): # everything can be turned round the tube, so one of the flips may stand at place 0
        if np.isin(w ^ w[f], w).any(): return 3 # f + x = y; a shadow is never nothing, so x = f does not count
    if most == 3: return 0
    pairs = w[first] ^ w[second]
    s = np.sort(pairs)
    if (s[1:] == s[:-1]).any(): return 4
    for f in (0, n):
        o = np.sort(pairs ^ w[f])
        at = np.searchsorted(s, o)
        if (s[np.minimum(at, len(s) - 1)] == o).any(): return 5
    return 0
print('eyes', *eyes, 'smallest set of flips at one moment that does not show, up to five:', relations(range(len(eyes)), 5) or 'none')
if len(eyes) > 2:
    for e in range(len(eyes)): print('  without eye', eyes[e], 'up to three:', relations([x for x in range(len(eyes)) if x != e], 3) or 'none')

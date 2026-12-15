"""Arithmetic packed signatures for V atoms without enumerating worlds (V up to 12: 4**V bits per plane).
World index k has base-4 digits, atom 0 most significant, digit = 2*p + n (same order as terms.worlds)."""
from terms import ATOM, AND, NOT

_ATOM_CACHE = {}


def atom_planes(V, i):
    key = (V, i)
    if key not in _ATOM_CACHE:
        unit = 4 ** (V - 1 - i)
        block = (1 << unit) - 1
        cycle_p = (block << (2 * unit)) | (block << (3 * unit))   # digits 2,3 have p = 1
        cycle_n = (block << unit) | (block << (3 * unit))         # digits 1,3 have n = 1
        width = 4 * unit
        rep = ((1 << (width * 4 ** i)) - 1) // ((1 << width) - 1)
        _ATOM_CACHE[key] = (cycle_p * rep, cycle_n * rep)
    return _ATOM_CACHE[key]


class Packed:
    def __init__(self, V):
        self.V, self.cache = V, {}
        self.nodes = 0

    def sig(self, t):
        hit = self.cache.get(t)
        if hit is not None:
            return hit
        op = t[0]
        if op == ATOM:
            s = atom_planes(self.V, t[1])
        elif op == NOT:
            a = self.sig(t[1])
            s = (a[1], a[0])
        else:
            a, b = self.sig(t[1]), self.sig(t[2])
            s = (a[0] & b[0], a[1] | b[1]) if op == AND else (a[0] | b[0], a[1] & b[1])
        self.nodes += 1
        self.cache[t] = s
        return s

    def equal(self, a, b):
        return self.sig(a) == self.sig(b)


class PackedTable:
    """Exact semantic table to `depth` over V atoms using arithmetic packed signatures (no world enumeration).
    Per-class minimal representatives; building from retained representatives only is exact for minimal terms.
    Aborts, reporting the level reached, when the retained signature bytes exceed `mem_cap` (censoring)."""

    def __init__(self, V, depth, mem_cap=1_500_000_000):
        from terms import ATOM as _A, NOT as _N, AND as _AND, OR as _OR  # noqa: F401
        self.V, self.depth, self.mem_cap = V, depth, mem_cap
        self.best, self.levels, self.constructions = {}, [[]], 0
        self.reached, self.censored = 0, None
        self.bytes_per_sig = 2 * (4 ** V // 8)
        self.retained = 0

    def _add(self, level, t, s):
        if s in self.best:
            return
        self.best[s] = t
        level.append((t, s))
        self.retained += 1

    def build(self):
        from terms import AND, OR, atom, binop, neg
        lv1 = []
        for i in range(self.V):
            t = atom(i)
            self.constructions += 1
            self._add(lv1, t, atom_planes(self.V, i))
        self.levels.append(lv1)
        self.reached = 1
        for n in range(2, self.depth + 1):
            lv = []
            for t, s in self.levels[n - 1]:
                self.constructions += 1
                self._add(lv, neg(t), (s[1], s[0]))
            for i in range(1, (n - 1) // 2 + 1):
                j = n - 1 - i
                for ai, (a, sa) in enumerate(self.levels[i]):
                    for bi, (b, sb) in enumerate(self.levels[j]):
                        if i == j and bi < ai:
                            continue
                        self.constructions += 2
                        self._add(lv, binop(AND, a, b), (sa[0] & sb[0], sa[1] | sb[1]))
                        self._add(lv, binop(OR, a, b), (sa[0] | sb[0], sa[1] & sb[1]))
                if self.retained * self.bytes_per_sig > self.mem_cap:
                    self.censored = f"level {n}: retained signature bytes exceed cap {self.mem_cap}"
                    self.levels.append(lv)
                    return
            self.levels.append(lv)
            self.reached = n
            if self.retained * self.bytes_per_sig > self.mem_cap:
                self.censored = f"after level {n}: retained signature bytes exceed cap {self.mem_cap}"
                return

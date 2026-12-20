"""Canonical ROBDD over the two signed planes of each atom, with a fixed atom order.

Each atom i contributes two Boolean variables (i, 0) (the p-plane bit) and (i, 1) (the n-plane bit),
adjacent in the order. A term compiles to a pair of roots (P, N): P is the p-plane, N the n-plane.
Negation only swaps the planes, so the builder needs AND and OR only.

Node cap and wall cap are enforced: exceeding either raises CapExceeded, which is recorded as a censored
result, never as a count.
"""
import time

from terms import ATOM, AND, NOT, OR


class CapExceeded(Exception):
    pass


INF = 1 << 30


class ROBDD:
    def __init__(self, atom_order, node_cap=1_000_000, wall_cap=1.0):
        self.rank = {}
        for pos, a in enumerate(atom_order):
            self.rank[(a, 0)] = 2 * pos
            self.rank[(a, 1)] = 2 * pos + 1
        self.nodes = [None, None]  # 0 and 1 are terminals; others are (var, lo, hi)
        self.unique = {}
        self.op_cache = {}
        self.node_cap = node_cap
        self.wall_cap = wall_cap
        self.started = time.perf_counter()

    def _check(self):
        if len(self.nodes) > self.node_cap:
            raise CapExceeded("node cap")
        if time.perf_counter() - self.started > self.wall_cap:
            raise CapExceeded("wall cap")

    def mk(self, var, lo, hi):
        if lo == hi:
            return lo
        key = (var, lo, hi)
        nid = self.unique.get(key)
        if nid is None:
            nid = len(self.nodes)
            self.nodes.append(key)
            self.unique[key] = nid
        return nid

    def _rank(self, x):
        return INF if x < 2 else self.rank[self.nodes[x][0]]

    def apply(self, op, x, y):
        if op == "and":
            if x == 0 or y == 0:
                return 0
            if x == 1:
                return y
            if y == 1:
                return x
        else:
            if x == 1 or y == 1:
                return 1
            if x == 0:
                return y
            if y == 0:
                return x
        if x == y:
            return x
        if x > y:
            x, y = y, x
        key = (op, x, y)
        hit = self.op_cache.get(key)
        if hit is not None:
            return hit
        rx, ry = self._rank(x), self._rank(y)
        if rx == ry:
            var, xl, xh = self.nodes[x]
            _, yl, yh = self.nodes[y]
            lo = self.apply(op, xl, yl)
            hi = self.apply(op, xh, yh)
        elif rx < ry:
            var, xl, xh = self.nodes[x]
            lo = self.apply(op, xl, y)
            hi = self.apply(op, xh, y)
        else:
            var, yl, yh = self.nodes[y]
            lo = self.apply(op, x, yl)
            hi = self.apply(op, x, yh)
        z = self.mk(var, lo, hi)
        self.op_cache[key] = z
        self._check()
        return z

    def compile(self, t):
        """Returns (P, N) roots of term t."""
        if t[0] == ATOM:
            i = t[1]
            return self.mk((i, 0), 0, 1), self.mk((i, 1), 0, 1)
        if t[0] == NOT:
            p, n = self.compile(t[1])
            return n, p
        p1, n1 = self.compile(t[1])
        p2, n2 = self.compile(t[2])
        if t[0] == AND:
            return self.apply("and", p1, p2), self.apply("or", n1, n2)
        return self.apply("or", p1, p2), self.apply("and", n1, n2)

    def reachable(self, roots):
        seen = set()
        todo = list(roots)
        while todo:
            x = todo.pop()
            if x < 2 or x in seen:
                continue
            seen.add(x)
            _, lo, hi = self.nodes[x]
            todo.append(lo)
            todo.append(hi)
        return len(seen)

    def evaluate(self, x, assignment):
        """assignment maps (atom, plane) to 0 or 1."""
        while x >= 2:
            var, lo, hi = self.nodes[x]
            x = hi if assignment[var] else lo
        return x

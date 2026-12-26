#!/usr/bin/env python3
"""Checks a ferryman run without using any of its code. Standard library only.

usage: verify_ferryman.py RUN_FOLDER [RUN_FOLDER ...]

Draws every problem again, solves it by a different program, and compares the digests, counts and receipts in
ferryman_run_raw.json. Exit code 0 only if nothing differs. The work counters of the solvers are not checked, except
those of the plain Hungarian method.
"""
import hashlib
import json
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from heapq import heappop, heappush
from itertools import permutations, product
from pathlib import Path

M = (1 << 64) - 1
GOLD = 0x9E3779B97F4A7C15
INF = float("inf")


def mix(z):
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
    return z ^ (z >> 31)


def fold(h, *values):
    for v in values:
        h = mix(((h ^ (v & M)) + GOLD) & M)
    return h


class Rng:
    def __init__(self, *parts):
        self.state = fold(20261223, *parts)

    def next(self):
        self.state = (self.state + GOLD) & M
        return mix(self.state)

    def below(self, n):
        return (self.next() >> 32) * n >> 32

    def between(self, low, high):
        return low + self.below(high - low + 1)

    def split(self, total, k):
        cuts = [0] + sorted(self.below(total + 1) for _ in range(k - 1)) + [total]
        return [b - a for a, b in zip(cuts, cuts[1:])]


def bits(m):
    return [i for i in range(m.bit_length()) if m >> i & 1]


def assign(cost, allowed):
    """Hungarian method, a row at a time. Returns objective, columns, duals and the number of edges looked at."""
    n = len(cost)
    big = 1 << 40
    u, v, owner, back = [0] * (n + 1), [0] * (n + 1), [0] * (n + 1), [0] * (n + 1)
    seen = 0
    for i in range(1, n + 1):
        owner[0], at = i, 0
        slack, free, used = [INF] * (n + 1), list(range(1, n + 1)), []
        while True:
            row = owner[at]
            used.append(at)
            if at:
                free.remove(at)
            seen += len(free)
            c, a, ur, delta = cost[row - 1], allowed[row - 1], u[row], INF
            for j in free:
                d = (c[j - 1] if a >> (j - 1) & 1 else big) - ur - v[j]
                if d < slack[j]:
                    slack[j], back[j] = d, at
                if slack[j] < delta:
                    delta, nxt = slack[j], j
            for j in used:
                u[owner[j]] += delta
                v[j] -= delta
            for j in free:
                slack[j] -= delta
            at = nxt
            if owner[at] == 0:
                break
        while at:
            owner[at] = owner[back[at]]
            at = back[at]
    column = [0] * n
    for j in range(1, n + 1):
        column[owner[j] - 1] = j - 1
    return sum(cost[i][column[i]] for i in range(n)), column, u[1:], v[1:], seen


def ambiguous(cost, allowed, column, u, v):
    """Rows that can reach themselves over tight edges, by Warshall's closure."""
    n = len(cost)
    owner = {j: i for i, j in enumerate(column)}
    reach = [0] * n
    for i in range(n):
        for j in bits(allowed[i]):
            slack = cost[i][j] - u[i] - v[j]
            assert slack >= 0
            if slack == 0 and j != column[i]:
                reach[i] |= 1 << owner[j]
        assert allowed[i] >> column[i] & 1
    for k in range(n):
        for i in range(n):
            if reach[i] >> k & 1:
                reach[i] |= reach[k]
    return sum(1 << i for i in range(n) if reach[i] >> i & 1)


def walks(at, to):
    return [[abs(a - x) + abs(b - y) for x, y in to] for a, b in at]


def instance(world, n, number):
    r = Rng(1, world, n, number)
    full = [(1 << n) - 1] * n
    if world == 1:
        points = [[r.below(12) for _ in range(4)] for _ in range(n)]
        return walks([p[:2] for p in points], [p[2:] for p in points]), full
    cost = [[r.below(1000) for _ in range(n)] for _ in range(n)]
    if world == 0:
        return cost, full
    p = list(range(n))
    for i in range(n - 1, 0, -1):
        j = r.below(i + 1)
        p[i], p[j] = p[j], p[i]
    allowed = []
    for i in range(n):
        m = 1 << p[i]
        for _ in range(7):
            m |= 1 << r.below(n)
        allowed.append(m)
    return cost, allowed


def solve_static(job):
    cost, allowed = instance(*job)
    objective, column, u, v, seen = assign(cost, allowed)
    return objective, ambiguous(cost, allowed, column, u, v), seen


def solve_moving(number):
    r = Rng(2, number)
    at = [[r.below(1000), r.below(1000)] for _ in range(32)]
    to = [[r.below(1000), r.below(1000)] for _ in range(32)]
    out = []
    for tick in range(64):
        if tick == 32:
            at = [[r.below(1000), r.below(1000)] for _ in range(32)]
        cost, allowed = walks(at, to), [(1 << 32) - 1] * 32
        objective, column, u, v, _ = assign(cost, allowed)
        out += [objective, ambiguous(cost, allowed, column, u, v)]
        for group in (at, to):
            for p in group:
                for k in (0, 1):
                    p[k] = min(max(p[k] + r.between(-2, 2), 0), 999)
    return out


def check_tiny():
    masks = [sum(1 << (4 * i + j) for i, j in enumerate(p)) for p in permutations(range(4))]
    several = 0
    for x in range(1 << 16):
        costs = [(x & m).bit_count() for m in masks]
        several += costs.count(min(costs)) > 1
    infeasible = sum(all(x & m for m in masks) for x in range(1 << 16))
    return {"tiny_costs": 1 << 16, "tiny_masks": 1 << 16, "tiny_ambiguous": several, "tiny_infeasible": infeasible}


def differing(best_plans):
    return sum(1 << i for i in range(len(best_plans[0])) if any(p[i] != best_plans[0][i] for p in best_plans))


def check_small():
    h = 0
    for number in range(100):  # partial
        r = Rng(5, number)
        m, k = r.between(0, 4), r.between(1, 4)
        high = (3, 10, 50, 1000)[number & 3]
        cost = [r.between(0, high) for _ in range(16)]
        destroy = [r.between(0, high) for _ in range(4)]
        create = [r.between(0, high) for _ in range(4)]
        banned = [r.next() & 15 for _ in range(4)] if number % 5 == 0 else [0] * 4
        plans = {}
        for p in product(range(-1, k), repeat=m):
            used = [j for j in p if j >= 0]
            if len(set(used)) < len(used) or any(j >= 0 and banned[i] >> j & 1 for i, j in enumerate(p)):
                continue
            total = sum(destroy[i] if j < 0 else cost[i * k + j] for i, j in enumerate(p)) + sum(create[j] for j in range(k) if j not in used)
            plans.setdefault(total, []).append(p)
        h = fold(h, min(plans), differing(plans[min(plans)]))
    out = {"partial_digest": h}
    h = several = 0
    for number in range(200):  # every permutation of 6
        r = Rng(7, number)
        high = (3, 9, 30, 100)[number & 3]
        cost = [[r.between(-high, high) for _ in range(6)] for _ in range(6)]
        banned = [r.next() & r.next() & 63 for _ in range(6)] if number % 3 == 0 else [0] * 6
        plans = {}
        for p in permutations(range(6)):
            if not any(banned[i] >> j & 1 for i, j in enumerate(p)):
                plans.setdefault(sum(cost[i][j] for i, j in enumerate(p)), []).append(p)
        mask = differing(plans[min(plans)]) if plans else 0
        several += mask != 0
        h = fold(h, min(plans) if plans else 0, mask)
    out |= {"optima_digest": h, "optima_multiple": several}
    h = found = number = 0
    while found < 200:  # infeasible graphs
        r = Rng(6, number)
        number += 1
        density = r.between(2, 5)
        allowed = [sum(1 << j for j in range(16) if r.below(16) < density) for _ in range(16)]
        left, right = shortage(allowed)
        if left:
            found += 1
            h = fold(h, left, right)
    return out | {"hall_digest": h, "hall_graphs": 200}


def shortage(allowed):
    """The rows that some largest matching leaves out, straight from that definition, and their columns."""
    n = len(allowed)

    def size(skip):
        owner = {}

        def place(i, seen):
            for j in bits(allowed[i]):
                if j not in seen:
                    seen.add(j)
                    if j not in owner or place(owner[j], seen):
                        owner[j] = i
                        return True
            return False
        return sum(place(i, set()) for i in range(n) if i != skip)
    best = size(-1)
    if best == n:
        return 0, 0
    left = sum(1 << i for i in range(n) if size(i) == best)
    right = 0
    for i in bits(left):
        right |= allowed[i]
    assert right.bit_count() < left.bit_count()
    return left, right


def flow(supply, demand, cost):
    """Shortest paths from all sources at once, on a residual graph with potentials. Returns objective and sources that can change."""
    m, k = len(supply), len(demand)
    s, t, n = m + k, m + k + 1, m + k + 2
    low = min(0, min(map(min, cost)))
    cap = [dict() for _ in range(n)]
    price = [dict() for _ in range(n)]

    def edge(a, b, c, w):
        cap[a][b], cap[b][a], price[a][b], price[b][a] = c, 0, w, -w
    for i in range(m):
        edge(s, i, supply[i], 0)
        for j in range(k):
            edge(i, m + j, sum(supply), cost[i][j] - low)
    for j in range(k):
        edge(m + j, t, demand[j], 0)
    level = [0] * n
    while True:
        dist, back, heap = [INF] * n, [None] * n, [(0, s)]
        dist[s] = 0
        while heap:
            d, a = heappop(heap)
            if d > dist[a]:
                continue
            for b, c in cap[a].items():
                if c > 0 and d + price[a][b] + level[a] - level[b] < dist[b]:
                    dist[b], back[b] = d + price[a][b] + level[a] - level[b], a
                    heappush(heap, (dist[b], b))
        if dist[t] == INF:
            break
        level = [x + min(d, dist[t]) for x, d in zip(level, dist)]
        path, b = [], t
        while b != s:
            path.append((back[b], b))
            b = back[b]
        push = min(cap[a][b] for a, b in path)
        for a, b in path:
            cap[a][b] -= push
            cap[b][a] += push
    sent = [[cap[m + j][i] for j in range(k)] for i in range(m)]
    assert [sum(x) for x in sent] == supply and [sum(x) for x in zip(*sent)] == demand
    objective = sum(sent[i][j] * cost[i][j] for i in range(m) for j in range(k))
    # duals from scratch, by relaxing until nothing changes; that this ends proves the flow optimal
    p, q = [0] * m, [INF] * k
    for _ in range(m + k + 1):
        changed = False
        for i in range(m):
            for j in range(k):
                if p[i] + cost[i][j] < q[j]:
                    q[j], changed = p[i] + cost[i][j], True
                if sent[i][j] and q[j] - cost[i][j] < p[i]:
                    p[i], changed = q[j] - cost[i][j], True
        if not changed:
            break
    assert not changed
    tight = [[j for j in range(k) if p[i] + cost[i][j] == q[j]] for i in range(m)]
    unsure = 0
    for i in range(m):
        # group the sinks by what can be exchanged without source i, then look for an exchange inside source i
        after = [{b for a in range(m) if a != i and sent[a][j] for b in tight[a]} | {j} for j in range(k)]
        for _ in range(k):
            after = [set().union(*(after[b] for b in x)) for x in after]
        if any(sent[i][b] and b != j for j in tight[i] for b in after[j]):
            unsure |= 1 << i
    return objective, unsure


def check_flow():
    h = 0
    several = 0
    for number in range(300):
        r = Rng(11, number)
        m, k = r.between(2, 3), r.between(2, 3)
        mass = r.between(4, 8)
        supply, demand = r.split(mass, m), r.split(mass, k)
        found = flow(supply, demand, [[r.between(-1, 1) for _ in range(k)] for _ in range(m)])
        several += found[1] != 0
        h = fold(h, *found)
    for number in range(100):
        r = Rng(8, number)
        m, k = r.between(1, 8), r.between(1, 8)
        mass = r.between(1, 64)
        supply, demand = r.split(mass, m), r.split(mass, k)
        h = fold(h, *flow(supply, demand, [[r.between(0, 60) for _ in range(k)] for _ in range(m)]))
    for number in range(100):
        r = Rng(9, number)
        m, k = r.between(1, 16), r.between(1, 16)
        mass = r.between(0, 5000)
        supply, demand = r.split(mass, m), r.split(mass, k)
        h = fold(h, *flow(supply, demand, [[r.between(-500, 500) for _ in range(k)] for _ in range(m)]))
    least = INF
    for number in range(20):
        r = Rng(10, number)
        mass = r.between(5_000_001, 1_000_000_000)
        least = min(least, mass)
        supply, demand = r.split(mass, 16), r.split(mass, 16)
        h = fold(h, *flow(supply, demand, [[r.between(-1000, 1000) for _ in range(16)] for _ in range(16)]))
    return {"flow_digest": h, "flow_large_mass_min": least, "flow_tiny_multiple": several}


def check_tree():
    def draw(r, width, units, heavy):
        n = 1 << width
        weight = [0, 0] + [r.between(0, heavy) for _ in range(2 * n - 2)]
        supply, demand = [0] * n, [0] * n
        for _ in range(units):
            supply[r.below(n)] += 1
            demand[r.below(n)] += 1
        return weight, supply, demand

    def work(width, weight, supply, demand):
        total, inside = 0, [a - b for a, b in zip(supply, demand)]
        for k in range(width, 0, -1):
            half = 1 << (k - 1)
            total += sum(w * abs(d) for w, d in zip(weight[2 * half:4 * half], inside))
            inside = [a + b for a, b in zip(inside[:half], inside[half:])]
        return total
    h = 0
    for number in range(100):
        h = fold(h, work(4, *draw(Rng(12, number), 4, 16, 9)))
    most = 0
    for width in (8, 10):
        r, n = Rng(13, width), 1 << width
        weight, supply, demand = draw(r, width, 4 * n, 1000)
        for _ in range(2000):
            held = demand if r.below(2) else supply
            x, y = r.below(n), r.below(n)
            mass = r.below(held[x] + 1)
            held[x] -= mass
            held[y] += mass
            same = width if x == y else ((x ^ y) & -(x ^ y)).bit_length() - 1
            most = max(most, 2 * (width - same))
            h = fold(h, work(width, weight, supply, demand))
    return {"tide_digest": h, "tide_touched_max": most, "tide_moves": 4000}


SOLVERS = {1: "AUCTION", 2: "LAPJV", 3: "CURRENT_JV", 4: "ESTUARY", 5: "TIDE"}
STATUS = ["", "OK", "MULTIPLE", "INFEASIBLE", "UNBALANCED", "CAPACITY", "OVERFLOW", "BUDGET", "UNRESOLVED"]
# the sample receipts, worked out by hand: solver, status, objective, ambiguous rows, Hall masks
TOUR = [
    (3, "UNRESOLVED", 0), (2, "OK", 5), (3, "OK", 5), (1, "OK", 5), (1, "OK", 5), (3, "MULTIPLE", 6, 3), (3, "UNRESOLVED", 0, 3), (3, "CAPACITY", 0),
    (1, "MULTIPLE", 7, 7), (2, "MULTIPLE", 7, 7), (2, "MULTIPLE", 7, 7), (1, "BUDGET", 0), (1, "OVERFLOW", 0), (2, "CAPACITY", 0), (3, "INFEASIBLE", 0, 0, 5, 1),
    (2, "OK", 9), (2, "MULTIPLE", 9, 2), (4, "OK", 150), (4, "MULTIPLE", 5, 3), (4, "UNBALANCED", 0),
    (5, "OK", 110), (5, "OK", 106), (5, "OK", 106), (5, "CAPACITY", 0), (5, "UNBALANCED", 0),
]


def check_receipts(run, folder):
    wrong, start = [], 0x46657272796D616E
    raw = [bytes.fromhex(x) for x in run["receipts"]]
    root = start
    for i, r in enumerate(raw):
        w = struct.unpack("<8Q", r)
        objective, unsure, left, right = struct.unpack("<q3Q", r[:32])
        got = (r[60], STATUS[r[61]], objective, unsure, left, right)
        if i >= len(TOUR) or got != TOUR[i] + (0,) * (6 - len(TOUR[i])):
            wrong.append(f"receipt {i}: {got}")
        if w[5] != fold(root, *(w[k] for k in (0, 1, 2, 3, 4, 6, 7))):
            wrong.append(f"receipt {i}: the chain is broken")
        root = w[5]
    if len(raw) != len(TOUR):
        wrong.append("wrong number of receipts")
    body = struct.pack("<4Q", int.from_bytes(b"FERRYMN1", "little"), len(raw), start, root) + b"".join(raw)
    if (folder / "ferryman.cold").read_bytes() != body + hashlib.sha256(body).digest():
        wrong.append("the snapshot is not what the receipts give")
    return len(raw), wrong


def main():
    folders = [Path(p) for p in sys.argv[1:]]
    if not folders:
        sys.exit(__doc__)
    texts = [(f / "ferryman_run_raw.json").read_bytes() for f in folders]
    run = json.loads(texts[0])
    bad, checked = [], 0

    def same(name, mine, theirs):
        nonlocal checked
        checked += 1
        if mine != theirs:
            bad.append(f"{name}: {mine} here, {theirs} in the run")
    same("runs identical", True, all(t == texts[0] for t in texts))
    static = [(w, n, k) for w in range(3) for n in range(4, 65) for k in range(16 if n == 64 else 2)]
    with ProcessPoolExecutor(4) as pool:
        moving = [pool.submit(solve_moving, i) for i in range(12)]
        parts = [pool.submit(f) for f in (check_flow, check_tree, check_small, check_tiny)]
        # large and small problems mixed, so that the workers finish together
        solved = list(pool.map(solve_static, static, chunksize=6))
        h, evals = 0, [0, 0, 0]
        for (world, n, _), (objective, mask, seen) in zip(static, solved):
            h = fold(h, objective, mask)
            evals[world] += seen if n == 64 else 0
        same("static_digest", h, run["static_digest"])
        same("static_problems", len(static), run["static_problems"])
        same("hungarian_evals", evals, run["hungarian_evals"])
        same("moving_digest", fold(0, *(x for job in moving for x in job.result())), run["moving_digest"])
        same("moving_solves", 768, run["moving_solves"])
        for job in parts:
            for name, value in job.result().items():
                same(name, value, run[name])
    # the claims about work, from the counters in the file
    for i in range(3):
        same("LAPJV reads fewest", True, run["lapjv_evals"][i] < min(run["hungarian_evals"][i], run["auction_evals"][i]))
    for i in range(2):
        same("warm against cold auction", True, 5 * run["current_evals"][i] < run["cold_auction_evals"][i])
        same("warm against cold LAPJV", True, 5 * run["current_evals"][i] <= 4 * run["cold_lapjv_evals"][i])
    same("spreading bids", True, run["flat_naive_bids"] > 30 * run["flat_aware_bids"])
    same("flow steps", True, run["flow_large_augs_max"] <= 64)
    for name, value in run.items():  # every error counter in the file is zero
        if name.endswith(("_errs", "leaks", "bad_frees", "warm_allocs", "budget_stops")):
            same(name, 0, value)
        if name.startswith("fm_g"):
            same(name, True, value)
    receipts = 0
    for folder in folders:
        receipts, wrong = check_receipts(run, folder)
        bad += wrong
        checked += 1
    for line in bad:
        print("MISMATCH", line)
    print(f"FERRYMAN_ORACLE checked={checked} receipts={receipts} mismatches={len(bad)}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()

"""python no_mistakes.py said.txt : judges what the library said, from the definitions alone.
Rest: nobody is on the wrong side of its hands, no roads are left that could share their way, nobody was lost, the roads are no longer than before. Asked: every possible hand is tried and priced here, over ways found by Floyd and Warshall."""
import sys
SIDE, FAR = 64, 1 << 20
wrong = lines = 0
def bad(l, why):
    global wrong; wrong += 1; print('WRONG', l.strip()[:120], why)
def web(words):
    at, thread = {}, []
    for x in words:
        if x == '/': thread.append([])
        elif ':' in x: a, b = x.split(':'); at[int(a)] = divmod(int(b), SIDE)
        else: thread[-1].append(int(x))
    return at, thread
def apart(at, a, b): return abs(at[a][0] - at[b][0]) + abs(at[a][1] - at[b][1])
def roads(thread, but=None): return {frozenset(p) for k, t in enumerate(thread) if k != but for p in zip(t, t[1:])}
def length(at, r): return sum(apart(at, *p) for p in r)
def ways(at, r):
    d = {(a, b): 0 if a == b else FAR for a in at for b in at}
    for p in r: a, b = p; d[a, b] = d[b, a] = apart(at, a, b)
    for c in at: # Floyd and Warshall
        for a in at:
            for b in at: d[a, b] = min(d[a, b], d[a, c] + d[c, b])
    return d
def price(at, r, i, rate, hand=None): # tubes of the new road, in 128ths, and what the letters lose
    d = ways(at, r | ({frozenset((i, hand))} if hand is not None else set()))
    late = sum((min(d[i, j], 3 * apart(at, i, j)) - apart(at, i, j)) * x for j, x in enumerate(rate) if j != i)
    return late + (0 if hand is None else 128 * apart(at, i, hand)), d
last = None; matter = 4 * 4095
for l in open(sys.argv[1]):
    v = l.split(); lines += 1
    if v[0] == 'town': town = web(v[2:])
    if v[0] == 'rest':
        at, thread = web(v[3:]); r = roads(thread)
        if length(at, r) > length(town[0], roads(town[1])): bad(l, 'longer')
        if [(t[0], t[-1]) for t in thread if t] != [(t[0], t[-1]) for t in town[1] if t] or any(at[i] != town[0][i] for i in range(8)): bad(l, 'somebody is not where they were')
        for a in at:
            mine = [b for p in r if a in p for b in p if b != a]
            for k in (0, 1):
                if a >= 8 and (2 * sum(at[b][k] > at[a][k] for b in mine) > len(mine) or 2 * sum(at[b][k] < at[a][k] for b in mine) > len(mine)): bad(l, f'home {a} should walk')
            if a >= 8 and len(mine) < 3: bad(l, f'home {a} is no crossroads')
            for b in mine:
                for c in mine:
                    s = sum(max(0, min(at[b][k] - at[a][k], at[c][k] - at[a][k]), min(at[a][k] - at[b][k], at[a][k] - at[c][k])) for k in (0, 1))
                    if b < c and s > 1 and len(at) < 24: bad(l, f'{a}: the ways to {b} and {c} could be one')
        last = at, thread
    if v[0] == 'asked':
        i, why, changed, rate = int(v[2]), v[3], int(v[4]), [int(x) for x in v[5:13]]; at, thread = last; now = web(v[13:])[1]
        rest = roads(thread, i); top = rate.index(max(rate)); none, d = price(at, rest, i, rate)
        prices = {x: price(at, rest, i, rate, x)[0] for x in range(8) if x != i}; best = min(prices.values())
        own = length(at, roads(thread) - rest); keep = price(at, roads(thread), i, rate)[0] + 128 * (own - own // 8)
        if [t for k, t in enumerate(now) if k != i] != [t for k, t in enumerate(thread) if k != i]: bad(l, 'it has touched the hands of others')
        t = now[i]
        if thread[i] and own > 0 and keep <= min(best, none): want = why == ('SURE' if thread[i][-1] == top else 'NEEDS_A_FRIEND') and t == thread[i] and not changed
        elif best < none: want = len(t) == 2 and t[0] == i and prices[t[1]] == best and why == ('SURE' if t[1] == top else 'NEEDS_A_FRIEND')
        elif d[i, top] < 3 * apart(at, i, top): want = why == ('NOTHING_LEFT' if d[i, top] == apart(at, i, top) else 'NEEDS_A_FRIEND') and (not t or t[0] == i and t[-1] == top and roads([t]) <= rest and length(at, roads([t])) == d[i, top])
        else: want = not t and why == ('NO_WORDS' if 3 * max(rate) < sum(rate) else 'NOT_WORTH_IT')
        if not want or changed != (t != thread[i]): bad(l, (none, best, keep))
    if v[0] == 'end' and int(v[5]) != matter - 0: bad(l, 'matter')
print(f'no_mistakes: {lines} lines, {wrong} wrong'); sys.exit(wrong > 0)

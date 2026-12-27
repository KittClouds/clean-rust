"""python marks.py <folder of the judging>: all figures and the marks. A row's cost per tick is tubes + 64 * letters that are late."""
import csv, glob, itertools, statistics as S, sys
BIN, N, WORTH = 256, 64, 64
D = sys.argv[1]
def load(kind):
    rows = {}
    for f in sorted(glob.glob(f'{D}/{kind}-*.csv')):
        for x in csv.DictReader(open(f)):
            q = {k: int(x[k]) for k in ('tubes_at_start', 'sent', 'came', 'lost', 'refused', 'under_way', 'off', 'homes', 'molts')}
            q['tubes'], q['late'], q['built'] = ([int(x[f'{c}{i}']) for i in range(N)] for c in 'tlb')
            q['cost'] = [(t / 13 + WORTH * l) / BIN for t, l in zip(q['tubes'], q['late'])]
            k = (x['body'], x['roads'], x['world'], x['head'], x['feet']); assert (int(x['life']), k) not in rows; rows[int(x['life']), k] = q
    return rows, sorted({a for a, _ in rows})
def say(v): m, e = S.mean(v), S.stdev(v) / len(v) ** .5; return m, e, abs(m) > 2 * e
def fmt(v, w=9): m, e, c = say(v); return f'{m:{w}.1f} +- {2 * e:<7.1f}{"*" if c else " "}'
mean = S.mean
once, lives = load('once'); key = lambda *k: tuple(k)
SKY = ('CALM', 'CHANGE', 'UPHEAVAL'); ROADS = ('messy', 'tidy'); AGE = ('old', 'young')
def cost(a, k, x=0, y=N): return mean(once[a, k]['cost'][x:y])
def gain(a, b, r, s, h, x=0, y=N): return cost(a, (b, r, s, h, 'old'), x, y) - cost(a, (b, r, s, h, 'young'), x, y) # what young feet save, per tick
def B(a, b, r, s, h): return list(itertools.accumulate((u - v) * BIN for u, v in zip(once[a, (b, r, s, h, 'old')]['cost'], once[a, (b, r, s, h, 'young')]['cost'])))
def payback(c): last = max((i for i, x in enumerate(c) if x <= 0), default=-1); return (last + 1) * BIN + BIN if last < N - 1 else None
print(f'PART ONE  {len(lives)} lives. Cost per tick; 2 standard errors; * clear')
print('body   roads sky      head  feet | tubes at start | whole life | first 1,024 | last 4,096 = tubes + lateness | tubes built')
for k in dict.fromkeys(k for _, k in once):
    q = [once[a, k] for a in lives]
    print('%-7s%-6s%-9s%-6s%-6s|' % k, f"{mean(x['tubes_at_start'] for x in q):5.0f} | {mean(cost(a, k) for a in lives):6.1f} | {mean(cost(a, k, 0, 4) for a in lives):6.1f} | {mean(cost(a, k, 48) for a in lives):6.1f} = {mean(sum(x['tubes'][48:]) / 13 / 16 / BIN for x in q):5.1f} + {WORTH * mean(sum(x['late'][48:]) / 16 / BIN for x in q):5.1f} | {mean(sum(x['built']) / 13 for x in q):5.0f}")
print('\nWhat young feet save, per tick. Paid back: B(T) stays above zero from there to the end\nbody   roads sky      head  | whole life | first 1,024 | last 4,096 | paid back in lives, median tick of those | a tube built may cost, tube-ticks')
cells = [(b, r, s, h) for b in ('HOMES', 'TRAILS') for r in ROADS for s in SKY for h in (AGE if b == 'HOMES' else ('old',))]
for c in cells:
    p = [payback(B(a, *c)) for a in lives]; t = sorted(x for x in p if x); g = mean(gain(a, *c) for a in lives) * N * BIN; more = mean((sum(once[a, (*c, 'young')]['built']) - sum(once[a, (*c, 'old')]['built'])) / 13 for a in lives)
    print('%-7s%-6s%-9s%-6s|' % c, fmt([gain(a, *c) for a in lives]), '|', fmt([gain(a, *c, 0, 4) for a in lives]), '|', fmt([gain(a, *c, 48) for a in lives]), f'| {len(t):2} of {len(p)}, {t[len(t) // 2] if t else "-"} | {f"{g / more:.0f}" if g > 0 else "-"}')
print('\nThe sixteen: HOMES, CALM and UPHEAVAL. Effect on cost per tick of the second level (young head, young feet, tidy, upheaval); whole life, last 4,096')
F = {'head': (3, 'young'), 'feet': (4, 'young'), 'roads': (1, 'tidy'), 'sky': (2, 'UPHEAVAL')}
sixteen = [('HOMES', r, s, h, f) for r in ROADS for s in ('CALM', 'UPHEAVAL') for h in AGE for f in AGE]
def effect(a, names, x=0): # Yates: mean of the signed costs, twice
    t = 0
    for k in sixteen:
        g = 1
        for n in names: g *= 1 if k[F[n][0]] == F[n][1] else -1
        t += g * cost(a, k, x)
    return t / 8
for n in range(1, 5):
    for names in itertools.combinations(F, n): print(f"{' x '.join(names):28}", fmt([effect(a, names) for a in lives]), '|', fmt([effect(a, names, 48) for a in lives]))
again, L2 = load('again'); R = list(dict.fromkeys((k[0], k[4]) for _, k in again)); AG = {(a, k[0], k[4]): q for (a, k), q in again.items()}
def c2(a, b, r, x=0, y=N): return mean(AG[a, b, r]['cost'][x:y])
print(f'\nPART TWO  {len(L2)} lives, UPHEAVAL\nbody   young feet | cost | against never | against once | first half, second half | molts | tubes built')
for b, r in R:
    q = [AG[a, b, r] for a in L2]
    print(f"{b:7}{r:11}| {mean(c2(a, b, r) for a in L2):6.1f} | {fmt([c2(a, b, r) - c2(a, b, 'never') for a in L2]) if r != 'never' else ' ' * 21} | {fmt([c2(a, b, r) - c2(a, b, 'once') for a in L2]) if r != 'once' else ' ' * 21} | {mean(c2(a, b, r, 0, 32) for a in L2):6.1f} {mean(c2(a, b, r, 32) for a in L2):6.1f} | {mean(x['molts'] for x in q):4.1f} | {mean(sum(x['built']) / 13 for x in q):6.0f}")
T = [x for f in sorted(glob.glob(f'{D}/thousand-*.csv')) for x in csv.DictReader(open(f))]
print('\nPART THREE  nights until the memory was not whole (1000: never), all lives sorted')
for k in dict.fromkeys((x['check_up'], x['asleep'], x['harm']) for x in T):
    v = [x for x in T if (x['check_up'], x['asleep'], x['harm']) == k]
    print(f'heals first: {k[0]:4}asleep {k[1]:>2}  spoilt a day {k[2]:>3} |', *sorted(int(x['nights']) if int(x['wrong']) else 1000 for x in v))
everybody = list(once.values()) + list(again.values()); clear = lambda v, sign: (lambda m, e, c: c and m * sign > 0)(*say(v))
HEADS = lambda f: mean(f(h) for h in AGE); total = lambda k: sum(x[k] for x in everybody)
M = {}
M[1] = all(clear([gain(a, 'TRAILS', 'messy', s, 'old', 48) for a in lives], 1) and mean(gain(a, 'TRAILS', 'messy', s, 'old', 48) for a in lives) >= .15 * mean(cost(a, ('TRAILS', 'messy', s, 'old', 'old'), 48) for a in lives) for s in SKY) and clear([mean(gain(a, 'TRAILS', 'tidy', s, 'old') for s in SKY) for a in lives], -1) and clear([mean(gain(a, 'HOMES', 'tidy', s, h) for s in SKY for h in AGE) for a in lives], -1)
M[2] = clear([mean(gain(a, 'HOMES', r, s, 'old') for r in ROADS for s in SKY) for a in lives], -1)
peace = lambda a, x, y: mean(gain(a, 'HOMES', 'messy', s, h, x, y) for s in SKY[:2] for h in AGE)
M[3] = mean(-peace(a, 0, 4) for a in lives) >= .2 * mean(cost(a, ('HOMES', 'messy', s, h, 'old'), 0, 4) for a in lives for s in SKY[:2] for h in AGE) and clear([peace(a, 48, N) for a in lives], 1)
mess = lambda a, s: HEADS(lambda h: gain(a, 'HOMES', 'messy', s, h) - gain(a, 'HOMES', 'tidy', s, h))
m4 = [mess(a, 'CALM') - mess(a, 'UPHEAVAL') for a in lives]; M[4] = clear([mess(a, 'CALM') for a in lives], 1) and clear(m4, 1)
m5 = [mean(gain(a, 'HOMES', r, 'CHANGE', 'young') - gain(a, 'HOMES', r, 'CHANGE', 'old') for r in ROADS) for a in lives]; M[5] = clear(m5, 1)
missing = sum(x['sent'] - x['came'] - x['lost'] - x['under_way'] - x['refused'] for x in everybody); M[6] = missing == 0 and total('lost') == 0 and total('refused') == 0 and all(x['off'] == 0 for x in everybody)
m2 = lambda b, r: mean(c2(a, b, r) for a in L2); fixed = ('8192', '4096', '2048', '1024', '512')
M[7] = m2('TRAILS', 'once') <= .85 * m2('TRAILS', 'never') and all(m2('TRAILS', r) >= .95 * m2('TRAILS', 'once') for r in fixed) and clear([c2(a, 'TRAILS', '512') - c2(a, 'TRAILS', 'once') for a in L2], 1)
row = [m2('HOMES', r) for r in ('never', 'once') + fixed]; M[8] = clear([c2(a, 'HOMES', 'once') - c2(a, 'HOMES', 'never') for a in L2], 1) and row == sorted(row)
tired = lambda b, r: mean(c2(a, b, r, 32) for a in L2) / mean(c2(a, b, r, 0, 32) for a in L2) - 1
M[9] = all(tired(b, '1024') - tired(b, 'never') < .05 for b in ('HOMES', 'TRAILS'))
kept = lambda x: int(x['nights']) == 1000 and int(x['wrong']) == 0
M[10] = all(kept(x) for x in T if x['check_up'] == 'yes') and all(not kept(x) and int(x['nights']) < 100 for x in T if (x['check_up'], x['asleep'], x['harm']) == ('no', '31', '1')) and all(x['lied'] == '0' for x in T)
print('\nM1  tidy, not paid back: TRAILS', fmt([mean(gain(a, 'TRAILS', 'tidy', s, 'old') for s in SKY) for a in lives]), 'HOMES', fmt([mean(gain(a, 'HOMES', 'tidy', s, h) for s in SKY for h in AGE) for a in lives]))
print('M2  old head, young feet save', fmt([mean(gain(a, 'HOMES', r, s, 'old') for r in ROADS for s in SKY) for a in lives]))
print('M3  messy and at peace, young feet save: first', fmt([peace(a, 0, 4) for a in lives]), 'last', fmt([peace(a, 48, N) for a in lives]))
print('M4  mess makes young feet worth: CALM', fmt([mess(a, 'CALM') for a in lives]), 'UPHEAVAL', fmt([mess(a, 'UPHEAVAL') for a in lives]), 'difference', fmt(m4))
print('M5  young feet with a young head instead of an old one save', fmt(m5))
print(f"M6  letters {total('sent')}, came {total('came')}, under way {total('under_way')}, lost {total('lost')}, refused {total('refused')}, missing {missing}; lives where matter is missing {sum(x['off'] != 0 for x in everybody)}")
print('M9  second half against first, percent:', *(f'{b} {r} {100 * tired(b, r):.1f};' for b in ('HOMES', 'TRAILS') for r in ('never', '1024')))
print(*(f"M{k} {'held' if v else 'FAILED'}" for k, v in M.items()))

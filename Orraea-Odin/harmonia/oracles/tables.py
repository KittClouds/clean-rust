# Reads the judged lives and works out every figure of the README again. Whole numbers until the last division.
import csv, sys
from collections import defaultdict
LIFE, WITH = 2048, ('alone','random','practice_best','harmonia','flatterer','told')
FORGETFUL = ('SHEET','SHEET_MENDER','FOUR_BYTES','FOUR_COPIES','SMALL_SHEET','TWIN_CELL','NEAREST_KEY')
where = sys.argv[1]
rows = list(csv.DictReader(open(f'{where}/lives.csv')))
tiles, weathers = list(dict.fromkeys(r['tile'] for r in rows)), list(dict.fromkeys(r['weather'] for r in rows))
def mean(rs, w): return 100 * sum(int(r[w]) for r in rs) / (LIFE * len(rs))
def line(name, rs): print(f'{name:26}' + ''.join(f'{mean(rs, w):10.2f}' for w in WITH))
print(' ' * 26 + ''.join(f'{w:>10}' for w in WITH)[:200]); line('ALL', rows)
for w in weathers: line(w, [r for r in rows if r['weather'] == w])
print()
for t in tiles: line(t, [r for r in rows if r['tile'] == t])
line('no memory', [r for r in rows if r['tile'] in FORGETFUL]); line('with a memory', [r for r in rows if r['tile'] not in FORGETFUL])
def compare(a, b):
    good, bad = [], []
    for t in tiles:
        for w in weathers:
            d = [int(r[a]) - int(r[b]) for r in rows if r['tile'] == t and r['weather'] == w]
            n, s = len(d), sum(d); spread = sum((n * x - s) ** 2 for x in d) / n ** 2 / (n - 1) / n  # squared standard error of the mean
            m = s / n
            if abs(m) * 100 > LIFE and m * m > 9 * spread: (good if m > 0 else bad).append((round(100 * m / LIFE, 1), t, w))
    return good, bad
for b in ('alone', 'random', 'practice_best', 'told'):
    good, bad = compare('harmonia', b); print(f'harmonia against {b}: clearly better {len(good)}, clearly worse {len(bad)} of {len(tiles) * len(weathers)}', sorted(bad)[:12] if b != 'told' else '')
fixed = defaultdict(int); cell = defaultdict(dict)
for r in csv.DictReader(open(f'{where}/fixed.csv')): fixed[r['shape']] += int(r['hits_of_8_lives']); cell[r['tile'], r['weather']][r['shape']] = int(r['hits_of_8_lives'])
n = 8 * LIFE * len(tiles) * len(weathers); first = [r for r in rows if int(r['life']) < 8]
top = max(fixed, key=fixed.get)
print(f'on the first 8 lives: best single shape {top} {100 * fixed[top] / n:.2f}, best shape for every pair {100 * sum(max(c.values()) for c in cell.values()) / n:.2f}, harmonia {mean(first, "harmonia"):.2f}')
straight = [w for w in weathers if 'turned' not in w]
line('without turned wires', [r for r in rows if r['weather'] in straight])
f8 = [r for r in first if r['weather'] in straight]; m = 8 * LIFE * len(tiles) * len(straight)
by = defaultdict(int)
for (t, w), c in cell.items():
    if w in straight:
        for k, v in c.items(): by[k] += v
print(f'  first 8 lives without turned wires: best single shape {max(by, key=by.get)} {100 * max(by.values()) / m:.2f}, best shape for every pair {100 * sum(max(c.values()) for (t, w), c in cell.items() if w in straight) / m:.2f}, harmonia {mean(f8, "harmonia"):.2f}')
felt = 3 * len(rows); print('rested', sum(int(r['rested']) for r in rows), 'of', felt, 'questions to the spare per life', sum(int(r['asked']) for r in rows) // len(rows))
for w in weathers: print(f'{w:26} rested {100 * sum(int(r["rested"]) for r in rows if r["weather"] == w) / (3 * 24 * len(tiles)):.0f} %')

print('\nTURNED WIRES, who gains by the ears')
for t in tiles: line(t, [r for r in rows if r['tile'] == t and r['weather'] == 'turned wires'])

def read(name): return list(csv.DictReader(open(f'{sys.argv[2]}/{name}.csv')))
if len(sys.argv) > 2:
    w = read('walk'); T = 8192 * len(w)
    print('\nWALK through changing weather: ' + ', '.join(f'{k} {100 * sum(int(r[k]) for r in w) / T:.2f}' for k in ('alone','harmonia','told')), ' tiles worse:', [t for t in tiles if sum(int(r['harmonia']) - int(r['alone']) for r in w if r['tile'] == t) < 0])
    s = read('second'); T = 1024 * len(s)
    rest = 't0.m0.b1.p0.e0'
    print(f"SECOND harmonia: one {100 * sum(int(r['one']) for r in s) / T:.2f}, two {100 * sum(int(r['two']) for r in s) / T:.2f}; first rests {sum(r['first_shape'] == rest for r in s)}, second rests {sum(r['second_shape'] == rest for r in s)} of {len(s)}")
    for a, name in ((True, 'the first grew something'), (False, 'the first rests')):
        q = [r for r in s if (r['first_shape'] != rest) == a]
        print(f"  {name}: {len(q)}, second rests in {sum(r['second_shape'] == rest for r in q)}, one {100 * sum(int(r['one']) for r in q) / 1024 / len(q):.2f}, two {100 * sum(int(r['two']) for r in q) / 1024 / len(q):.2f}")
    for k in ('always the same', 'says anything'):
        q = [r for r in read('deaf') if r['neighbour'] == k]
        print(f"DEAF {k}: right {100 * sum(int(r['hits']) for r in q) / LIFE / len(q):.2f}, at rest {sum(r['shape'] == rest for r in q)} of {len(q)}")
    m = read('mirror')
    print('MIRROR, percent of the most possible: feeling, pleasure, right')
    for who in ('FEELING', 'PLEASURE', 'TRUTH'):
        q = [r for r in m if r['led_by'] == who]
        print(f'  led by {who:9}' + ''.join(f"{100 * sum(int(r[k]) for r in q) / sum(int(r[k + '_most']) for r in q):9.2f}" for k in ('feeling', 'pleasure', 'right')))
    print('LIAR: right in percent; lies on purpose alone, with harmonia; by chance alone, with harmonia')
    for t in ('QST_V2', 'QST_V3', 'NEMESIS_CHAMPION'):
        for p in ('160', '320'):
            q = [r for r in read('liar') if r['tracker'] == t and r['signs_turned'] == p]
            print(f'  {t:18}{p}' + ''.join(f'{100 * sum(int(r[k]) for r in q) / 1600 / len(q):9.2f}' for k in ('on_purpose_alone', 'on_purpose_harmonia', 'by_chance_alone', 'by_chance_harmonia')))

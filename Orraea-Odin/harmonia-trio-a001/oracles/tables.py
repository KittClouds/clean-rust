"""All figures of harmonia-trio-a001 from the judged lives. tables.py lives.csv curve.csv"""
import csv, sys
from collections import defaultdict
read = lambda f: [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(f))]
rows, curve = read(sys.argv[1]), read(sys.argv[2])
WAYS = ['INVENTS', 'F', 'P', 'R', 'RF', 'RP', 'FP', 'RFP', 'LESSON', 'BY_CHANCE', 'MISHEARD']
COLS = ['alone', 'organs'] + WAYS + ['told']
pc = lambda q, w: 100 * sum(r[w] for r in q) / 1024 / len(q)
asked = lambda q, w: sum(r[w + '_asked'] for r in q) / len(q)
def line(name, q): print(f'{name:30s}{len(q):5d}' + ''.join(f'{pc(q, w):9.1f}' for w in COLS) + f'{asked(q, "RFP"):7.2f}')
def by(key, q=rows):
    g = defaultdict(list)
    for r in q: g[r[key]].append(r)
    return g
def gain(q, a, b):
    # lives of one tile resemble each other, so the uncertainty comes from the tiles
    d = [pc(t, a) - pc(t, b) for t in by('tile', q).values()]; m = sum(d) / len(d)
    return pc(q, a) - pc(q, b), (sum((x - m) ** 2 for x in d) / (len(d) * (len(d) - 1))) ** .5
print(f'{"percent right":30s}{"lives":>5s}' + ''.join(f'{w:>9s}' for w in COLS) + '  asked')
line('ALL', rows)
kinds, worlds, tiles = by('kind'), by('world'), by('tile')
for g in (kinds, worlds, tiles):
    print()
    for k, q in g.items(): line(k, q)
print('\nTHREE TOGETHER MINUS OTHERS, points, with the uncertainty from 22 tiles')
for k, q in [('ALL', rows)] + list(kinds.items()):
    print(f'{k:14s}' + ''.join(f'  {w} {gain(q, "RFP", w)[0]:+6.1f} ±{gain(q, "RFP", w)[1]:4.1f}' for w in ('INVENTS', 'RF', 'RP', 'FP', 'BY_CHANCE', 'MISHEARD')))
print('\nQUESTIONS ASKED, mean:', {w: round(asked(rows, w), 2) for w in ('P', 'RP', 'FP', 'RFP', 'BY_CHANCE', 'MISHEARD')})
print('FERRYMAN CALLED IN A LIFE, mean:', round(sum(r['calls'] for r in rows) / len(rows)))
print('\nWHAT CAME OF IT, three together against her organs alone')
for k, q in [('ALL', rows)] + list(kinds.items()):
    d = [(r['RFP'] - r['organs']) / 10.24 for r in q]
    print(f'{k:14s} better by a point {sum(x > 1 for x in d):5d}, worse by a point {sum(x < -1 for x in d):4d}, worse by ten {sum(x < -10 for x in d):3d}, of {len(d)}')
print('and against Harmonia as she was')
for k, q in [('ALL', rows)] + list(kinds.items()):
    d = [(r['RFP'] - r['INVENTS']) / 10.24 for r in q]
    print(f'{k:14s} better by a point {sum(x > 1 for x in d):5d}, worse by a point {sum(x < -1 for x in d):4d}, worse by ten {sum(x < -10 for x in d):3d}, of {len(d)}')
ONE_HOT = ('TWO_STRIKES', 'QST_V3_LANES')
print('\nONE WIRE FOR EACH WORD (two strikes, lanes), by lot'); line('these two', [r for r in worlds['by lot'] if r['tile'] in ONE_HOT]); line('the others', [r for r in worlds['by lot'] if r['tile'] not in ONE_HOT])
print('\nTHE WALL: harmed worlds, by how many of 256 hurt words are again words of the neighbour')
harmed = [r for r in rows if r['kind'] not in ('WELL', 'BEYOND')]
for name, lo, hi in (('up to a tenth', 0, 25), ('to a half', 26, 128), ('more than half', 129, 256)):
    q = [r for r in harmed if lo <= r['still_words'] <= hi]
    if q: line(name, q)
print('\nHOW MUCH EACH QUESTION BRINGS (three together, other dice): right %, and questions really asked')
for world, q in [('all four', curve)] + list(by('world', curve).items()):
    print(f'{world:24s}' + ''.join(f'  {a:2d}: {pc(p, "right"):5.1f} ({sum(r["asked"] for r in p) / len(p):4.1f})' for a, p in by('allowed', q).items()) + f'   told {pc(q, "told"):5.1f}')
print('\nPREDICTIONS')
def say(n, ok, text): print(f'{n:2d} {"HELD  " if ok else "FAILED"} {text}')
K = lambda k, w: pc(kinds[k], w)
say(1, K('LOT', 'RFP') - K('LOT', 'INVENTS') >= 40, f'no rule: {K("LOT", "INVENTS"):.1f} -> {K("LOT", "RFP"):.1f}, at least 40 more')
say(2, K('LOT', 'RF') < 35, f'sorting without a question in LOT: {K("LOT", "RF"):.1f}, below 35')
two = max(('RF', 'RP', 'FP'), key=lambda w: K('LOT_AND_RULE', w))
say(3, K('LOT_AND_RULE', 'RFP') - K('LOT_AND_RULE', two) >= 20, f'lot and rule: three {K("LOT_AND_RULE", "RFP"):.1f}, best two ({two}) {K("LOT_AND_RULE", two):.1f}, at least 20 more')
say(4, K('SHORT', 'RP') - K('SHORT', 'INVENTS') >= 15, f'short rules, only questions added: {K("SHORT", "INVENTS"):.1f} -> {K("SHORT", "RP"):.1f}, at least 15 more')
say(5, abs(K('WELL', 'RFP') - K('WELL', 'INVENTS')) <= 1 and asked(kinds['WELL'], 'RFP') < 4, f'nothing to mend: {K("WELL", "INVENTS"):.1f} -> {K("WELL", "RFP"):.1f} within 1, {asked(kinds["WELL"], "RFP"):.2f} questions, fewer than 4')
say(6, abs(K('BEYOND', 'RFP') - K('BEYOND', 'organs')) <= 5, f'beyond: {K("BEYOND", "organs"):.1f} -> {K("BEYOND", "RFP"):.1f}, within 5')
hot = pc([r for r in worlds['by lot'] if r['tile'] in ONE_HOT], 'RFP'); say(7, hot < 60, f'one wire for each word, by lot: {hot:.1f}, below 60')
d = pc(rows, 'RFP') - pc(rows, 'BY_CHANCE'); say(8, d < 5 and asked(rows, 'BY_CHANCE') > asked(rows, 'RFP'), f'questions by lot: {d:.1f} worse, less than 5, and {asked(rows, "BY_CHANCE"):.2f} instead of {asked(rows, "RFP"):.2f} questions')
a, b = K('LOT', 'RFP') - K('LOT', 'LESSON'), K('LOT_AND_RULE', 'RFP') - K('LOT_AND_RULE', 'LESSON'); say(9, a >= 10 and b >= 30, f'the same answers without listening: {a:.1f} worse in LOT (at least 10), {b:.1f} in LOT_AND_RULE (at least 30)')
d = pc(rows, 'RFP') - pc(rows, 'MISHEARD'); say(10, d >= 5, f'one answer in eight wrong: {d:.1f} worse, at least 5')

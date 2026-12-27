"""All figures of harmonia-back-a001 from the judged lives. tables.py lives.csv. Written before the judging."""
import csv, sys
from collections import defaultdict, Counter
rows = [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(sys.argv[1]))]
WAYS = ['SURE_16', 'WHY', 'BACK', 'BACK_8', 'NO_WAY_BACK', 'ALONE', 'MUDDLED', 'MISHEARD']
for r in rows: r['BETTER'] = max(r['SURE_16'], r['WHY']) # the better of the two in every single life: only the judge can choose like that
pc = lambda q, w: 100 * sum(r[w] for r in q) / 1024 / len(q) if q else 0
asked = lambda q, w: sum(r[w + '_asked'] for r in q) / len(q)
def by(key, q=rows):
    g = defaultdict(list)
    for r in q: g[r[key]].append(r)
    return g
def gain(q, a, b): # lives of one tile resemble each other, so the uncertainty comes from the tiles
    d = [pc(t, a) - pc(t, b) for t in by('tile', q).values()]; m = sum(d) / len(d)
    return pc(q, a) - pc(q, b), (sum((x - m) ** 2 for x in d) / max(1, len(d) * (len(d) - 1))) ** .5
kinds, tiles, worlds = by('kind'), by('tile'), by('world')
def line(name, q): print(f'{name:30s}{len(q):5d}{pc(q, "organs"):7.1f}' + ''.join(f'{pc(q, w):14.1f}' for w in WAYS) + f'{pc(q, "BETTER"):8.1f}{pc(q, "told"):7.1f}' + f'{asked(q, "SURE_16"):7.2f}{asked(q, "WHY"):6.2f}{asked(q, "BACK"):6.2f}')
print(f'{"percent right":30s}{"lives":>5s}{"organs":>7s}' + ''.join(f'{w:>14s}' for w in WAYS) + '  better   told  questions SURE_16, WHY, BACK')
line('ALL', rows)
for g in (kinds, worlds, tiles):
    print()
    for k, q in g.items(): line(k if g is not tiles else f'{k} {q[0]["wires"]}/{q[0]["words"]}', q)
print('\nQUESTIONS, mean:', {w: round(asked(rows, w), 2) for w in WAYS})
print('\nBACK MINUS OTHERS, points, with the uncertainty from the tiles:' + ''.join(f'  {w} {gain(rows, "BACK", w)[0]:+5.1f} ±{gain(rows, "BACK", w)[1]:3.1f}' for w in WAYS + ['BETTER'] if w != 'BACK'))
for a in ('SURE_16', 'WHY', 'NO_WAY_BACK', 'BETTER'):
    d = [r['BACK'] - r[a] for r in rows]
    print(f'LIVES, BACK against {a}: better by a point {sum(v > 10 for v in d)}, by ten {sum(v > 102 for v in d)}; worse by a point {sum(v < -10 for v in d)}, by ten {sum(v < -102 for v in d)}; the same {sum(v == 0 for v in d)}')
print('worse than her organs by ten:', {w: sum(r[w] - r['organs'] < -102 for r in rows) for w in WAYS})
print('\nRIGHT WORDS LESS A PRICE FOR EVERY QUESTION, mean of 1,024 a life:')
for price in (0, 5, 10, 20, 40): print(f'  price {price:2d}  ' + '  '.join(f'{w} {sum(r[w] - price * r[w + "_asked"] for r in rows) / len(rows):.0f}' for w in WAYS[:5]))
print('\nTHE WAY BACK. BACK called somebody, and in the end she wore')
came = [r for r in rows if r['BACK_called'] != '-']
for who in ('HERSELF', 'OWN', 'GUEST', 'NAMES'):
    q = [r for r in came if r['BACK_who'] == who]
    if q: print(f'  {who:8s}{len(q):5d} lives  ' + '  '.join(f'{w} {pc(q, w):.1f}' for w in ('organs', 'SURE_16', 'WHY', 'NO_WAY_BACK', 'BACK', 'told')))
beat = [r for r in came if 'BEAT' in r['BACK_called']]
back = [r for r in beat if r['BACK_who'] == 'OWN']
print(f'Tick-Tock came in {len(beat)} lives: BACK {pc(beat, "BACK"):.1f}, NO_WAY_BACK {pc(beat, "NO_WAY_BACK"):.1f}, WHY {pc(beat, "WHY"):.1f}. She went back to her own idea in {len(back)}, right to do so (not 10 points behind NO_WAY_BACK) in {sum(r["BACK"] >= r["NO_WAY_BACK"] - 102 for r in back)}')
print('the losses of harmonia-why in these lives, points over all: friend called and SURE_16 better by ten %.2f; stopped without words and SURE_16 better by ten %.2f; the same for BACK: %.2f and %.2f' % tuple(
    sum(r['SURE_16'] - r[w] for r in rows if r['SURE_16'] - r[w] > 102 and (r[w + '_called'] != '-' if k else r[w + '_called'] == '-')) / len(rows) / 10.24 for w in ('WHY', 'BACK') for k in (1, 0)))
print('\nWHY SHE STOPPED: lives, percent right')
for w in ('WHY', 'BACK'): print(f'  {w:5s}' + '  '.join(f'{k} {len(q)}: {pc(q, w):.1f}' for k, q in sorted(by(w + '_why').items())))
print('\nPREDICTIONS')
def say(n, ok, text): print(f'{n:2d} {"HELD  " if ok else "FAILED"} {text}')
b = lambda a, c, q=rows: pc(q, a) - pc(q, c)
g = b('BACK', 'WHY'); say(1, 3.5 <= g <= 8, f'against WHY {g:+.1f}, 3.5 to 8')
g = b('BACK', 'SURE_16'); say(2, 6 <= g <= 11, f'against SURE_16 {g:+.1f}, 6 to 11')
g = b('BACK', 'BETTER'); say(3, g >= -1.5, f'against the better of the two in every life {g:+.1f}, at least -1.5')
q = worlds['by lot then adding up in time']; say(4, pc(q, 'BACK') >= 50 and pc(q, 'WHY') <= 20, f'by lot, then adding up in time: BACK {pc(q, "BACK"):.1f}, at least 50; WHY {pc(q, "WHY"):.1f}, at most 20')
g = b('BACK', 'NO_WAY_BACK'); say(5, 1 <= g <= 5, f'the way back alone {g:+.1f}, 1 to 5')
say(6, asked(rows, 'BACK') < asked(rows, 'SURE_16'), f'questions: BACK {asked(rows, "BACK"):.2f}, SURE_16 {asked(rows, "SURE_16"):.2f}')
g = b('BACK_8', 'WHY'); say(7, g >= 0, f'BACK with 8 questions against WHY with 16 {g:+.1f}, at least 0')
g = b('BACK', 'SURE_16', kinds['WELL']); say(8, abs(g) <= 1, f'nothing to mend {g:+.2f}, within 1')
g = b('BACK', 'WHY', kinds['BEYOND']); say(9, g >= -1, f'the four worlds beyond her, against WHY {g:+.1f}, at least -1')
g = b('MUDDLED', 'ALONE'); say(10, g <= 1, f'the wrong friend against nobody {g:+.1f}, at most 1')
g = b('MISHEARD', 'BACK'); say(11, g >= -10, f'one wrong answer in eight {g:+.1f}, at least -10')

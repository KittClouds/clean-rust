"""All figures of harmonia-why-a001 from the judged lives. tables.py lives.csv. Written before the judging."""
import csv, sys
from collections import defaultdict, Counter
rows = [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(sys.argv[1]))]
WAYS = ['SURE_8', 'SURE_16', 'ALONE', 'WHY', 'WHY_8', 'ONLY_BEAT', 'ONLY_PICTURES', 'MUDDLED', 'MISHEARD']
PRACTISED = ('calm', 'broken wires', 'leaking', 'by lot', 'by lot then leaking', 'by lot then checkered', 'leaking then by lot', 'mirrored every other tick', 'a foreign tongue')
REASONS = ['SURE', 'NOTHING_LEFT', 'NOT_WORTH_IT', 'NO_WORDS', 'NEEDS_A_FRIEND']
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
def line(name, q): print(f'{name:30s}{len(q):5d}{pc(q, "organs"):7.1f}' + ''.join(f'{pc(q, w):14.1f}' for w in WAYS) + f'{pc(q, "told"):7.1f}' + f'{asked(q, "SURE_8"):7.2f}{asked(q, "SURE_16"):6.2f}{asked(q, "WHY"):6.2f}')
print(f'{"percent right":30s}{"lives":>5s}{"organs":>7s}' + ''.join(f'{w:>14s}' for w in WAYS) + '   told  questions SURE_8, SURE_16, WHY')
old, new = [r for r in rows if r['world'] in PRACTISED], [r for r in rows if r['world'] not in PRACTISED]
line('ALL', rows); line('the nine practised worlds', old); line('the other eleven', new)
for g in (kinds, worlds, tiles):
    print()
    for k, q in g.items(): line(k if g is not tiles else f'{k} {q[0]["wires"]}/{q[0]["words"]}', q)
print('\nQUESTIONS, mean:', {w: round(asked(rows, w), 2) for w in WAYS})
print('\nWHY MINUS OTHERS, points, with the uncertainty from the tiles')
for k, q in [('ALL', rows), ('practised', old), ('not practised', new)]: print(f'{k:14s}' + ''.join(f'  {w} {gain(q, "WHY", w)[0]:+5.1f} ±{gain(q, "WHY", w)[1]:3.1f}' for w in WAYS if w != 'WHY'))
for a in ('SURE_8', 'SURE_16'):
    d = [r['WHY'] - r[a] for r in rows]
    print(f'LIVES, WHY against {a}: better by a point {sum(v > 10 for v in d)}, by ten {sum(v > 102 for v in d)}; worse by a point {sum(v < -10 for v in d)}, by ten {sum(v < -102 for v in d)}; the same {sum(v == 0 for v in d)}')
print('worse than her organs by ten:', {w: sum(r[w] - r['organs'] < -102 for r in rows) for w in WAYS})
print('\nRIGHT WORDS LESS A PRICE FOR EVERY QUESTION, mean of 1,024 a life:')
for price in (0, 5, 10, 20, 40): print(f'  price {price:2d}  ' + '  '.join(f'{w} {sum(r[w] - price * r[w + "_asked"] for r in rows) / len(rows):.0f}' for w in WAYS[:5]))

def true(way, r): # is the reason true? Held against what another way of living reached in the same life
    why, now = r[way + '_why'], r[way]
    if why == 'SURE': return now * 10 >= r['told'] * 9
    if why == 'NEEDS_A_FRIEND': return r['WHY'] - now >= 100
    if why == 'NO_WORDS': return max(r['SURE_16'], r['WHY']) - now < 100
    return r['SURE_16'] - now < 100
for way in ('ALONE', 'WHY'):
    print(f'\nWHY {way} STOPPED: lives, reason true, questions; percent right of the same lives under')
    for why in REASONS:
        q = [r for r in rows if r[way + '_why'] == why]
        if q: print(f'  {why:15s}{len(q):5d}{100 * sum(true(way, r) for r in q) / len(q):7.1f} %{asked(q, way):6.2f}   ' + '  '.join(f'{w} {pc(q, w):.1f}' for w in ('organs', 'ALONE', 'SURE_16', 'WHY', 'MUDDLED', 'told')))
print('\nWHICH FRIEND SHE ASKS FOR (ALONE), and what each brings')
for need in ('BEAT', 'PICTURES'):
    q = [r for r in rows if r['ALONE_why'] == 'NEEDS_A_FRIEND' and r['ALONE_needs'] == need]
    if q: print(f'  {need:9s}{len(q):5d} lives   ' + '  '.join(f'{w} {pc(q, w):.1f}' for w in ('ALONE', 'SURE_16', 'ONLY_BEAT', 'ONLY_PICTURES', 'WHY', 'MUDDLED', 'told')) + f'   worlds {dict(Counter(r["world"] for r in q).most_common(6))}')
print('called:', dict(Counter(r['WHY_called'] for r in rows)), ' wears names:', sum(r['WHY_wears'] == 'names' and r['WHY_new'] for r in rows))
print('\nWHY by the number of words of the tile, in the four worlds beyond her:')
for lo, hi in ((1, 16), (17, 64), (65, 256)):
    q = [r for r in kinds['BEYOND'] if lo <= r['words'] <= hi]
    if q: print(f'  {lo:3d} to {hi:3d} words {len(q):4d} lives  SURE_16 {pc(q, "SURE_16"):.1f}  WHY {pc(q, "WHY"):.1f}  told {pc(q, "told"):.1f}')
print('\nPREDICTIONS')
def say(n, ok, text): print(f'{n:2d} {"HELD  " if ok else "FAILED"} {text}')
g = gain(rows, 'WHY', 'SURE_16')[0]; say(1, 4 <= g <= 11, f'all: {pc(rows, "SURE_16"):.1f} -> {pc(rows, "WHY"):.1f}, {g:+.1f}, 4 to 11 better')
v = pc(worlds['by lot then checkered'], 'WHY'); say(2, v >= 70, f'by lot, then checkered: {v:.1f}, at least 70')
v = pc(worlds['mirrored every other tick'], 'WHY'); say(3, v >= 85, f'mirrored: {v:.1f}, at least 85')
v = pc(worlds['a foreign tongue'], 'WHY'); say(4, 30 <= v <= 60, f'a foreign tongue: {v:.1f}, 30 to 60')
say(5, asked(rows, 'WHY') < asked(rows, 'SURE_16'), f'questions: SURE_16 {asked(rows, "SURE_16"):.2f}, WHY {asked(rows, "WHY"):.2f}')
g = gain(rows, 'WHY_8', 'SURE_8')[0]; say(6, g >= 4, f'with 8 questions: {g:+.1f}, at least 4')
g = gain(rows, 'MUDDLED', 'ALONE')[0]; say(7, g <= 1, f'the wrong friend: {g:+.1f} against nobody, at most 1')
g = gain(kinds['WELL'], 'WHY', 'SURE_8')[0]; say(8, abs(g) <= 1, f'nothing to mend: {g:+.2f}, within 1')
share = lambda names: (lambda q: 100 * sum(true('ALONE', r) for r in q) / max(1, len(q)))([r for r in rows if r['ALONE_why'] in names])
v = [share(['SURE']), share(['NEEDS_A_FRIEND']), share(['NO_WORDS']), share(['NOT_WORTH_IT', 'NOTHING_LEFT'])]
say(9, all(a >= b for a, b in zip(v, (85, 70, 90, 90))), f'true reasons: SURE {v[0]:.1f} (85), NEEDS_A_FRIEND {v[1]:.1f} (70), NO_WORDS {v[2]:.1f} (90), the other two {v[3]:.1f} (90)')
g = gain(new, 'WHY', 'SURE_8')[0]; say(10, -1 <= g <= 3, f'the eleven other worlds: {g:+.1f}, -1 to 3')

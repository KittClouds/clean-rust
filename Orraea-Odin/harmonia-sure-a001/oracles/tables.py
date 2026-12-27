"""All figures of harmonia-sure-a001 from the judged lives. tables.py lives.csv. Written before the judging was finished."""
import csv, sys
from collections import defaultdict, Counter
rows = [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(sys.argv[1]))]
WAYS = ['TRIO', 'NO_TRY_ON', 'NO_GO_ON', 'NO_DARE', 'SURE', 'SPEND', 'PEEK', 'BY_CHANCE', 'MISHEARD']
SILENT = ('LATTICE_BOOK', 'ADDRESS_GUARD', 'PALADIN')
pc = lambda q, w: 100 * sum(r[w] for r in q) / 1024 / len(q)
asked = lambda q, w: sum(r[w + '_asked'] for r in q) / len(q)
def by(key, q=rows):
    g = defaultdict(list)
    for r in q: g[r[key]].append(r)
    return g
def gain(q, a, b): # lives of one tile resemble each other, so the uncertainty comes from the tiles
    d = [pc(t, a) - pc(t, b) for t in by('tile', q).values()]; m = sum(d) / len(d)
    return pc(q, a) - pc(q, b), (sum((x - m) ** 2 for x in d) / max(1, len(d) * (len(d) - 1))) ** .5
kinds, tiles, worlds = by('kind'), by('tile'), by('world')
def line(name, q): print(f'{name:30s}{len(q):5d}{pc(q, "organs"):7.1f}' + ''.join(f'{pc(q, w):10.1f}' for w in WAYS) + f'{pc(q, "told"):7.1f}' + f'{asked(q, "TRIO"):7.2f}{asked(q, "SURE"):6.2f}')
print(f'{"percent right":30s}{"lives":>5s}{"organs":>7s}' + ''.join(f'{w:>10s}' for w in WAYS) + '   told  questions TRIO, SURE')
quiet, loud = [r for r in rows if r['tile'] in SILENT], [r for r in rows if r['tile'] not in SILENT]
line('ALL', rows); line('the three silent tiles', quiet); line('the other 19', loud)
for g in (kinds, worlds, tiles):
    print()
    for k, q in g.items(): line(k, q)
print('\nQUESTIONS, mean:', {w: round(asked(rows, w), 2) for w in WAYS})
print('\nSURE MINUS OTHERS, points, with the uncertainty from the tiles')
for k, q in [('ALL', rows), ('the three silent tiles', quiet), ('the other 19', loud)] + list(kinds.items()):
    print(f'{k:24s}' + ''.join(f'  {w} {gain(q, "SURE", w)[0]:+5.1f} ±{gain(q, "SURE", w)[1]:4.1f}' for w in WAYS if w != 'SURE'))
d = [(r['SURE'] - r['TRIO'], r) for r in rows]
print(f'\nLIVES against TRIO: better by a point {sum(v > 10 for v, _ in d)}, by ten {sum(v > 102 for v, _ in d)}; worse by a point {sum(v < -10 for v, _ in d)}, by ten {sum(v < -102 for v, _ in d)}; the same {sum(v == 0 for v, _ in d)}')
print('better by ten, tiles:', dict(Counter(r['tile'] for v, r in d if v > 102)), '\nworse by ten, tiles:', dict(Counter(r['tile'] for v, r in d if v < -102)))
print('worse than her organs by ten:', {w: sum(r[w] - r['organs'] < -102 for r in rows) for w in WAYS})
def early(w): return [r for r in rows if not r[w + '_new'] and r[w + '_asked'] < 8 and r['told'] - r[w] > 300]
def early_idea(w): return [r for r in early(w) if r[w + '_idea'] != 'none']
print('\nENDED WITH NOTHING NEW, QUESTIONS LEFT AND MUCH TO WIN (all; with an idea in hand):', {w: (len(early(w)), len(early_idea(w))) for w in WAYS})
print('and with no question left:', {w: sum(not r[w + '_new'] and r[w + '_asked'] == 8 and r['told'] - r[w] > 300 for r in rows) for w in WAYS})
print('\nPREDICTIONS')
def say(n, ok, text): print(f'{n:2d} {"HELD  " if ok else "FAILED"} {text}')
g = gain(rows, 'SURE', 'TRIO')[0]; say(1, 2 <= g <= 6, f'all: {pc(rows, "TRIO"):.1f} -> {pc(rows, "SURE"):.1f}, {g:+.1f}, 2 to 6 better')
q = tiles['LATTICE_BOOK']; g = gain(q, 'SURE', 'TRIO')[0]; say(2, g >= 10, f'LATTICE_BOOK: {pc(q, "TRIO"):.1f} -> {pc(q, "SURE"):.1f}, at least 10 better')
g = gain(loud, 'SURE', 'TRIO')[0]; say(3, abs(g) <= 1, f'the other 19 tiles: {g:+.2f}, within 1')
g = gain(kinds['WELL'], 'SURE', 'TRIO')[0]; say(4, abs(g) <= 1, f'nothing to mend: {g:+.2f}, within 1')
g = asked(rows, 'SURE') - asked(rows, 'TRIO'); say(5, g <= 1.5, f'questions: {asked(rows, "TRIO"):.2f} -> {asked(rows, "SURE"):.2f}, at most 1.5 more')
l = {w: gain(rows, 'SURE', w)[0] for w in ('NO_TRY_ON', 'NO_GO_ON', 'NO_DARE')}; say(6, l['NO_GO_ON'] > max(l['NO_TRY_ON'], l['NO_DARE']), f'lost without each part: {({k: round(v, 2) for k, v in l.items()})}, most without GO_ON')
g, a = gain(rows, 'SPEND', 'SURE')[0], asked(rows, 'SPEND') - asked(rows, 'SURE'); say(7, g <= 1 and a >= 1, f'always all questions: {g:+.2f} (at most 1) for {a:.2f} more questions (at least 1)')
g = gain(rows, 'PEEK', 'SURE')[0]; say(8, abs(g) <= 1, f'peeking: {g:+.2f}, within 1')
g = gain(rows, 'SURE', 'BY_CHANCE')[0]; say(9, g < 2.3, f'moments by lot: {g:.2f} worse, less than 2.3')
a, b = len(early_idea('SURE')), len(early_idea('TRIO')); say(10, a <= 10 and b >= 50, f'turned down with questions left: {a} (at most 10), TRIO {b} (at least 50)')
shy = [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(sys.argv[2]))]
print('\nAFTER THE JUDGING: beside whom does the habit pay? The shy box, 30 wires, silent when more than `reach` wires are wrong, 80 lives each')
print('words reach   TRIO   SURE   told   questions TRIO, SURE   nothing new although much to win: TRIO, SURE')
for (m, r), q in sorted(by('box', [{**r, 'box': (r['words'], r['reach'])} for r in shy]).items()):
    lost = lambda w: sum(not v[w + '_new'] and v['told'] - v[w] > 300 for v in q)
    print(f'{m:5d} {r:5d} {pc(q, "TRIO"):6.1f} {pc(q, "SURE"):6.1f} {pc(q, "told"):6.1f}   {asked(q, "TRIO"):.2f}, {asked(q, "SURE"):.2f}   {lost("TRIO")}, {lost("SURE")}')
print('worse by ten under SURE:', sum(r['SURE'] - r['TRIO'] < -102 for r in shy), 'of', len(shy))

def cause(r):
    if r['kind'] == 'WELL': return 'nothing to mend'
    if r['kind'] == 'BEYOND': return 'worlds meant to be beyond them'
    if 'checkered' in r['world']: return 'by lot, then checkered'
    if r['tile'] in ('TWO_STRIKES', 'QST_V3_LANES'): return 'one wire for each word'
    if r['told'] - r['SURE'] <= 300: return 'nearly right'
    return 'a wrong idea is worn' if r['SURE_new'] else 'nothing new, all 8 questions used' if r['SURE_asked'] == 8 else 'nothing new, questions left'
print('\nAFTER THE JUDGING: what still separates SURE from a harm taken away, points over all 1,760 lives')
for k, q in sorted(by('cause', [{**r, 'cause': cause(r)} for r in rows]).items(), key=lambda v: -sum(r['told'] - r['SURE'] for r in v[1])):
    print(f'{k:36s}{len(q):5d} lives {100 * sum(r["told"] - r["SURE"] for r in q) / 1024 / len(rows):6.2f}')
gave = [r for r in early('TRIO')]
print(f'\nThe {len(gave)} lives in which TRIO gave up: SURE asked {sum(r["SURE_asked"] - r["TRIO_asked"] for r in gave) / len(gave):.1f} questions more and won {sum(r["SURE"] - r["TRIO"] > 102 for r in gave)} of them')

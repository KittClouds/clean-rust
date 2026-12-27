# Reads the judged lives and works out every figure of the README and every prediction of the plan again.
import csv, sys
from math import sqrt
LIFE, where = 2048, sys.argv[1]
WAYS = 'alone first sooner album hunch dreams whole ill_dreams ill_whole told'.split()
rows = list(csv.DictReader(open(f'{where}/lives.csv')))
tiles, skies = list(dict.fromkeys(r['tile'] for r in rows)), list(dict.fromkeys(r['sky'] for r in rows))
def mean(rs, w): return 100 * sum(int(r[w]) for r in rs) / (LIFE * len(rs))
def line(name, rs): print(f'{name:36}{len(rs):6}' + ''.join(f'{mean(rs, w):11.2f}' for w in WAYS))
def lead(rs, a, b): # with its standard error, lives of one tile and sky kept together
    cells = {}
    for r in rs: cells.setdefault((r['tile'], r['sky']), []).append(100 * (int(r[a]) - int(r[b])) / LIFE)
    n = len(rs); var = 0
    for d in cells.values():
        m = sum(d) / len(d)
        if len(d) > 1: var += sum((x - m) ** 2 for x in d) * len(d) / (len(d) - 1)
    return sum(map(sum, cells.values())) / n, sqrt(var) / n
def say(name, rs, a, b):
    m, e = lead(rs, a, b); print(f'{name:52}{m:+7.2f} +- {e:.2f}'); return m
print(f'{"percent right":36}{"lives":>6}' + ''.join(f'{w:>11}' for w in WAYS))
known, unmet = [r for r in rows if r['met'] == '1'], [r for r in rows if r['met'] == '0']
line('ALL', rows); line('15 tiles the first one met', known); line('7 tiles neither had met', unmet)
print()
for s in skies: line(s, [r for r in rows if r['sky'] == s])
print()
for t in tiles: line(t, [r for r in rows if r['tile'] == t])
print('\nquestions to the spare copy in a life: ' + ', '.join(f"{w} {sum(int(r['asked_' + w]) for r in rows) // len(rows)}" for w in WAYS[1:]))
print('\nSTEP BY STEP, points')
total = say('whole over first', rows, 'whole', 'first'); k = say('  known tiles', known, 'whole', 'first'); u = say('  unmet tiles', unmet, 'whole', 'first')
soon = say('sooner over first', rows, 'sooner', 'first'); album = say('album over sooner', rows, 'album', 'sooner'); hunch = say('hunch over sooner', rows, 'hunch', 'sooner')
free = say('dreams worn at once over sooner', rows, 'dreams', 'sooner'); whole = say('dreams with the court over sooner', rows, 'whole', 'sooner')
ill = say('ILL dreams worn at once over sooner', rows, 'ill_dreams', 'sooner'); court = say('ILL dreams with the court over sooner', rows, 'ill_whole', 'sooner')
say('told over whole', rows, 'told', 'whole')
turned = [r for r in rows if r['sky'].startswith('turned')]; blind = [r for r in turned if r['blind'] == '1']; clear = [r for r in turned if r['blind'] == '0']
print('\nTURNED WIRES'); line('nobody can hear it', blind); line('it can be heard', clear)
wall = (mean(blind, 'whole') - mean(blind, 'alone')) / (mean(blind, 'told') - mean(blind, 'alone')); print(f'share of the told gain behind the wall {wall:.2f}, in front of it {(mean(clear, "whole") - mean(clear, "alone")) / (mean(clear, "told") - mean(clear, "alone")):.2f}')
def cells(a, b):
    good, bad = [], []
    for t in tiles:
        for s in skies:
            rs = [r for r in rows if r['tile'] == t and r['sky'] == s]; m, e = lead(rs, a, b)
            if abs(m) > 1 and abs(m) > 3 * e: (good if m > 0 else bad).append((round(m, 1), t, s))
    return good, bad
good, bad = cells('whole', 'alone'); print(f'\nwhole against alone: clearly better in {len(good)}, clearly worse in {len(bad)} of {len(tiles) * len(skies)}'); [print('  ', b) for b in sorted(bad)]
g2, b2 = cells('whole', 'first'); print(f'whole against first: clearly better in {len(g2)}, clearly worse in {len(b2)}'); [print('  ', b) for b in sorted(b2)[:10]]
steady = [r for r in rows if r['sky'] in skies[:12]]; tales = [r for r in rows if r['sky'] in skies[12:]]
st, ta = lead(steady, 'whole', 'first')[0], lead(tales, 'whole', 'first')[0]
calm = [lead([r for r in rows if r['sky'] == s], 'whole', 'alone')[0] for s in ('calm', 'chatter')]
print('\nPREDICTIONS')
for i, (ok, what) in enumerate([
    (k >= 2 and u >= 2, f'whole over first: known {k:+.2f}, unmet {u:+.2f}; both at least 2'),
    (soon >= total * 2 / 3, f'sooner gives {soon:.2f} of {total:.2f}'),
    (0 < whole < 1, f'dreams with the court {whole:+.2f}, between 0 and 1'),
    (ill < -2 and court > -.5, f'ill dreams {ill:+.2f} without, {court:+.2f} with the court'),
    (abs(album) < .5 and abs(hunch) < .5, f'album {album:+.2f}, hunch {hunch:+.2f}'),
    (wall < .25, f'behind the wall {wall:.2f} of the told gain'),
    (min(calm) > -1, f'calm {calm[0]:+.2f}, chatter {calm[1]:+.2f} against alone'),
    (len(bad) * 20 < len(tiles) * len(skies), f'{len(bad)} clearly worse than alone'),
    (ta > st, f'lead in stories {ta:+.2f}, in steady weather {st:+.2f}')], 1): print(f'  {i} {"HELD    " if ok else "NOT HELD"} {what}')
print('\nTRANSFER: every time a dream wanted another shape than she felt, both on the next 128 real ticks')
d = list(csv.DictReader(open(f'{where}/transfer.csv')))
for name, ill in (('honest', '0'), ('ill', '1')):
    for worn in ('all', '1'):
        q = [r for r in d if r['ill'] == ill and (worn == 'all' or r['worn'] == worn)]
        if not q: print(f'{name:8} none'); continue
        up, down = sum(int(r['real_gain']) > 0 for r in q), sum(int(r['real_gain']) < 0 for r in q)
        print(f"{name:8}{'every dream' if worn == 'all' else 'worn':12} {len(q):6}  gain in the dream {sum(int(r['dream_gain']) for r in q) / 10 / len(q):+6.2f}  in the world {sum(int(r['real_gain']) for r in q) * 100 / 128 / len(q):+6.2f}  helped {100 * up / len(q):.0f} %, hurt {100 * down / len(q):.0f} %")

print('\nTHE SECOND STEP, new dice, after the judging had been seen')
rows = list(csv.DictReader(open(f'{where}/joined.csv'))); WAYS = 'alone first whole joined joined_hunch'.split()
print(f'{"percent right":36}{"lives":>6}' + ''.join(f'{w:>11}' for w in WAYS)); line('ALL', rows)
for s in skies: line(s, [r for r in rows if r['sky'] == s])
print('questions to the spare copy in a life: ' + ', '.join(f"{w} {sum(int(r['asked_' + w]) for r in rows) // len(rows)}" for w in WAYS[1:]))
a = say('joined over whole', rows, 'joined', 'whole'); d = say('one hunch over joined', rows, 'joined_hunch', 'joined'); say('joined over first', rows, 'joined', 'first'); say('joined with a hunch over first', rows, 'joined_hunch', 'first')
small = [r for r in rows if r['tile'] == 'SMALL_SHEET' and r['sky'] == 'chatter']; line('small sheet in chatter', small)
g, b = cells('joined', 'whole'); print(f'joined against whole: clearly better in {len(g)}, clearly worse in {len(b)}', sorted(b)); g, w = cells('joined', 'alone'); print(f'joined against alone: clearly better in {len(g)}, clearly worse in {len(w)}', sorted(w))
g, w = cells('joined_hunch', 'alone'); print(f'joined with a hunch against alone: clearly better in {len(g)}, clearly worse in {len(w)}', sorted(w))
q = sum(int(r['asked_joined_hunch']) for r in rows) // len(rows)
for n, ok, what in (('a', 0 < a < .5, f'{a:+.2f}'), ('b', mean(small, 'alone') - mean(small, 'joined') < 2, f"{mean(small, 'joined') - mean(small, 'alone'):+.2f}"), ('c', not b, f'{len(b)} clearly worse'), ('d', d >= .3 and q > 700000, f'{d:+.2f}, {q} questions')): print(f'  {n} {"HELD    " if ok else "NOT HELD"} {what}')

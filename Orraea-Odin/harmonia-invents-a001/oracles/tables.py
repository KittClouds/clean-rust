"""All figures of harmonia-invents-a001 from the judged lives. tables.py lives.csv"""
import csv, sys
from collections import Counter, defaultdict

rows = list(csv.DictReader(open(sys.argv[1])))
WAYS = ['alone', 'organs', 'box', 'BLOCKS', 'ALBUM', 'PAINTED', 'told']
for r in rows:
    for k in r:
        if k not in ('tile', 'kind', 'world') and not k.endswith(('_glasses', '_shape')): r[k] = int(r[k])

def pc(q, w): return 100 * sum(r[w] for r in q) / 1024 / len(q)
def gain(q, a, b):
    d = [100 * (r[a] - r[b]) / 1024 for r in q]; m = sum(d) / len(d)
    return m, (sum((x - m) ** 2 for x in d) / (len(d) * max(len(d) - 1, 1))) ** .5
def line(name, q): print(f'{name:36s}{len(q):6d}' + ''.join(f'{pc(q, w):9.2f}' for w in WAYS) + f'   worn {100 * sum(r["ALBUM_agreed"] for r in q) / len(q):5.1f} %')
def by(key): 
    g = defaultdict(list)
    for r in rows: g[r[key]].append(r)
    return g

print(f'{"percent right":36s}{"lives":>6s}' + ''.join(f'{w:>9s}' for w in WAYS))
line('ALL', rows)
kinds, worlds, tiles = by('kind'), by('world'), by('tile')
print()
for k, q in kinds.items(): line(k, q)
print()
for k, q in worlds.items(): line(k, q)
print()
for k, q in tiles.items(): line(k, q)

print('\nWHERE THE WALL IS: harmed worlds, by how many of 256 hurt words are again words of the neighbour')
harmed = [r for r in rows if r['kind'] in ('KNOWN', 'NEW', 'TWO_KNOWN', 'KNOWN_AND_NEW')]
for name, lo, hi in (('none to a tenth', 0, 25), ('a tenth to a half', 26, 128), ('more than half', 129, 256)):
    q = [r for r in harmed if lo <= r['still_words'] <= hi]
    if q: line(name, q)
print()
for k in ('KNOWN', 'NEW', 'TWO_KNOWN', 'KNOWN_AND_NEW'):
    q = [r for r in kinds[k] if r['still_words'] <= 25]
    if q: line(k + ', outside the wall', q)
print()
for k, q in worlds.items():
    q = [r for r in q if r['still_words'] <= 25]
    if q and q[0]['kind'] not in ('PLAIN', 'NO_RULE'): line(k + ', outside', q)

print('\nWORN GLASSES')
for h in ('BLOCKS', 'ALBUM', 'PAINTED'):
    w = [r for r in rows if r[h + '_agreed']]
    d = [r[h + '_would'] - r['organs'] for r in w]
    print(f'{h:8s} worn {len(w)}, helped by a point or more {sum(x > 10 for x in d)}, harmed by a point or more {sum(x < -10 for x in d)}, mean {sum(d) / 10.24 / len(d):+.2f}')
    all_at_once = 100 * sum(r[h + '_would'] for r in rows) / 1024 / len(rows)
    print(f'{"":8s} if every idea were worn unasked {all_at_once:.2f} instead of {pc(rows, h):.2f}')
print('looks in a life, mean:', {h: round(sum(r[h + '_looked'] for r in rows) / len(rows)) for h in ('BLOCKS', 'ALBUM', 'PAINTED')})
print('questions to the spare copy, mean:', {h: round(sum(r[h + '_asked'] for r in rows) / len(rows)) for h in ('BLOCKS', 'ALBUM', 'PAINTED')})

print('\nWHAT SHE INVENTED, for each harm the three most common that were worn and right in at least half the ticks')
for k, q in worlds.items():
    c = Counter(r['ALBUM_glasses'] for r in q if r['ALBUM_agreed'] and r['ALBUM_would'] >= 512)
    if c: print(f'{k:36s}', '; '.join(f'{g} ({n})' for g, n in c.most_common(3)))

print('\nPREDICTIONS')
def say(n, held, text): print(f'  {n} {"HELD    " if held else "NOT HELD"} {text}')
g = lambda q, a, b: gain(q, a, b)[0]
def pm(q, a, b): m, s = gain(q, a, b); return f'{m:+.2f} +- {s:.2f}'
say(1, g(kinds['KNOWN'], 'ALBUM', 'organs') >= 20, 'known harms, album over organs ' + pm(kinds['KNOWN'], 'ALBUM', 'organs'))
say(2, g(kinds['TWO_KNOWN'], 'ALBUM', 'BLOCKS') >= 15, 'two known harms, album over blocks ' + pm(kinds['TWO_KNOWN'], 'ALBUM', 'BLOCKS'))
can = ['rolling plug', 'in steps', 'fours reversed', 'leaking far', 'checkered', 'adding up in time']
cannot = ['riffled', 'odd wires from the other end', 'mirrored every other tick', 'pair sums']
G = {k: g(worlds[k], 'ALBUM', 'organs') for k in can + cannot}
say(3, all(G[k] >= 10 for k in can) and all(G[k] < 5 for k in cannot), ', '.join(f'{k} {v:+.1f}' for k, v in G.items()))
say(4, abs(g(kinds['NEW'], 'ALBUM', 'BLOCKS')) < 2, 'new harms, album over blocks ' + pm(kinds['NEW'], 'ALBUM', 'BLOCKS'))
say(5, abs(g(kinds['PLAIN'], 'ALBUM', 'organs')) <= 1, 'plain worlds, album over organs ' + pm(kinds['PLAIN'], 'ALBUM', 'organs'))
keeps = {k: 100 - 100 * sum(r['ALBUM_agreed'] for r in worlds[k]) / len(worlds[k]) for k in ('a foreign tongue', 'proper words wrong ones')}
say(6, g(worlds['by lot'], 'ALBUM', 'organs') < 3 and min(keeps.values()) >= 95, f'by lot {pm(worlds["by lot"], "ALBUM", "organs")}; keeps her old ears: ' + ', '.join(f'{k} {v:.1f} %' for k, v in keeps.items()))
say(7, g(rows, 'ALBUM', 'PAINTED') >= 2, 'album over painted ' + pm(rows, 'ALBUM', 'PAINTED'))
say(8, g(kinds['KNOWN'], 'box', 'BLOCKS') > 0 and g(kinds['NEW'], 'BLOCKS', 'box') > 0, 'known: box over blocks ' + pm(kinds['KNOWN'], 'box', 'BLOCKS') + '; new: blocks over box ' + pm(kinds['NEW'], 'BLOCKS', 'box'))

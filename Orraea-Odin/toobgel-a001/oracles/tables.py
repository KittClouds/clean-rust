"""Counts the judged lives again, from the raw lines alone. python tables.py LIVES.csv"""
import csv, sys, random
rows = list(csv.DictReader(open(sys.argv[1])))
worlds, ways = list(dict.fromkeys(r['world'] for r in rows)), list(dict.fromkeys(r['way'] for r in rows))
by = {(r['world'], int(r['seed']), r['way']): r for r in rows}
seeds = {w: sorted({int(r['seed']) for r in rows if r['world'] == w}) for w in worlds}
def percent(w, y, some=None):
    rs = [by[w, s, y] for s in some or seeds[w]]
    return 100 * sum(int(r['right']) for r in rs) / sum(int(r['wanted']) for r in rs)
print('| World | ' + ' | '.join(ways) + ' |\n|---|' + '---:|' * len(ways))
for w in worlds: print(f'| {w} | ' + ' | '.join(f'{percent(w, y):.1f}' for y in ways) + ' |')
mean = {y: sum(percent(w, y) for w in worlds) / len(worlds) for y in ways}
print('| mean | ' + ' | '.join(f'{mean[y]:.1f}' for y in ways) + ' |')
print('| closed tubes, mean | ' + ' | '.join(f"{sum(int(r['tubes']) for r in rows if r['way'] == y) / sum(r['way'] == y for r in rows):.0f}" for y in ways) + ' |')
print('| wrong words | ' + ' | '.join(str(sum(int(r['wrong']) for r in rows if r['way'] == y)) for y in ways) + ' |')
print('\nToobGel minus the same without one organ, points over the mean of all worlds, middle 95 % of 1,000 draws of lives:')
dice = random.Random(1)
for y in ways[1:]:
    d = []
    for _ in range(1000):
        t = 0
        for w in worlds:
            some = dice.choices(seeds[w], k=len(seeds[w])); t += percent(w, 'TOOBGEL', some) - percent(w, y, some)
        d.append(t / len(worlds))
    d.sort(); print(f'{y:12} {mean["TOOBGEL"] - mean[y]:6.1f}  ({d[25]:.1f} to {d[974]:.1f})')
print('lives', len(rows), ' lives where a crumb was lost or made:', sum(int(r['matter_off']) for r in rows), ' three flips at once met by ToobGel:', sum(int(r['lost']) for r in rows if r['way'] == 'TOOBGEL'))

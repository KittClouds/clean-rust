"""python marks.py folder : the table of all lives, and which marks of PLAN.md were met. Reads lives-*.csv and maps.csv."""
import csv, glob, sys, collections
d = sys.argv[1]
rows = [r for f in sorted(glob.glob(d + '/lives-*.csv')) for r in csv.DictReader(open(f))]
by = collections.defaultdict(dict)
for r in rows: by[r['world'], r['way']][int(r['life'])] = {k: int(v) for k, v in r.items() if k not in ('world', 'way')}
W = list(dict.fromkeys(r['world'] for r in rows)); Y = list(dict.fromkeys(r['way'] for r in rows))
T = 12288 - 3072
roads = lambda r: r['upkeep'] / 13
late = lambda r: (r['took'] - r['least']) * 64 / T
cost = lambda r: roads(r) + late(r)
mean = lambda f, w, y: sum(map(f, by[w, y].values())) / len(by[w, y])
print('lives', {len(v) for v in by.values()})
print('cost a tick: tubes held + 64 for every tick a letter is late (tubes held)\n' + ' ' * 12 + ''.join(f'{w:>16}' for w in W))
for y in Y: print(f'{y:12}' + ''.join(f'{mean(cost, w, y):9.1f} ({mean(roads, w, y):4.0f})' for w in W))
print('times the shortest way'); 
for y in Y: print(f'{y:12}' + ''.join(f"{sum(r['took'] for r in by[w, y].values()) / sum(r['least'] for r in by[w, y].values()):16.3f}" for w in W))
print('what Why says, percent (sure, nothing left, not worth it, no words, needs a friend)')
for y in ('PATIENT', 'BLASTEMA'):
    for w in W: s = [sum(r[k] for r in by[w, y].values()) for k in ('sure', 'nothing_left', 'not_worth', 'no_words', 'friend')]; print(f'  {y:9} {w:9}', [round(100 * x / sum(s), 1) for x in s], 'remembers the friend %.1f %%' % (100 * sum(r['right'] for r in by[w, y].values()) / sum(r['asked'] for r in by[w, y].values())))
def less(a, b, worlds):  # how much cheaper a is than b, in percent, mean over worlds; and in how many lives
    p = [100 - 100 * mean(cost, w, a) / mean(cost, w, b) for w in worlds]
    n = [cost(by[w, a][i]) < cost(by[w, b][i]) for w in worlds for i in by[w, a]]; m = [cost(by[w, a][i]) > cost(by[w, b][i]) for w in worlds for i in by[w, a]]
    print(f'  {a} against {b}: {sum(p) / len(p):.1f} % less; ' + ', '.join(f'{w} {x:.1f}' for w, x in zip(worlds, p)) + f'; better in {sum(n)}, worse in {sum(m)} of {len(n)} lives')
    return sum(p) / len(p)
maps = [{k: int(v) for k, v in r.items()} for r in csv.DictReader(open(d + '/maps.csv'))]
S = lambda k: sum(m[k] for m in maps)
print(f"maps {len(maps)}: roads alone {S('alone') / len(maps):.1f}, homes by lot {S('spread') / len(maps):.1f}, homes that walk {S('homes') / len(maps):.1f}, planner {S('planner') / len(maps):.1f}; shorter than the planner on {sum(m['homes'] < m['planner'] for m in maps)}, as long on {sum(m['homes'] == m['planner'] for m in maps)}; turns up to {max(m['turns'] for m in maps)}")
work = [w for w in W if w != 'RARE']; change = ['RESTLESS', 'WOUNDS', 'MELTS']
m = {}
m['M1'] = S('homes') <= 1.01 * S('planner') and S('longer') == 0 and S('way') <= 1.01 * S('least')
a, b = less('HOMES_TOLD', 'ALONE_TOLD', work), less('HOMES_TOLD', 'SPREAD_TOLD', work); m['M2'] = a >= 10 and b >= 10
gone = [r for r in rows if int(r['letters']) != int(r['reached']) + int(r['lost']) + int(r['under_way'])]; lost = sum(int(r['lost']) for r in rows); off = sum(int(r['off']) != 0 for r in rows)
goo = max(sum(r['took'] for r in by[w, 'GOO'].values()) / sum(r['least'] for r in by[w, 'GOO'].values()) for w in W if w != 'WOUNDS')
print(f"  letters {sum(int(r['letters']) for r in rows)}, came {sum(int(r['reached']) for r in rows)}, under way at the end {sum(int(r['under_way']) for r in rows)}, lost {lost}, lives where one is missing {len(gone)}, lives where matter is missing {off}; bare goo at most {goo:.3f} times the shortest way")
m['M3'] = not gone and lost == 0 and off == 0 and goo <= 3.1
m['M4'] = less('PATIENT', 'NO_WHY', W) >= 10 and mean(roads, 'RARE', 'PATIENT') < .1 * mean(roads, 'RARE', 'NO_WHY')
a, b = less('BLASTEMA', 'PATIENT', change), less('BLASTEMA', 'PATIENT', [w for w in W if w not in change]); m['M5'] = a >= 2 and b >= -1
m['M6'] = less('BLASTEMA', 'YOUNG_ALL', change + ['MOODY']) >= 5
best = [w for w in W if mean(cost, w, 'BLASTEMA') < min(mean(cost, w, 'LETTERS'), mean(cost, w, 'FADE'), mean(cost, w, 'GOO'))]; print('  cheaper than without homes in', best); less('BLASTEMA', 'FADE', W); less('BLASTEMA', 'LETTERS', W); less('QUICK', 'PATIENT', W); m['M7'] = len(best) >= 7
print(' '.join(f"{k} {'held' if v else 'FAILED'}" for k, v in m.items()))

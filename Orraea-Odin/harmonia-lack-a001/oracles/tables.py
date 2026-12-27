"""All figures of the README, from receipts/lives.csv. Usage: python tables.py LIVES.csv"""
import csv, sys
from collections import Counter

R = list(csv.DictReader(open(sys.argv[1])))
for r in R:
    for k in r:
        if k not in ('tile', 'kind', 'world', 'verdict', 'shape', 'glasses', 'behind', 'belief'): r[k] = int(r[k])
    r['missing'] = r['verdict'] == 'SOMETHING_MISSING'
    r['pairs_worn'] = r['pairs_would'] if r['pairs_agreed'] else r['right']
    r['free'] = r['pieces_would'] if r['pieces_agreed'] else r['right']
    r['worn'] = r['pieces_agreed'] and r['missing'] and r['glasses'] != 'none'
    r['ends'] = r['pieces_would'] if r['pieces_agreed'] and r['missing'] else r['right']
# the wall exists only for tiles that have one
R = [r for r in R if r['world'] != 'proper words wrong ones' or r['has_wall']]
pc = lambda rows, k: 100 * sum(r[k] for r in rows) / (1024 * max(len(rows), 1))
share = lambda rows, f: 100 * sum(map(f, rows)) / max(len(rows), 1)
print(len(R), 'lives;', len({r['tile'] for r in R if r['has_wall']}), 'of', len({r['tile'] for r in R}), 'tiles have a wall')
print(f"{'world':32}{'n':>4} | cannot tell, nothing missing, SOMETHING | understood  right | two organs | invention  freely, in the end, worn | talked into: dream  world  allowed")
for w in dict.fromkeys(r['world'] for r in R):
    q = [r for r in R if r['world'] == w]
    c = Counter(r['verdict'] for r in q)
    heard = [r for r in q if r['verdict'] != 'CANNOT_TELL']
    und = sum(min(r['understood'], 1024) for r in heard) / 10.24 / max(len(heard), 1)
    print(f"{q[0]['kind']} {w:30}{len(q):4} | {c['CANNOT_TELL']:4}{c['NOTHING_MISSING']:5}{c['SOMETHING_MISSING']:5} | {und:5.1f} ({pc(heard, 'right'):5.1f}) {pc(q, 'right'):5.1f} | {pc(q, 'pairs_worn'):5.1f} | {pc(q, 'free'):5.1f} {pc(q, 'ends'):5.1f} {sum(r['worn'] for r in q):4} | {pc(heard, 'belief_dream_cured'):5.1f} {pc(q, 'belief_would'):5.1f} {sum(r['belief_agreed'] for r in q):3}")
a = [r for r in R if r['kind'] == 'a']
print('\n1 understood less right, plain worlds:', {w: round(sum(min(r['understood'], 1024) - r['right'] for r in a if r['world'] == w and r['verdict'] != 'CANNOT_TELL') / 10.24 / max(1, sum(r['world'] == w and r['verdict'] != 'CANNOT_TELL' for r in a)), 1) for w in dict.fromkeys(r['world'] for r in a)})
print(f"2 false alarms in plain worlds {share(a, lambda r: r['missing']):.1f} %, without gusts {share([r for r in a if r['world'] != 'gusts'], lambda r: r['missing']):.1f} %")
by = Counter(r['tile'] for r in a if r['missing']); print('  by tile', dict(by))
four = ('wires swapped in pairs', 'wires reversed', 'every third tick turned over', 'wires leak')
low = [r for r in R if r['world'] in four and r['right'] < 614]
print(f"3 noticed when mostly wrong {share(low, lambda r: r['missing']):.1f} % of {len(low)}; late wires {share([r for r in R if r['world'] == 'half the wires late' and r['right'] < 614], lambda r: r['missing']):.1f} %")
print('  not noticed, by tile', dict(Counter(r['tile'] for r in low if not r['missing'])))
print(f"4 wall: {share([r for r in R if r['world'] == 'proper words wrong ones'], lambda r: r['verdict'] == 'NOTHING_MISSING'):.1f} % nothing missing")
q = [r for r in R if r['world'] == 'a foreign tongue']; print(f"5 foreign: noticed {share(q, lambda r: r['missing']):.1f} %, invention worn {share(q, lambda r: r['worn']):.1f} %")
q = [r for r in R if r['world'] == 'turned in the rain']; print(f"6 two organs, turned rain {pc(q, 'pairs_worn') - pc(q, 'right'):+.1f}; turned, three voices {pc([r for r in R if r['world'] == 'turned three voices'], 'pairs_worn') - pc([r for r in R if r['world'] == 'turned three voices'], 'right'):+.1f}")
q = [r for r in R if r['world'] in four]; print(f"7 inventions in the four worlds {pc(q, 'right'):.1f} -> {pc(q, 'ends'):.1f} ({pc(q, 'free'):.1f} without the verdict); two organs {pc(q, 'pairs_worn'):.1f}")
worn = [r for r in q if r['worn']]; print(f"  worn {len(worn)}: {pc(worn, 'right'):.1f} -> {pc(worn, 'ends'):.1f}; worse by more than a point {sum(r['ends'] < r['right'] - 10 for r in worn)}")
b = [r for r in R if r['verdict'] != 'CANNOT_TELL']
q = [r for r in b if r['world'] == 'calm']; print(f"9 talked into, calm: right in its dream {pc(q, 'belief_dream_cured'):.1f} (untreated {pc(q, 'belief_dream_ill'):.1f}), in the world {pc(q, 'belief_would'):.1f} against {pc(q, 'right'):.1f}; allowed {sum(r['belief_agreed'] for r in R)} of {len(R)} = {share(R, lambda r: r['belief_agreed']):.1f} %")
al = [r for r in R if r['belief_agreed']]; print(f"  the allowed ones: {pc(al, 'right'):.1f} -> {pc(al, 'belief_would'):.1f}", dict(Counter(r['world'] for r in al)))
print('10 cost in plain worlds:', {w: round(pc([r for r in a if r['world'] == w], 'ends') - pc([r for r in a if r['world'] == w], 'right'), 2) for w in dict.fromkeys(r['world'] for r in a)})
w = [r for r in R if r['worn']]; print(f"all inventions worn {len(w)}: better by a point {sum(r['ends'] > r['right'] + 10 for r in w)}, worse {sum(r['ends'] < r['right'] - 10 for r in w)}")
print('glasses in the end:'); [print(' ', k, Counter('+'.join(p.split(':')[0] for p in r['glasses'].split('+')) for r in w if r['world'] == k).most_common(3)) for k in dict.fromkeys(r['world'] for r in w)]
print('tiles, the four worlds:', {t: (round(pc([r for r in R if r['tile'] == t and r['world'] in four], 'right'), 1), round(pc([r for r in R if r['tile'] == t and r['world'] in four], 'ends'), 1)) for t in dict.fromkeys(r['tile'] for r in R)})
print('questions to the spare copy: guesses tried per life', sum(r['tried'] for r in R) // len(R))

# After the judgement, to explain it: where a damage turns words into other proper words, nobody can hear it.
import os
W = {(r['tile'], r['damage']): int(r['percent_proper']) for r in csv.DictReader(open(os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), 'walls.csv')))}
D = {'wires swapped in pairs': 'PAIRS', 'wires reversed': 'REVERSED', 'wires leak': 'LEAK', 'HELD riffled': 'RIFFLE', 'HELD running count': 'RUNNING'}
print('\nby how many words become other proper words (swapped, reversed, leaking, riffled, running count):')
for name, f in (('no wall: under 10 %', lambda v: v < 10), ('half a wall', lambda v: 10 <= v < 60), ('a wall: 60 % and more', lambda v: v >= 60)):
    q = [r for r in R if r['world'] in D and f(W[r['tile'], D[r['world']]])]
    l = [r for r in q if r['right'] < 614]
    print(f"  {name:24} lives {len(q):4} right {pc(q, 'right'):5.1f} -> {pc(q, 'ends'):5.1f}; mostly wrong {len(l)}, noticed {share(l, lambda r: r['missing']):.1f} %", {w: f"{share([r for r in l if r['world'] == w], lambda r: r['missing']):.0f} %" for w in D})
print('three ways to use a guess, all worlds by kind (as she is / every guess worn / if fresh ticks agree / and something is missing):')
for k in 'abdc':
    q = [r for r in R if r['kind'] == k]; print(f"  {k}: {pc(q, 'right'):.1f} / {pc(q, 'pieces_would'):.1f} / {pc(q, 'free'):.1f} / {pc(q, 'ends'):.1f}")
bad = [r for r in w_ if r['ends'] < r['right'] - 10] if (w_ := [r for r in R if r['worn']]) else []
print('worn and worse, by tile', Counter(r['tile'] for r in bad).most_common(), 'by world', Counter(r['world'] for r in bad).most_common())
lanes = ('TWO_STRIKES', 'QST_V3_LANES'); q = [r for r in w_ if r['tile'] not in lanes]
print(f"worn, without the two lane tiles: {len(q)}, better by a point {sum(r['ends'] > r['right'] + 10 for r in q)}, worse {sum(r['ends'] < r['right'] - 10 for r in q)}, {pc(q, 'right'):.1f} -> {pc(q, 'ends'):.1f}")
q = [r for r in R if r['world'] in four and r['tile'] not in lanes]; print(f"the four worlds without the lane tiles {pc(q, 'right'):.1f} -> {pc(q, 'ends'):.1f}")

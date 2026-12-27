"""Looked at after the judging: where knowing why wins, and where it loses. after.py lives.csv"""
import csv, sys
from collections import Counter
rows = [{k: int(v) if v.lstrip('-').isdigit() else v for k, v in r.items()} for r in csv.DictReader(open(sys.argv[1]))]
N = len(rows) * 10.24
def split(name, q):
    c, n = Counter(), Counter()
    for r in q:
        k = r['WHY_why'] + (' after ' + r['WHY_called'] if r['WHY_called'] != '-' else '')
        c[k] += r['WHY'] - r['SURE_16']; n[k] += 1
    print(f'\n{name}: {len(q)} lives, {sum(c.values()) / N:+.2f} points of all')
    for k, v in sorted(c.items(), key=lambda p: p[1]): print(f'  {k:38s}{n[k]:5d} lives {v / N:+6.2f}')
won, lost = [r for r in rows if r['WHY'] - r['SURE_16'] > 102], [r for r in rows if r['SURE_16'] - r['WHY'] > 102]
split('WHY better than SURE_16 by ten points', won); split('WHY worse than SURE_16 by ten points', lost)
print('  worlds', dict(Counter(r['world'] for r in lost).most_common(8))); print('  tiles', dict(Counter(r['tile'] for r in lost).most_common(6)))
bad = [r for r in lost if r['WHY_called'] != '-' and r['WHY_wears'] == 'names']
print(f'  in {len(bad)} of them named pictures are worn: {sum(r["WHY"] for r in bad) / max(1, len(bad)) / 10.24:.1f} % right, SURE_16 {sum(r["SURE_16"] for r in bad) / max(1, len(bad)) / 10.24:.1f}')
early = [r for r in lost if r['WHY_why'] == 'NO_WORDS']
print(f'  in {len(early)} she gave up with NO_WORDS after {sum(r["WHY_asked"] for r in early) / max(1, len(early)):.1f} questions; SURE_16 needed {sum(r["SURE_16_asked"] for r in early) / max(1, len(early)):.1f}; {sum(r["SURE_8"] - r["WHY"] > 102 for r in early)} of them SURE_8 has too')
best = lambda q: sum(max(r['WHY'], r['SURE_16']) for r in q) / 10.24 / len(q)
print(f'\nIf she went back to her own ideas whenever that is better (needs the judge, an upper bound): {best(rows):.1f} over all')
print('nothing to mend, tile by tile where WHY is worse than her organs by ten:', dict(Counter((r['tile'], r['WHY_why'], r['WHY_called']) for r in rows if r['kind'] == 'WELL' and r['organs'] - r['WHY'] > 102)))

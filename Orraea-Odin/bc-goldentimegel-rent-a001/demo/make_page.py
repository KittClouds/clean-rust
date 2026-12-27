"""Puts the engines and the figures of receipts/judging into demo/page.html. The result is one single file, demo/when-forgetting-pays.html."""
import csv, glob, itertools, json, pathlib, statistics as S
here = pathlib.Path(__file__).resolve().parent; root = here.parents[1]; J = here.parent / 'receipts/judging'
def load(kind):
    return {(int(x['life']), x['body'], x['roads'], x['world'], x['head'], x['feet']): [int(x[f't{i}']) / 13 + 64 * int(x[f'l{i}']) for i in range(64)] for f in sorted(glob.glob(f'{J}/{kind}-*.csv')) for x in csv.DictReader(open(f))}
once, again = load('once'), load('again'); lives = sorted({k[0] for k in once}); cases = {}
for k in dict.fromkeys(k[1:5] for k in once):
    b = [list(itertools.accumulate(u - v for u, v in zip(once[a, *k, 'old'], once[a, *k, 'young']))) for a in lives]
    cases[' '.join(k)] = {'mean': [round(S.mean(x[i] for x in b) / 100) for i in range(1, 64, 2)], 'lives': [[round(x[i] / 100) for i in range(1, 64, 2)] for x in b], 'paid': sum(x[-1] > 0 for x in b)}
rhythm = {b: {r: round(S.mean(sum(v) for k, v in again.items() if (k[1], k[5]) == (b, r)) / 16384, 1) for r in dict.fromkeys(k[5] for k in again if k[1] == b)} for b in ('TRAILS', 'HOMES')}
T = [x for f in sorted(glob.glob(f'{J}/thousand-*.csv')) for x in csv.DictReader(open(f))]
night = lambda c, a, h: sorted(int(x['nights']) for x in T if (x['check_up'], x['asleep'], x['harm']) == (c, a, h))
mid = lambda v: v[(len(v) - 1) // 2]
nights = [[int(a), int(h), mid(night('no', a, h)), mid(night('yes', a, h))] for a in ('8', '16', '31') for h in ('0', '1', '16', '256')]
page = (here / 'page.html').read_text(encoding='utf8'); engine = ''.join((root / p).read_text(encoding='utf8') for p in ('bc-goldentimegel-a00/oracles/engine.js', 'bc-goldentimegel-a03/oracles/homes.js', f'{here.parent.name}/oracles/world.js'))
a, b, c = '/*ENGINE*/\n', '/*END OF ENGINE*/', '/*DATA*/null/*END OF DATA*/'; assert page.count(a + b) == 1 and page.count(c) == 1 and '</script' not in engine
(here / 'when-forgetting-pays.html').write_text(page.replace(a + b, a + engine + b).replace(c, json.dumps({'cases': cases, 'rhythm': rhythm, 'nights': nights}, separators=(',', ':'))), encoding='utf8', newline='\n')

"""Plants one fault at a time in a copy; the unit tests or the practice table must notice. Usage: planted_faults.py PACKAGE WORK_DIR"""
import os, shutil, subprocess, sys, json
from concurrent.futures import ThreadPoolExecutor
P, W = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
ODIN = os.path.dirname(P)
K = f'-collection:kitsune={ODIN}/kitsune-fst/src'
F = [
    ('no fault', 'src/lack.odin', '', ''),
    ('she compares with herself, not with her dreams', 'src/lack.odin', 'understood(&bed.night, shape, spare, &p) * MARGIN', 'f.understood * MARGIN'),
    ('the dreams are quiet', 'src/lack.odin', 'lie[i] = int(4 * (1024 - root(rho2 * 1024)) / 2)', 'lie[i] = 0'),
    ('dreamt words last as long as they like', 'src/lack.odin', '>= int(p.keep)', '>= 1016'),
    ('she listens to the same moment', 'src/lack.odin', 's.x[t + p.lag], int(shape.turn)', 's.x[t], int(shape.turn)'),
    ('anybody seems to speak', 'src/lack.odin', 'return sum > 0 && sum * sum > SPEECH * squares', 'return true'),
    ('only the next tick is searched for words', 'src/lack.odin', 'for lag in 1 ..= LAGS {', 'for lag in 1 ..= 1 {'),
    ('fresh ticks always agree', 'src/invent.odin', 'return own * ha.HEARD >= most && gain > 0 && gain * gain > ha.CLEARLY * squares', 'return true'),
    ('any gain on fresh ticks will do', 'src/invent.odin', 'gain * gain > ha.CLEARLY * squares', 'true'),
    ('late glasses keep their own time', 'src/invent.odin', 'if i < g.n && p.kind == .WAIT', 'if i < 0 && p.kind == .WAIT'),
    ('the last guess is the best', 'src/invent.odin', 'h.best[at - 1].sum < new.sum', 'h.best[at - 1].sum > new.sum'),
    ('only one piece', 'src/invent.odin', 'if f.glasses.n == 1 { put_on', 'if f.glasses.n == 7 { put_on'),
    ('the rhythm starts at every record', 'src/invent.odin', '(from + t) % int(p.a)', 't % int(p.a)'),
]
def run(i):
    name, file, old, new = F[i]
    d = f'{W}/m{i}'
    shutil.rmtree(d, ignore_errors=True)
    # the copy lies beside a link-free path: imports of the sealed packages are made absolute through a mirror of the same depth
    os.makedirs(f'{d}/harmonia-lack-a001')
    for s in ('src', 'cli', 'tests'): shutil.copytree(f'{P}/{s}', f'{d}/harmonia-lack-a001/{s}')
    if old:
        p = f'{d}/harmonia-lack-a001/{file}'; t = open(p, encoding='utf8').read(); assert t.count(old) == 1, (name, t.count(old))
        open(p, 'w', encoding='utf8', newline='\n').write(t.replace(old, new))
    for a, _, fs in os.walk(f'{d}/harmonia-lack-a001'):
        for f in fs:
            p = os.path.join(a, f); t = open(p, encoding='utf8').read()
            open(p, 'w', encoding='utf8', newline='\n').write(t.replace('"../../harmonia/', '"orraea:harmonia/'))
    c = [K, f'-collection:orraea={ODIN}']
    b = subprocess.run(['odin', 'build', f'{d}/harmonia-lack-a001/cli', *c, '-o:speed', '-microarch:native', f'-out:{d}/l.exe'], capture_output=True, text=True)
    t = subprocess.run(['odin', 'test', f'{d}/harmonia-lack-a001/tests', *c, f'-out:{d}/t.exe', '-define:ODIN_TEST_FANCY=false', '-define:ODIN_TEST_THREADS=2'], capture_output=True, text=True)
    assert b.returncode == 0, b.stderr[:500]
    return dict(fault=name, tests_notice='All tests were successful' not in t.stdout + t.stderr, exe=f'{d}/l.exe')
os.makedirs(W, exist_ok=True)
rows = [run(i) for i in range(len(F))] # one compiler at a time
for r in rows: r['table'] = subprocess.run([r.pop('exe'), 'practice', '24'], capture_output=True, text=True, timeout=300).stdout
for r in rows: r['table_notices'] = r['table'] != rows[0]['table']
for r in rows: del r['table']
json.dump(rows, open(f'{W}/faults.json', 'w'), indent=1)
print('PLANTED', len(F) - 1, 'CAUGHT', sum(r['tests_notice'] or r['table_notices'] for r in rows[1:]), 'CLEAN COPY', rows[0])
for r in rows[1:]: print(r)

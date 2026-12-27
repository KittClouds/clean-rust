"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('places do not go round', 'recipe.odin', 'return r + w if r < 0 else r', 'return 0 if r < 0 else r'),
    ('what she filled in is always dark', 'recipe.odin', 'case .MINE: pile[n - 1] = int(y >> uint(round_to(pile[n - 1], w)) & 1)', 'case .MINE: pile[n - 1] = 0'),
    ('the moment before is now', 'recipe.odin', 'case .BEFORE: pile[n - 1] = int(before >>', 'case .BEFORE: pile[n - 1] = int(now >>'),
    ('nonsense can be read', 'recipe.odin', 'if pile[n - 1 - k] != need { return }', '_ = need'),
    ('the second glass is not worn', 'recipe.odin', 'for &r in g.recipe[:g.n] {\n		before', 'for &r in g.recipe[:min(g.n, 1)] {\n		before'),
    ('late glasses are not known to be late', 'recipe.odin', 'if o == .NOW { return 0 }', 'if o != .NOW { return 0 }'),
    ('the shelf loses recipes, as it did at first', 'shelf.odin', '4 if o == .MINE else 3', '3'),
    ('the shelf forgets the second lamp', 'shelf.odin', 'case .DIFFER: return v.row[m.a][k] ~ v.row[m.b][k]', 'case .DIFFER: return v.row[m.a][k]'),
    ('the crumpled world is not crumpled', 'invent.odin', 'away := (i + 1) * 397', 'away := i * 0'),
    ('she does not look at the crumpled world', 'invent.odin', 'if !bed.painted { looks += nearest(', 'if false { looks += nearest('),
    ('long recipes cost nothing', 'invent.odin', 'SIMPLE :: #config(SIMPLE, 4)', 'SIMPLE :: #config(SIMPLE, 0)'),
    ('the notebook is not opened', 'invent.odin', 'for &r in album.recipe[:album.n] { if n < BASES', 'for &r in album.recipe[:0] { if n < BASES'),
    ('nothing has a name', 'invent.odin', 'if known == r { n += 1; continue next }', '_ = known'),
    ('she tries nothing on', 'invent.odin', 'if f.feels > best.feels { best^ = f^ }', 'if f.looks > best.looks { best^ = f^ }'),
    ('no organs grow behind the glasses', 'invent.odin', 'f.shape, _ = ha.grow(spare, &bed.record)', 'f.shape = ha.REST'),
    ('the usual state of the wires is forgotten', 'invent.odin', 'wires) * ha.RECORD - usual', 'wires) * ha.RECORD'),
    ('she listens to this moment, not the next', 'invent.odin', 'at := t + late + k * beat', 'at := t + (k - 1) * beat; _ = late'),
    ('the spare copy is not woken', 'invent.odin', '	spare.wake(spare.inside)\n', ''),
    ('the world always agrees', 'invent.odin', 'if sum[side] <= 0 || sum[side] * sum[side] <= ha.CLEARLY * squares[side] { return false }', '_, _ = sum, squares'),
    ('any small gain is worth it', 'invent.odin', '|| f.is - f.was < WORTH && f.is < 3 * max(f.was, 1) {', '{'),
    ('the wrong ticks decide', 'invent.odin', 'wear(&f.glasses, bed.glass[:], from, spare.wires)', 'wear(&f.glasses, bed.glass[:], from + 1, spare.wires)'),
    ('everything goes into the notebook', 'childhood.odin', 'if p.lives >= OFTEN &&', 'if p.lives >= 1 &&'),
    ('looking straight through is an invention', 'childhood.odin', 'p.does != rest &&', ''),
]
want = open(f'{pkg}/receipts/glance.txt', encoding='utf8').read().split()
FLAGS = ['-o:speed', '-microarch:native', f'-collection:kitsune={house}/kitsune-fst/src', f'-collection:house={house}']

one_at_a_time = threading.Lock()
def run(*a): return subprocess.run(a, capture_output=True, text=True, encoding='utf8', errors='replace', timeout=170)
def compile(*what): # one compiler at a time, and again if it dies because the machine is out of memory
    for _ in range(4):
        with one_at_a_time: b = run('odin', *what, *FLAGS)
        if b.returncode == 0: return
        time.sleep(5)
    raise RuntimeError(f'{what[1]} does not build: {b.stderr[-600:]}')

def trial(job):
    n, (name, file, old, new) = job
    at = f'{work}/m{n}'
    shutil.rmtree(at, ignore_errors=True); os.makedirs(at)
    for d in ('src', 'cli', 'tests'):
        shutil.copytree(f'{pkg}/{d}', f'{at}/{d}')
        os.makedirs(f'{at}/receipts', exist_ok=True); shutil.copy(f'{pkg}/receipts/notebook.txt', f'{at}/receipts')
        for f in os.listdir(f'{at}/{d}'):
            t = open(f'{at}/{d}/{f}', encoding='utf8').read().replace('"../../', '"house:').replace('#load("house:', f'#load("{house}/')
            if (d, f) == ('src', file):
                assert t.count(old) == 1, (name, t.count(old)); t = t.replace(old, new)
            open(f'{at}/{d}/{f}', 'w', encoding='utf8', newline='\n').write(t)
    compile('build', f'{at}/cli', f'-out:{at}/h.exe')
    compile('build', f'{at}/tests', '-build-mode:test', f'-out:{at}/t.exe', '-define:ODIN_TEST_THREADS=2', '-define:ODIN_TEST_FANCY=false')
    practice = run(f'{at}/h.exe', 'practice', '6', '8').stdout.split() != want
    t = run(f'{at}/t.exe')
    said = t.stdout + t.stderr
    assert 'Finished' in said, (name, said[-600:])
    shutil.rmtree(at, ignore_errors=True)
    return {'fault': name, 'tests_notice': t.returncode != 0, 'practice_notices': practice}

os.makedirs(work, exist_ok=True)
with ThreadPoolExecutor(2) as pool: found = list(pool.map(trial, enumerate([('no fault', '', '', '')] + FAULTS)))
clean, found = found[0], found[1:]
clean = not clean['tests_notice'] and not clean['practice_notices']
caught = sum(f['tests_notice'] or f['practice_notices'] for f in found)
json.dump({'planted': len(found), 'caught': caught, 'caught_by_tests_alone': sum(f['tests_notice'] for f in found), 'clean_copy_passes': clean, 'faults': found}, open(out, 'w', newline='\n'), indent=1)
print(f'PLANTED {len(found)} CAUGHT {caught} CLEAN {clean}')
for f in found:
    if not (f['tests_notice'] and f['practice_notices']): print(f)
sys.exit(0 if caught == len(found) and clean else 1)

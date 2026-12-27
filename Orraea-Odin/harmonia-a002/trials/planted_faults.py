"""Plants faults in copies of src and looks whether the unit tests or the practice receipt notice. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('she listens to this moment, not the next', 'mind.odin', 'for i := t + beat; i <', 'for i := t; i <'),
    ('the usual state of the wires is forgotten', 'mind.odin', 'wires) * r.n - usual', 'wires) * r.n'),
    ('less bad counts as good', 'mind.odin', ' || new.sum * i64(heard) < new.most', ''),
    ('a first word without light has no usual state', 'mind.odin', 'if voice != last || !spoken {', 'if voice != last || t == 0 {'),
    ('any gain is called clear', 'mind.odin', 'i128(clearly) * (n * squares - g * g)', '0 * i128(clearly) * (n * squares - g * g)'),
    ('the glance drops the better ones', 'mind.odin', 'if mood.sum <= sum {', 'if mood.sum >= sum {'),
    ('the spare copy is not woken', 'mind.odin', '	spare.wake(spare.inside)\n', ''),
    ('she never asks whether the world is new', 'mind.odin', 'if m.fresh > 0 && h.record.n', 'if m.fresh > 0 && 0 * h.record.n'),
    ('every feeling is a new world', 'mind.odin', 'moved = clearly(h, &h.proven.mood, &h.trial.mood)', 'moved = true'),
    ('rivals are judged on ticks from before they were named', 'mind.odin', 'heard_since(h, max(o.from, h.rivals[me].from))', 'min(h.t - h.since, RECORD) / BLOCK'),
    ('the court does not ask for proof', 'mind.odin', '4 * sum * sum * i128(n - 1) > i128(h.manners.court) * (i128(n) * squares - sum * sum)', 'n > 0'),
    ('the court seats the wrong one', 'mind.odin', 'd := i128(o.fresh[b % BLOCKS] - h.rivals[me].fresh[b % BLOCKS])', 'd := -i128(o.fresh[b % BLOCKS] - h.rivals[me].fresh[b % BLOCKS])'),
    ('dreams are worn although there is a court', 'mind.odin', 'chosen := ask_the_court(h, felt, spare.wires)', 'chosen := dreamt'),
    ('she keeps the body of who she was', 'mind.odin', 'h.shape, h.body = h.best.shape, h.best.body', 'h.shape = h.best.shape'),
    ('she is led by the truth', 'mind.odin', '		if told {\n', '		if told || r.truth[0] != ha.NOBODY {\n'),
    ('the dream forgets the plug', 'dream.odin', 'ha.turn_back(y, wires - turn, wires) if turn > 0 else y', 'y'),
    ('the dream knows no broken wire', 'dream.odin', 'gap * 4 < a * b', 'gap * 4 < 0 * a * b'),
    ('the dream is dreamt without damage', 'dream.odin', 'y := (says ~ was ~ x) &~ stuck | x & stuck', 'y := says; _, _, _ = was, x, stuck'),
    ('looking back keeps the worse chime', 'dream.odin', 'if lead > 0 { z.guess[i] = a }', 'if lead < 0 { z.guess[i] = a }'),
    ('every dream wish is granted', 'dream.odin', 'better(&z.moods[1], top, h.record.n / BLOCK, 1 << 20, h.manners.clearly) > 0', 'z.moods[1].sum > top.sum / 2'),
    ('she never asks whether somebody speaks', 'mind.odin', 'if m.speech > 0 && !somebody_speaks', 'if false && !somebody_speaks'),
    ('a word is compared with itself', 'mind.odin', 'for lag in 1 ..= int(ha.BEATS)', 'for lag in 0 ..= int(ha.BEATS)'),
]
want = open(f'{pkg}/receipts/practice.txt', encoding='utf8').read().split()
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
    for d in ('src', 'boxes', 'cli', 'tests'):
        shutil.copytree(f'{pkg}/{d}', f'{at}/{d}')
        for f in os.listdir(f'{at}/{d}'):
            t = open(f'{at}/{d}/{f}', encoding='utf8').read().replace('"../../', '"house:').replace('#load("house:', f'#load("{house}/')
            if (d, f) == ('src', file):
                assert t.count(old) == 1, (name, t.count(old)); t = t.replace(old, new)
            open(f'{at}/{d}/{f}', 'w', encoding='utf8', newline='\n').write(t)
    compile('build', f'{at}/cli', f'-out:{at}/h.exe')
    compile('build', f'{at}/tests', '-build-mode:test', f'-out:{at}/t.exe', '-define:ODIN_TEST_THREADS=2', '-define:ODIN_TEST_FANCY=false')
    practice = run(f'{at}/h.exe', 'practice').stdout.split() != want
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

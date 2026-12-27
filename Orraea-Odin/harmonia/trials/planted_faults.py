"""Plants faults in copies of src and looks whether the unit tests or the practice receipt notice. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg)
FAULTS = [
    ('the ears turn the wrong way', 'harmonia.odin', 'x >> uint(by) | x << uint(wires - by)', 'x << uint(by) | x >> uint(wires - by)'),
    ('bandages never let go of a wire', 'harmonia.odin', 't < -TRUST_BAR', 't < TRUST_BAR'),
    ('trust learns the opposite', 'harmonia.odin', '* 2 - 1) * TRUST_ONE', '* 2 - 1) * -TRUST_ONE'),
    ('the memory never fades', 'harmonia.odin', '* VOTE_ONE - v >> s.memory', '* VOTE_ONE - v >> 15'),
    ('all speakers share one memory', 'harmonia.odin', 'b.vote[slot][:wires]', 'b.vote[0][:wires]'),
    ('patience runs out one answer early', 'harmonia.odin', 'b.held[slot] < s.patience', 'b.held[slot] + 1 < s.patience'),
    ('the drum skips a speaker', 'harmonia.odin', 'if slot + 1 < int(s.beat)', 'if slot + 2 < int(s.beat)'),
    ('the feeling listens to this moment, not the next', 'grow.odin', 'for i := t + int(s.beat); i <', 'for i := t; i <'),
    ('the usual state of the wires is forgotten', 'grow.odin', '* RECORD - usual', '* RECORD'),
    ('any gain is called clear', 'grow.odin', 'sum * sum <= CLEARLY * squares', 'sum * sum <= 0 * squares'),
    ('less bad counts as good', 'grow.odin', 'own * HEARD < new.most || ', ''),
    ('she is led by the truth', 'grow.odin', 'v += chime_beyond_usual(', 'v += int(word == r.truth[t]) * 100_000 + 0 * chime_beyond_usual('),
    ('the spare copy is not woken', 'grow.odin', '	spare.wake(spare.inside)\n', ''),
    ('the first gain is taken, not the largest', 'grow.odin', 'g > top {', 'g > 0 && top == 0 {'),
]
FAULTS.append(('she feels only once in her life', 'grow.odin', '		h.at = 0\n', '		h.at = 1 << 30\n'))
want = open(f'{pkg}/receipts/practice.txt', encoding='utf8').read().split()
FLAGS = ['-o:speed', '-microarch:native', f'-collection:kitsune={house}/kitsune-fst/src', f'-collection:house={house}']

def trial(job):
    n, (name, file, old, new) = job
    at = f'{work}/m{n}'
    shutil.rmtree(at, ignore_errors=True); os.makedirs(at)
    for d in ('src', 'boxes', 'cli', 'tests'): shutil.copytree(f'{pkg}/{d}', f'{at}/{d}')
    for d in ('boxes', 'cli'):
        for f in os.listdir(f'{at}/{d}'):
            t = open(f'{at}/{d}/{f}', encoding='utf8').read().replace('"../../', '"house:').replace('#load("house:', f'#load("{house.replace(chr(92), "/")}/')
            open(f'{at}/{d}/{f}', 'w', encoding='utf8', newline='\n').write(t)
    if old:
        t = open(f'{at}/src/{file}', encoding='utf8').read()
        assert t.count(old) == 1, (name, t.count(old))
        open(f'{at}/src/{file}', 'w', encoding='utf8', newline='\n').write(t.replace(old, new))
    run = lambda *a: subprocess.run(a, capture_output=True, text=True, encoding='utf8', errors='replace', timeout=170)
    b = run('odin', 'build', f'{at}/cli', *FLAGS, f'-out:{at}/h.exe')
    assert b.returncode == 0, (name, b.stderr[-600:])
    try: practice = run(f'{at}/h.exe', 'practice').stdout.split() != want
    except subprocess.TimeoutExpired: practice = None
    t = run('odin', 'test', f'{at}/tests', *FLAGS, f'-out:{at}/t.exe', '-define:ODIN_TEST_THREADS=2', '-define:ODIN_TEST_FANCY=false')
    said = t.stdout + t.stderr
    assert 'Finished' in said, (name, said[-600:])
    shutil.rmtree(at, ignore_errors=True)
    return {'fault': name, 'tests_notice': t.returncode != 0, 'practice_notices': practice}

os.makedirs(work, exist_ok=True)
with ThreadPoolExecutor(3) as pool: found = list(pool.map(trial, enumerate([('no fault', '', '', '')] + FAULTS)))
clean, found = found[0], found[1:]
caught = sum(bool(f['tests_notice'] or f['practice_notices']) for f in found)
json.dump({'planted': len(found), 'caught': caught, 'clean_copy_passes': not clean['tests_notice'] and clean['practice_notices'] is False, 'faults': found}, open(out, 'w', newline='\n'), indent=1)
print(f'PLANTED {len(found)} CAUGHT {caught} CLEAN {clean}')
for f in found:
    if not (f['tests_notice'] and f['practice_notices']): print(f)
sys.exit(0 if caught == len(found) and not clean['tests_notice'] and clean['practice_notices'] is False else 1)

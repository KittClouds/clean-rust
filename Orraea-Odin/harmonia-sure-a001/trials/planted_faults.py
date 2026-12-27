"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('an idea that is ahead is never tried on', 'sure.odin', '(.DARE if leader == 0 else .TRY_ON) not_in habit', '(leader != 0 || .DARE not_in habit)'),
    ('who she is ends the asking', 'sure.odin', '(.DARE if leader == 0 else .TRY_ON) not_in habit', '(leader == 0 || .TRY_ON not_in habit)'),
    ('she does not dare to ask without an idea', 'sure.odin', 'if z.n == 1 && .DARE not_in habit', 'if z.n == 1'),
    ('no question that parts them, no question', 'sure.odin', 'if at < 0 && .GO_ON in habit', 'if false'),
    ('she peeks at the deciding ticks', 'sure.odin', 'peek := .PEEK in habit', 'peek := true'),
    ('anything sounds right', 'sure.odin', 'old, &f, spare) != .NO { return }', 'old, &f, spare) != .NO || true { return }'),
    ('nothing sounds right', 'sure.odin', 'old, &f, spare) != .NO { return }', 'old, &f, spare) != .NO && false { return }'),
    ('spending is the habit', 'sure.odin', 'if stop && .SPEND not_in habit', 'if false'),
    ('answers speak for ideas made from them', 'sure.odin', 'for p in z.pins[since:z.asked]', 'for p in z.pins[min(since, 0):z.asked]'),
    ('she may ask without end', 'sure.odin', 'z.asked >= min(ask.allowed, tr.QUESTIONS)', 'z.asked >= tr.QUESTIONS'),
    ('sounding right is enough in the end', 'sure.odin', 'case .SOUNDS_RIGHT: r.new = new.right >= was.right + tr.AHEAD_BY', 'case .SOUNDS_RIGHT: r.new = true'),
    ('the fresh world has no say', 'sure.odin', 'case .NO:', 'case .NO: r.new = true'),
    ('wrong ideas stay in the race', 'sure.odin', 'if s[i].wrong > wrong { continue }', '_ = wrong'),
    ('orders that were wrong keep their seat', 'sure.odin', 'if o.sorted && score(z, &o, o.since).wrong > 0 { seat = i + 1; break }', '_, _ = o, i'),
    ('Ferryman does not hear the answers', 'sure.odin', 'z.pins[:z.asked], beginnings', 'z.pins[:0], beginnings'),
    ('the same moment twice', 'sure.odin', 'if p.at == t { continue next }', '_ = p; if false { continue next }'),
    ('Prismatic takes the first moment', 'sure.odin', 'pick := pr.static_greedy(label[:z.n], test[:n], among)', 'pick := 0 if n > 0 else -1; _ = among'),
    ('the race forgets who she is', 'sure.odin', 'if one { race = 1 | 1 << uint(leader) }', '_ = one'),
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
        for f in os.listdir(f'{at}/{d}'):
            t = open(f'{at}/{d}/{f}', encoding='utf8').read().replace('"../../', '"house:').replace('#load("house:', f'#load("{house}/')
            if (d, f) == ('src', file):
                assert t.count(old) == 1, (name, t.count(old)); t = t.replace(old, new)
            open(f'{at}/{d}/{f}', 'w', encoding='utf8', newline='\n').write(t)
    compile('build', f'{at}/cli', f'-out:{at}/h.exe')
    compile('build', f'{at}/tests', '-build-mode:test', f'-out:{at}/t.exe', '-define:ODIN_TEST_THREADS=2', '-define:ODIN_TEST_FANCY=false')
    practice = run(f'{at}/h.exe', 'practice', '2').stdout.split() != want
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

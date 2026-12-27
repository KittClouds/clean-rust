"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('an order is not worn', 'friends.odin', 'if f.sorted { for &v in x', 'if false { for &v in x'),
    ('the crumpled world does not count', 'friends.odin', 'f.feels += v if side == 0 else -v', 'f.feels += v if side == 0 else 0'),
    ('an order costs nothing to say', 'friends.odin', 'signs := ORDER_SIGNS if f.sorted else 0', 'signs := 0'),
    ('she listens to this moment, not the next', 'friends.odin', 'at := t + late + k * beat', 'at := t + (k - 1) * beat; _ = late'),
    ('no organs grow behind the plugs', 'friends.odin', 'if g.feels > f.feels { f^ = g }', '_ = g'),
    ('the world always says better', 'friends.odin', '{ return .NO }', '{ return .SOUNDS_BETTER }'),
    ('the wrong ticks decide', 'friends.odin', 'dress(f, bed.glass[:], from, spare.wires)', 'dress(f, bed.glass[:], from + 1, spare.wires)'),
    ('beginnings by lot', 'sorter.odin', 'if off == least { ties += 1;', 'if true { ties += 1;'),
    ('an answer weighs as much as any guess', 'sorter.odin', 'PIN :: 24', 'PIN :: 1'),
    ('Ferryman is asked only once', 'sorter.odin', 'if !carry(k, wires, &next) || next == z.order { break }', 'if true { break }'),
    ('the same order six times', 'sorter.odin', 'if same * 16 < SAMPLE * 15 { continue }', 'if same >= 0 { continue }'),
    ('the worst orders are kept', 'sorter.odin', 'for at > 0 && k.best[at - 1].loss > z.loss', 'for at > 0 && k.best[at - 1].loss < z.loss'),
    ('one lamp shown everywhere looks perfect', 'blind.odin', 'so_far += c; sum += abs(so_far - under[d])', 'so_far += c'),
    ('the blind look sees no crumpled world', 'blind.odin', 'if far[0] * 5 > far[1] * 4 { continue }', '_ = far'),
    ('the same rule in many orders', 'blind.odin', 'if b.far == far { continue next }', '_ = b'),
    ('the worst bases are kept', 'blind.odin', 'for at > 0 && z.base[at - 1].off > here', 'for at > 0 && z.base[at - 1].off < here'),
    ('answers speak for ideas made from them', 'together.odin', 'for p in z.pins[since:z.asked]', 'for p in z.pins[min(since, 0):z.asked]'),
    ('Ferryman does not hear the answers', 'together.odin', 'z.pins[:z.asked], beginnings', 'z.pins[:0], beginnings'),
    ('Prismatic takes the first moment', 'together.odin', 'pick := pr.static_greedy(label[:z.n], test[:n], among)', 'pick := 0 if n > 0 else -1; _ = among'),
    ('changing words do not matter', 'together.odin', 'u32(4 + unsteady)', 'u32(4 + 0 * unsteady)'),
    ('she may ask without end', 'together.odin', 'z.asked >= min(ask.allowed, QUESTIONS)', 'z.asked >= QUESTIONS'),
    ('sounding right is enough', 'together.odin', 'case .SOUNDS_RIGHT: r.new = new.right >= was.right + AHEAD_BY', 'case .SOUNDS_RIGHT: r.new = true'),
    ('nobody tries behind her notebook', 'together.odin', 'album.recipe[:min(album.n, 8)]', 'album.recipe[:0]'),
    ('nobody tries behind a rule', 'together.odin', 'for g, i in z.base[1:z.n_base] {\n		was', 'for g, i in z.base[1:1] {\n		was'),
    ('wrong ideas stay in the race', 'together.odin', 'if s[i].wrong > wrong { continue }', '_ = wrong'),
    ('orders that were wrong keep their seat', 'together.odin', 'if o.sorted && score(z, &o, o.since).wrong > 0 { seat = i + 1; break }', '_, _ = o, i'),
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

"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('a lucky guess is proof', 'why.odin', 'proven := bits >= PROOF && times >= 2', '_ = bits; proven := times >= 1'),
    ('she wears what only equals her', 'why.odin', 'score(&m.z, &m.self, since).right + tr.AHEAD_BY }', 'score(&m.z, &m.self, since).right }'),
    ('she is sure without listening', 'why.odin', 'if tr.world_says(&z.bed, &m.x, 0, m.organs, &f, spare) != .NO { r.reason', 'if true { r.reason'),
    ('she never doubts', 'why.odin', 'm.streak = 0; m.doubt += 2', 'm.streak = 0'),
    ('told words calm her', 'why.odin', 'if !told { m.doubt', 'if !told || true { m.doubt'),
    ('doubt never fades', 'why.odin', 'm.doubt = max(0, m.doubt - 1)', '_ = m.doubt'),
    ('a new idea gets no try of its own', 'why.odin', 'untried := f.since == z.asked &&', 'untried := false && f.since == z.asked &&'),
    ('a new idea gets tries without end', 'why.odin', 'm.doubt < ENOUGH_DOUBT', 'm.doubt < 1000'),
    ('the beat has to wait for full doubt', 'why.odin', 'm.doubt > 0 && beating', 'm.doubt >= DOUBT && beating'),
    ('she calls whom she may not call', 'why.odin', 'calls - friends != {}', 'false'),
    ('she always calls the wrong friend', 'why.odin', 'if m.muddled && calls != {}', 'if calls != {}'),
    ('a question that is free', 'why.odin', '\t\tz.asked += 1\n\t\tif m.beat.on', '\t\tz.asked += int(z.world[pick].said[at] == word)\n\t\tif m.beat.on'),
    ('the purse has no bottom', 'why.odin', 'most := min(ask.allowed, MOST)', 'most := MOST; _ = ask.allowed'),
    ('names cost more than the purse holds', 'why.odin', 'ticks < PRICE || z.asked >= most', 'ticks < PRICE || z.asked >= MOST'),
    ('the fresh world is not asked about its beat', 'why.odin', 'if !has_beat(&x, spare.wires) { return }', ''),
    ('the fresh world is not asked about its pictures', 'why.odin', 'r.new = off * 16 / tr.LISTEN <= m.picture.loose * 3 / 2 + 8', 'r.new = off >= 0'),
    ('the fresh world has no say', 'why.odin', 'case .NO: return', 'case .NO:'),
    ('no wire is ever upside down', 'why.odin', 'm.beat.mask ~= more', '_ = more'),
    ('answers do not turn wires over', 'why.odin', 'if m.beat.on && m.streak == 0 && turn_over', 'if false && turn_over'),
    ('every world has a beat', 'beat.odin', 'return middle[0] > 2 * middle[1] && middle[0] >= middle[1] + 2', 'return middle[0] >= 0'),
    ('odd wires are not turned back', 'beat.odin', 'v = y ~ b.flip', 'v = y'),
    ('the beat is lost in the fresh ticks', 'why.odin', 'even_out(&m.beat, x, from, spare.wires)\n\tif r.by_picture {\n\t\tfor', 'even_out(&m.beat, x, from + 1, spare.wires)\n\tif r.by_picture {\n\t\tfor'),
    ('wires are turned over at the least excuse', 'beat.odin', 'turned * 4 < plain * 3', 'turned < plain * 100'),
    ('Ferryman turns wires over by a hair', 'beat.odin', '* 2 > all { over', '* 4 > all { over'),
    ('every glimpse is a picture of its own', 'pictures.odin', 'd <= (0 if long >= CLEAR else g.near)', 'd < 0'),
    ('all pictures are one', 'pictures.odin', 'd <= (0 if long >= CLEAR else g.near)', 'd <= 64'),
    ('the smallest picture first', 'pictures.odin', 'p.ticks > ticks { best', 'p.ticks > 0 { best'),
    ('the last name wins', 'pictures.odin', 'if i >= 0 && g.p[i].word == ha.NOBODY { g.p[i]', 'if i >= 0 { g.p[i]'),
    ('one word held for a while is much evidence', 'race.odin', 'if abs(q.at - p.at) < HELD { continue next }', ''),
    ('a word told before is full proof', 'race.odin', 'bits += 1 if told else a_word', '_ = told; bits += a_word'),
    ('she asks about the same stay again', 'race.odin', 'abs(p.at - t) <= APART', 'p.at == t'),
    ('wrong ideas stay in the race', 'race.odin', 'if s[i].wrong > wrong { continue }', '_ = wrong'),
    ('answers speak for ideas made from them', 'race.odin', 'for p in z.pins[since:z.asked]', 'for p in z.pins[min(since, 0):z.asked]'),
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
    practice = [w for seed in ('66000000', '66000036') for w in run(f'{at}/h.exe', 'practice', '3', seed, 'why').stdout.split()] != want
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

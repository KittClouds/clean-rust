"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4])
house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('a lucky guess is proof', 'back.odin', 'v.proven = bits >= PROOF && times >= 2', 'v.proven = bits + times >= 1'),
    ('whoever comes takes her place while she asks', 'back.odin', 'own_counts := alone || !m.no_way_back', 'own_counts := alone'),
    ('there is no way back at the end', 'back.odin', 'if m.no_way_back && m.has_guest { hope[0] = -1 }', 'if m.has_guest { hope[0] = -1 }'),
    ('the friend does not hear the answers', 'back.odin', 'if m.has_guest { hear(&m.guest, at, word, s, album, spare, seed) }\n\t}\n', '}\n'),
    ('she does not hear the answers to the friend', 'back.odin', 'word := ask.answer(ask.data, at)\n\t\thear(&m.own, at, word, s, album, spare, seed)\n\t\tif', 'word := ask.answer(ask.data, at)\n\t\tif m.has_guest { m.own.z.asked += 1; m.own.z.pins[m.own.z.asked - 1] = {at, word} } else { hear(&m.own, at, word, s, album, spare, seed) }\n\t\tif'),
    ('what was not foreseen counts as well', 'back.odin', 'l.streak = 0; l.doubt += 2', 'l.streak = 0; l.doubt += 2; l.foresaw += 1'),
    ('old merits count for her', 'back.odin', 'm.own.foresaw, l.foresaw = 0, 0', 'l.foresaw = 0'),
    ('nobody asks where the two disagree', 'back.odin', 'at = duel(m, &o, &g)', 'at = -1'),
    ('they argue to the last question', 'back.odin', '>= LEAD { return -1 }', '>= 100 { return -1 }'),
    ('she asks where the two agree', 'back.odin', 'if o.f.said[t] == g.f.said[t] { continue }', 'if o.f.said[t] != g.f.said[t] { continue }'),
    ('names are never tested', 'back.odin', '(s.right + s.wrong + DOUBT_NAME)', '(s.right + DOUBT_NAME)'),
    ('Snapshot comes also when it cannot pay', 'back.odin', '- m.own.z.asked) >= WORTH {', '- m.own.z.asked) >= 0 {'),
    ('Snapshot comes also when no picture comes back', 'back.odin', 'hw.returning(&m.picture) * 2 >= tr.LISTEN &&', ''),
    ('she gives up as soon as she doubts', 'back.odin', 'in_doubt(l, v, GIVE_UP) &&', 'in_doubt(l, v, DOUBT) &&'),
    ('she sees no progress', 'back.odin', '!(PROGRESS && v.pick > 0 && v.sounds)', '!(!PROGRESS && v.pick > 0 && v.sounds)'),
    ('she never gives up', 'back.odin', 'return in_doubt(l, v, GIVE_UP) &&', 'return false && in_doubt(l, v, GIVE_UP) &&'),
    ('the purse has no bottom', 'back.odin', 'most := min(ask.allowed, MOST)', 'most := MOST; _ = ask.allowed'),
    ('she calls whom she may not call', 'back.odin', 'if wants <= friends && wants & r.called == {} {', 'if wants & r.called == {} {'),
    ('she always calls the wrong friend', 'back.odin', 'if m.muddled { wants =', 'if true { wants ='),
    ('the fresh world is not asked about its beat', 'back.odin', 'if !hw.has_beat(&x, spare.wires) { return }', ''),
    ('the fresh world is not asked about its pictures', 'back.odin', 'off * 16 / tr.LISTEN <= m.picture.loose * 3 / 2 + 8', 'off >= 0'),
    ('the fresh world has no say', 'back.odin', 'case .NO: return f, false', 'case .NO: return f, true'),
    ('she never doubts', 'back.odin', 'l.streak = 0; l.doubt += 2', 'l.streak = 0'),
    ('told words calm her', 'back.odin', 'if !told { l.doubt', 'if !told || true { l.doubt'),
    ('she is sure without listening', 'back.odin', 'return v.proven && v.closed && v.sounds', 'return v.proven && v.closed'),
    ('both draw on the same paper', 'back.odin', 'copy_line(&m.guest, &m.own)', 'm.guest = m.own'),
    ('no wire is ever upside down', 'back.odin', 'm.beat.mask ~= more', '_ = more'),
    ('the least promising idea first', 'back.odin', 'if h > hope[b] { b = i }', 'if h >= 0 && (h < hope[b] || hope[b] < 0) { b = i }'),
    ('a tie goes to the friend', 'back.odin', 'if h > hope[b] { b = i }', 'if h >= hope[b] { b = i }'),
    ('the beat is lost in the fresh ticks', 'back.odin', 'case .GUEST: hw.even_out(&m.guest.beat, x, from,', 'case .GUEST: hw.even_out(&m.guest.beat, x, from + 1,'),
    ('she wears what only equals her', 'back.odin', '+ tr.AHEAD_BY }', '}'),
    ('names are worn whatever they are worth', 'back.odin', 'if names_promise(m) * m.own.z.asked <= score(&m.own.z, &m.self, 0).right * tr.LISTEN { return }', ''),
    ('one word held for a while is much evidence', 'race.odin', 'if abs(q.at - p.at) < HELD { continue next }', ''),
    ('she asks about the same stay again', 'race.odin', 'abs(p.at - t) <= APART', 'p.at == t'),
    ('wrong ideas stay in the race', 'race.odin', 'if s[i].wrong > wrong { continue }', '_ = wrong'),
    ('answers speak for ideas made from them', 'race.odin', 'for p in z.pins[since:z.asked]', 'for p in z.pins[min(since, 0):z.asked]'),
]
for name, file, old, _ in FAULTS: assert open(f'{pkg}/src/{file}', encoding='utf8').read().count(old) == 1, name # looked at before an hour is spent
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
    practice = [w for seed in ('67600000', '67600036') for w in run(f'{at}/h.exe', 'practice', '2', seed, 'back').stdout.split()] != want
    t = run(f'{at}/t.exe') # a fault may also bring the tests down
    assert name != 'no fault' or 'Finished' in t.stdout + t.stderr, t.stderr[-600:]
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

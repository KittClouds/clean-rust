"""Plants faults in copies of src and looks whether the unit tests or a short practice notices. python planted_faults.py PACKAGE WORKPLACE OUT"""
import json, os, shutil, subprocess, sys, threading
from concurrent.futures import ThreadPoolExecutor
pkg, work, out = (os.path.abspath(p) for p in sys.argv[1:4]); house = os.path.dirname(pkg).replace('\\', '/')
FAULTS = [
    ('the seam is one row short', 'wall.odin', '(e[i] << 3 | e[i - 1] >> 61)', '(e[i] << 2 | e[i - 1] >> 62)'),
    ('the end of the line is not joined', 'wall.odin', 'e[0] = h[62] >> 63 | h[63] << 1', 'e[0] = 0'),
    ('time forgets the second half', 'wall.odin', 'w.a[i], w.b[i] = n[i] ~ w.b[i], w.a[i]', 'w.a[i], w.b[i] = n[i], w.a[i]'),
    ('the second crowd goes up too', 'wall.odin', 'turn(&w.b, -rows * STRANDS)', 'turn(&w.b, rows * STRANDS)'),
    ('eyes that three flips can blind', 'shadow.odin', 'int{1, 19, 27, 15}', 'int{1, 19, 11, 17}'),
    ('another field', 'shadow.odin', 'v ~= 0x1053', 'v ~= 0x1099'),
    ('a hurt shadow is taken for a hurt wall', 'shadow.odin', 'if wrong == 1 {', 'if wrong == 9 {'),
    ('it believes the first eye', 'shadow.odin', 'if x != d[e] { return false }', 'if x != d[e] && e > 9 { return false }'),
    ('only half of the pairs', 'shadow.odin', 'g.ago < ago || g == h', 'g.ago <= ago || g == h'),
    ('the hurt is undone a tick too late', 'shadow.odin', 'run(&x, h.ago)', 'run(&x, h.ago + 1)'),
    ('the shadow does not hear of writing', 'goo.odin', 'shadow_flip(&g.shadow, i * 64 + b)', 'shadow_flip(&g.shadow, i * 64 + b, true)'),
    ('it reads before it looks', 'goo.odin', 'name: u16) -> bool {\n\tlook(g)\n\tfor i in 0 ..< CARDS {\n\t\tc :=', 'name: u16) -> bool {\n\tfor i in 0 ..< CARDS {\n\t\tc :='),
    ('half a turn of the bits too much', 'wave.odin', '{turn61(x[0], 30), turn61(x[1], 30)}', '{turn61(x[0], 31), turn61(x[1], 31)}'),
    ('the seam turns the wrong way', 'wave.odin', 'n.left[12] = eighth(l, -r)', 'n.left[12] = eighth(l, r)'),
    ('a watched walker looks whole', 'wave.odin', 'if watched {', 'if false {'),
    ('the mirror image instead of the inverse', 'wave.odin', 'k.back = {one_over(k.k[0]), one_over(k.k[1])}', 'k.back = {bar(k.k[0]), bar(k.k[1])}'),
    ('any copy will do', 'models.odin', 'if wrong_bit(loss, gain, n, k) < wrong_bit(loss, gain, n, need) { need = k }', 'if wrong_bit(loss, gain, n, k) < 0 { need = k }'),
    ('small change is thrown away', 'models.odin', 'c.leak[k] -= x << part', 'c.leak[k] = 0; c.lost += x & 1'),
    ('the seam state forgets the quarter turn', 'models.odin', 'times({0, PRIME - seam}, psi[n - 1])', 'times({PRIME - seam, 0}, psi[n - 1])'),
    ('twelve crumbs are enough', 'goo.odin', 'CLOSED :: STRANDS', 'CLOSED :: STRANDS - 1'),
    ('crumbs vanish in storms', 'goo.odin', 'g.goo[to] += i32(n)', 'g.goo[to] += i32(n) - 1'),
    ('what falls into a hole is gone', 'goo.odin', 'pushed += g.goo[p]; g.goo[p] = 0', 'g.goo[p] = 0'),
    ('goo runs away from hunger', 'goo.odin', 'if g.hunger[b] > g.hunger[a] else', 'if g.hunger[b] < g.hunger[a] else'),
    ('nobody hears hunger', 'goo.odin', 'h = max(h, old[q])', 'h = max(h, old[p])'),
    ('tubes never get a cap', 'goo.odin', 't.life = i16(g.habits.life)', 't.life = 0'),
    ('dead ends stay', 'goo.odin', 't.thick < CLOSED || loose ||', 't.thick < CLOSED || loose && false ||'),
    ('the scent takes goo and tube alike', 'goo.odin', '1 if closed else g.habits.slower', '1 if closed || true else g.habits.slower'),
    ('more words on a lane than fit', 'goo.odin', 'if int(lane^) >= g.habits.lanes { continue }', ''),
    ('patience without end', 'goo.odin', '> g.habits.purse { continue }', '> 100000 { continue }'),
    ('wishes run the wrong way', 'goo.odin', 'g.wishes[q] |= 1 << uint(s)', 'g.wishes[p] |= 1 << uint(s)'),
]
FLAGS = ['-o:speed', '-microarch:native', f'-collection:kitsune={house}/kitsune-fst/src', f'-collection:house={house}']
one_at_a_time = threading.Lock()
def run(*a): return subprocess.run(a, capture_output=True, text=True, encoding='utf8', errors='replace', timeout=170)
def compile_(*a): # tried again only when the compiler dies without naming an error in the text
    for _ in range(5):
        with one_at_a_time: r = run('odin', 'build', *a)
        if r.returncode == 0 or ' Error: ' in r.stderr: break
    return r
def try_one(k):
    name, file, old, new = FAULTS[k] if k >= 0 else ('nothing', 'goo.odin', 'CLOSED :: STRANDS', 'CLOSED :: STRANDS')
    d = f'{work}/m{k}'; shutil.rmtree(d, ignore_errors=True)
    for part in ('src', 'cli', 'tests'): shutil.copytree(f'{pkg}/{part}', f'{d}/{part}')
    for part in ('cli', 'tests'):
        for f in os.listdir(f'{d}/{part}'):
            s = open(f'{d}/{part}/{f}', encoding='utf8').read().replace('"../../tubulina', '"house:tubulina'); open(f'{d}/{part}/{f}', 'w', encoding='utf8', newline='\n').write(s)
    s = open(f'{d}/src/{file}', encoding='utf8').read(); assert s.count(old) == 1, (name, s.count(old))
    open(f'{d}/src/{file}', 'w', encoding='utf8', newline='\n').write(s.replace(old, new))
    r = compile_(f'{d}/tests', '-build-mode:test', *FLAGS, '-define:ODIN_TEST_THREADS=2', '-define:ODIN_TEST_FANCY=false', f'-out:{d}/t.exe'); assert r.returncode == 0, (name, r.stderr[:600])
    try: t = run(f'{d}/t.exe')
    except subprocess.TimeoutExpired: return name, 'unit tests (never ends)'
    if t.returncode: return name, 'unit tests'
    r = compile_(f'{d}/cli', *FLAGS, f'-out:{d}/g.exe'); assert r.returncode == 0, (name, r.stderr[:600])
    g = run(f'{d}/g.exe', 'judge', '1', '1000')
    return name, None if g.stdout.split() == want else 'practice'
want = open(f'{pkg}/receipts/glance.csv', encoding='utf8').read().split()
os.makedirs(work, exist_ok=True)
for name, file, old, _ in FAULTS: n = open(f'{pkg}/src/{file}', encoding='utf8').read().count(old); assert n == 1, (name, n)
assert try_one(-1)[1] is None, 'the copy without a fault is not like the original'
with ThreadPoolExecutor(4) as pool: found = list(pool.map(try_one, range(len(FAULTS))))
for name, by in found: print(f'{"caught by " + by if by else "NOT CAUGHT":28} {name}')
json.dump({'planted': len(found), 'caught': sum(bool(b) for _, b in found), 'faults': [{'fault': n, 'caught_by': b} for n, b in found]}, open(out, 'w', encoding='utf8', newline='\n'), indent=1)
print(f'PLANTED_FAULTS {sum(bool(b) for _, b in found)}/{len(found)}'); sys.exit(any(not b for _, b in found))

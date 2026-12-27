"""python plant_faults.py folder out.json : plants one mistake at a time into a copy of the library and looks who notices: the tests, the Python oracle, or the page's engine."""
import json, os, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
PKG = pathlib.Path(__file__).resolve().parents[1]; ROOT = PKG.parent; WORK = pathlib.Path(sys.argv[1]); ODIN = r'C:\Tools\Odin\dev-2026-12\odin.exe'
F = [('nest.odin', a, b, w) for a, b, w in [
    ('return r if r < 2 else t.first[layer] + r - 2', 'return r if r < 2 else t.first[0] + r - 2', 'both layers write their past to the same cells'),
    ('start + g.round(t.book[i].size, x + y)', 'start + (x + y) & n', 'an echo runs over the edge instead of round the ring'),
    ('touched += e.n[i][moment]', 'touched += 1', 'the price of a write is counted too low'),
    ('for from in 0 ..< 2 {\n\t\tb := &t.book[i]', 'for from in 0 ..< 1 {\n\t\tb := &t.book[i]', 'nobody hears of a change to one tick ago'),
    ('if wrong { moved = w.doubt[p] & bit == 0; w.doubt[p] |= bit; return }', 'if false { return }', 'who is wrong does not raise a hand'),
    ('m |= 3 } }', 'm |= 0 } }', 'raised hands are not seen'),
    ('if t.lost[q] & one != 0 || c^', 'if t.lost[q] & one != 0 && c^', 'cells that were wrong are not written back'),
    ('f.whole = !moved || broken(t) == 0', 'f.whole = true', 'it calls itself whole without asking all checks again'),
    ('if f.left == 0 && f.doubted == 0 {', 'if f.doubted == 0 {', 'it calls itself whole although cells are missing'),
    ('if !m.whole && vouched { fetch(t, b, i, p); m.whole', 'if false { m.whole', 'siblings cannot overrule a gel full of nonsense'),
    ('if !m.whole && vouched { fetch(t, b, i, p); m.whole', 'if !m.whole && vouched { m.whole', 'it is overruled with what a failed cure left behind'),
    ('if 2 * agree < there && !anyway', 'if false', 'the free cells are believed at once whatever the rest says'),
    ('if w.tried[p][i] == look { return }', '', 'what failed is tried again and again (slower, no fault)'),
    ('trust = true } else', 'return } else', 'those in doubt are never heard'),
    ('if !m.whole {\n\t\tw.tried', 'if !m.whole {\n\t\tif true { return }\n\t\tw.tried', 'what could be filled is thrown away when not all could')]]
F += [('maps.odin', a, b, w) for a, b, w in [
    ('e := c - (z.side - 1) if way == g.RIGHT', 'e := c if way == g.RIGHT', 'the way to the right ends in the wrong column of the next gel'),
    ('c & (z.side - 1) if way == g.DOWN', 'c if way == g.DOWN', 'the way down ends in the lowest row of the next gel'),
    ('m.dead[gel + d] == 0 && m.room[gel + d] < 0 { m.room', 'm.room[gel + d] < 0 { m.room', 'rooms go through walls'),
    ('far[m.room[q]] = far[r] + 1', 'far[m.room[q]] = far[r]', 'every room says it is as near as the one before'),
    ('if m.room[p] != r { continue }', '', 'the big map takes every gel for one room'),
    ('far[m.room[q]] >= here { continue }', 'far[m.room[q]] > here { continue }', 'a letter may go to a room that is no nearer'),
    ('price := level + 1 + apart(m.t, q, goal)', 'price := -level', 'it takes the farthest door'),
    ('if m.dead[goal] != 0 { return }', '', 'a goal under a wound calls out')]]
def one(job):
    i, (file, a, b, what) = job; d = WORK / f'f{i:02}'; shutil.rmtree(d, ignore_errors=True)
    for x in ('src', 'tests', 'oracles/speak'): shutil.copytree(PKG / x, d / 'bc-goldentimegel-a01' / x)
    shutil.copytree(ROOT / 'bc-goldentimegel-a00/src', d / 'bc-goldentimegel-a00/src'); p = d / 'bc-goldentimegel-a01/src' / file; s = p.read_text(encoding='utf8')
    if s.count(a) != 1: return what, 'NOT PLANTED', s.count(a)
    p.write_text(s.replace(a, b), encoding='utf8', newline='\n'); k = d / 'bc-goldentimegel-a01'
    def run(*c, out=None): # None: it took too long. Then what it started has to go too, or it runs for ever
        q = subprocess.Popen(c, stdout=out or subprocess.PIPE, stderr=subprocess.STDOUT, cwd=d)
        try: said = q.communicate(timeout=60)[0]; return subprocess.CompletedProcess(c, q.returncode, said)
        except subprocess.TimeoutExpired: subprocess.run(['taskkill', '/T', '/F', '/PID', str(q.pid)], capture_output=True); q.communicate()
    r = run(ODIN, 'test', str(k / 'tests'), '-o:speed', f'-out:{d}/t.exe')
    if r is None or r.returncode: return what, 'tests', 'too slow' if r is None else ' '.join(sorted({l.split('tests.')[1].split()[0] for l in r.stdout.decode(errors='replace').splitlines() if ' - tests.' in l})) or 'does not build or falls over'
    run(ODIN, 'build', str(k / 'oracles/speak'), '-o:speed', f'-out:{d}/s.exe')
    with open(d / 'said.txt', 'wb') as f: r = run(str(d / 's.exe'), out=f)
    if r is None or r.returncode: return what, 'speaker', 'falls over or never ends'
    r = run(sys.executable, '-I', '-B', str(PKG / 'oracles/no_mistakes.py'), str(d / 'said.txt'))
    if r is None or r.returncode: return what, 'oracle', r.stdout.decode().splitlines()[-1] if r else 'too slow'
    r = run('node', str(PKG / 'oracles/page_replay.js'), str(d / 'said.txt'))
    return (what, 'page', r.stdout.decode().splitlines()[-1]) if r is None or r.returncode else (what, 'NOBODY', '')
WORK.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor(3) as pool: rows = [dict(file=f[0], mistake=r[0], noticed_by=r[1], how=str(r[2])) for f, r in zip(F, pool.map(one, enumerate(F)))]
for r in rows: print(f"{r['noticed_by']:12} {r['file']:10} {r['mistake']}  {r['how']}")
pathlib.Path(sys.argv[2]).write_text(json.dumps(rows, indent=1) + '\n', encoding='utf8', newline='\n')
print(f"{sum(r['noticed_by'] in ('tests', 'oracle', 'speaker', 'page') for r in rows)} of {len(rows)} noticed")

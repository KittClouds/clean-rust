"""python plant_faults.py folder out.json : plants one mistake at a time into a copy of the library and looks who notices: the tests, the Python oracle, or the page's engine."""
import json, os, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
PKG = pathlib.Path(__file__).resolve().parents[1]; ROOT = PKG.parent; WORK = pathlib.Path(sys.argv[1]); ODIN = r'C:\Tools\Odin\dev-2026-12\odin.exe'
DONORS = ['bc-goldentimegel-a00']
F = [('homes.odin', a, b, w) for a, b, w in [
    ('return 1 if 2 * more > all', 'return 1 if 2 * more >= all', 'a home also walks when just half of its hands are there'),
    ('dx, dy := side_step(right, left, all)', 'dx, dy := side_step(left, right, all)', 'homes walk away from their hands'),
    ('if all <= 2 {', 'if all <= 1 {', 'a home with two hands thinks it is a crossroads'),
    ('if i != h && w.at[i] == w.at[h]', 'if false && w.at[i] == w.at[h]', 'two homes on one place stay two'),
    ('if w.spread { return share_at_sites(w, v, to) }', 'if w.spread { return false }', 'homes that cannot walk are never used'),
    ('for &t in w.thread { straighten(&t) }\n	return true', 'return true', 'a thread may go to the same home twice'),
    ('if s := abs(dx) + abs(dy); s > most {', 'if s := abs(dx); s > most {', 'only ways side by side are shared, not ways up and down'),
    ('t.n == LONG { return false }', 't.n == LONG { continue }', 'a thread that is full is left out, and the web is torn'),
    ('if k != but { for', 'if true { for', 'who asks how it would be without its own road hears it with that road'),
    ('d < far[i] { far[i], back[i] = d, u8(n) }', 'far[i] == UNHEARD { far[i], back[i] = d, u8(n) }', 'the first way that is heard of is taken for the shortest')]]
F += [('why.odin', a, b, w) for a, b, w in [
    ('(min(way, 3 * least) - least)', '(way - least)', 'it forgets that letters can wade'),
    ('min(far[i][j], d + far[x][j])', 'far[i][j]', 'a new hand helps nobody'),
    ('d + far[x][j]', 'far[x][j]', 'the way to the friend is not counted'),
    ('(own - own >> 3)', '(own - own >> 1)', 'it clings to its road too long'),
    ('if own > 0 && keep <= least', 'if keep <= least', 'it holds on to a road that others hold anyway'),
    ('.NOTHING_LEFT if far[i][top] == apart(w, i, top) else .NEEDS_A_FRIEND', '.NOTHING_LEFT', 'a detour is called a straight road'),
    ('rate[top] * 3 < sum', 'rate[top] * 3 > sum', 'no words and not worth it are mixed up')]]
F += [('blastema.odin', a, b, w) for a, b, w in [
    ('if now == c.home { c.held = 0; return false }', 'if now == c.home { return false }', 'strays are added up over the years'),
    ('c.held < n.hold ||', '', 'a mind grows young at the first strange letter that is loud'),
    ('|| c.fast[0][now] < i32(n.trust) << (5 + FINE)', '', 'it does not ask whether it trusts the new friend'),
    ('{ c.slow[0] = c.fast[0] }', '{}', 'it feels the change and forgets nothing'),
    ('if to < 0 { return false }', 'if to < 0 { return n.young != .NEVER }', 'silence is taken for a change'),
    ('leave(w, int(t.by[k]))', 'w.at[t.by[k]] = -1', 'a home dissolves while others still hold its hand')]]
F += [('ground.odin', a, b, w) for a, b, w in [
    ('d.b.dead[q] == 0 && d.far[q] < 0', 'd.far[q] < 0', 'roads are laid through holes'),
    ('if x == ALWAYS { x = GRACE }', '', 'old roads are fed for ever'),
    ('if x != ALWAYS { x -= 1; if x == 0 { t.life = 0 } }', 'if x != ALWAYS { x = 0 }', 'old roads go before the new ones are there'),
    ('t.thick -= 1; d.b.goo[p] += 1', 't.thick -= 1', 'crumbs of faded roads are lost'),
    ('2 * int(tube_at(d, p, w)^ == ALWAYS) + int(w == last)', 'int(w == last)', 'a new road does not join one that is there')]]
F = [f for f in F if f[3]]
def one(job):
    i, (file, a, b, what) = job; d = WORK / f'f{i:02}'; shutil.rmtree(d, ignore_errors=True)
    for x in ('src', 'tests', 'oracles/speak'): shutil.copytree(PKG / x, d / 'bc-goldentimegel-a03' / x)
    for x in DONORS: shutil.copytree(ROOT / x / 'src', d / x / 'src')
    p = d / 'bc-goldentimegel-a03/src' / file; s = p.read_text(encoding='utf8')
    if s.count(a) != 1: return what, 'NOT PLANTED', s.count(a)
    p.write_text(s.replace(a, b), encoding='utf8', newline='\n'); k = d / 'bc-goldentimegel-a03'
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

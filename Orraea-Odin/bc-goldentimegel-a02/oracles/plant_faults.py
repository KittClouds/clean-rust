"""python plant_faults.py folder out.json : plants one mistake at a time into a copy of the library and looks who notices: the tests, the Python oracle, or the page's engine."""
import json, os, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
PKG = pathlib.Path(__file__).resolve().parents[1]; ROOT = PKG.parent; WORK = pathlib.Path(sys.argv[1]); ODIN = r'C:\Tools\Odin\dev-2026-12\odin.exe'
KITSUNE = f'-collection:kitsune={ROOT}/kitsune-fst/src' # the TwinTsugi donor, used by the tests only, needs it
DONORS = ['axon_tile', 'bc-goldentimegel-a00', 'bc-goldentimegel-a01', 'cap-frozen', 'cap-hildi-ex-nihilo-a001', 'cbwa-v2', 'credit', 'dendrite_axon', 'dragonfly-spanner', 'gmn-a001', 'holo', 'holotsugi', 'kitsune-trace', 'mnemosyne-bc01', 'palindromia', 'physis', 'qst-v3', 'tilewires', 'tubulina', 'tubulina-v2', 'twintsugi-beam-a001', 'walshveil']
F = [('dream.odin', a, b, w) for a, b, w in [
    ('v := (d.t.cells[p] ~ anatomy(d, p)) & TUBES', 'v := d.t.cells[p] ~ anatomy(d, p)', 'writing the roads down wipes the picture'),
    ('d.t.lost[p] = all', 'd.t.lost[p] = 0', 'who forgets does not say so'),
    ('b.goo[f] += i32(t.thick); t^ = {}', 't^ = {}', 'crumbs of melted roads are lost'),
    ('for w in 0 ..< 2 { melt(d.b, w, int(d.flat[p])) }', '', 'who sleeps keeps the roads'),
    ('if want >> uint(w) & 1 == 0 { melt(d.b, w, f) } else if', 'if', 'the new roads stay beside the old ones'),
    ('max(d.b.tube[w][f].life, i16(d.b.habits.life))', 'd.b.tube[w][f].life', 'the old roads are remembered and nobody builds them'),
    ('i128(old.ticks) * i128(new.least)', 'i128(old.ticks) * i128(old.least)', 'letters with different distances are compared'),
    ('u > 10100 * u0 || s > 10100 * s0', 'false', 'a body may be cheaper and much slower'),
    ('<= 19800 * u0', '<= 20000 * u0', 'a dream that is just as good is kept'),
    ('return n.mend(d.t, d.w).whole', 'n.mend(d.t, d.w); return true', 'they say they woke, whatever happened')]]
F += [('home.odin', a, b, w) for a, b, w in [
    ('case 5: x ~= 2', 'case 5: x ~= 4', 'a knocked bit is mended in the wrong place'),
    ('else if doubt >= 2', 'else if doubt >= 1', 'two hearings are enough'),
    ('h^ = home_of(v, 0) } else if', 'h^ = home_of(v, doubt) } else if', 'doubt never fades'),
    ('case 7: return x & 7, false', '', 'two wrong bits are not seen'),
    ('road << 4 >= passed', 'road << 5 >= passed', 'roads are called old too early'),
    ('passed[gel] = 0', '', 'letters of long ago still count'),
    ('return u32(v) * u32(v)', 'return 1', 'the homes are not asked'),
    ('if can_wake(d, who) { asleep', 'if true { asleep', 'people fall asleep whom nobody can wake'),
    ('for &c in b.cells { c = 0 }', '', 'the trial waking works on what lay there before (cells are missing anyway)'),
    ('if !who[x] && refused', 'if refused', 'who sleeps already keeps the ticket')]]
def one(job):
    i, (file, a, b, what) = job; d = WORK / f'f{i:02}'; shutil.rmtree(d, ignore_errors=True)
    for x in ('src', 'tests', 'oracles/speak'): shutil.copytree(PKG / x, d / 'bc-goldentimegel-a02' / x)
    for x in DONORS: shutil.copytree(ROOT / x / 'src', d / x / 'src')
    p = d / 'bc-goldentimegel-a02/src' / file; s = p.read_text(encoding='utf8')
    if s.count(a) != 1: return what, 'NOT PLANTED', s.count(a)
    p.write_text(s.replace(a, b), encoding='utf8', newline='\n'); k = d / 'bc-goldentimegel-a02'
    def run(*c, out=None): # None: it took too long. Then what it started has to go too, or it runs for ever
        q = subprocess.Popen(c, stdout=out or subprocess.PIPE, stderr=subprocess.STDOUT, cwd=d)
        try: said = q.communicate(timeout=60)[0]; return subprocess.CompletedProcess(c, q.returncode, said)
        except subprocess.TimeoutExpired: subprocess.run(['taskkill', '/T', '/F', '/PID', str(q.pid)], capture_output=True); q.communicate()
    r = run(ODIN, 'test', str(k / 'tests'), KITSUNE, '-o:speed', f'-out:{d}/t.exe')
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

"""python plant_faults.py <working folder> <report.json> : plants one mistake at a time in a copy, and asks who notices. Tests first, then the second voice on two rows
of a life that is broken off after twelve. The clean copy goes the same way and must pass."""
import json, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
PKG = pathlib.Path(__file__).resolve().parents[1]; ROOT = PKG.parent; ME = PKG.name; WORK = pathlib.Path(sys.argv[1]); ODIN = r'C:\Tools\Odin\dev-2026-12\odin.exe'
F = [('', '', '', 'nothing: the clean copy'),
    ('src/young.odin', '{ c.slow = c.fast }', '{ c.slow[0] = c.fast[0] }', 'a young head keeps old memories of letters that came'),
    ('src/young.odin', 'b.goo[p] += i32(t.thick); t = {}', 't = {}', 'the crumbs of molten tubes are lost'),
    ('src/young.odin', 'd.want[q][p] = 0', '', 'the old roads are still wanted'),
    ('src/young.odin', 'for &a in w.at[h.STATIONS:] { a = -1 }', '', 'the homes stay where they were'),
    ('src/young.odin', 'for &t in w.thread { t = {} }', '', 'the hands are still held'),
    ('cli/life.odin', 'int(b.now - l.birth > l.least)', 'int(b.now - l.birth >= l.least)', 'letters in time count as late'),
    ('cli/life.odin', 'if t.thick > w.thick[q][p]', 'if t.thick != w.thick[q][p]', 'crumbs that leave count as built'),
    ('cli/life.odin', 'copy(to.d.want[q], from.d.want[q]);', '', 'one way of living leaves its roads to the next'),
    ('cli/life.odin', 'copy(b.goo, c.goo);', '', 'one way of living leaves its goo to the next'),
    ('cli/life.odin', 'if stray >= STRAY', 'if stray < STRAY', 'nine letters in ten go to anybody'),
    ('cli/life.odin', 'if head { for &c in w.cell', 'if !head { for &c in w.cell', 'old and young heads are mixed up'),
    ('cli/life.odin', 'if r.once { return tick == 0 }', 'if r.once { return tick == 1 }', 'the molt comes a tick late'),
    ('cli/life.odin', 'eve.restless = sky == .UPHEAVAL', 'eve.restless = sky != .UPHEAVAL', 'calm and upheaval are mixed up'),
    ('cli/life.odin', 'w.web.spread = b.size, by_lot', 'w.web.spread = b.size, false', 'messy roads are tidy ones'),
    ('cli/life.odin', 'w.sent + waiting', 'w.sent', 'letters under way at the start are forgotten')]
def one(job):
    i, (file, a, b, what) = job; d = WORK / f'f{i:02}'; shutil.rmtree(d, ignore_errors=True); k = d / ME
    for x in ('src', 'cli', 'tests'): shutil.copytree(PKG / x, k / x)
    for x in ('a00', 'a01', 'a02', 'a03'): shutil.copytree(ROOT / f'bc-goldentimegel-{x}/src', d / f'bc-goldentimegel-{x}/src')
    if file:
        p = k / file; s = p.read_text(encoding='utf8')
        if s.count(a) != 1: return what, 'NOT PLANTED', str(s.count(a))
        p.write_text(s.replace(a, b), encoding='utf8', newline='\n')
    def run(*c, seconds=100):
        q = subprocess.Popen(c, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, cwd=d)
        try: said = q.communicate(timeout=seconds)[0]; return q.returncode, said.decode(errors='replace')
        except subprocess.TimeoutExpired: subprocess.run(['taskkill', '/T', '/F', '/PID', str(q.pid)], capture_output=True); q.communicate(); return None, 'too slow'
    code, said = run(ODIN, 'test', str(k / 'tests'), '-o:speed', f'-out:{d}/t.exe')
    if code != 0: return what, 'tests', ' '.join(sorted({l.split('tests.')[1].split()[0] for l in said.splitlines() if ' - tests.' in l})) or said[:200]
    code, said = run(ODIN, 'build', str(k / 'cli'), '-o:speed', '-microarch:native', f'-out:{d}/r.exe')
    if code != 0: return what, 'DOES NOT BUILD', said[:200]
    q = subprocess.Popen([str(d / 'r.exe'), 'once', '0', '1', '1'], stdout=subprocess.PIPE); rows = [q.stdout.readline() for _ in range(13)]; q.kill(); q.wait(); q.stdout.close()
    (d / 'rows.csv').write_bytes(b''.join(rows))
    code, said = run('node', str(PKG / 'oracles/second_voice.js'), 'once', '0', '1', str(d / 'rows.csv'), '1', '10')
    return (what, 'second voice', said.splitlines()[-1]) if code != 0 else (what, 'NOBODY', said.strip().splitlines()[-1])
WORK.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor(4) as pool: rows = [dict(file=f[0], mistake=r[0], noticed_by=r[1], how=r[2]) for f, r in zip(F, pool.map(one, enumerate(F)))]
for r in rows: print(f"{r['noticed_by']:13} {r['file']:15} {r['mistake']}  {r['how']}")
clean, rows = rows[0], rows[1:]
pathlib.Path(sys.argv[2]).write_text(json.dumps({'clean': clean, 'planted': rows}, indent=1) + '\n', encoding='utf8', newline='\n')
n = sum(r['noticed_by'] in ('tests', 'second voice') for r in rows); print(f"clean copy {'passes' if clean['noticed_by'] == 'NOBODY' else 'FAILS'}, {n} of {len(rows)} noticed"); sys.exit(clean['noticed_by'] != 'NOBODY')

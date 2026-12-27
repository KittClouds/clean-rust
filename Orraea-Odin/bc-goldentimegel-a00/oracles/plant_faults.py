"""Plants one mistake at a time into a copy of the library and looks who notices: the tests, or the oracles (Python and the page).
Usage: python oracles/plant_faults.py <folder for copies>. Three at a time."""
import concurrent.futures as cf, json, pathlib, re, shutil, subprocess, sys
here = pathlib.Path(__file__).resolve().parent.parent
work = pathlib.Path(sys.argv[1]).resolve()
ODIN = r'C:\Tools\Odin\dev-2026-12\odin.exe'
FAULTS = [
 ('book.odin', 'one half-way rung less', ('j == 1 || j == k - 1', 'j == 1')),
 ('book.odin', 'whoever is missing is not wiped (no fault at all: the sum of a check takes back whatever stood there)', ('b.cells[r * n + p] = 0 } }', 'b.cells[r * n + p] ~= 0 } }')),
 ('book.odin', 'whole without looking at the checks', ('if x != 0 { f.whole = false; break }', 'if x == 1 { f.whole = false; break }')),
 ('book.odin', 'the strict cure is not strict', ('(bad || strict)', 'bad')),
 ('book.odin', 'a check that adds up does not count', ('if bad && !good', 'if bad'), ('if !good && (bad || strict)', 'if bad || strict && !good')),
 ('book.odin', 'the vote is turned round', ('asked - slack, asked >> 1 + 1', 'slack, 1')),
 ('book.odin', 'a question asked twice is asked twice', ('if old == y { m -= 1; ask[i] = ask[m]; continue next }', 'if old == y { continue next }')),
 ('shadow.odin', 'the second clock is not asked', ('if m == when_[1] { break }', 'if m >= 0 { break }')),
 ('shadow.odin', 'the 64 bits may tell different stories (a second net: the clocks catch it too)', ('else if d[e][i][j] != 0 { return }', 'else if d[e][i][j] == 1 { return }')),
 ('shadow.odin', 'undo takes back too late', ('leap(z, &more[0], &more[1], h.ago, &rest)', 'leap(z, &more[0], &more[1], h.ago + 1, &rest)')),
 ('ways.odin', 'lets go of the wall too early', ('apart(z, at, to) < int(w.best)', 'apart(z, at, to) <= int(w.best)')),
 ('ways.odin', 'any second visit is a round', ('w.at == w.met && way == int(w.first)', 'w.at == w.met')),
 ('ways.odin', 'the wrong one is shut in', ('return w.turns == (-4 if', 'return w.turns != (-4 if')),
 ('ways.odin', 'the hands are swapped along the wall', ('side := -1 if w.mode == .LEFT_HAND else 1', 'side := 1 if w.mode == .LEFT_HAND else -1')),
 ('armour.odin', 'two hits look like one', ('if bits.count_ones(byte^) & 1 == 0 { return 0, .TORN }', 'if byte^ == 255 { return 0, .TORN }')),
 ('armour.odin', 'the wrong bit is turned', ('{128, 16, 32, 1,', '{128, 32, 16, 1,')),
 ('armour.odin', 'a torn byte is not told by the others', ('a[g * 9 + torn] = armour_byte(all); if torn < 8 {', 'a[g * 9 + torn] = armour_byte(all); if torn < 7 {')),
 ('body.odin', 'a melting tube loses a crumb', ('b.goo[q] += i32(n - (n >> 1))', 'b.goo[q] += i32(n >> 1)')),
 ('body.odin', 'a wound swallows tubes', ('else { pushed += i32(t.thick) }', 'else { pushed += 0 }')),
 ('body.odin', 'the hand stays although the world changed', ('l.mode != .FREE && l.weather != b.weather', 'l.mode != .FREE && l.weather > b.weather')),
 ('body.odin', 'the name is not given back on the way back', ('if way == LEFT { l.names -= ', 'if way == LEFT { l.names += ')),
 ('body.odin', 'the second twin is delivered too', ('if !m.known {', 'if !m.known || l.twin == 2 {')),
 ('body.odin', 'the scent is followed uphill', ('m.far >= l.trail', 'm.far > l.trail + 9')),
 ('body.odin', 'a closed wound leaves its line', ('draw_line(b, middle, 0 - name)', 'draw_line(b, middle, name - name)')),
 ('body.odin', 'a call goes through goo as through tubes', ('int(s.mark[s.front[s.goo_at]].far) >= b.habits.wade', 'int(s.mark[s.front[s.goo_at]].far) >= 1')),
]
def run(cmd, t=100):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=t)
        return r.returncode, r.stdout + r.stderr
    except subprocess.TimeoutExpired: return 'time', ''
def one(i):
    file, name, *changes = FAULTS[i]
    d = work / f'f{i:02}'; root = d / 'pack'
    if d.exists(): shutil.rmtree(d)
    for x in ('src', 'tests', 'oracles', 'demo'): shutil.copytree(here / x, root / x)
    p = root / 'src' / file; s = p.read_text(encoding='utf8'); old = s
    hit = [c for c in changes if s.count(c[0]) == 1]
    if hit: s = s.replace(*hit[0])
    if s == old: return dict(fault=name, file=file, noticed_by='NOT PLANTED')
    p.write_text(s, encoding='utf8', newline='\n')
    t = root / 'tests' / 'golden_test.odin'
    # The copies stand elsewhere, without the donor. What only the donor could notice is not counted here
    x = t.read_text(encoding='utf8').replace('import tt "../../twintsugi-beam-a001/src"\n', '').replace('testing.expect_value(t, mine, u8(tt.tta_encode(v)))', '')
    x = x.replace('theirs := tt.TwinTsugi_Array_Cell(one)', '').replace('w, _ := tt.tta_heal(&theirs)', '').replace('x == v && w == v', 'x == v')
    t.write_text(x, encoding='utf8', newline='\n')
    rc, out = run([ODIN, 'test', str(root / 'tests'), '-o:speed', '-microarch:native', '-define:ODIN_TEST_THREADS=2', '-out:' + str(d / 't.exe')])
    if rc == 'time': return dict(fault=name, file=file, noticed_by='tests (they never end)')
    if rc != 0:
        if 'Finished' not in out and 'expected' not in out and 'out of range' not in out: return dict(fault=name, file=file, noticed_by='DOES NOT COMPILE: ' + out[:200])
        return dict(fault=name, file=file, noticed_by='tests', tests=sorted(set(re.findall(r'golden_test\.(\w+)', out)) - {'odin'})[:3])
    rc, out = run([ODIN, 'build', str(root / 'oracles' / 'speak'), '-o:speed', '-microarch:native', '-out:' + str(d / 's.exe')])
    rc, out = run([str(d / 's.exe')])
    if rc != 0: return dict(fault=name, file=file, noticed_by='speaker stops')
    (d / 'said.txt').write_text(out)
    a = run(['python', str(root / 'oracles' / 'no_mistakes.py'), str(d / 'said.txt')])[0]; b = run(['node', str(root / 'oracles' / 'page_replay.js'), str(d / 'said.txt')])[0]
    return dict(fault=name, file=file, noticed_by=' and '.join([x for x, y in (('python oracle', a), ('page', b)) if y]) or 'NOBODY')
work.mkdir(parents=True, exist_ok=True)
with cf.ThreadPoolExecutor(3) as pool: rows = list(pool.map(one, range(len(FAULTS))))
for r in rows: print(r['noticed_by'][:60].ljust(28), r['file'].ljust(13), r['fault'], *r.get('tests', []))
if len(sys.argv) > 2: pathlib.Path(sys.argv[2]).write_text(json.dumps(rows, indent=1), encoding='utf8', newline='\n')

"""Takes the count "wrong" of the judged lives apart, in a copy of the program: did a word change, or did it come a second time?
python twice_or_changed.py PACKAGE WORKPLACE"""
import csv, io, os, shutil, subprocess, sys
pkg, work = (os.path.abspath(p) for p in sys.argv[1:3]); house = os.path.dirname(pkg).replace('\\', '/')
line = 'if !s.open || int(s.to) != int(c.to) || s.word != c.word { r.wrong += 1; continue }'
def lives(name, new):
    d = f'{work}/{name}'
    shutil.rmtree(d, ignore_errors=True)
    for part in ('src', 'cli'): shutil.copytree(f'{pkg}/{part}', f'{d}/{part}')
    f = f'{d}/cli/games.odin'; s = open(f, encoding='utf8').read(); assert s.count(line) == 1
    open(f, 'w', encoding='utf8', newline='\n').write(s.replace(line, new))
    f = f'{d}/cli/instruments.odin'; s = open(f, encoding='utf8').read().replace('../../tubulina', f'{house}/tubulina'); os.remove(f)
    m = f'{d}/cli/main.odin'; s = open(m, encoding='utf8').read().replace('case "instruments": instruments()', '').replace('case "speed": speed()', '')
    open(m, 'w', encoding='utf8', newline='\n').write(s)
    for _ in range(5):
        if subprocess.run(['odin', 'build', f'{d}/cli', '-o:speed', '-microarch:native', f'-out:{d}/g.exe'], capture_output=True).returncode == 0: break
    rows = list(csv.DictReader(io.StringIO(subprocess.run([f'{d}/g.exe', 'judge'], capture_output=True, text=True, check=True).stdout)))
    total = {}
    for r in rows: total[r['way']] = total.get(r['way'], 0) + int(r['wrong'])
    return total
changed = lives('changed', 'if s.word != c.word || int(s.to) != int(c.to) { r.wrong += 1 }\n\t\t\tif !s.open || int(s.to) != int(c.to) || s.word != c.word { continue }')
twice = lives('twice', 'if s.word == c.word && int(s.to) == int(c.to) && !s.open { r.wrong += 1 }\n\t\t\tif !s.open || int(s.to) != int(c.to) || s.word != c.word { continue }')
print('way, words that arrived changed or at the wrong station, right words that came a second time')
for y in changed: print(f'{y}, {changed[y]}, {twice[y]}')

from pathlib import Path
import hashlib,shutil
from drain import ROOT,PROFILES

lab=Path('D:/orraenix-outbox-v01')
before=lab/'previous'
after=lab/'release'
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()

for folder in (before,after):folder.mkdir(exist_ok=True)
for name in ['orraenix-workspace.exe','workbench.py','serve-workbench-tunnel.py']:
    assert digest(ROOT/name)==digest(Path('D:/orraenix-library-r01/release')/name)
    if not (before/name).exists():
        shutil.copy2(ROOT/name,before/name)
    assert digest(before/name)==digest(ROOT/name)
exe='orraenix-workspace.exe'
shutil.copy2(Path('D:/orraenix-r01-workspace-target/release')/exe,after/exe)
assert digest(before/exe)!=digest(after/exe)
for name in ['workbench.py','serve-workbench-tunnel.py']:
    source=(before/name).read_text(encoding='utf8')
    start=source.index('"""Workbench adapter for the native Library submission contract.')
    finish=source.index('if __name__ == "__main__":',start)
    source=source[:start]+Path('governed.py').read_text(encoding='utf8')+'\n'+source[finish:]
    source=source.replace(digest(before/exe),digest(after/exe))
    compile(source,name,'exec')
    (after/name).write_text(source,encoding='utf8')
for p in PROFILES:
    (after/p.with_suffix('.outbox.pin').name).write_text(digest(p))
print(digest(after/exe))

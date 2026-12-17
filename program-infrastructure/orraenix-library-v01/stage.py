from pathlib import Path
import hashlib,shutil
src=Path(__file__).parent
live=Path('D:/orraenix-workbench-r02')
lab=Path('D:/orraenix-library-r01')
old=lab/'previous'
new=lab/'release'
old.mkdir(exist_ok=True)
new.mkdir(exist_ok=True)
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
pins={'orraenix-workspace.exe':'b8871d47d439a3fd4b6760689a86ce525e518defc51d2d967f8dd26a3555861f',
'workbench.py':'c3d9256177257c54d3f9039bd0e3a335a14bfb5e2499991b0b77f67ab2cf5375',
'serve-workbench-tunnel.py':'57be94d987b73f901c1a2eb3283822131d9e6cac868f52c8abbcb4d5f64f8236'}
for file,h in pins.items():
 assert digest(live/file)==h,(file,digest(live/file))
 if not (old/file).exists():shutil.copy2(live/file,old/file)
 assert digest(old/file)==h
for file in ['orraenix-workspace.exe','provision_registrar.exe']:
 shutil.copy2(Path('D:/orraenix-r01-workspace-target/release')/file,new/file)
wrapper=(src/'governed.py').read_text()
def stage(file,needle,replace):
 s=(old/file).read_text()
 assert s.count(needle)==1
 s=s.replace(needle,replace).replace(pins['orraenix-workspace.exe'],digest(new/'orraenix-workspace.exe'))
 s=s.replace('if __name__ == "__main__":',wrapper+'\nif __name__ == "__main__":')
 compile(s,file,'exec')
 (new/file).write_text(s,encoding='utf-8')
 print(file,digest(new/file))
stage('workbench.py','serve(Workbench(parsed.worker, parsed.config))','serve(Governed(Workbench(parsed.worker, parsed.config)))')
stage('serve-workbench-tunnel.py','if len(desk.tools)!=50:', 'desk=Governed(desk)\n        if len(desk.tools)!=51:')

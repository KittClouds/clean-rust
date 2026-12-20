from hall_build import *
from pathlib import Path
import shutil
entry=DB.parent/'serve-workbench-tunnel.py'
original=BASE/'serve-hall.py'
check(entry.read_bytes()==original.read_bytes(),'unexpected deployed launcher')
for name in ['hall_source.py','hall_build.py','hall_runtime.py']:
    shutil.copyfile(name,ROOT/name)
if not (ROOT/'active.json').exists():Builder().baseline()
pins=''
for name in ['hall_source.py','hall_build.py','hall_runtime.py','orraenix-workspace.exe','import_hall.exe','index_hall.exe','prepare_r03_store.exe','keys.json']:
    path=(BASE if name=='keys.json' else ROOT)/name
    pins+='        Path(r"'+str(path)+'"): "'+sha(path.read_bytes())+'",\n'
s=original.read_text().replace('    pins = {\n','    pins = {\n'+pins)
a=s.index('    adapter = LiveWorkbench(')
b=s.index('    try:',a)
s=s[:a]+'''    sync=Path("D:/orraenix-hall-sync-v01")
    sys.path.insert(0,str(sync))
    from hall_runtime import Runtime,Builder
    adapter=Runtime(Builder(), ROOT/"website-agent.json", ner)
    if Path(__file__).resolve()==ROOT/"serve-workbench-tunnel.py":
        adapter.thread.start()
''' +s[b:]
s=s.replace('marker = ROLLOUT /','marker = sync /').replace('marker.replace(ROLLOUT /','marker.replace(sync /')
(ROOT/'serve-sync.py').write_text(s)
print('staged',sha((ROOT/'serve-sync.py').read_bytes()))

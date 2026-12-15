from stage import *
import shutil,re,importlib.util
entry=live.parent/'serve-workbench-tunnel.py'
def validate(path):
 spec=importlib.util.spec_from_file_location('launcher',path)
 mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
 mod.verify_pins()
 return mod
prev=validate(entry)
assert prev.ROLLOUT==old
for name in ['entity-registry-admission.json','legacy_schemas.py','live_instruments.py','workbench.py','Start-LiveEncoder.ps1']:
 shutil.copyfile(old/name,d/name)
backup=d/'previous-launcher.py'
if not backup.exists():shutil.copyfile(entry,backup)
assert backup.read_bytes()==entry.read_bytes()
script=entry.read_text().replace(str(old),str(d))
for name in ['orraenix-workspace.exe','instrument-admissions.json','serve-live.json']:
 script=script.replace(sha((old/name).read_bytes()),sha((d/name).read_bytes()))
new=d/'serve-hall.py'
new.write_text(script)
mod=validate(new)
assert mod.ROLLOUT==d
print('pins pass')

from pathlib import Path
import os,sys,hashlib,subprocess,json,shutil
from hall_source import DB,ROOT,check,sha,raw,load,ro,WING,heads
entry=DB.parent/'serve-workbench-tunnel.py'
old=ROOT/'serve-sync.py'
assert sha(old.read_bytes())=='7344cf532cc18c1a97f9dede1a706f4fc63021506f1d636a1695b38aed43db0a'
assert entry.read_bytes()==old.read_bytes()
src=Path(__file__).with_name('hall_source.py')
patched=ROOT/'hall_source_r08.py'
if patched.exists():assert patched.read_bytes()==src.read_bytes()
else:shutil.copyfile(src,patched)
with ro(WING) as c:assert heads(c)==load(ROOT/'active.json')['heads']
script=old.read_text().replace('hall_source.py','hall_source_r08.py').replace(sha((ROOT/'hall_source.py').read_bytes()),sha(patched.read_bytes()))
script=script.replace('    from hall_runtime import Runtime,Builder','    import hall_source_r08\n    sys.modules["hall_source"]=hall_source_r08\n    from hall_runtime import Runtime,Builder')
script=script.replace('"tool_count": len(adapter.tools),','"tool_count": len(adapter.tools), "r08_owner_segments": True,')
tmp=entry.with_suffix('.r08-stage.py')
tmp.write_text(script)
req=dict(jsonrpc='2.0',id=1,method='tools/call',params=dict(name='orraenix_workspace_discover',arguments=dict(domain='foxglove')))
r=subprocess.run([sys.executable,tmp],input=raw(req)+b'\n',capture_output=True,timeout=120)
if r.returncode:raise RuntimeError('Stage failed '+str(r.returncode)+' '+str(r.stderr[-100:]))
d=json.loads(json.loads(r.stdout)['result']['content'][0]['text'])
assert d['hall_sync']['state']=='current' and d['instruments']['ner_extract']['foxglove']['registry_entries']==86
print('stage verified',sha(tmp.read_bytes()),d['hall_sync']['indexed_manuscript_versions'])
if '--activate' in sys.argv:
    assert entry.read_bytes()==old.read_bytes()
    os.replace(tmp,entry)

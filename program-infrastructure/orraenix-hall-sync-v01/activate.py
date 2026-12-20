from hall_source import *
import subprocess,sys,shutil
entry=DB.parent/'serve-workbench-tunnel.py'
new=ROOT/'serve-sync.py'
backup=BASE/'serve-hall.py'
req=dict(jsonrpc='2.0',id=1,method='tools/call',params=dict(name='orraenix_workspace_discover',arguments=dict(domain='foxglove')))
result=subprocess.run([sys.executable,new],input=raw(req)+b'\n',capture_output=True,timeout=90)
if result.returncode:raise RuntimeError(result.stderr[-400:])
resp=json.loads(json.loads(result.stdout)['result']['content'][0]['text'])
print(resp['hall_sync'])
check(resp['hall_sync']['state']=='current' and resp['instruments']['lexical_lookup']['foxglove']['keys']==4063 and resp['instruments']['ner_extract']['foxglove']['registry_entries']==86,'failed preflight')
if '--activate' in sys.argv:
    check(entry.read_bytes()==backup.read_bytes(),'unexpected predecessor')
    tmp=entry.with_suffix('.sync.tmp')
    shutil.copyfile(new,tmp)
    check(tmp.read_bytes()==new.read_bytes(),'staged launcher changed')
    os.replace(tmp,entry)

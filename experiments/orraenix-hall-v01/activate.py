from deploy import *
import sys,subprocess,os
req=dict(jsonrpc='2.0',id=1,method='tools/call',params=dict(name='orraenix_workspace_discover',arguments=dict(domain='foxglove')))
p=subprocess.run([sys.executable,'-c',"import faulthandler,runpy;faulthandler.dump_traceback_later(8,repeat=True);runpy.run_path(r'"+str(new)+"',run_name='__main__')"],input=raw(req)+b'\n',stdout=subprocess.PIPE,timeout=28)
assert p.returncode==0
a=json.loads(json.loads(p.stdout)['result']['content'][0]['text'])
assert a['instruments']['lexical_lookup']['foxglove']['keys']==4063
print('discovery pass')
temp=entry.with_suffix('.hall.tmp')
shutil.copyfile(new,temp)
assert sha(temp.read_bytes())==sha(new.read_bytes()) and entry.read_bytes()==backup.read_bytes()
os.replace(temp,entry)
validate(entry)

from stage import *
import subprocess
prev=load(d/'selected.json')['domains']['foxglove']
out={}
for book in 'ABCDEFGH':
 sel=[r for r in prev if r['key']['local_id'].startswith('hall-v5-'+book+'-') or (book=='A' and not r['key']['local_id'].startswith('hall-'))]
 assert len(sel)>0
 p=d/(book+'.json')
 put(p,dict(domains=dict(foxglove=sel)))
 dest=d/('book-'+book)
 if not (dest/'pin.json').exists():
    proc=subprocess.run([d/'prepare_r03_store.exe',d/'trial.json',p,dest],capture_output=True)
    print(book,proc.stderr.decode()[-450:],flush=True)
    assert proc.returncode==0
    pin=json.loads(proc.stdout)['generations']['foxglove']
    put(dest/'pin.json',dict(pin=pin,rows=int(proc.stderr.split()[1])))
 out[book]=load(dest/'pin.json')
put(d/'books.json',out)

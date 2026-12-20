from pathlib import Path
import json,sys,random,subprocess,tempfile,hashlib
import numpy as np
base=Path(__file__).resolve().parents[1]
exp=base.parents[1]/'experiments'
bin=Path('D:/genesis-odin-syve-span-a021/bin')
seed=0x2202B00757A92026
rng=random.Random(seed)
v=['word'+chr(97+i//26)+chr(97+i%26) for i in range(128)]
def doc(s):return ['','','',s]
def run(name,docs,qs,n=None,reps=1,fuzz=False):
    data=dict(docs=docs,queries=qs,n=n or len(docs),reps=reps,fuzz=fuzz)
    with tempfile.TemporaryDirectory(dir=bin) as td:
        path=Path(td)/'in.json'
        path.write_text(json.dumps(data,ensure_ascii=False),encoding='utf8')
        result=subprocess.run([bin/'main.exe',path],stdout=subprocess.PIPE,text=True)
        print(name,result.stdout[:130],result.stdout[-90:],flush=True)
        result.check_returncode()
        rows=[list(map(int,line.split()[1:])) for line in result.stdout.splitlines() if line.startswith('row ')]
        record=dict(packet_sha256=hashlib.sha256(path.read_bytes()).hexdigest(),summary=[s for s in result.stdout.splitlines() if not s.startswith('row ')],rows=rows)
        if not fuzz:assert len(rows)==len(qs)*2*reps*(6 if reps==1 else 2)
        return record
def save(name,data):
    with (base/'results'/(name+'.json')).open('x') as f:json.dump(data,f,separators=(',',':'))
if sys.argv[1]=='fuzz':
    docs=[doc(' '.join(v[i%8::8])+'. '+('padding '*49+'end.\n\n')* (0 if i<130 else [22,41,120,640][i-130])) for i in range(134)]
    qs=[' '.join([v[0]]+rng.sample(v[1:],i%128 if i<5000 else i%12)) for i in range(5500)]
    save('fuzz',run('fuzz',docs,qs,fuzz=True))
if sys.argv[1]=='scale':
    for n in [10000,100000,500000]:
        for long in [False,True]:
            name=f'scale-{n}-{long}'
            if (base/'results'/(name+'.json')).exists():continue
            docs=[doc(' '.join(v[i::128])+'. '+('padding '*49+'end.\n\n')*(22 if long else 0)) for i in range(128)]
            qs=[' '.join(rng.sample(v,g)) for _ in range(4) for g in (8,32,128)]
            save(name,run(name,docs,qs,n,5))

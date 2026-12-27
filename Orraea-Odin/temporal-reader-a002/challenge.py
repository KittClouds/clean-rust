"""Freeze visible commands separately from the dictionary interpreter's labels."""
from pathlib import Path
import random,hashlib,json
d=Path('C:/orraea-odin-target/temporal-reader-a002/challenge')
sizes=[1024,8192,32768,131072]
d.mkdir(exist_ok=False)
manifest=[]
with (d/'streams.bin').open('xb') as streams,(d/'answers.csv').open('x') as answers:
 for task in range(3):
  for size in sizes:
   for seed in range(4):
    rng=random.Random(2027013100+seed+100*task+size)
    log=bytearray()
    env=[{} for _ in range(4)] if task==0 else [{}]
    room=0
    def emit(op,k=0,v=0):
        log.extend([ord(op),k,v,10])
    def write(k):
        v=rng.randrange(256)
        env[room].setdefault(k,[]).append((len(log),v))
        emit('W',k,v)
    for k in range(16):write(k)
    if task==1:
        for k in range(16):write(k)
    while len(log)<size-32:
        p=rng.randrange(100)
        if task==0 and p<16:
            step=rng.choice([-1,1])
            if room==0:step=1
            if room==3:step=-1
            room+=step
            emit('+' if step==1 else '-')
        elif task==2 and p<24:
            if room==0 or (room<6 and rng.randrange(2)):
                env.append({});room+=1;emit('[')
            else:
                env.pop();room-=1;emit(']')
        else:write(rng.randrange(16))
    for k in rng.sample(range(16),8):
        emit('P' if task==1 else '?',k)
        matches=next((scope[k] for scope in reversed(env) if k in scope),[]) if task==2 else env[room].get(k,[])
        if task==1:
            current=matches[-1][1]
            matches=[pair for pair in matches if pair[1]!=current]
        pos,value=matches[-1] if matches else (-1,-1)
        print(len(manifest),k,pos,value,sep=',',file=answers)
    assert len(log)==size
    streams.write(log)
    manifest.append(dict(task=task,size=size,seed=seed,sha256=hashlib.sha256(log).hexdigest()))
(d/'population.json').write_text(json.dumps(manifest,indent=2))
print(len(manifest),hashlib.sha256((d/'streams.bin').read_bytes()).hexdigest())



"""Standalone exact HOMEOSTASIS reference. Seeded fixture mode writes inputs only."""
import sys,random,struct,json,hashlib,itertools
from pathlib import Path
assert __debug__
def gen_a004_noise(fam_name: str, rr: random.Random, xs0: list[int], ctxs: list[int]) -> list[int]:
    N = len(xs0)
    if fam_name == "TINY":     return [rr.randint(-1, 1) for _ in range(N)]
    if fam_name == "RARE":     return [(rr.choice((-50, 50)) if rr.randrange(10) == 0 else 0) for _ in range(N)]
    if fam_name == "BURST":    return [(rr.choice((-25, 25)) if (ctxs[i] & 15) < 4 else rr.randint(-1, 1)) for i in range(N)]
    if fam_name == "OFTEN":    return [(rr.choice((-50, 50)) if rr.randrange(10) < 3 else 0) for _ in range(N)]
    if fam_name == "GROWS":    return [rr.randint(-abs(xs0[i]), abs(xs0[i])) for i in range(N)]
    if fam_name == "BELL":     return [sum(rr.randint(-2, 2) for _ in range(4)) for _ in range(N)]
    if fam_name == "WIDE":     return [rr.randint(-8, 8) for _ in range(N)]
    if fam_name == "ONE_SIDE": return [(50 if rr.randrange(5) == 0 else rr.randint(-2, 2)) for _ in range(N)]
    raise ValueError(fam_name)


base=Path(sys.argv[1])
rng=random.Random(20261225)
xs=[rng.randint(-8,8) for _ in range(128)]
ys=[rng.randint(-8,8) for _ in range(128)]
ctx=[rng.randrange(16) for _ in xs]
families="TINY RARE BURST OFTEN GROWS BELL WIDE ONE_SIDE".split()
noise=[gen_a004_noise(f,random.Random(71000+i*100+s),xs,ctx) for i,f in enumerate(families) for s in range(10)]


r=random.Random(202602)
two=[]
for k in range(64):
    a=r.randint(420,670)
    g=r.randint(1000,1450)
    two.append([[a,g,g,a],[a,g,-g,a],[1200+k,0,0,-1150-k],[0,1024,-1024,0]][k%4])
r=random.Random(303030)
three=[]
for k in range(64):
    if k<16:
        g=r.randint(850,1350)
        m=[r.randint(500,800),g,0,0,r.randint(500,800),g,-g,0,r.randint(500,800)]
    elif k<48:
        a,b=(1,400) if k<32 else (-1,500)
        m=[a*r.randint(950,1400) if i==j else r.randint(-b,b) for i in range(3) for j in range(3)]
    else:m=[0,1024,0,0,0,1024,(-1 if k&1 else 1)*1024,0,0]
    three.append(m)
blob=bytes(a&255 for row in [xs,ys,ctx,*noise] for a in row)
blob+=b''.join(struct.pack('<h',a) for row in two+three for a in row)
if '--fixtures' in sys.argv:
    for run in ('run1','run2'):(base/run/'inputs.bin').write_bytes(blob)
    sys.exit(0)

def margins(m):
    s=1024
    if len(m)==4:
        a,b,c,d=m
        return [s*s+t*(a+d)*s+a*d-b*c for t in (-1,1)]+[s*s-a*d+b*c]
    a,b,c,d,e,f,g,h,i=m
    t=-a-e-i
    u=a*e+e*i+a*i-b*d-c*g-f*h
    v=c*e*g+b*d*i+a*f*h-a*e*i-b*f*g-c*d*h
    return [s**3+t*s*s+u*s+v,s**3-t*s*s+u*s-v,s**3-abs(v),s**6-v*v-abs(v*t*s*s-u*s**4)]

def govern(matrix):
    m=matrix.copy()
    n=2 if len(m)==4 else 3
    thresholds=[65536]*3 if n==2 else [2**26]*3+[2**56]
    rounds=0
    while any(a<b for a,b in zip(margins(m),thresholds)):
        diag=set(range(0,n*n,n+1))
        off=set(range(n*n))-diag
        if max(abs(m[i]) for i in diag)>=(896 if n==2 else 832): change=diag
        elif max(abs(m[i]) for i in off)>16: change=off
        else: change=diag|off
        for i in change:m[i]=(1 if m[i]>0 else -1)*(abs(m[i])//2)
        rounds+=1
    x=[512,256,-256][:n]
    for _ in range(200):
        x=[max(-2**24,min(2**24,sum(v*w for v,w in zip(m[i:i+n],x))//1024)) for i in range(0,n*n,n)]
    return [int(min(margins(matrix))>0),rounds,max(map(abs,x)),*m]

assert (base/'inputs.bin').read_bytes()==blob
out=json.loads((base/'homeo_law_run_raw.json').read_bytes())
assert out['matrices']==[govern(m) for m in two+three]
assert all(not stable and k>0 and final<=4 for stable,k,final,*_ in out['matrices'])
assert out['race']==[0,8] and out['return_wakes']==4 and out['warm_allocs']==0

def adaptive(relax):
    truth=[int(i>=150) for i in range(300)]
    obs=truth.copy()
    for t in (20,45,70,95,175,200,225,250):obs[t:t+3]=[1-truth[t]]*3
    last=-100
    current=prior=flips=good=calm=0
    h=peak=3
    for i,item in enumerate(obs):
        if item==current:
            calm+=1
            if relax and calm>=relax and h>3:h-=1;calm=0
        else:
            calm=0
            if i+1>=h and obs[i+1-h:i+1]==[item]*h:
                if relax and item==prior and i-last<=6:h=min(h+1,6)
                peak=max(peak,h)
                last=i
                flips+=1
                prior,current=current,item
        good+=current==truth[i]
    return [flips,good,peak]
assert out['adaptive']==[adaptive(k) for k in (0,40,64)]
assert [a[0] for a in out['adaptive']]==[17,5,3]
assert out['asym']==[26,2,222,235]

points=list(zip(xs,ys,ctx))
def ev(l,p):
    k,axis,a,b,m,c=l
    x=p[axis]
    if k==1:return m if a<=x<b else 0
    active=(x<b)==bool(a) if k==0 else (p[2]&a).bit_count()%2==b
    return m*x+c if active else 0
banks=[
 [[0,0,0,0,2,1],[0,0,0,0,1,2],[1,0,-2,3,3,0],[1,0,-2,3,4,0],[2,0,11,1,1,3],[2,0,11,1,2,4],[0,1,0,1,4,1],[0,1,0,1,-4,-1]],
 [[0,0,0,0,m,1] for m in (1,2,3,-1)]+[[0,1,0,0,2,1],[0,1,0,0,1,2],[0,1,0,0,-3,-3],[0,0,0,1,2,0],[1,0,-2,3,4,0],[1,0,-2,4,4,0],[2,0,11,1,1,1],[2,0,10,1,1,1]]]
for bank,result in zip(banks,out['folds'],strict=True):
    groups={}
    for *gate,m,b in bank:
        sums=groups.setdefault(tuple(gate),[0,0])
        sums[0]+=m
        sums[1]+=b
    assert result==[[*key,*v] for key,v in groups.items() if any(v)]
    for p in points:assert sum(ev(l,p) for l in bank)==sum(ev(l,p) for l in result)
assert out['parked_mass']==sum(10 for x in xs if x in (0,1))
assert out['spoof_utility']==-sum(abs(ev([0,1,0,0,-4,-3],p)) for p in points[1::2])
def wake(nz):
    changes=[]
    mass=0
    for i in range(1,128,2):
        p=ev([0,0,0,0,3,2],points[i])
        if p:
            changes.append(abs(nz[i])-abs(nz[i]-p))
            mass+=abs(p)
    ds=sum((v>0)-(v<0) for v in changes)
    return len(changes)>=8 and ds>0 and ds**2>=16*len(changes) and 4*sum(changes)>=mass and sum(changes)>2*sum(-v for v in changes if v<0)
assert sum(map(wake,noise))==out['false_wakes']==0
MASK=(1<<64)-1
def mix(h,x):
    z=h^(x&MASK)
    return ((z<<23)|(z>>41))*0x9e3779b97f4a7c15&MASK
phi=[0]*3
digest=0
for tick in range(1,401):
    for p in points[:32]:
        sent=40 if 7<=p[0]<9 else 0
        par=8*((p[2]&11).bit_count()%2)
        law=3*p[0]+2 if p[0]>=0 else 0
        if tick==120:
            for order in itertools.permutations(range(3)):
                e=par
                for j in order:
                    after=e-[sent,-law,par][j]
                    phi[j]+=abs(e)-abs(after)
                    e=after
        g=sent+par+law*(tick<120)+(3*p[1]+4)*(tick>=200 and p[1]>=0)
        e=-sent if tick%50 else 0
        digest=mix(mix(digest,g),e)
assert phi==out['poison_phi'] and phi[1]<0<=phi[2]
assert out['loop']==[8,1,1,digest]

raw=(base/'homeo_law_snapshot.bin').read_bytes()
assert hashlib.sha256(raw[:-32]).digest()==raw[-32:]
rows=list(struct.iter_unpack('<8Q',raw[:-32]))
root=0
for i,row in enumerate(rows,1):
    for j,v in enumerate(row):root=mix(root,v if j!=5 else 0)
    assert row[5]==root and row[4]==i
assert root==out['root'] and len(rows)==269
def race(protected):
    slots={'sentinel':0}
    hits=0
    for tick in range(1,401):
        key='sentinel' if tick%50==0 else tick
        hits+=int(key=='sentinel' and key in slots)
        if len(slots)==4 and key not in slots:
            candidates=[x for x in slots if x!='sentinel' or not protected]
            del slots[min(candidates,key=slots.get)]
        slots[key]=tick
    return hits
assert [race(False),race(True)]==[r[1] for r in rows[128:130]]==out['race']
assert [rows[i][6]&65535 for i in (132,133,134,141,142,157,158)]==[521,520,256,262,522,780,263]
assert rows[141][:2]==(4+(4<<16),2)
assert rows[157][0]==4+(2<<16)
assert rows[158][3]==out['spoof_utility']&MASK
sequence=[]
current=0
for tick in range(300):
    truth=(tick//60)%3
    seen=(truth+int(tick%30 in (14,15)))%3
    if tick==0 or seen!=last:run=0
    last=seen
    run+=1
    if seen!=current and run>=3:
        sequence.extend([(3,current),(4,seen)])
        assert seen==truth
        current=seen
assert sequence==[(r[6]&255,r[0]) for r in rows[147:155]]
for row,(_,steps,_,*matrix) in zip(rows,out['matrices']):
    state=0
    for v in matrix:state=mix(state,v)
    assert state==row[0] and row[1]==steps and row[6]&255==13
wd=[r for r in rows if (r[6]>>24)&255==2]
expected=[]
healthy=[(2*x+1 if x>=0 else 0)+6*((c&11).bit_count()%2) for x,_,c in points]
for y,g,e in out['wd']:
    assert y==healthy[0]
    drift=max(abs(g-healthy[0]),abs(g+e-y))
    expected.append((523 if drift else 256,drift))
assert expected==[(256,0),(523,1),(523,1),(523,1)]==[(r[6]&65535,r[2]) for r in wd]
active=[True]*3
history=0
for t in range(100):
    active[t%3]=not active[t%3]
    for (x,y,c),goal in zip(points,healthy):
        g=sum(a for a,on in zip([2*x+1 if x>=0 else 0,6*((c&11).bit_count()%2),-4*y-3 if y>=0 else 0],active) if on)
        history=mix(mix(history,g),goal-g)
assert out['mutation_digest']==history
assert sum(out['cache'])==400 and out['cache'][0]>350
print(json.dumps(dict(records=len(rows),matrices=128,noise=80,loop_ticks=400,phi=phi,mismatches=0)))



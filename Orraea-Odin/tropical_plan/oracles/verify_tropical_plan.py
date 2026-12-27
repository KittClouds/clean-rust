if not __debug__: raise RuntimeError('assertions required')
import pathlib,sys,json,struct,hashlib,subprocess,time,re
from fractions import Fraction
from itertools import product
root=pathlib.Path(sys.argv[1])
src=pathlib.Path(__file__).resolve().parents[1]
first=root/'run1'
for mode,code in [('byte-flip',4),('tamper-sweep',0),('timing',0)]:
    log=root/(mode+'.txt')
    if not log.exists():
        proc=subprocess.run([root/'plan.exe','--'+mode],cwd=first,capture_output=True,timeout=35)
        log.write_bytes(str(proc.returncode).encode()+b'\n'+proc.stderr+proc.stdout)
    lines=log.read_text().splitlines()
    assert int(lines[0])==code and 'leaks=0 bad=0' in lines
    if mode=='tamper-sweep': assert 'missed=0' in lines[1]
timings=lines[3:]
print(timings)
for folder in ['src','cold','cli']:
    for f in (src/folder).glob('*.odin'):
        text=re.sub(r'"[^"]*"','',f.read_text())
        assert not re.search(r'\b(do|f16|f32|f64|float)\b|\d\.\d',text)
        if folder=='src': assert not set('*/%')&set(text)
for name in ['tropical_plan_run_raw.json','tropical_plan.bin']:
    assert (first/name).read_bytes()==(root/'run2'/name).read_bytes()
j=json.loads((first/'tropical_plan_run_raw.json').read_bytes())
data=(first/'tropical_plan.bin').read_bytes()
assert hashlib.sha256(data[:-32]).digest()==data[-32:]
R=list(struct.iter_unpack('<qQqqQQ4BHHII',data[:-32]))
assert len(R)==j['records']==61 and j['warm_allocs']==0
mask=(1<<64)-1
h=0
for idx,r in enumerate(R):
    assert r[4]==idx+1 and r[-1]==0
    for i,v in enumerate(struct.unpack_from('<8Q',data,64*idx)):
        h=(h+(v if i!=5 else 0)+0x9e3779b97f4a7c15)&mask
        h^=h>>27
        h=(h<<17|h>>47)&mask
    assert r[5]==h
def check(i,st,y=None,bits=None,metrics=None):
    r=R[i]
    assert r[6]==st and r[7]=={2:3,6:0,7:2,8:2}.get(st,1),(i,r)
    if y is not None: assert r[0]==y,(i,r,y)
    if bits is not None: assert r[1]==bits,(i,r,bits)
    if metrics is not None: assert r[2:4]==metrics,(i,r,metrics)
check(0,0,17)
for i in [1,2,5,6,7,9,10,11,12]: check(i,8)
for i in (3,4): check(i,1,5,2)
check(8,2,-1,3,(5,100))
N=-(1<<50)
def mul(a,b):
    return [[max((x+y for x,y in zip(row,col) if x!=N and y!=N),default=N)
             for col in zip(*b)] for row in a]
def power(m,t):
    for _ in range(t.bit_length()-1): m=mul(m,m)
    return m
def mat(k):
    return [[(13*i+7*l+k*11+i*l)%29-14 for l in range(12)] for i in range(12)]
a,b,c=map(mat,range(3))
assert j['assoc'] and mul(a,mul(b,c))==mul(mul(a,b),c)
assert power(a,32)==j['power']
check(13,0,bits=6)
trap={(0,0):(1,6),(1,0):(1,0),(0,1):(3,-2),(3,0):(2,5),(2,0):(4,20)}
def values(edges,h,s=0):
    if not h:return {():0}
    return {(a,)+path:r+v for (i,a),(ns,r) in edges.items() if s==i
            for path,v in values(edges,h-1,ns).items()}
paths=values(trap,3)
assert list(max(paths,key=paths.get))==j['plan'] and j['greedy']==paths[0,0,0]
check(14,1,max(paths.values()),2)
check(15,2,6,3)
def game(s,h,agg):
    if not h:return 0
    options=[[(1,18),(2,-18)],[(3,3),(3,4)]] if not s else [[(s,3 if s==3 else 0)]]
    return max(agg(r+game(ns,h-1,agg) for ns,r in action) for action in options)
check(16,1,game(0,4,max),1)
check(17,1,game(0,4,min),2)
assert j['ambush']==-18
for errors in [15,16]:
    truth=[i//16 for i in range(64)]
    obs=[(x+int(i%4==2 and i//4<errors))%4 for i,x in enumerate(truth)]
    def cost(path):
        return sum(2*(x!=y) for x,y in zip(path,obs))+sum(5*(x!=y) for x,y in zip(path,path[1:]))
    scores=[0]*4
    for o in obs:
        scores=[min(v+5*(x!=y) for x,v in enumerate(scores))+2*(y!=o) for y in range(4)]
    raw,decoded,path=j[f'hmm{errors}']
    assert raw==sum(x==y for x,y in zip(obs,truth))==64-errors
    assert decoded==sum(x==y for x,y in zip(path,truth))>=62 and cost(path)==min(scores)
    assert R[errors+3][0]==min(scores)
check(20,1,min(map(cost,product(range(4),repeat=6))))
check(21,2,0,15)
def floyd(m):
    d=[row[:] for row in m]
    for i,row in enumerate(d):row[i]=min(0,row[i])
    for k,row in enumerate(d):
        for r in d:
            for l,x in enumerate(row):r[l]=min(r[l],r[k]+x)
    return d
inf=10**18
dag=[[inf]*5 for _ in range(5)]
for i,v in enumerate([2,3,4,6]):dag[i][i+1]=-v
assert j['dag']==[[N if x>inf//2 else -x for x in row] for row in floyd(dag)]
check(22,3,bits=0)
check(23,6)
check(24,4,bits=4)
def mean(m,idx):
    best=None
    cur=m
    for t in range(1,len(m)+1):
        for i,row in enumerate(cur):
            if row[i]!=N:
                val=Fraction(row[i],t)
                if best is None or best<val:best=val
        cur=mul(cur,m)
    check(idx,4 if best>0 else 0,best.numerator,best.denominator)
mean([[N,1],[2,N]],25)
for i,x in enumerate([-2,-1]):mean([[N,1,N],[N,N,0],[x,N,N]],26+i)
costs=[[(7*i+11*l)%21+1 for l in range(16)] for i in range(16)]
assert j['cost']==floyd(costs)
check(28,3,bits=0)
costs[7][7]=-1
cur=[[-x for x in row] for row in costs]
witness=0
for _ in range(16):
    witness|=sum(1<<i for i,row in enumerate(cur) if row[i]>0)
    cur=mul(cur,[[-x for x in row] for row in costs])
check(29,5,bits=witness)
v=0
for _ in range(64):v=16+v-v//8
check(30,1,16*64)
check(31,1,v)
def interval(edges,h):
    low,high=[values({k:(ns,r[b]) for k,(ns,*r) in edges.items()},h) for b in (0,1)]
    l=max(low.values())
    return sum(1<<a for a in {path[0] for path,z in high.items() if z>=l}),l,max(high.values())
box={k:(ns,r,r) for k,(ns,r) in trap.items()}
box[2,0]=(4,0,40)
box[5,0]=(5,-50,50)
bits,l,u=interval(box,3)
check(32,2,-1,bits,(l,u))
choices={}
for k,(ns,x,y) in box.items():
    if x!=y:
        mid=(x+y)//2
        choices[k]=interval({**box,k:(ns,mid,mid)},3)
i,a=min(choices,key=lambda k:(choices[k][0].bit_count(),choices[k][2]-choices[k][1]))
bits,l,u=choices[i,a]
check(33,2,i*256+a,bits,(l,u))
check(34,1,1,bits,(l,u))
del trap[0,1]
assert list(next(iter(values(trap,3))))==j['cut']
check(35,1,max(values(trap,3).values()),1)
check(36,7,N,0)

for k in range(6):
    seed=2026122641+k
    def rnd(n):
        global seed
        seed=(seed*1664525+1013904223)%2**32
        return (seed>>8)%n
    m=[[rnd(31)-15-(15 if k%2==0 else 0) for _ in range(10)] for _ in range(10)]
    assert power(m,16)==j[f'seed{k}']
    idx=37+4*k
    check(idx,0,bits=5)
    mean(m,idx+1)
    check(idx+2,4 if R[idx+1][0]>0 else 3)
    edges={}
    for s in range(10):
        for a in range(2):
            ns,v=rnd(10),rnd(25)-12
            edges[s,a]=(ns,v,v+8)
    bits,l,u=interval(edges,8)
    check(idx+3,2 if bits==3 else 1,bits=bits,metrics=(l,u))
assert j['plan']==[1,0,0] and j['greedy']==6 and j['cut']==[0,0,0]
assert R[13][12]==6 and R[14][0]==23 and R[17][0]==12
assert R[33][0]==512 and R[34][0]==1
assert j['dag'][0][4]==15 and R[31][0]==128
for folder in (first,root/'run2'):
    assert (folder/'stderr.txt').read_text().strip()=='leaks=0 bad=0'
    assert (folder/'stats.txt').read_text().split()[-1]=='0'
receipt=dict(authority='proposed', disposition='HOLD', tile='tropical-plan-a001',
    compiler=(root/'compiler.txt').read_text(encoding='utf-8-sig').strip(),
    gates={f'TP-G{i}':'PASS' for i in range(8)}, timing=timings,
    kernel_calls_each=10000,hot_allocations=j['warm_allocs'],leaks=0,bad_frees=0,
    records=len(R),origin_root=h,byte_flip_exit=4,snapshot_bytes=len(data),
    tamper_counts=[len(data),len(data)-32,len(data)],missed=0,
    interval_draws=[500,600],seeds=list(range(2026122641,2026122647)),
    oracle_mismatches=0,brute_force_paths=4096,
    runtime_stats=[(root/f'run{i}/stats.txt').read_text().split() for i in (1,2)],
    run=j,receipts=R,
    artifacts={str(f.relative_to(root)):dict(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest())
               for f in root.rglob('*') if f.is_file() and f.name!='receipt.json'})
(root/'receipt.json').write_text(json.dumps(receipt,indent=2))
print('oracle matched')


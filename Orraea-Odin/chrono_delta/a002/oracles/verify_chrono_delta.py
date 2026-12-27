"""Deterministic fixture producer and separate unbounded-integer reference."""
import array, hashlib, json, random, struct, sys
from pathlib import Path
MASK=(1<<64)-1
def mix(h,x):
    z=(h^x)&MASK
    return (((z<<23)|(z>>41))*0x9e3779b97f4a7c15)&MASK
def fold(h,*values):
    for x in values:h=mix(h,x)
    return h

families='TINY RARE BURST OFTEN GROWS BELL WIDE ONE_SIDE'.split()
def noise(f,r,x,ctx):
    if f==0:return r.randint(-1,1)
    if f==1:return r.choice([-50,50]) if not r.randrange(10) else 0
    if f==2:return r.choice([-25,25]) if ctx<4 else r.randint(-1,1)
    if f==3:return r.choice([-50,50]) if r.randrange(10)<3 else 0
    if f==4:return r.randint(-abs(x),abs(x))
    if f==5:return sum(r.randint(-2,2) for _ in range(4))
    if f==6:return r.randint(-8,8)
    return 50 if not r.randrange(5) else r.randint(-2,2)

def fixtures():
    r=random.Random(2026122630)
    tokens=[(r.randint(-100,100),r.randint(0,512),r.randrange(5),r.randrange(4),r.randint(2,8),r.randint(-30,30),r.randint(-30,30)) for _ in range(1024)]
    cases=[]
    for i in range(7):
        rng=random.Random(2026122630+i)
        n=512 if i==0 else 128
        scan=[(rng.randrange(4),rng.randint(-100,100),rng.randint(-100,100)) for _ in range(n)]
        boxes=[(rng.randint(-10,-1),rng.randint(1,10),rng.randint(0,512),rng.randrange(5)) for _ in range(16)]
        paths=[[rng.randint(-4,4)]+[rng.randint(a,b) for a,b,_,_ in boxes] for _ in range(200 if not i else 50)]
        cases.append((scan,boxes,paths))
    trials=[]
    for t in range(80):
        rng=random.Random(40000+t)
        rows=[]
        for _ in range(100):
            x,ctx=rng.randint(-8,8),rng.randrange(16)
            rows.append([noise(t//10,rng,x,ctx) for _ in range(4)])
        trials.append(rows)
    storm=[]
    for _ in range(2):
        indices=set(r.sample(range(200),40))
        storm.append([[r.choice([-50,50]) if i in indices else 0 for _ in range(4)] for i in range(200)])
    return tokens,cases,trials,storm

def binary(data):
    tokens,cases,trials,storm=data
    rows=tokens+[row for case in cases for group in case for row in group]+[row for seq in trials+storm for row in seq]
    buf=array.array('i',(v for row in rows for v in row))
    assert sys.byteorder=='little' and buf.itemsize==4
    return buf.tobytes()

def trap(state,u,d,l):
    h,rd,ri,prev=state
    dec,rd=divmod(h*d+rd,1024)
    value,ri=divmod((4-l)*prev+l*u+ri,4)
    return (h-dec+value,rd,ri,u),dec,value

def rot(z,q):
    x,y=z
    return [(x,y),(-y,x),(-x,-y),(y,-x)][q%4]
def near(x,p):
    return (-1 if x<0 else 1)*((abs(x)+2**(p-1))//2**p)
def lift(x,y,p,sign):
    x-=sign*near(y,p)
    y+=sign*(near(x,p-1)-near(x,3*p-1)+near(x,5*p-1))
    x-=sign*near(y,p)
    return x,y
def step(z,t,reverse=False):
    u,d,lam,q,p,a,b=t
    if reverse:
        z=(z[0]-a,z[1]-b)
        if lam:z=lift(*z,p,-1)
        return rot(z,-q)
    z=rot(z,q)
    if lam:z=lift(*z,p,1)
    return z[0]+a,z[1]+b

def compose(a,b):
    x,y=rot(a[1:],b[0])
    return ((a[0]+b[0])%4,x+b[1],y+b[2])
def scan(xs):
    # Recursive pair contraction and expansion independently checks all tree prefixes.
    if len(xs)==1:return xs
    prefix=scan([compose(x,y) for x,y in zip(xs[::2],xs[1::2])])
    out=[]
    for i,x in enumerate(xs[::2]):
        out.extend((compose(prefix[i-1],x) if i else x,prefix[i]))
    return out

def walsh(i):
    return [(-1)**((i&j).bit_count()) for j in range(16)]
def value(i):
    return [10+i,20-i,3*i+1,-i-7]
def read(m,k):
    return [sum(a*b for a,b in zip(row,k))//16 for row in m]
def update(m,key,v,add=False):
    delta=v if add else [a-b for a,b in zip(v,read(m,key))]
    for i,row in enumerate(m):
        for j,w in enumerate(key):row[j]+=delta[i]*w
    return delta
def blank():return [[0]*16 for _ in range(4)]
def matrix_hash(re,im):
    h=mix(4,4)
    for a,b in zip(re,im):
        for x,y in zip(a,b):h=fold(h,x,y)
    return h
def batch(t):
    return [((4*t+j)%16,[v+7*t for v in value((4*t+j)%16)]) for j in range(4)]
def matrix(tokens):
    re,im=blank(),blank()
    log=[]
    h=0
    for t in range(128):
        for i in range(4):
            for j in range(16):
                re[i][j],im[i][j]=step((re[i][j],im[i][j]),tokens[t])
        ds=[(walsh(k),update(re,walsh(k),v)) for k,v in batch(t)]
        h=mix(h,matrix_hash(re,im))
        log.append(ds)
    for t in reversed(range(128)):
        for key,d in log[t]:update(re,key,[-v for v in d],True)
        for i in range(4):
            for j in range(16):
                re[i][j],im[i][j]=step((re[i][j],im[i][j]),tokens[t],True)
    assert re==im==blank()
    return h

def cryo(rows,edit=False):
    crystal=value(3)
    votes=melts=h=0
    pending=None
    target=[150,-160,170,-180] if edit else value(3)
    for delta in rows:
        x=[a+b for a,b in zip(target,delta)]
        if x==crystal:votes=0
        elif votes==0:pending=x;votes=1
        elif pending==x:votes+=1
        else:votes-=1
        status=2
        if votes==4:
            votes=0;melts+=1;crystal=x;status=1
        h=fold(h,status,votes,*crystal)
    return h,melts,crystal==target


def verify(root,data):
    tokens,cases,trials,storm=data
    assert binary(data)==(root/'inputs.bin').read_bytes()
    rows=json.loads((root/'chrono_delta_run_raw.json').read_text())
    snap=(root/'chrono_delta_snapshot.bin').read_bytes()
    assert len(snap)==64*len(rows)+32 and hashlib.sha256(snap[:-32]).digest()==snap[-32:]
    last=0
    for i,row in enumerate(rows):
        fields=struct.unpack_from('<QQqqQQBBBBHHII',snap,i*64)
        assert [fields[8],fields[6],*fields[:4]]==row and fields[4]==i+1
        words=list(struct.unpack_from('<8Q',snap,i*64))
        words[5]=0
        for word in words:last=mix(last,word)
        assert last==fields[5]
        assert fields[7]==[1,1,1,1,3,3,3,3,2][row[1]]
    it=iter(rows)
    def check(org,st=0,v=0,aux=0,a=0,b=0):
        expected=[org,st,v,aux,a,b]
        r=next(it)
        assert r==expected,(r,expected)
    re,im=blank(),blank()
    update(re,walsh(0),[10]*4)
    check(3,0,matrix_hash(re,im),1)
    for org,code in [(3,6),(3,7),(3,8),(0,8),(0,8),(1,8),(7,8)]:check(org,code)
    state=(5,0,0,0)
    h=D=I=0
    for u,d,l,*_ in tokens:
        D+=state[0]*d
        I+=(4-l)*state[3]+l*u
        state,dec,val=trap(state,u,d,l)
        D-=1024*dec
        I-=4*val
        h=fold(h,state[0],state[1]*4+state[2])
    assert D==state[1] and I==state[2]
    check(0,0,h,1024)
    state=(5,0,0,0)
    for _ in range(256):state=trap(state,0,64,4)[0]
    check(0,0,256,0,5,state[0])
    z=(10000,-7000)
    h=0
    for t in tokens[:1000]:
        z=step(z,t)
        h=mix(h,mix(*z))
    for t in tokens[:1000][::-1]:z=step(z,t,True)
    assert z==(10000,-7000)
    check(1,0,h,1000)
    bits=[t[3]&1 for t in tokens]
    parity=scan([(2*b,0,0) for b in bits[:512]])
    assert all(v[0]==2*(sum(bits[:i+1])%2) for i,v in enumerate(parity))
    check(1,0,1024,512,512)
    for xs,boxes,paths in cases:
        seq=scan(xs)
        h=0
        acc=(0,0,0)
        for x,v in zip(xs,seq):
            acc=compose(acc,x)
            assert v==acc
            h=fold(h,*v)
        check(2,0,h,len(xs).bit_length()-1,*seq[-1][1:])
        low,high,pl,ph=-4,4,0,0
        ranges=[]
        for i,(l,u,d,lam) in enumerate(boxes):
            low=low-(low*d+(1023 if i else 0))//1024+((4-lam)*pl+lam*l)//4
            high=high-(high*d)//1024+((4-lam)*ph+lam*u+(3 if i else 0))//4
            ranges.append((low,high))
            pl,ph=l,u
        for threshold in (10000,0):
            hits=sum(l<threshold<=u for l,u in ranges)
            check(7,4 if hits else 0,16,hits,low,high)
        h=fold(0,*(x for pair in ranges for x in pair))
        for path in paths:
            state=(path[0],0,0,0)
            for x,(l,u,d,lam),(lo,hi) in zip(path[1:],boxes,ranges):
                assert l<=x<=u
                state=trap(state,x,d,lam)[0]
                assert lo<=state[0]<=hi
                h=mix(h,state[0])
        check(7,0,h,len(paths))
    re,im,add=blank(),blank(),blank()
    truth={}
    for t in range(6):
        for k,v in batch(t):
            truth[k]=v
            update(re,walsh(k),v)
            update(add,walsh(k),v,True)
        check(3,0,matrix_hash(re,im))
    a=sum(read(add,walsh(k))==v for k,v in truth.items())
    b=sum(read(re,walsh(k))==v for k,v in truth.items())
    assert (a,b)==(8,16)
    check(3,0,16,4,a,b)
    update(re,[-1]+[1]*15,list(range(1000,1004)))
    damaged=sum(read(re,walsh(k))!=v for k,v in truth.items())
    assert damaged>0
    check(3,5,matrix_hash(re,im),damaged)
    check(4,0,matrix(tokens),128,0,128)
    check(5,0,sum(any(row) for row in storm[0]),200)
    def verify_cryo(seq,edit):
        h,m,ok=cryo(seq,edit)
        assert ok and m==int(edit)
        check(5,0,h,m,int(ok),len(seq))
    verify_cryo(storm[0],False)
    verify_cryo(storm[1],True)
    for seq in trials:verify_cryo(seq,False)
    early=[]
    for i in range(8):
        prefix=trials[i*10][:20]+[[0]*4]*4
        h,m,ok=cryo(prefix,True)
        early.append(int(ok))
        check(5,0,h,m,int(ok),24)
        verify_cryo(prefix+[[0]*4]*2,True)
    verify_cryo([[0]*4]*4,True)
    def trunc(v,q):return (-1 if v<0 else 1)*(abs(v)//q)
    for i in range(64):
        a=(1024+(i%8)*97)*(-1 if i&1 else 1)
        b=(i//8)*151*(-1 if i&2 else 1)
        count=0
        while min((1024-a)**2+b*b,(1024+a)**2+b*b,1024**2-a*a-b*b)<65536:
            a,b=trunc(a,2),trunc(b,2)
            count+=1
        x,y=8192,-6144
        for _ in range(200):x,y=trunc(a*x-b*y,1024),trunc(b*x+a*y,1024)
        assert (x,y)==(0,0)
        check(6,3,((a&0xffffffff)<<32)|(b&0xffffffff),count,a,b)
    assert next(it,None) is None
    print(json.dumps(dict(records=len(rows),mismatches=0,seed_range=[2026122631,2026122636],
        conservation_steps=len(tokens),conservation_drift=[0,0],lift_rewind=1000,scan_prefixes=sum(len(c[0]) for c in cases),
        interval_paths=sum(len(c[2]) for c in cases),additive_recall=8,delta_recall=16,
        damaged_by_17=damaged,rewound_entries=128,logged_i64_per_step=16,
        false_melts=0,noise_trials=80,families=families,edits=8,edits_at_four=early,spoof_welded=True,schur_zero=64)))
if __name__=='__main__':
    root=Path(sys.argv[1])
    data=fixtures()
    if '--fixtures' in sys.argv:
        buf=binary(data)
        for run in ('run1','run2'):(root/run/'inputs.bin').write_bytes(buf)
    else:verify(root,data)



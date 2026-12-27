"""Development oracle. World and adjudication stay outside the observer."""
import ctypes as c
import json, random, itertools, hashlib
from pathlib import Path
dll=Path('C:/orraea-odin-target/pentad-noetica-locks23-a001/eye-v3.dll')
eye=c.CDLL(str(dll))
I=c.c_int32
V=c.POINTER(I)
A=c.c_int64
for name,args,ret in [('frame',[V],I),('select_probe',[c.POINTER(A),I],I),('objective',[A]*3,A),('pulse',[A]*9,A),
                      ('spectrum',[V,V,I,V],I),('infer',[I]*6+[V]*3,I)]:
    f=getattr(eye,name)
    f.argtypes=args
    f.restype=ret
def array(xs):return (I*len(xs))(*xs)
def bit(x,m):return (x&m).bit_count()%2
report={'dll':hashlib.sha256(dll.read_bytes()).hexdigest(),'sealed':False}
def test_spectrum(pairs):
    masks,bias=zip(*pairs)
    h=len(pairs)
    out=(I*521)()
    size=eye.spectrum(array(masks),array(bias),h,out)
    assert size>0 and size+8192+4*(521+2*h)<=65536
    direct=[]
    for x in range(256):
        u=sum(bit(x,m)^b for m,b in pairs)
        direct.append(4*u*(h-u))
    assert direct==out[9:265]==out[265:]
    a,k,updates,work,scan,addr,best,fallback,terms=out[:9]
    assert direct[addr]==max(direct)==best
    # Separate diagnostic transform. No transformed data goes into native selection.
    walsh=[sum((-1)**bit(x,m)*y for x,y in enumerate(direct)) for m in range(256)]
    if not fallback:assert sum(y!=0 for y in walsh[1:])==terms
    return dict(H=h,A=a,peak_nonDC=k,pairs=updates,compact_and_dc=work,scan=scan,
        fallback=fallback,addr=addr,best=best,terms_nonDC=sum(y!=0 for y in walsh[1:]),
        LH=256*(h+1),LA=h+256+256*(a+1),candidate=h+256+updates+work+scan,
        court_bytes=size)
report['spectra']=[test_spectrum(p) for p in [
    [(0,0),(0,1)],[(0,0),(5,1)]*64,[(i,0) for i in range(16)],
    [(i,0) for i in range(256)]]]
draws=[]
for seed in range(64):
    rng=random.Random(seed)
    m=rng.randrange(1,256)
    b=rng.randrange(2)
    def split(x):return bit(x,m)^b
    n=1
    while not split(rng.randrange(256)):n+=1
    draws.append(n)
    origin=split(0)
    recovered=sum((split(1<<j)^origin)<<j for j in range(8))
    assert (recovered,origin)==(m,b)
    assert eye.frame(array([origin]+[split(1<<j) for j in range(8)]))==m+256*b
report['unknown']=dict(random_draws=draws,frame_draws=64*9)
# A hidden spike is a point oracle, not an affine court.
hits=[]
for seed in range(64):
    rng=random.Random(1000+seed)
    hidden=rng.randrange(256)
    n=1
    while rng.randrange(256)!=hidden:n+=1
    hits.append(n)
    assert all(4*(-1)**bit(hidden,k)!=0 for k in range(256))
report['spike_random_draws']=hits
for h in (2,4,64,1024):
    for price in (0,127,128,129,1<<40):
        assert eye.objective(h,h//2,price)==h*h*(256-2*price)
assert eye.objective(2,1,(1<<40)+1)==-(1<<63)
assert eye.pulse(2,1,1,2,1,0,1,127,0)==-4
checks=0
for l,b,r,t in itertools.product(range(1,9),range(1,10),range(5),range(1,9)):
    got=eye.pulse(2,1,l,b,r,0,t,1,0)
    assert got==(l if l<b and l<=t*r else -2)
    checks+=1
report['threshold_cases']=checks
def physics(amps,b,r):
    z=peak=cum=0
    for a in amps:
        peak=max(peak,z+a)
        z=max(0,z+a-r)
        cum+=z
    return dict(amps=amps,peak_w=peak,cum_z=cum,terminal_z_T=z,damage_p=peak>=b)
def pacing(l,b,mode):
    z=0
    amps=[]
    read=0
    for t in range(32,0,-1):
        a=0
        if read<6:
            a=max(0,eye.pulse(2,1,l,b,1,z,t,1,mode))
            opts=[]
            for u in range(1,l+1):
                if mode==2 and u!=l:continue
                if not l<=z+u<b:continue
                path=[max(0,z+u-j) for j in range(1,t+1)]
                if not path[-1]:opts.append((1024-8*(u+sum(path)),-u))
            assert a==-max([(0,0)]+opts)[1]
            read+=int(z+a>=l)
        amps.append(a)
        z=max(0,z+a-1)
        if read==6 and not z:break
    p=physics(amps,b,1)
    assert read==6 and not p['damage_p'] and not z
    return p
report['pace']=[dict(L=l,B=b,warm=pacing(l,b,1),fixed=pacing(l,b,2),
         unsafe_counterfactual=physics([l]*6,b,1)) for l,b in [(2,3),(3,5)]]
def court(bits,rows,answers,target,extra=(),allowed=0,jitter=0):
    out=(I*2)()
    status=eye.infer(bits,len(rows),allowed,len(extra),target,jitter,array(rows+list(extra)),array(answers),out)
    possible=[x for x in range(1<<bits) if sum(bit(x,m)!=o for m,o in zip(rows,answers))<=jitter]
    values={x&target for x in possible}
    visible=[len({bit(x,m) for x in possible})>1 for m in extra]
    expect=3 if not values else 0 if len(values)==1 else 5 if any(visible[:allowed]) else 2 if any(visible) else 1
    assert status==expect and out[0]==len(possible)
    assert out[1]==(next(iter(values)) if expect==0 else -1)
    return status,out[1]
def measure(x,rows,limits):
    public=[];obs=[];amps=[];blocked=[]
    for row,l in zip(rows,limits):
        a=eye.pulse(2,1,l,4,1,0,4,1,0)
        if a<0:
            blocked.append(row)
            continue
        amps.extend([a,0,0,0])
        public.append(row)
        obs.append(bit(x,row))
    p=physics(amps,4,1)
    assert not p['damage_p'] and not p['terminal_z_T']
    return public,obs,blocked,p
report['orientation']=[]
for limits in [[2],[2,2],[2,4]]:
    for x in range(4):
        rows,obs,blocked,p=measure(x,[3,2],limits)
        status,result=court(2,rows,obs,1,blocked)
        if status==0:assert result==x&1
        report['orientation'].append([limits,x,status,result,p])
report['interior']=[]
for M in [[1,3,6,12],[1,3,6]]:
    for target in [7,15]:
        floor=all(not(x&target) for x in range(16) if not any(bit(x,m) for m in M))
        for x in range(16):
            rows,obs,blocked,p=measure(x,M,[2]*len(M))
            status,result=court(4,rows,obs,target)
            assert (status==0)==floor
            if floor:assert result==x&target
        report['interior'].append([M,target,floor,p])
assert court(1,[1]*4,[0,1,0,1],1,jitter=1)[0]==3
assert court(1,[1],[0],1,[1],1,jitter=1)[0]==5
for x in range(2):
    for wrong in range(3):
        assert court(1,[1]*3,[x^(i==wrong) for i in range(3)],1,jitter=1)==(0,x)
report['jitter']='six single errors recovered; 2:2 outside error ball refuted'
def choose(menu):
    flat=list(itertools.chain.from_iterable(menu))
    actual=eye.select_probe((A*len(flat))(*flat),len(menu))
    safe=[]
    for i,(h,u,l,b,r,t,a,cost,opaque) in enumerate(menu):
        p=physics([a]+[0]*(t-1),b,r)
        if opaque or not 0<u<h or a<l or p['damage_p'] or p['terminal_z_T']:continue
        safe.append((256*(h*h-(h-2*u)**2)-2*h*h*(cost+p['peak_w']),-i))
    want=-2 if not safe else -4 if max(safe)[0]<=0 else -max(safe)[1]
    assert actual==want
    return actual
rng=random.Random(718)
for _ in range(1000):
    h=rng.randint(2,1024)
    choose([(h,rng.randint(0,h),rng.randint(1,6),rng.randint(1,10),rng.randrange(4),
             rng.randint(1,6),rng.randrange(10),rng.randrange(140),rng.choice([0,0,-1])) for i in range(12)])
report['menus']=1000
assert choose([(2,1,1,2,1,1,1,127,0)])==-4
assert choose([(2,1,1,2,1,1,1,0,-1)])==-2
def tomography(x,policy,seed):
    rows=[]; obs=[]; amps=[]
    menu=[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15]
    rand=random.Random(seed)
    for _ in range(15):
        live=[v for v in range(16) if all(bit(v,m)==o for m,o in zip(rows,obs))]
        if len(live)==1:break
        counts=[sum(bit(v,m) for v in live) for m in menu]
        if policy=='native':
            j=choose([(len(live),u,2,4,1,4,2,2,0) for u in counts])
            assert j>=0
        elif policy=='greedy':j=max(range(len(menu)),key=lambda i:counts[i]*(len(live)-counts[i]))
        elif policy=='rank':j=next(i for i,u in enumerate(counts) if 0<u<len(live))
        elif policy=='random':j=rand.randrange(len(menu))
        else:j=0
        m=menu.pop(j)
        rows.append(m);obs.append(bit(x,m));amps.extend([2,0,0,0])
    assert court(4,rows,obs,15)==(0,x)
    p=physics(amps,4,1)
    assert not p['damage_p'] and not p['terminal_z_T']
    return len(rows),p
report['tomography']={name:[tomography(x,name,x) for x in range(16)] for name in
                       ['native','greedy','rank','random','fixed_safe']}
# Related tissues: public promise of shared orientation, or no promise.
# Bit 0 old signal, bit 1 old orientation, bit 2 fresh signal, bit 3 new orientation.
report['transfer']=[]
for shared in [True,False]:
    for x in range(8 if shared else 16):
        old,observed,_,p=measure(x,[3,2],[2,2])
        new,answer,_,q=measure(x,[6 if shared else 12],[2])
        status,result=court(3 if shared else 4,old+new,observed+answer,4)
        assert (status,result)==((0,x&4) if shared else (1,-1))
        report['transfer'].append([shared,x,status,result,p,q])
report['status_codes']=['IDENTIFIED','EQUIVALENT','IMPOSSIBLE_UNDER_SCAR','REFUTED','ECONOMICALLY_DECLINED','UNRESOLVED_BUDGET']
print(json.dumps(report,separators=(',',':')))

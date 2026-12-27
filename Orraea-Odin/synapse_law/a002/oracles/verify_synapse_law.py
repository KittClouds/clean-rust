"""Scalar integer oracle. Fixtures contain observations only."""
import array, hashlib, json, random, struct, sys
from pathlib import Path

MASK=(1<<64)-1
def mix(h,v):
    z=h^(v&MASK)
    return (((z<<23)|(z>>41))*0x9e3779b97f4a7c15)&MASK

def digest(v):
    h=0
    for x in v:h=mix(h,x)
    return h

def dot(x,y):return sum(a*b for a,b in zip(x,y))
def limits(w,l,h):
    return (sum(min(a*b,a*c) for a,b,c in zip(w,l,h)),
            sum(max(a*b,a*c) for a,b,c in zip(w,l,h)))

P=[(2,1,0,0),(1,-1,0,0),(1,1,0,0),(1,0,0,0),(0,1,0,0)]
V=[P[0],(0,0,0,0),(0,0,1,-1)]
def truth(k,x):
    a,b,c,d=x
    if k==0:return 3*(2*a+b)+32 if 2*a+b>=3 else 0
    if k==1:return 32 if -3<=a-b<4 else 0
    if k==2:return 3*(c-d)+1 if a+b>=2 else 0
    if k==3:return 64*((a>=0)^(b>=0))
    return 64*((a>=3)^(b>=-3))

def noise(f,r,x):
    if f==0:return r.randint(-1,1)
    if f==1:return r.choice([-50,50]) if r.randrange(10)==0 else 0
    if f==2:return r.choice([-25,25]) if x[3]&15<4 else r.randint(-1,1)
    if f==3:return r.randint(-abs(x[0]),abs(x[0]))
    if f==4:return sum(r.randint(-2,2) for _ in range(4))
    if f==5:return r.choice([-50,50]) if r.randrange(10)<3 else 0
    if f==6:return r.randint(-8,8)
    return 50 if not r.randrange(5) else r.randint(-2,2)

def fixtures():
    r=random.Random(2026122600)
    def rows(n,d,a,b):return [[r.randint(a,b) for _ in range(d)] for _ in range(n)]
    weights=rows(40,16,-3,3)
    queries=rows(64,16,-128,127)
    vectors=rows(1064,4,-12,12)
    wide=[]
    for seed in range(2026122621,2026122627):
        rng=random.Random(seed)
        wide.extend([[rng.randint(-500,500) for _ in range(16)] for _ in range(64)])
    grid=[-5,-4,-3,-1,0,2,3,5]
    a=[(i,j) for i in grid for j in grid]
    b=a.copy()
    r.shuffle(b)
    train=[[i,j,r.randint(-8,8),r.randint(-8,8)] for pair in zip(a,b) for i,j in pair]
    test=rows(64,4,-7,7)
    targets=[]
    for k in (0,1,2,3,4,4):
        y=[truth(k,x) for x in train]
        if len(targets)==5:
            for i in r.sample(range(128),26):y[i]+=r.choice([-50,50])
        targets.append(y)
    targets.extend([[x[0]**2+x[1]**2 for x in train],[r.randint(-50,50) for _ in train]])
    for count in (80,50):
        for i in range(count):
            rr=random.Random(87000+count*100+i)
            targets.append([noise(i//10,rr,x)+(truth(0,x) if count==50 else 0) for x in train])
    return weights,queries,vectors,wide,train,test,targets

def fit(X,Y,T,k):
    cols=[[dot(p,x) for x in X] for p in P]
    cuts=[sorted(set(c[::2])) for c in cols]
    best=10**9
    def candidates():
        if 3<=k<=5:
            for i in range(len(P)):
                for j in range(i+1,len(P)):
                    for a in cuts[i]:
                        for b in cuts[j]:
                            yield [64*((u>=a)^(v>=b)) for u,v in zip(cols[i],cols[j])],(i,j,a,b)
        else:
            for value in V:
                base=[3*dot(value,x) for x in X]
                for i,c in enumerate(cols):
                    for lo in cuts[i]:
                        for hi in ([h for h in cuts[i] if h>lo] if k==1 else [None]):
                            active=[v>=lo and (hi is None or v<hi) for v in c]
                            errors=sorted(Y[j]-base[j] for j in range(0,128,2) if active[j])
                            if len(errors)<6:continue
                            m=errors[len(errors)//2]
                            if k>=8:m=((m+8)//16)*16
                            yield [v+m if on else 0 for v,on in zip(base,active)],(i,lo,hi,m,value)
    for pred,param in candidates():
        score=sum(min(abs(u-v),16) for u,v in zip(pred[::2],Y[::2]))
        if score<best:best,win,params=score,pred,param
    err=[(abs(y),abs(y-p)) for y,p in zip(Y[1::2],win[1::2])]
    a,b=map(sum,zip(*err))
    ha,hb=map(sum,zip(*[(min(u,16),min(v,16)) for u,v in err]))
    ds=sum((u>v)-(u<v) for u,v in err)
    gain=sum(max(0,u-v) for u,v in err)
    n=sum(p!=0 for p in win[1::2])
    ok=n>=6 and ds>0 and ds**2>=9*n and gain>2*(gain+b-a) and 4*hb<=3*ha and 10*b<=7*a
    status=1 if ok else 7
    if k<8 and k!=5 and b:status=4
    def apply(x):
        if 3<=k<=5:
            i,j,l,h=params
            return 64*((dot(P[i],x)>=l)^(dot(P[j],x)>=h))
        i,lo,hi,m,value=params
        z=dot(P[i],x)
        return 3*dot(value,x)+m if z>=lo and (hi is None or z<hi) else 0
    return status,n,a,b,[apply(x) for x in T] if status==1 else []


def active(i,z):
    return (z>=140,z< -80,-128<=z<128)[i%3]

def plane_oracle(w,x):
    s=0
    for j in reversed(range(8)):
        s+=(-1 if j==7 else 1)*(1<<j)*sum(v for v,a in zip(w,x) if a>>j&1)
    assert s==dot(w,x)
    return s

def layer(W,x):
    return [dot(W[i+16],x)+i-8 if active(i,dot(w,x)) else 0 for i,w in enumerate(W[:16])]

def interval(W,x):
    low=high=mask=0
    for i,w in enumerate(W[:16]):
        mid=dot(w,x)
        radius=3*sum(map(abs,w))
        l,h=mid-radius,mid+radius
        states={active(i,v) for v in (l,h,0) if l<=v<=h}
        if True not in states:continue
        m=dot(W[16+i],x)+i-8
        r=3*sum(map(abs,W[16+i]))
        vals=[m-r,m+r]
        if False in states:mask|=1<<i;vals.append(0)
        low+=min(vals);high+=max(vals)
    return low,high,mask

def transform(x,inv=False):
    a,b,c,d=x
    for i in (reversed(range(4)) if inv else range(4)):
        def f1():return (d+i-1 if c-d>=i else 0,1-c if c+d<2 else 0)
        def f2():return (b+1 if -10<=a<10 else 0,a-1 if (a+b)&1 else 0)
        if inv:
            u,v=f2();c-=u;d-=v
            u,v=f1();a-=u;b-=v
        else:
            u,v=f1();a+=u;b+=v
            u,v=f2();c+=u;d+=v
    return [a,b,c,d]

def verify(root):
    W,Q,X,wide,A,T,Y=fixtures()
    raw=json.loads((root/'synapse_law_run_raw.json').read_text())
    snap=(root/'synapse_law_snapshot.bin').read_bytes()
    assert len(snap)==64*len(raw)+32 and hashlib.sha256(snap[:-32]).digest()==snap[-32:]
    last=0
    for i,row in enumerate(raw):
        fields=struct.unpack_from('<QQqqQQBBBBHHII',snap,i*64)
        assert [fields[8],fields[6],*fields[:4]]==row and fields[4]==i+1
        words=list(struct.unpack_from('<8Q',snap,i*64))
        words[5]=0
        for word in words:last=mix(last,word)
        assert last==fields[5]
        assert fields[7]==[1,1,3,1,0,2,2,0][row[1]]
    it=iter(raw)
    def check(*values):
        row=next(it)
        assert row[:len(values)]==list(values),(row,values)
        return row
    check(0,6);check(0,0,130);check(0,5);check(1,5);check(1,0,0,0,0,0)
    used=router=0
    for x in Q:
        vals=layer(W,x)
        for w in W:plane_oracle(w,x)
        r=check(0,0,sum(vals)&MASK,digest(vals))
        cost=0
        for i,w in enumerate(W[:16]):
            for j in reversed(range(8)):
                lo=[a>>j<<j for a in x]
                hi=[v+(1<<j)-1 for v in lo]
                l,h=limits(w,lo,hi)
                if len({active(i,z) for z in (l,h,0) if l<=z<=h})==1:
                    cost+=8-j+8*active(i,l)
                    break
        assert r[4:]==[cost,256]
        used+=cost
        winners=sorted(range(8),key=lambda i:(-dot(W[32+i],x),i))[:2]
        out=sum(vals[2*i]+vals[2*i+1] for i in winners)
        z=check(2,0,out&MASK,sum(1<<i for i in winners))
        assert 0<z[4]<=64 and z[5]==64
        router+=z[4]
    for l,h in [([5*i-32 for i in range(16)],)*2,([-127]*16,[127]*16)]:
        box=[limits(w,l,h) for w in W[32:]]
        chosen=sorted(range(8),key=lambda i:(-box[i][0],i))[:2]
        overlap=sum(1<<i for i in range(8) if i not in chosen and box[i][1]>=box[chosen[-1]][0])
        check(2,2 if overlap else 0,sum(1<<i for i in chosen),overlap)
        assert bool(overlap)==(l!=h)
    for i in range(6):
        terms=[]
        for x in wide[64*i:64*i+64]:
            y=sum(layer(W,x))
            l,h,mask=interval(W,x)
            assert l<=y<=h
            terms.extend((y,l,h,mask))
        check(1,0,digest(terms))
    check(6,3,3,0,10,3);check(3,3,3,0,4,3)
    for i in range(256):
        a,b=i%16-8,i//16-8
        base=(b+2 if a>=1 else 0)+(2*a if b< -1 else 0)
        adapter=(2*b+3 if a>=1 else 0)+(a+b-2 if -3<=a-b<4 else 0)
        folded=(3*b+5 if a>=1 else 0)+(2*a if b< -1 else 0)+(a+b-2 if -3<=a-b<4 else 0)
        assert base+adapter==folded
        check(3,0,folded&MASK)
    terms=[]
    for x in X[:1000]:
        y=transform(x)
        assert transform(y,True)==x
        terms.extend(y)
    check(4,0,digest(terms));check(5,1,256);check(4,6)
    counts=[0]*5
    for k,y in enumerate(Y):
        status,n,base,err,out=fit(A,y,T,k)
        check(8 if 3<=k<=5 else 7,status,digest(out),n,base,err)
        if k<6:assert out==[truth(min(k,4),x) for x in T],k
        if k==4:
            check(1,0,0,0,0,0);check(1,2,0,7,0,64)
        if 6<=k<8:assert status==4
        if 8<=k<88:assert status==7
        if k>=88 and out:
            assert out==[truth(0,x) for x in T]
            counts[(k-88)//10]+=1
    residual=[64*(x[0]>=3)-16*(x[1]>=3) for x in A]
    outputs=[0]*64
    for step in range(2):
        st,n,a,b,p=fit(A,residual,T+A,88)
        assert st==1
        if step==0:initial=a
        residual=[u-v for u,v in zip(residual,p[64:])]
        outputs=[u+v for u,v in zip(outputs,p)]
    assert outputs==[64*(x[0]>=3)-16*(x[1]>=3) for x in T] and b==0
    check(7,1,2,digest(outputs),initial,0)
    st,n,a,b,p=fit(A,[16*int(x[1]>=5) for x in A],T,88)
    assert n==8 and st==7 and b==0
    check(7,4,0,0,a,a)
    for i in range(5):
        weak=[y+int(2*x[0]+x[1]>=3) for x,y in zip(A,Y[8+10*i])]
        st,n,a,b,p=fit(A,weak,T,88)
        assert st==7
        check(7,4,0,0,a,a)
    assert next(it,None) is None
    print(json.dumps(dict(records=len(raw),mismatches=0,planes_read=used,planes_full=16384,
        router_read=router,router_full=4096,expert_skips=384,feistel_roundtrips=1000,
        weak_abstentions=5,residual_steps=2,heldout_exact=counts,pure_noise_false=0,interval_checks=1000,wide_queries=384)))
    assert used*5<=16384*3 and router<4096 and sum(counts)>=46

if __name__=='__main__':
    root=Path(sys.argv[1])
    if '--fixtures' in sys.argv:
        buf=array.array('i',(v for group in fixtures() for row in group for v in row))
        assert buf.itemsize==4 and sys.byteorder=='little'
        for run in ('run1','run2'):(root/run/'inputs.bin').write_bytes(buf.tobytes())
    else:verify(root)





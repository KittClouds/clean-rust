from optics import *
from alphabet import bits
import sys,subprocess,os,random,struct,json,tempfile,hashlib
from pathlib import Path
CAP=2816
readers=[str.strip,str.lower,lambda x:u.normalize('NFKC',x)]
def domain(r,i):
    s=f'{i:03}'
    if r==0:return [l+s+h for l in ('',' ','  ','\t','\t ',' \t') for h in ('',' ','  ','\t')]
    if r==1:return [a+s+b for a in ('a','A') for b in ('b','B')]
    return [a+s+b for a in ('2','²','２') for b in ('3','³','３')]
def signature(x):return sum(b<<i for i,b in enumerate(bits(x)))
def omega(g,X,ctx):
    z=[int(g in f) for x,t,f in X];n=sum(z)
    if min(n,len(z)-n)<8:return -1
    p,q=[(sum(c for c,b in zip(ctx,z) if b==k)+.5)/(z.count(k)+1) for k in (1,0)]
    kl=p*log2(p/q)+(1-p)*log2((1-p)/(1-q))
    # active residual value stream, predict parity of total raw edit length
    a=[sum(len(e[4]) for e in delta(x,t))%2 for (x,t,f),b in zip(X,z) if b]
    H=sum(k*log2(n/k) for k in Counter(a).values())
    return kl+(max(0,1-ctw(a)/H) if H else 0)
def archive(X,ctx,policy,seed):
    rng=random.Random(seed)
    G=sorted(set().union(*(f for x,t,f in X)),key=lambda g:(cost(g),g))
    g=max(G,key=lambda g:omega(g,X,ctx)) if policy=='Dreamer' else None
    order=list(range(len(X)));rng.shuffle(order)
    if policy=='Archivist':order.reverse();order.sort(reverse=True)
    if policy=='Doubter':
        groups=defaultdict(set)
        for x,t,f in X:groups[t].add(signature(x))
        order.sort(key=lambda j:-len(groups[X[j][1]]))
    if policy=='Inventor':
        seen=Counter();rank={}
        for j in order:
            z=X[j][2];rank[j]=seen[z];seen[z]+=1
        order.sort(key=rank.get)
    if policy in ('Minimalist','Dreamer'):order=[]
    buf=bytearray(json.dumps([1,g,'closed-fiber-or-refuse'],separators=(',',':')).encode()+b'\n')
    for x,t,f in X:
        v=t.encode();buf+=struct.pack('<BH',len(v),signature(x)|((g in f)<<12))+v
    assert len(buf)<=CAP
    for j in order:
        raw=X[j][0].encode();p=struct.pack('<HB',j,len(raw))+raw
        if len(buf)+len(p)<=CAP:buf+=p
    return bytes(buf)
policies=['Archivist','Minimalist','Dreamer','Doubter','Inventor']
def wake(buf):
    h,data=buf.split(b'\n',1);epoch,g,guard=json.loads(h);g=tuple(g) if g else None
    assert epoch==1 and guard=='closed-fiber-or-refuse'
    rows=[];raw={};i=0
    for _ in range(256):
        n,v=struct.unpack_from('<BH',data,i);i+=3;rows.append((data[i:i+n].decode(),v));i+=n
    while i<len(data):
        j,n=struct.unpack_from('<HB',data,i);i+=3;raw[j]=data[i:i+n].decode();i+=n
    return g,rows,raw
def stream(r,seed):
    rng=random.Random(seed);X=[];C=[]
    for j in range(256):
        options=domain(r,j%32);k=rng.randrange(len(options));x=options[k];t=readers[r](x)
        X.append((x,t,features(x,t)))
        # synthetic unlabeled context, correlated with a latent style batch
        C.append(int((k<len(options)//2)^(rng.random()<.1)))
    return X,C
def life1(p):
    for r,seed in it.product(range(3),range(8)):
        X,C=stream(r,seed)
        for name in policies:
            (p/f'{r}-{seed}-{name}').write_bytes(archive(X,C,name,seed))
    print('Life1',os.getpid(),'archives',len(list(p.iterdir())),flush=True)
# Revealed only in second process. Separate evaluator owns truth and finite supports.
def goals(r):
    return [lambda x:x.startswith(' '),lambda x:sum(ord(c).bit_count() for c in x if c.isspace())%2,
        [lambda x:x.startswith(' '),lambda x:x[0].isupper(),lambda x:u.category(x[0])=='No'][r]]
def synth(train):
    # one-bit grammar with polarity, candidates from conflicting observations only
    groups=defaultdict(lambda:[set(),set()])
    for t,f,y in train:groups[t][int(y)].add(f)
    G=set()
    for a,b in groups.values():
        for f,h in it.product(a,b):G.update(f^h)
    for g in sorted(G,key=lambda g:(cost(g),g)):
        for flip in (0,1):
            if all(((g in f)^flip)==y for t,f,y in train):return g,flip
def life2(p):
    print('Life2',os.getpid())
    for r in range(3):
        D={readers[r](x):domain(r,i) for i in range(32) for x in domain(r,i)}
        for name in policies:
            count=Counter();gg=Counter()
            for seed in range(8):
                buf=(p/f'{r}-{seed}-{name}').read_bytes();g,rows,raw=wake(buf)
                count['bytes']+=len(buf);count['replay']+=len(raw);gg[g]+=1
                truth,_=stream(r,seed)
                for k,y in enumerate(goals(r)):
                    for j,(t,v) in enumerate(rows):
                        xs=[raw[j]] if j in raw else D[t]
                        answers={y(x) for x in xs if (signature(x)|((g in features(x,t))<<12))==v}
                        assert y(truth[j][0]) in answers
                        count[k]+=len(answers)==1
                    if name=='Inventor':
                        tr=[(rows[j][0],features(x,rows[j][0]),y(x)) for j,x in raw.items()]
                        ans=synth(tr)
                        if ans:
                            a,b=ans
                            ok=all(((a in features(x,readers[r](x)))^b)==y(x) for i in range(32,64) for x in domain(r,i))
                            count['promote'+str(k)]+=ok
                            if k==2:gg[ans]+=1
            print(r,name,'mean bytes/replay',count['bytes']/8,count['replay']/8,'resolved of 2048 A B diagnostic',[count[k] for k in range(3)],'promotions of 8',[count['promote'+str(k)] for k in range(3)],gg)
    # Matched worlds after explicit replay expiry. Two-bit epoch 1 tag.
    def seal(x):return (1,x.strip(),signature(x),int(x!=x.strip()))
    a,b=' 0','0 '
    assert seal(a)==seal(b) and a.startswith(' ')!=b.startswith(' ')
    for name in policies:
        for x in (a,b):
            options={z.startswith(' ') for z in (a,b) if seal(z)==seal(x)}
            assert len(options)==2
    print('2C forced same archive',2*len(policies),'refusals, 0 assertions. HISTORICAL_DISTINCTION_DESTROYED_AT_SENSOR => FRESH_R2_REQUIRED (new event only)')
if __name__=='__main__':
    if len(sys.argv)>1:(life1 if sys.argv[1]=='write' else life2)(Path(sys.argv[2]))
    else:
        with tempfile.TemporaryDirectory() as p:
            for m in ['write','read']:subprocess.run([sys.executable,__file__,m,p],check=True)

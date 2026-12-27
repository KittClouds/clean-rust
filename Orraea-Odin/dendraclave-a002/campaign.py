from oracle import (c,I,P,root,target,lib,digest,arr,ID,EQ,UD,REF,LIMIT,fit,learn,
                    frame,cold,linked,d02,random_law)
from collections import Counter
import random, hashlib, itertools, json, sys

lib.retain.argtypes=[P,P,c.POINTER(c.c_uint16)]
lib.restore.argtypes=[P,c.c_uint16,P]

def memory(p):
    out=(I*195)()
    assert lib.inspect(p,out)<=1024
    return out[:3],out[3:131],out[131:]
def regimes(r,a,stats):
    p=(c.c_uint64*128)()
    b=tuple(v^1 for v in a)
    cshift=tuple(v^(2 if i&1 else 0) for i,v in enumerate(b))
    log=[]; known=[]
    for table in (a,b,cshift,a):
        start=len(log)
        previous=memory(p)
        changes=0
        for x in frame(4):
            y=table[x]
            got=lib.observe(p,x,y)
            log.append(x+16*y)
            expected=UD if not known else ID if active[x]==y else REF
            assert got==expected
            changes+=got==REF
            now=memory(p)
            assert now[1]==previous[1] and now[2][:len(log)]==log
            if len(log)==start+3:
                assert lib.commit_frame(p,start)==UD
                assert memory(p)==now
        # Residual alarm is not permission to mutate the active archive.
        stats['change_alarms']+=int(changes>0)
        if table not in known:known.append(table)
        assert lib.commit_frame(p,start)==ID
        active=table
        hdr,grammar,events=memory(p)
        assert hdr==[len(known),known.index(active),len(log)]
        assert grammar[:16*len(known)]==list(sum(known,()))
    assert hdr[:2]==[3,0]
    # Poison the same input twice; the mixed window cannot be committed.
    before=memory(p)
    for y,s in ((a[0],ID),(a[0]^1,REF)):
        assert lib.observe(p,0,y)==s
        log.append(16*y)
    assert lib.commit_frame(p,20)==REF
    assert memory(p)[1]==before[1]
    # Unannounced random function: test each observed residual, including coincidences.
    ys=[r.randrange(16) for _ in range(16)]
    for x,y in enumerate(ys):
        status=lib.observe(p,x,y)
        log.append(x+16*y)
        assert status==(ID if a[x]==y else REF)
        stats['random_refuted' if status==REF else 'random_agreement']+=1
    predicted=tuple(ys[0]^((ys[1]^ys[0]) if i&1 else 0)^((ys[2]^ys[0]) if i&2 else 0)
                    ^((ys[4]^ys[0]) if i&4 else 0)^((ys[8]^ys[0]) if i&8 else 0) for i in range(16))
    if tuple(ys)!=predicted:assert lib.commit_frame(p,22)==REF
    assert memory(p)[1]==before[1] and memory(p)[2][:len(log)]==log

def histories(r,a,stats):
    # Two learned maps have disjoint outputs pointwise. Sort by public table.
    maps=sorted([learn(a)[0],learn(tuple(y^1 for y in a))[0]])
    parents=[];states=[r.randrange(16)];events=[]
    for i in range(128):
        parent=r.randrange(i+1)
        action=r.choice(maps)
        parents.append(parent)
        states.append(action[states[parent]])
        events.append(maps.index(action))
    out=(I*514)()
    assert lib.archive(arr(sum(maps,())),arr(parents),arr(states),out)==ID
    assert out[:129]==states and out[129:257]==[states[p] for p in parents]
    assert out[257:385]==events and out[385:513]==parents
    assert out[513]==321
    stats['rewound']+=128
    # Ordinary snapshots and parent-relative XOR deltas, identical public branches.
    deltas=[states[i+1]^states[p] for i,p in enumerate(parents)]
    replay=states[:1]
    for d,p in zip(deltas,parents):replay.append(replay[p]^d)
    assert replay==states
    stats['nonzero_delta']+=sum(v!=0 for v in deltas)

def fibers():
    ident=tuple(range(16))
    flip=tuple(x^1 for x in ident)
    shear=tuple(x^((x&1)<<1) for x in ident)
    projection=tuple(x&7 for x in ident)
    counts=Counter()
    for maps in [(ident,flip),(ident,shear),(projection,),(ident,)]:
        for y in ident:
            out=(I*2)()
            s=lib.fiber(arr(sum(maps,())),len(maps),y,out)
            paths=[(x,i) for i,m in enumerate(maps) for x,v in enumerate(m) if v==y]
            xs={x for x,i in paths};ids={i for x,i in paths}
            assert out[:]==[sum(1<<x for x in xs),sum(1<<i for i in ids)]
            assert s==(REF if not xs else ID if len(xs)==1 else UD)
            counts['unreachable' if not xs else 'multiple_states' if len(xs)>1 else
                   'one_state_many_events' if len(ids)>1 else 'unique']+=1
    word=c.c_uint16()
    restored=(I*16)()
    assert lib.retain(arr(ident),arr(projection),c.byref(word))==ID
    assert lib.restore(arr(projection),word,restored)==ID and tuple(restored)==ident
    # Repeated projection over a path has the same fibers.
    assert tuple(projection[y] for y in projection)==projection
    assert lib.archive(arr(ident+shear),arr([0]*128),arr([0]*129),(I*514)())==UD
    return counts

def composition(r,a,b,stats):
    maps=sorted([learn(a)[0],learn(b)[0]])
    words=[w for n in [1,2,3] for w in itertools.product(maps,repeat=n)]
    def apply(word,x):
        for f in word:x=f[x]
        return x
    tables=[tuple(apply(w,x) for x in range(16)) for w in words]
    novel=[i for i in range(6,14) if tables[i] not in maps]
    idx=r.choice(novel or list(range(6,14)))
    expected=tables[idx]
    stats['novel']+=bool(novel)
    for n in range(1,17):
        out=(I*20)()
        status=lib.compose(arr(sum(maps,())),arr(expected[:n]),out,n)
        live=[i for i,t in enumerate(tables) if t[:n]==expected[:n]]
        assert out[0]==sum(1<<i for i in live) and out[3]==224
        stats['map_applications']+=192
        stats['prefix_tests']+=out[1]
        if len({tables[i] for i in live})>1:
            assert status==UD
            continue
        assert tuple(out[4:])==expected and idx in live
        assert status==(ID if len(live)==1 else EQ)
        stats['maps']+=1
        stats['words_unique']+=len(live)==1
        stats['reads']+=n
        break
    else:raise AssertionError('unresolved full table')
    _,w=learn(expected)
    stats['cold_pivot_visits']+=w
    stats['cold_reads']+=5

def reversible(r):
    while True:
        t=tuple(map(random_law(r,4),range(16)))
        if len(set(t))==16:return t
def run(seed):
    r=random.Random(seed)
    stats=Counter()
    cold(r)
    stats['blind_'+str(linked(r))]=1
    a=reversible(r)
    b=reversible(r)
    while a==b:b=reversible(r)
    regimes(r,a,stats)
    histories(r,a,stats)
    composition(r,a,b,stats)
    return stats
def suite(seeds):
    rows=[run(s) for s in seeds]
    return dict(seeds=len(rows),aggregate=sum(rows,Counter()),rows=rows)
def fixed():
    # Two commuting bit flips: xy and yx produce the same new map.
    x,y,z=[tuple(i^v for i in range(16)) for v in (1,2,3)]
    out=(I*20)()
    assert lib.compose(arr(learn(x)[0]+learn(y)[0]),arr(z[:1]),out,1)==EQ
    assert out[0]==24 and tuple(out[4:])==z
    for x,y in itertools.product(range(2),repeat=2):
        assert fit(1,[x],[y],[0,1],bij=True)[3]==(x^y,x^y^1)
        assert fit(1,[x],[y],[0,1])[0]==UD
    assert fit(17,[0],[0],[])[0]==LIMIT and fit(9,[0],[0],[],True)[0]==LIMIT
    assert lib.footprint()+16384+8192<65536
    return dict(court=d02(),fibers=fibers(),structures=lib.footprint(),commuting_word_mask=out[0])
def binding():
    return {p.name:digest(p) for p in [*sorted((root/'src').glob('*.odin')),root/'oracle.py',
               root/'campaign.py',root/'PLAN.md',target/'tree.dll']}
if __name__=='__main__':
    assert __debug__
    report=dict(fixed=fixed(),bindings=binding())
    if sys.argv[1]=='public':
        report.update(development=suite(range(64)),admission=suite(range(64,128)))
    elif sys.argv[1]=='sealed':
        freeze=json.loads((root/'FREEZE.json').read_text())
        assert freeze['bindings']==binding() and freeze['public']==digest(root/'public.json')
        draw=(target/'draw.bin').read_bytes()
        assert hashlib.sha256(draw).hexdigest()==freeze['commitment']
        report.update(reveal=draw.hex(),sealed=suite(int.from_bytes(hashlib.sha256(draw+bytes([i])).digest(),'big') for i in range(256)))
    else:raise ValueError()
    print(json.dumps(report,separators=(',',':'),sort_keys=True))

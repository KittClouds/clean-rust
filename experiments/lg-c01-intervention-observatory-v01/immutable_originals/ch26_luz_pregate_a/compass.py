from second import *
import string
def split_models(rows):
    gs=set().union(*(ordered(x,t) for x,t,y in rows))
    return [(g,b) for g in sorted(gs,key=lambda g:(cost2(g),g)) for b in (0,1)
            if all(((g in ordered(x,t))^b)==y for x,t,y in rows)]
def vote(h,x,t):
    g,b=h;return (g in ordered(x,t))^b
# Reader is an oracle to caller. Only observed pairs reach learner.
for r,base,alphabet in [(0,'999',list(' \t\n\u00a0\u2003\x85')),(1,'a999b',list('zABCD')),(2,'29993',list('²³⁴¹２①'))]:
    read=a.readers[r];goal=a.goals(r)[2]
    X,_=a.stream(r,0)
    _,_,raw=a.wake(a.archive(X,[0]*256,'Inventor',0))
    rows=[(x,read(x),goal(x)) for x in raw.values()]
    V=split_models(rows)
    qs=list(dict.fromkeys([s+base+e for s,e in it.product(['']+alphabet,repeat=2)]+[s+base[1:] for s in alphabet]))
    print('reader',r,'initial',len(V),V[0],'stress errors',sum(vote(V[0],x,read(x))!=goal(x) for x in qs),'of',len(qs))
    while V:
        def score(x):
            k=sum(vote(h,x,read(x)) for h in V)
            return min(k,len(V)-k)
        x=max(qs,key=score)
        if score(x)==0:break
        V=[h for h in V if vote(h,x,read(x))==goal(x)]
        print('asked',ascii(x),'remaining',len(V))
    print('survivors',V[:4], 'release', 'UNRESOLVED' if not V else 'on bounded pool only')
# Fault blocks. All three channels must differ to correct one arbitrary block.
roles=[[' 0','0 '],['0\t','\t0'],['0\u00a0','\u20030']]
def code(h):return tuple(tuple(map(h,l)) for l in roles)
C=[code(str.isdecimal),code(lambda s:s.strip().isdecimal())]
def decode(x):
    hit=[i for i,c in enumerate(C) if sum(u!=v for u,v in zip(c,x))<=1]
    return hit[0] if len(hit)==1 else None
n=0
for i,c in enumerate(C):
    for j in range(3):
        for v in it.product([0,1],repeat=2):
            if v==c[j]:continue
            x=list(c);x[j]=v
            assert decode(x)==i and [k for k in range(3) if x[k]!=C[i][k]]==[j]
            n+=1
print('single block faults corrected and located',n,'common strip fault on raw decoded as',decode(code(lambda s:str.isdecimal(s.strip()))))
# Invertible history versus fresh prediction
for axis in ('left','right'):
    y=lambda s:s.startswith(' ') if axis=='left' else s.endswith(' ')
    z=[' 0','0 ']
    print(axis,[y(s) for s in z])

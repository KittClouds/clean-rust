from functools import lru_cache
import unicodedata as u,itertools as it
from collections import Counter,defaultdict
from math import log2,ceil,lgamma,log
@lru_cache(12000)
def delta(x,t):
    if x==t:return ()
    n,m=len(x),len(t)
    d=[[0]*(m+1) for _ in range(n+1)]
    for i in range(n,-1,-1):
        for j in range(m,-1,-1):
            d[i][j]=(m-j if i==n else n-i if j==m else min(d[i+1][j]+1,d[i][j+1]+1,d[i+1][j+1]+(x[i]!=t[j])))
    i=j=0; spans=[]; start=None
    while i<n or j<m:
        if i<n and j<m and x[i]==t[j]:
            if start is not None:spans.append((*start,i,j));start=None
            i+=1;j+=1;continue
        if start is None:start=(i,j)
        if i<n and j<m and d[i][j]==1+d[i+1][j+1]:i+=1;j+=1
        elif i<n and d[i][j]==1+d[i+1][j]:i+=1
        else:j+=1
    if start is not None:spans.append((*start,i,j))
    return tuple(('P' if b==0 else 'S' if l==m else 'I','D' if b==l else 'A' if a==k else 'R',b,l,x[a:k],t[b:l]) for a,b,k,l in spans)
def lift(t,edits):
    out='';p=0
    for z,op,i,j,x,y in edits:
        assert p<=i<=j<=len(t) and t[i:j]==y
        out+=t[p:i]+x;p=j
    return out+t[p:]
@lru_cache(12000)
def features(x,t):
    r=set()
    for z,o,i,j,v,w in delta(x,t):
        for c in v or '∅':
            for sym in ('','C'+u.category(c),'U'+c):
                for a,b in it.product(('',z),('',o)):
                    r.add((a,b,sym))
    return frozenset(r)
def cost(g):
    a,b,c=g
    return 3+2*bool(a)+2*bool(b)+(0 if not c else 6 if c[0]=='C' else 22)
def ctw(seq,depth=4):
    # binary CTW from grouped KT likelihoods with fixed zero past
    nodes=defaultdict(lambda:[0,0]);hist=''
    for b in seq:
        for i in range(depth+1):nodes[hist.ljust(depth,'0')[:i]][b]+=1
        hist=(str(int(b))+hist)[:depth]
    def mix(s):
        if s not in nodes:return 0.
        a,b=nodes[s]
        q=(lgamma(a+.5)+lgamma(b+.5)-lgamma(a+b+1)-2*lgamma(.5))/log(2)
        if len(s)==depth:return q
        w=mix(s+'0')+mix(s+'1')
        return max(q,w)+log2(1+2**-abs(q-w))-1
    return -mix('')

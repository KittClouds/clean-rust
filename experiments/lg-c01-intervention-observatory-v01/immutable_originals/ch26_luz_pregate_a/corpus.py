from docs import read,bits
from optics import *
import heapq,re
ds=read()
def bill(tokens,fn):
    group=defaultdict(Counter)
    for x,n in Counter(tokens).items():
        t=fn(x);e=delta(x,t)
        assert lift(t,e)==x
        group[t][bits(x)]+=n
    h=length=0;N=len(tokens)
    for c in group.values():
        a=list(c.values());s=sum(a);h+=sum(n*log2(s/n) for n in a)
        heapq.heapify(a)
        while len(a)>1:
            k=heapq.heappop(a)+heapq.heappop(a);length+=k;heapq.heappush(a,k)
    print(N,len(group),sum(len(c)>1 for c in group.values()),ceil(log2(max(map(len,group.values())))),round(h/N,8),round(length/N,8))
for pat in (r'\S+',r'\s+|\S+'):
    xs=re.findall(pat,' '.join(ds))
    for n,f in [('strip',str.strip),('lower',str.lower),('nfkc',lambda x:u.normalize('NFKC',x))]:
        print(pat,n,end=' ');bill(xs,f)
# bitwise CTW comparison with depth 10. Encode case on ASCII letters only.
data='\n'.join(ds).encode()[:65536]
stream=lambda x: [int(b) for y in x for b in format(y,'08b')]
case=[int(65<=v<=90) for v in data if 97<=v<=122 or 65<=v<=90]
itc=iter(case)
assert bytes(v-32 if 97<=v<=122 and next(itc) else v for v in data.lower())==data
print('CTW ideal bits, flat / spine / case',ctw(stream(data),10),ctw(stream(data.lower()),10),ctw(case,10))

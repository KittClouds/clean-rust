"""Additional counterexamples and rare-event check outside replay time."""
from optics import *
from exp_ch26_bifocal_and_throne_seed import extract_span_edit_script as seed
from exp_ch26_price_of_tomorrow_v2 import omega
from second import ordered
from alphabet import bits
v=[''.join(z) for n in range(5) for z in it.product('ab',repeat=n)]
def score(e):return sum(max(len(a),len(b)) for *_,a,b in e)
print('alignment',next((x,t,seed(x,t),delta(x,t)) for x,t in it.product(v,repeat=2) if score(seed(x,t))>score(delta(x,t))))
def check(x,t):
    e=delta(x,t)
    assert lift(t,e)==x
for x,t in it.product(v,repeat=2):check(x,t)
# The activation support floor also filters true one-in-ten-thousand events
for n in [1,8,10]:
    g=('P','','')
    X=[(' x','x',{g})]*n+[('x','x',set())]*(10000-n)
    print(n,'rare score',omega(g,X,[1]*n+[0]*(10000-n)))
# Try to learn a minimal set of features that separate all 12 response vectors.
# For every training pair sharing t with different F, require one differing feature.
def trial(xs):
    G=set();collisions=[];rows=defaultdict(set)
    for x in xs:
        t=x.strip();f=ordered(x,t);rows[t].add((f,bits(x)));G.update(f)
    for S in rows.values():
        for (f,b),(h,c) in it.combinations(S,2):
            if b!=c:collisions.append(f^h)
    if any(not z for z in collisions):return 'impossible under grammar'
    G=sorted(G);unique={}
    for g in G:
        cover=sum(1<<i for i,z in enumerate(collisions) if g in z)
        unique.setdefault(cover,g)
    full=(1<<len(collisions))-1
    for k in range(1,6):
        for group in it.combinations(unique,k):
            mask=0
            for c in group:mask|=c
            if mask==full:return [unique[c] for c in group]
ws=['',' ','\t','\x85']
print('panel for all 12',trial([l+x+h for l,x,h in it.product(ws,['','a','0','A'],ws)]))
# A non-ASCII interior character shares category Cc with tab.
for x in ['\t\t\t','\t\t\x85\t']:
    print(ascii(x),bits(x),ordered(x,'')==ordered('\t\t\t',''))

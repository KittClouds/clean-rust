"""CHIASMA V: bounded proof-carrying observation, Python 3 stdlib.
Synthetic declared models only. Compiler/checker separately coded, same author.
Run python chiasma_pass_v.py. Output JSON contains full certificates for named cases.
"""
from itertools import combinations,product
from collections import Counter,deque
from random import Random
from fractions import Fraction as Q
from hashlib import sha256
from pathlib import Path
import json,copy
R=Random(20261214)
X=range(8); N=256; FULL=255
F={'x':[x&1 for x in X],'y':[(x>>1)&1 for x in X],'z':[(x>>2)&1 for x in X], 'xy':[x&3 for x in X],'xz':[x&5 for x in X],'yz':[x&6 for x in X],'parity':[x.bit_count()%2 for x in X],'xyz':list(X)}
BASE=('x','y','z'); MENU=('xy','xz','yz','parity'); ALL=BASE+MENU

def digest(o):return sha256(json.dumps(o,sort_keys=True,separators=(',',':')).encode()).hexdigest()
def mkmodel(ops,g):return {'ops':ops,'g':g,'n':8}
def build(m):
    n=m['n']; N=1<<n
    T=[[sum(1<<y for y in {op[x][0] for x in range(n) if h>>x&1 and op[x][1]==r}) for op in m['ops'] for r in (0,1)] for h in range(N)]
    V=[sum(1<<g for g in {m['g'][x] for x in range(n) if h>>x&1}) for h in range(N)]
    q=V[:]; rounds=0
    while True:
        d={}; nq=[d.setdefault((V[h],*(q[j] for j in T[h])),len(d)) for h in range(N)];rounds+=1
        if len(set(q))==len(d):return T,V,nq,rounds
        q=nq

def witness(T,V,a,b):
    todo=deque([(a,b,())]);seen={(a,b)}
    while todo:
        a,b,w=todo.popleft()
        if V[a]!=V[b]:return list(w)
        for i,(x,y) in enumerate(zip(T[a],T[b])):
            if (x,y) not in seen:seen.add((x,y));todo.append((x,y,w+(i,)))
    return None

def signature(h,fs):return tuple(tuple(sorted({F[f][x] for x in X if h>>x&1})) for f in fs)
RMAP={f:[sum(1<<x for x in X if F[f][x] in {F[f][y] for y in X if h>>y&1}) for h in range(N)] for f in F}
def reconstruct(h,fs):
    s=FULL
    for f in fs:s&=RMAP[f][h]
    return s

def compile_finite(m,menu=MENU):
    T,V,q,rounds=build(m); reps=[q.index(i) for i in range(max(q)+1)]
    packet={'model_digest':digest(m),'factor_digest':digest({f:F[f] for f in BASE+tuple(menu)}),'class':q,'outputs':[V[h] for h in reps],'transitions':[[q[j] for j in T[h]] for h in reps],'rounds':rounds,'menu':list(menu)}
    # Synthesis: smallest factor-count globally sufficient in declared menu.
    for k in range(len(menu)+1):
        for s in combinations(menu,k):
            fs=BASE+s
            if all(q[h]==q[reconstruct(h,fs)] for h in range(N)):
                packet['seam']={'status':'CERTIFIED','selected':list(fs)};break
        else:continue
        break
    else:
        h=next(h for h in range(N) if q[h]!=q[reconstruct(h,BASE+tuple(menu))]);j=reconstruct(h,BASE+tuple(menu));packet['seam']={'status':'MENU_OBSTRUCTION','h':h,'j':j,'word':witness(T,V,h,j)}
    # Initialization from available factor readouts, not hidden exact cell.
    # Distinguish information loss from a deficient reconstruction algorithm.
    seen={}; conflict=None
    for h in range(N):
        sig=signature(h,BASE+tuple(menu))
        if sig in seen and q[h]!=q[seen[sig]]:
            j=seen[sig];conflict={'h':h,'j':j,'word':witness(T,V,h,j)};break
        seen[sig]=h
    packet['initialization']={'status':'ACQUISITION_REQUIRED',**conflict} if conflict else {'status':'DECODE_AVAILABLE_VIEW'}
    return packet

# Checker does not run partition refinement, seam search, or BFS. Uses set semantics.
def check_finite(m,p,expected_menu):
    try:
        assert p['model_digest']==digest(m) and p['menu']==list(expected_menu)
        fsall=BASE+tuple(expected_menu); assert p['factor_digest']==digest({f:F[f] for f in fsall})
        n=m['n']; cells=[frozenset(x for x in range(n) if h&(1<<x)) for h in range(1<<n)]
        code={s:h for h,s in enumerate(cells)}
        def v(s):return sum(2**i for i in set(m['g'][x] for x in s))
        def step(s,i):
            a,r=divmod(i,2);return frozenset(m['ops'][a][x][0] for x in s if m['ops'][a][x][1]==r)
        def follow(h,w):
            s=cells[h]
            for i in w:assert 0<=i<2*len(m['ops']);s=step(s,i)
            return v(s)
        def sig(s,fs):return tuple(frozenset(F[f][x] for x in s) for f in fs)
        def recon(s,fs):
            z=sig(s,fs);return frozenset(x for x in range(n) if all(F[f][x] in a for f,a in zip(fs,z)))
        q=p['class'];k=len(p['outputs']);assert len(q)==len(cells) and set(q)==set(range(k)) and len(p['transitions'])==k
        for h,s in enumerate(cells):
            assert p['outputs'][q[h]]==v(s)
            row=p['transitions'][q[h]];assert len(row)==2*len(m['ops'])
            for i,j in enumerate(row):assert j==q[code[step(s,i)]]
        a=p['seam'];status=a['status']
        if status=='CERTIFIED':
            fs=a['selected'];assert set(BASE)<=set(fs)<=set(fsall) and len(fs)==len(set(fs))
            for h,s in enumerate(cells):assert q[h]==q[code[recon(s,fs)]]
        else:
            assert status=='MENU_OBSTRUCTION';h,j,w=a['h'],a['j'],a['word'];assert recon(cells[h],fsall)==cells[j] and follow(h,w)!=follow(j,w)
            # Every subset of menu gives a superset of j. Verdict joins monotone;
            # once j differs from h no weaker factor family can recover exact language.
        a=p['initialization']
        if a['status']=='ACQUISITION_REQUIRED':
            h,j,w=a['h'],a['j'],a['word'];assert sig(cells[h],fsall)==sig(cells[j],fsall) and follow(h,w)!=follow(j,w)
        else:
            assert a['status']=='DECODE_AVAILABLE_VIEW'; seen={}
            for h,s in enumerate(cells):
                t=sig(s,fsall);assert seen.setdefault(t,q[h])==q[h]
        return True
    except (AssertionError,KeyError,IndexError,TypeError,ValueError):return False

# Geometric compiler: compact rational 2D polyhedra, explicit union of components.
BOX=[(1,0,1),(-1,0,1),(0,1,1),(0,-1,1)]
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def vertices(hs):
    out=set()
    for (a,b,c),(d,e,f) in combinations(hs,2):
        det=a*e-b*d
        if det:
            p=(Q(c*e-b*f,det),Q(a*f-c*d,det))
            if all(dot(h[:2],p)<=h[2] for h in hs):out.add(p)
    return sorted(out)
def linear_solve(cols,target):
    # Unique solution of possibly overdetermined system (small column support).
    k=len(cols);a=[[Q(c[i]) for c in cols]+[Q(t)] for i,t in enumerate(target)];r=0
    for j in range(k):
        piv=next((i for i in range(r,len(a)) if a[i][j]),None)
        if piv is None:return None
        a[r],a[piv]=a[piv],a[r];p=a[r][j];a[r]=[x/p for x in a[r]]
        for i in range(len(a)):
            if i!=r:
                p=a[i][j];a[i]=[x-p*y for x,y in zip(a[i],a[r])]
        r+=1
    if any(not any(row[:k]) and row[k] for row in a):return None
    return [a[i][k] for i in range(k)]
def dual(hs,u,opt=None):
    # Farkas normalized nonnegative certificate when opt is None.
    cols=[(*h[:2],1) if opt is None else h[:2] for h in hs];target=(0,0,1) if opt is None else u
    if opt==0 and u==(0,0):return [Q(0)]*len(hs)
    for k in range(1,len(target)+1):
        for idx in combinations(range(len(hs)),k):
            z=linear_solve([cols[i] for i in idx],target)
            if z is None or min(z)<0:continue
            val=sum(hs[i][2]*v for i,v in zip(idx,z))
            if (val<0 if opt is None else val==opt):
                ans=[Q(0)]*len(hs)
                for i,v in zip(idx,z):ans[i]=v
                return ans
    raise AssertionError(('no dual',hs,u,opt))
def geometric_compile(hs,u):
    vs=vertices(hs)
    if not vs:return {'status':'EMPTY','lambda':list(map(str,dual(hs,u)))}
    p=max(vs,key=lambda x:dot(u,x));v=dot(u,p)
    return {'status':'SUPPORT','p':list(map(str,p)),'upper':str(v),'lambda':list(map(str,dual(hs,u,v)))}
def geometric_check(hs,u,p):
    # no vertices, no optimization. Direct rational arithmetic checks only.
    try:
        l=[Q(x) for x in p['lambda']];assert len(l)==len(hs) and all(x>=0 for x in l)
        a=tuple(sum(v*h[j] for v,h in zip(l,hs)) for j in range(2));b=sum(v*h[2] for v,h in zip(l,hs))
        if p['status']=='EMPTY':assert a==(0,0) and b<0
        else:
            assert p['status']=='SUPPORT';w=tuple(Q(x) for x in p['p']);v=Q(p['upper']);assert len(w)==2 and all(dot(h[:2],w)<=h[2] for h in hs) and a==tuple(u) and b==v==dot(u,w)
        return True
    except (AssertionError,KeyError,IndexError,TypeError,ValueError,ZeroDivisionError):return False

def compile_union(components,eligible,u,gap):
    global_proofs=[geometric_compile(hs,(0,0)) for hs in components]
    local=[geometric_compile(hs+[eligible],u) for hs in components]
    valid=any(p['status']=='SUPPORT' for p in global_proofs)
    verdict='INVALID' if not valid else 'CERTIFIED' if all(p['status']=='EMPTY' or Q(p['upper'])<gap for p in local) else 'NOT_STRICTLY_DOMINANT'
    return {'binding':digest([components,eligible,u,gap]),'global':global_proofs,'conditioned':local,'verdict':verdict}
def check_union(components,eligible,u,gap,p):
    try:
        assert p['binding']==digest([components,eligible,u,gap])
        assert len(p['global'])==len(p['conditioned'])==len(components)
        for hs,a,b in zip(components,p['global'],p['conditioned']):assert geometric_check(hs,(0,0),a) and geometric_check(hs+[eligible],u,b)
        valid=any(a['status']=='SUPPORT' for a in p['global'])
        expected='INVALID' if not valid else 'CERTIFIED' if all(b['status']=='EMPTY' or Q(b['upper'])<gap for b in p['conditioned']) else 'NOT_STRICTLY_DOMINANT'
        return p['verdict']==expected
    except (AssertionError,KeyError,TypeError,ValueError):return False

def main():
    ident=[(x,0) for x in X];xor=[(x^((x>>1)&1),0) for x in X];rot=[(((x<<1)&7)|(x>>2),0) for x in X];ins=[(x,x&1) for x in X];par=F['parity']
    models={'opaque_parity':mkmodel([ident],par),'mutable_xor':mkmodel([xor],F['x']),'rotate_inspect':mkmodel([rot,ins],par)}
    for i in range(32):models['random_%02d'%i]=mkmodel([[(R.randrange(8),R.randrange(2)) for x in X] for a in range(2)],[R.randrange(2) for x in X])
    fc=Counter();att=Counter();named={};examples={}
    for name,m in models.items():
        p=compile_finite(m);assert check_finite(m,p,MENU);fc['models']+=1;fc['cell_checks']+=N;fc['transition_checks']+=N*2*len(m['ops']);fc['seam_'+p['seam']['status']]+=1;fc['init_'+p['initialization']['status']]+=1
        if p['seam']['status']=='MENU_OBSTRUCTION' and p['initialization']['status']=='DECODE_AVAILABLE_VIEW':examples.setdefault('representation_not_information',{'model':m,'certificate':p})
        for tag in ['output','transition','model','menu','factor','seam','initialization']:
            b=copy.deepcopy(p)
            if tag=='output':b['outputs'][0]^=1
            if tag=='transition':b['transitions'][0][0]=(b['transitions'][0][0]+1)%len(b['outputs'])
            if tag=='model':b['model_digest']='bad'
            if tag=='menu':b['menu'].append('xyz')
            if tag=='factor':b['factor_digest']='bad'
            if tag=='seam':b['seam']={'status':'CERTIFIED','selected':['xyz']}
            if tag=='initialization':b['initialization']={'status':'ACQUISITION_REQUIRED','h':0,'j':0,'word':[]}
            assert not check_finite(m,b,MENU);att[tag]+=1
        if not name.startswith('random'):named[name]={'model':m,'certificate':p,'states':len(p['outputs'])}
    # Explicit menu repair: full factor lawful only in a new admitted menu.
    p=compile_finite(models['rotate_inspect'],MENU+('xyz',));assert check_finite(models['rotate_inspect'],p,MENU+('xyz',));assert not check_finite(models['rotate_inspect'],p,MENU)
    named['rotate_inspect_full_factor']={'model':models['rotate_inspect'],'certificate':p,'states':len(p['outputs'])}
    # Additional exact view example: even and odd worlds, unary+all pairwise cannot tell them apart.
    E=sum(1<<x for x in X if par[x]==0);O=FULL^E
    assert signature(E,BASE+MENU[:3])==signature(O,BASE+MENU[:3]);T,V,q,_=build(models['opaque_parity']);assert V[E]!=V[O]
    # Full powerset: J(H) shares H's signature, hence view sufficiency iff J sufficient.
    # Restricted initial population: view can suffice without rectangular reconstruction.
    restricted=[(1<<0)|(1<<3),(1<<4)|(1<<7)]
    assert all(V[h]!=V[reconstruct(h,BASE)] for h in restricted)
    assert signature(restricted[0],BASE)!=signature(restricted[1],BASE)
    decoder={signature(h,BASE):q[h] for h in restricted}
    assert all(decoder[signature(h,BASE)]==q[h] for h in restricted)
    # Plan a lawful static probe from a finite readout menu. Hidden exact H is
    # used only by the fixture to supply the permitted set-valued readout.
    def plan(cells,fs):
        for k in range(len(fs)+1):
            for names in combinations(fs,k):
                dec={};ok=True
                for h in cells:
                    key=signature(h,names)
                    if dec.setdefault(key,q[h])!=q[h]:ok=False;break
                if ok:return names,dec
        return None
    assert plan([E,O],BASE+MENU[:3]) is None
    names,dec=plan([E,O],BASE+MENU)
    assert names==('parity',) and all(dec[signature(h,names)]==q[h] for h in [E,O])
    views={'restricted_initial_cells':restricted,'unary_decoder_classes':[q[h] for h in restricted], 'unary_reconstruction_verdicts':[V[reconstruct(h,BASE)] for h in restricted], 'parity_probe':list(names),'even_odd':[E,O]}
    # Execute generated observers: runtime reads only authorized initialization
    # signature and symbols; external fixture chooses receipts using exact cell.
    # Separate set-valued reference, no q table access in its step.
    saved_rng=R.getstate();runtime=Counter()
    for name in ('opaque_parity','mutable_xor','rotate_inspect_full_factor'):
        m=named[name]['model'];p=named[name]['certificate'];fs=p['seam']['selected'];q=p['class'];dec={signature(h,fs):q[h] for h in range(N)}
        assert all(dec[signature(h,fs)]==q[h] for h in range(N))
        for i in range(128):
            h=R.randrange(1,N);state=dec[signature(h,fs)];ref={x for x in X if h>>x&1};prev=None
            for t in range(32):
                a=R.randrange(len(m['ops']));op=m['ops'][a];possible={op[x][1] for x in ref}
                if t==31 and i%2==0 and len(possible)==1:r=1-next(iter(possible))
                else:r=R.choice(sorted(possible)) if possible else R.randrange(2)
                state=p['transitions'][state][2*a+r];ref={op[x][0] for x in ref if op[x][1]==r}
                verdict=sum(2**g for g in {m['g'][x] for x in ref});assert p['outputs'][state]==verdict
                runtime['transitions']+=1;runtime['invalid_steps']+=not ref;runtime['changed_verdicts']+=prev is not None and prev!=verdict;prev=verdict
            runtime['trajectories']+=1
    R.setstate(saved_rng)
    gc=Counter();ga=Counter();gnamed={}
    def geo_case(name,comps,elig,u,gap):
        p=compile_union(comps,elig,u,gap);assert check_union(comps,elig,u,gap,p);gc['cases']+=1;gc[p['verdict']]+=1
        gc['components']+=len(comps)
        for a in p['global']+p['conditioned']:gc['proof_'+a['status']]+=1
        # independent check is dual/primal; explicit reference derives verdict via vertices.
        vs=[v for hs in comps for v in vertices(hs)];es=[v for hs in comps for v in vertices(hs+[elig])];ref='INVALID' if not vs else 'CERTIFIED' if not es or max(dot(u,v) for v in es)<gap else 'NOT_STRICTLY_DOMINANT';assert ref==p['verdict']
        for tag in ['binding','verdict','drop_component','negative_multiplier','bound_or_empty']:
            b=copy.deepcopy(p)
            if tag=='binding':b['binding']='bad'
            if tag=='verdict':b['verdict']='INVALID' if p['verdict']!='INVALID' else 'CERTIFIED'
            if tag=='drop_component':b['conditioned'].pop()
            if tag=='negative_multiplier':b['conditioned'][0]['lambda'][0]='-1'
            if tag=='bound_or_empty':
                a=b['conditioned'][0]
                if a['status']=='EMPTY':a['lambda']=['0']*len(a['lambda'])
                else:a['upper']=str(Q(a['upper'])-1)
            assert not check_union(comps,elig,u,gap,b);ga[tag]+=1
        if name:gnamed[name]={'components':comps,'eligibility':elig,'direction':u,'gap':gap,'packet':p}
    for i in range(256):
        comps=[BOX+[tuple(R.randint(-3,3) for _ in range(3)) for _ in range(R.randrange(4))] for k in range(R.randrange(1,4))]
        geo_case(None,comps,tuple(R.randint(-3,3) for _ in range(3)),(R.randint(-4,4),R.randint(-4,4)),R.randint(-3,8))
    # disjoint points x=-1,+1, y=0, condition x=0 via component receipt prefilter
    for name,comps in [('disjoint_origin',[BOX+[(1,0,-1),(0,1,0),(0,-1,0),(1,0,0),(-1,0,0)],BOX+[(-1,0,-1),(0,1,0),(0,-1,0),(1,0,0),(-1,0,0)]]),('convex_origin',[BOX+[(1,0,0),(-1,0,0),(0,1,0),(0,-1,0)]]),('line',[BOX+[(1,0,0),(-1,0,0)]]),('tie',[BOX+[(1,0,0),(-1,0,0),(0,1,0),(0,-1,0)]])]:geo_case(name,comps,(0,0,0),(1,0),0)
    assert gnamed['disjoint_origin']['packet']['verdict']=='INVALID' and gnamed['convex_origin']['packet']['verdict']=='NOT_STRICTLY_DOMINANT' and gnamed['tie']['packet']['verdict']=='NOT_STRICTLY_DOMINANT'
    results={'seed':20261214,'finite':dict(fc),'finite_rejected_mutations':dict(att),'named':named,'extra_examples':examples,'restricted_views':views,'runtime':dict(runtime),'geometry':dict(gc),'geometry_rejected_mutations':dict(ga),'geometry_named':gnamed}
    Path(__file__).with_name('chiasma_pass_v_results.json').write_text(json.dumps(results,indent=2)+'\n')
    print(json.dumps({k:v for k,v in results.items() if k not in ('named','extra_examples','geometry_named')},indent=2));print('named',[(k,v['states'],v['certificate']['seam'],v['certificate']['initialization']) for k,v in named.items()]);print('extra examples',list(examples))
if __name__=='__main__':main()

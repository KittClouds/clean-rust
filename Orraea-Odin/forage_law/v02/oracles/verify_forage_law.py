from pass3_reference import ForageLawPass3Kernels,gen_rand_law,gen_a004_noise_scalar
import json,random,struct,sys,hashlib
from pathlib import Path
F=ForageLawPass3Kernels
def original_cases():
    pool_1d = [(x0, 0, 0) for x0 in range(-8, 9)]
    pool_3d = [(x0, x1, ctx) for x0 in (-6, -3, 0, 3, 6) for x1 in (-4, 1, 5) for ctx in (0, 3, 7, 12)]

    hyps_g1 = [(F.GRAM_C0_HALFSPACE, 0, 0, -8, 2, 1), (F.GRAM_C0_HALFSPACE, 0, 0, -10, 2, 1), (F.GRAM_C0_HALFSPACE, 0, 0, 0, 5, -3)]
    hyps_g3 = [(F.GRAM_C0_HALFSPACE, 0, 0, 2, 2, 1), (F.GRAM_C0_HALFSPACE, 0, 0, -5, 2, 1)]
    str_g3  = (F.GRAM_C0_HALFSPACE, 0, 0, 6, -4, 1)
    L_t = (F.GRAM_C0_HALFSPACE, 0, 0, 1, 4, -3)
    L_r = (F.GRAM_C0_HALFSPACE, 0, 0, 1, 2,  1)
    hyps16 = [
        (F.GRAM_C0_HALFSPACE, 0, 0, -2,  2,  1), (F.GRAM_C0_HALFSPACE, 0, 0,  0,  3,  4),
        (F.GRAM_C0_HALFSPACE, 0, 0,  2, -2,  5), (F.GRAM_C0_HALFSPACE, 0, 0,  1,  4, -3),
        (F.GRAM_C0_HALFSPACE, 0, 1,  0,  2, -4), (F.GRAM_C0_HALFSPACE, 0, 1,  2, -3,  2),
        (F.GRAM_C0_HALFSPACE, 1, 0, -1,  3,  2), (F.GRAM_C0_HALFSPACE, 1, 0,  2, -2,  6),
        (F.GRAM_C1_INTERVAL,  0, -4, 1,  9,  0), (F.GRAM_C1_INTERVAL,  0, -2, 4, -7,  0),
        (F.GRAM_C1_INTERVAL,  1, -3, 2,  6,  0), (F.GRAM_C1_INTERVAL,  1,  0, 5, -8,  0),
        (F.GRAM_C2_PARITY,    0, 0b1011, 1,  2,  3), (F.GRAM_C2_PARITY, 0, 0b1101, 0, -2,  5),
        (F.GRAM_C2_PARITY,    1, 0b0111, 1,  3, -2), (F.GRAM_C2_PARITY, 1, 0b1001, 0, -1,  7),
    ]
    fams = ("TINY", "RARE", "BURST", "OFTEN", "GROWS", "BELL", "WIDE", "ONE_SIDE")
    tot_ex_v3 = tot_wr_v3 = 0
    th_hyps = [(F.GRAM_C0_HALFSPACE, 0, 0, th, 3, 4) for th in range(-16, 17)]
    th_pool = [(x0, 0, 0) for x0 in range(-16, 17)]
    th_costs = [4 if (x0 & 1) == 0 else 1 for x0, _, _ in th_pool]
    def case(name,H,P,t=0,b=12,c=None,use=True,noisy=False,allow=True,m=2,q=None,fn=None,source=0):
        return name,H,P,t,b,c or [1]*len(P),use,noisy,allow,m,q if q!=None else [0]*len(P),fn or (lambda i,x,y,z,s:F.eval_hyp(H[t],x,y,z)),source
    for name,use,m in [('halve',False,1),('blind',False,2),('aware',True,2)]:
        for t in range(33):yield case(name,th_hyps,th_pool,t,14,th_costs,use,m=m)
    for use in (False,True):
        for t in range(16):yield case('multi'+str(int(use)),hyps16,pool_3d,t,16,[4 if abs(x)==6 else 2 if abs(y)>=4 else 1 for x,y,z in pool_3d],use)
    P=pool_1d
    H=[L_t,L_r]
    yield case('hidden',hyps_g1,P)
    yield case('empty',[],P,fn=lambda *a:0)
    yield case('empty',H,[])
    yield case('empty',H,P,b=0)
    yield case('empty',H,P,q=[])
    yield case('masked',H,P,q=[int(x>0) for x,y,z in P])
    yield case('single',[L_t],P)
    yield case('alien',[L_t],P,fn=lambda *a:99)
    yield case('inactive',hyps_g3,P,b=8,fn=lambda i,x,y,z,s:F.eval_hyp(str_g3,x,y,z))
    yield case('all99',H,P,fn=lambda *a:99)
    yield case('spoof',H,P,b=10,fn=lambda i,x,y,z,s:17 if x==8 else F.eval_hyp(L_t,x,y,z))
    yield case('triple',H,P,b=18,fn=lambda i,x,y,z,s:99 if x>=6 else F.eval_hyp(L_t,x,y,z))
    yield case('flicker',H,P,fn=lambda i,x,y,z,s:99 if s==0 else F.eval_hyp(L_t,x,y,z))
    yield case('credit',[(3,L_t,L_r),(3,L_r,L_r)],P,source=2)
    yield case('morphism',[(0,0,0,-8,8,1),(0,0,0,-8,-2,1)],P,1,source=4)
    yield case('lie',H,P,source=4)
    yield case('loop',H,P,b=36,noisy=True,source=4,fn=lambda i,x,y,z,s:99 if x==8 else F.eval_hyp(L_t,x,y,z)+(50 if random.Random(230+s).randrange(100)<15 else 0))
    for k in range(21):
        yield case('often_pins' if k<20 else 'stuck',H,P,b=24,noisy=True,fn=lambda i,x,y,z,s:99 if k==20 and x==8 else F.eval_hyp(L_t,x,y,z)+gen_a004_noise_scalar('OFTEN',random.Random((44000+k*97 if k<20 else 49999)+s),x,z))
    for fi,name in enumerate(fams):
        for sd in range(10):
            t=(fi*10+sd)%16
            yield case(name,hyps16,pool_3d,t,36,noisy=True,allow=False,fn=lambda i,x,y,z,s:F.eval_hyp(hyps16[t],x,y,z)+gen_a004_noise_scalar(name,random.Random(89000+fi*1000+sd*37+s),x,z))
    for tr in range(30):
        yield case('stranger',hyps16[:8],pool_3d,b=24,noisy=tr>=15,allow=False,fn=lambda i,x,y,z,s:(x*x+1,x*y+5,abs(x)*3-4)[tr%3]+(random.Random(78000+tr*31+s).randint(-4,4) if tr>=15 else 0))
    for sd in range(2026122611,2026122617):
        rr=random.Random(sd)
        for g in range(3):
            bank=[]
            while len(bank)<8:
                a=gen_rand_law(rr,g)
                if all(any(F.eval_hyp(a,*p)!=F.eval_hyp(b,*p) for p in pool_3d) for b in bank):bank.append(a)
            rc=[rr.choice((1,2,4)) for _ in pool_3d]
            t=rr.randrange(8)
            j=rr.randrange(60)
            yield case('sealed',bank,pool_3d,t,18,rc,fn=lambda i,x,y,z,s:999 if i==j else F.eval_hyp(bank[t],x,y,z))

            if not any(F.eval_hyp(bank[t],*p) for p in pool_3d):
                yield case('extended',bank,pool_3d+[(0,1,1),(3,1,1)],t,18,rc+[1,1],fn=lambda i,x,y,z,s:999 if i==j else F.eval_hyp(bank[t],x,y,z))

    for seed in range(20):yield case('weak',[(0,0,0,-8,0,1),(0,0,0,-8,0,2)],P,b=36,noisy=True,allow=False,fn=lambda i,x,y,z,s:1+random.Random(911+seed*100+s).randint(-8,8))

def cases():
    yield from original_cases()
    for case in original_cases():
        name,H,P,t,b,c,use,n,a,m,q,fn,source=case
        if name=='sealed':
            yield ('expanded_v02',H,P+[(0,1,1),(3,1,1)],t,b,c+[1,1],use,n,a,m,q+[0,0],fn,source)

def inspect():
    from collections import defaultdict,Counter
    stats=defaultdict(Counter)
    for name,H,P,t,b,c,use,n,a,m,q,fn,source in cases():
        r=F.run_forage_session_v3(H,P,fn,b,c,use,n,allow_quarantine=a,min_clean_coords=m,initial_quarantined=q)
        stats[name][r[0],r[2]==t,r[5]]+=1
        stats[name]['cost']+=r[4]
        stats[name]['max']=max(stats[name]['max'],r[3])
    for k,v in stats.items():print(k,v)








def fixtures():
    import array
    data=array.array('i')
    for name,H,P,t,b,c,use,n,a,m,q,fn,source in cases():
        idx={'multi0':0,'halve':1,'WIDE':2,'spoof':3,'inactive':4,'loop':6}.get(name,-1)
        data.extend([len(H),len(P),len(q),b,m,use,n,a,source,idx])
        for h in H:data.extend((*h[1],*h[2],1) if h[0]==3 else (*h,0,0,0,0,0,0,0))
        for p,cost in zip(P,c):data.extend((*p,cost))
        data.extend(q)
        data.extend(fn(i,*p,s) for i,p in enumerate(P) for s in range(b))
    return data.tobytes()

def mix(h,v):
    z=h^v
    return ((z<<23|z>>41)*0x9e3779b97f4a7c15)&((1<<64)-1)

def verify(root):
    rows=json.loads((root/'forage_law_run_raw.json').read_text())
    snap=(root/'forage_law_snapshot.bin').read_bytes()
    assert hashlib.sha256(snap[:-32]).digest()==snap[-32:]
    last=0
    for offset in range(0,len(snap)-32,64):
        words=list(struct.unpack_from('<8Q',snap,offset))
        assert words[4]==1+offset//64
        digest=words[5];words[5]=0
        for w in words:last=mix(last,w)
        assert last==digest
    assert len(snap)==64*(len(rows)-1)+32
    calm=[0]*200
    for i in range(15):calm[10+i*12]=50 if i%2==0 else -50
    spike=[0]*160
    for i in range(10,160,14):spike[i]=-50 if not i&2 else 10**9
    for row,x in zip(rows,[calm,spike]+[[0]*60+[r]*60 for r in (4,-4,10**9)]):
        assert tuple(row)==F.cusum_monitor_hardened(x)
    lut=0
    for i in range(69633):lut=mix(lut,F.pow2_neg_q16(i))
    assert rows[5]==[lut]
    stats={}
    failures=[]
    paired=[]
    original=root.parents[1]/'run1'
    old=json.loads((original/'forage_law_run_raw.json').read_text())
    assert rows[:len(old)]==old
    assert snap.startswith((original/'forage_law_snapshot.bin').read_bytes()[:-32])
    assert (root/'inputs.bin').read_bytes().startswith((original/'inputs.bin').read_bytes())
    for idx,case in enumerate(cases(),6):
        name,H,P,t,b,c,use,n,a,m,q,fn,source=case
        trace=[]
        def read(i,*args):
            trace.append(i)
            return fn(i,*args)
        out=F.run_forage_session_v3(H,P,read,b,c,use,n,allow_quarantine=a,min_clean_coords=m,initial_quarantined=q)
        if rows[idx]!=[*out,trace]:print(idx,name,rows[idx],out,trace,file=sys.stderr)
        st,tag,w,spent,cost,j,d=rows[idx][:7]
        if name in ('sealed','expanded_v02'):
            key=hashlib.sha256(repr((H,t,P[:60],c[:60],q[:60],b,[fn(i,*p,0) for i,p in enumerate(P[:60])])).encode()).hexdigest()
            if name=='sealed':
                paired.append(dict(seed=2026122611+len(paired)//3,grammar=H[0][0],key=key,old=rows[idx],truth=t))
            else:
                pair=paired[stats.get(name,{}).get('count',0)]
                assert pair['key']==key and len(P)==62 and len(set(P))==62
                assert w==t and st==tag==1 and spent<=18 and d>=2
                pair['new']=rows[idx]
                pair['active_support']=[i for i in set(trace) if fn(i,*P[i],0)==F.eval_hyp(H[t],*P[i])!=0]
                assert pair['active_support']
        v=stats.setdefault(name,dict(count=0,exact=0,wrong=0,cost=0,max_probes=0,pins=0))
        v['count']+=1;v['cost']+=cost;v['pins']+=j
        v['max_probes']=max(v['max_probes'],spent)
        v['exact']+=st==1 and t==w and name!='stranger'
        v['wrong']+=st==1 and (w!=t or name=='stranger')
        required={'hidden':3,'empty':6,'masked':5,'alien':4,'inactive':4,'all99':4,'weak':2}
        if name in required:assert st==required[name],(name,st)
        if name=='hidden':assert spent==1
        if name=='masked':assert spent==0
        if name=='single':assert spent==2
        if name=='loop':assert d>=4
        if name in ('spoof','stuck','loop','flicker','triple'):assert j==(3 if name=='triple' else 1)
        if name=='sealed' and st!=1:
            assert st==2 and all(F.eval_hyp(H[t],*p)==0 for p in P)
            failures.append(dict(index=idx,law=H[t],reason='no active witness on frozen domain'))
        if rows[idx]!=[*out,trace]:stats['errors']=stats.get('errors',0)+1
    assert idx+1==len(rows)
    for k,v in stats.items():
        if k=='errors':continue
        assert v['wrong']==0,(k,v)
        if k in ('halve','blind','aware','multi0','multi1','single','spoof','triple','flicker','credit','morphism','lie','loop','often_pins','stuck','extended'):assert v['exact']==v['count'],(k,v)
    assert stats['often_pins']['pins']==0
    assert stats['halve']['max_probes']<=6
    assert stats['aware']['cost']<stats['blind']['cost'] and stats['multi1']['cost']<stats['multi0']['cost']
    exact=sum(v['exact'] for k,v in stats.items() if k.isupper())
    assert exact>=72 and stats['BURST']['exact']>=9 and stats['WIDE']['exact']>=6
    assert rows[0][0]==rows[1][0]==0 and rows[2][1]==rows[3][1]==71
    assert len(failures)==1 and stats['sealed']['exact']==17 and stats['expanded_v02']['exact']==stats['expanded_v02']['count']==18
    assert not stats.get('errors')
    (root.parent/'paired-domains.json').write_text(json.dumps(paired,indent=2))
    print(json.dumps(dict(fr_g6='PASS_EXPANDED_V02',original='PARTIAL',exceptions=failures,noisy_exact=exact,records=len(rows)-1,mismatches=stats.get('errors',0),cases=stats,cusum=rows[:5]),indent=2))

if __name__=='__main__':
    root=Path(sys.argv[1])
    if '--fixtures' in sys.argv:
        data=fixtures()
        for d in ('run1','run2'):(root/d/'inputs.bin').write_bytes(data)
    else:verify(root)




"""Supplementary paired sensor failure check using the same compiled binary."""
from verify_forage_law import cases, F
from pathlib import Path
import json, array, sys
root=Path.cwd()
data=array.array('i')
expected=[]
for name,H,P,t,b,c,use,n,a,m,q,fn,source in cases():
    if name!='expanded_v02':continue
    for jam in (60,61):
        def y(i,*args):
            return 999 if i==jam else F.eval_hyp(H[t],*P[i])
        trace=[]
        def callback(i,*args):
            trace.append(i)
            return y(i)
        result=F.run_forage_session_v3(H,P,callback,b,c,use,n,allow_quarantine=a,min_clean_coords=m,initial_quarantined=q)
        expected.append((jam,t,[*result,trace]))
        data.extend([len(H),len(P),len(q),b,m,use,n,a,source,-1])
        for h in H:data.extend((*h,0,0,0,0,0,0,0))
        for p,cost in zip(P,c):data.extend((*p,cost))
        data.extend(q)
        data.extend(y(i) for i in range(len(P)) for s in range(b))
base=(root.parent/'run1'/'inputs.bin').read_bytes()
if '--fixtures' in sys.argv:
    (root/'inputs.bin').write_bytes(base+data.tobytes())
else:
    original=json.loads((root.parent/'run1'/'forage_law_run_raw.json').read_text())
    actual=json.loads((root/'forage_law_run_raw.json').read_text())
    assert actual[:len(original)]==original
    rows=actual[len(original):]
    assert len(rows)==len(expected)==36
    assert all(r==x for r,(_,_,x) in zip(rows,expected))
    print(json.dumps(dict(trials=len(rows),exact=sum(r[2]==t for r,(_,t,_) in zip(rows,expected)),wrong=sum(r[0]==1 and r[2]!=t for r,(_,t,_) in zip(rows,expected)),pins=sum(r[5] for r in rows),mismatches=0),indent=2))

import csv,json,math
from pathlib import Path
import numpy as np
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
p=D/'DEV-CENSUS-RAW.json'; j=json.loads(p.read_text(encoding='utf-8-sig')); q=j['dimensionless_feature_quantiles']
root=Path(r'D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus')
ranks={}
for inst in ('ALL','US500','DE40'):
    recs=[x for x in j['file_bindings'] if x['table']=='features' and (inst=='ALL' or x['instrument']==inst)]
    total=sum(x['rows'] for x in recs)
    cols=[]
    for key,x in sorted(q.items()):
        a=key.split('|')
        if len(a)==3 and a[0]=='features' and a[2]==inst and x['population_values_seen']==total: cols.append(a[1])
    rows=[]
    for f in recs:
        with (root/f['relative_path']).open('r',encoding='utf-8-sig',newline='') as h:
            rd=csv.DictReader(h,delimiter='\t')
            for row in rd:
                vals=[]
                for col in cols:
                    try: v=float(row[col])
                    except (ValueError,TypeError): raise RuntimeError(f'full-support field unexpectedly missing: {f["relative_path"]} {col}')
                    if not math.isfinite(v): raise RuntimeError('nonfinite in selected full-support feature')
                    vals.append(v)
                rows.append(vals)
    assert len(rows)==total,(inst,len(rows),total)
    a=np.asarray(rows,dtype=float); ev=np.maximum(np.linalg.eigvalsh(np.cov(a,rowvar=False)),0.0); tv=float(ev.sum()); probs=ev/tv if tv>0 else ev
    er=float(np.exp(-np.sum(probs[probs>0]*np.log(probs[probs>0])))) if tv>0 else 0.0
    pr=float(tv*tv/(ev@ev)) if tv>0 and float(ev@ev)>0 else 0.0
    desc=ev[::-1]; c=np.cumsum(desc)/tv if tv>0 else np.zeros_like(desc); r95=int(np.searchsorted(c,.95)+1) if tv>0 else 0
    ranks[inst]={'complete_case_n':total,'d':len(cols),'feature_columns':cols,'effective_rank_entropy':er,'participation_ratio':pr,'r95':r95,'r95_cap_16':min(16,r95),'top16_variance_fraction':float(desc[:16].sum()/tv) if tv>0 else 0.0,'missing_policy':'full-coverage columns only, complete rows, no imputation'}
j['feature_complete_case_rank']=ranks
p.write_text(json.dumps(j,sort_keys=True,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
print(json.dumps({k:{x:y for x,y in v.items() if x!='feature_columns'} for k,v in ranks.items()},sort_keys=True))

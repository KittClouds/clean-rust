import json,hashlib
from pathlib import Path
import numpy as np
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
p=D/'DEV-CENSUS-RAW.json'; j=json.loads(p.read_text(encoding='utf-8-sig'))
q=j['dimensionless_feature_quantiles']; rank={}
for inst in ('ALL','US500','DE40'):
    total=sum(x['rows'] for x in j['file_bindings'] if x['table']=='features' and (inst=='ALL' or x['instrument']==inst))
    cols=[]; arrays=[]
    for key,x in sorted(q.items()):
        parts=key.split('|')
        if len(parts)==3 and parts[0]=='features' and parts[2]==inst and x['population_values_seen']==total and len(x['values'])==total:
            cols.append(parts[1]); arrays.append(x['values'])
    if len(cols)>=2 and total>1:
        a=np.asarray(arrays,dtype=float).T
        ev=np.maximum(np.linalg.eigvalsh(np.cov(a,rowvar=False)),0.0)
        totalvar=float(ev.sum()); probs=ev/totalvar if totalvar>0 else ev
        er=float(np.exp(-np.sum(probs[probs>0]*np.log(probs[probs>0])))) if totalvar>0 else 0.0
        pr=float(totalvar*totalvar/(ev@ev)) if totalvar>0 and float(ev@ev)>0 else 0.0
        desc=ev[::-1]; c=np.cumsum(desc)/totalvar if totalvar>0 else np.zeros_like(desc)
        r95=int(np.searchsorted(c,.95)+1) if totalvar>0 else 0
        rank[inst]={'complete_case_n':total,'d':len(cols),'feature_columns':cols,'effective_rank_entropy':er,'participation_ratio':pr,'r95':r95,'r95_cap_16':min(r95,16),'top16_variance_fraction':float(desc[:16].sum()/totalvar) if totalvar>0 else 0.0,'missing_policy':'complete-case over all selected full-coverage columns; no imputation'}
j['feature_complete_case_rank']=rank
life=j['structure_lifecycle']; states=life['states']; full=np.asarray(life['transition_count_matrix'],dtype=float); active=[i for i in range(len(states)) if full[i].sum()>0]
P=np.zeros((len(active),len(active)),float); cleared={}
for oi,i in enumerate(active):
    row=full[i,active]; den=float(row.sum()); cleared[states[i]]=int(den)
    if den:P[oi]=row/den
if len(active)>1:
    mags=sorted((float(abs(x)) for x in np.linalg.eigvals(P)),reverse=True); gap=1.0-mags[1]
else: mags=[1.0]; gap=None
life['spectral_eigenvalue_moduli_desc']=mags; life['spectral_gap_1_minus_abs_lambda2']=gap; life['cleared_denominator_active_transition_counts']=cleared; life['total_outgoing_transition_counts_by_state']={states[i]:int(full[i].sum()) for i in range(len(states))}; life['cleared_denominator_definition']='Rows to the terminal state RETIRED are excluded before row normalization; report denominator separately from raw outgoing counts.'
j['derived_stats_correction']='Recomputed complex-eigenvalue modulus correctly; complete-case feature rank uses only full-coverage finite dimensions and no imputation.'
p.write_text(json.dumps(j,sort_keys=True,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
print(json.dumps({'feature_rank':{k:{x:y for x,y in v.items() if x!='feature_columns'} for k,v in rank.items()},'gap':gap,'eigen_moduli':mags,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}))

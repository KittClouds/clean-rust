"""Separate postcommit semantic scoring and family-clustered fixed-policy analysis."""
import sys
from collections import defaultdict,Counter
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from surfaces import pairs,key
from infer import panels
from verify import label,certificate

def interval(k,n=60):return [float(beta.ppf(.025,k,n-k+1)) if k else 0.,float(beta.ppf(.975,k+1,n-k)) if k<n else 1.]
def distribution(values):
    a=np.asarray([v for v in values if v is not None],np.float64)
    return None if len(a)==0 else dict(minimum=float(a.min()),p05=float(np.quantile(a,.05)),median=float(np.median(a)),maximum=float(a.max()))

def metrics():
    for n,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/n)==h
    populations=panels();public={d:{r['case_id']:r for r in pop} for d,pop in populations.items()}
    oracle={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    records=list(rows(OUT/'REQUESTS.jsonl'));proofs=list(rows(OUT/'PROOFS.jsonl'))
    catalog=list(rows(OUT/'EVAL-CATALOG.jsonl'));details=[];errors=[];symbolic=[];vectors={};matrix={}
    idx={};fresh_groups=defaultdict(list);unrelated=Counter();probe_index={p['probe_id']:p for p in rows(OUT/'PROBE-SCORES.jsonl')}
    for r in records:
        row=public[r['domain']][r['case_id']];out=[f['premise_id'] for f in row['facts'] if f['child']==r['current']]
        assert len(out)<=1;target=out[0] if out else len(row['facts'])
        if r['domain']=='FRESH' and r['initial']:assert oracle[r['case_id']]['local_target']==target
        if r['policy']=='R':values=r['scores'];margin=values[target]-max(v for i,v in enumerate(values) if i!=target)
        else:
            values=r['contrasts']+[0.0]
            assert values[target] is not None
            competitors=[v for i,v in enumerate(values) if i!=target and v is not None]
            margin=values[target]-max(competitors) if competitors else None
        d=dict(domain=r['domain'],surface=r['surface'],condition=r['condition'],case_id=r['case_id'],family_id=r['family_id'],
            current=r['current'],initial=r['initial'],policy=r['policy'],target=target,choice=r['selected_action'],correct=r['selected_action']==target,
            target_margin=margin,eligible_count=r['eligible_count'])
        selected=r['selected_action']
        d['selected_role']='STOP' if selected==len(row['facts']) else ('OUTGOING' if row['facts'][selected]['child']==r['current'] else 'INCOMING' if row['facts'][selected]['parent']==r['current'] else 'UNRELATED')
        d['selected_packet']=None if selected==len(row['facts']) else {k:catalog[r['feature_ids'][selected]][k] for k in ('fact','question')}
        details.append(d);idx[r['domain'],r['surface'],r['condition'],r['case_id'],r['policy'],r['current']]=d
        if r['domain']=='FRESH' and r['initial']:
            fresh_groups[r['surface'],r['condition'],r['family_id'],r['policy']].append(d)
            for i,f in enumerate(row['facts']):
                if r['current'] not in (f['child'],f['parent']):
                    unrelated[r['policy']+'_occurrences']+=1
                    unrelated[r['policy']+'_selected']+=r['selected_action']==i
                    if r['policy']=='Q':assert r['contrasts'][i] is None
        if not d['correct']:errors.append(d)
    semantics={}
    for p in proofs:
        row=public[p['domain']][p['case_id']];assert certificate(row,p)
        expected=label(row);k=p['domain']+'|'+p['policy']
        v=semantics.setdefault(k,dict(roots=0,valid=0,oracle_correct=0,initial_errors=0,later_errors=0))
        v['roots']+=1;v['valid']+=p['valid'];v['oracle_correct']+=p['valid'] and p['label']==expected
        first=idx[p['domain'],p['surface'],p['condition'],p['case_id'],p['policy'],row['start']]
        v['initial_errors']+=not first['correct'];v['later_errors']+=first['correct'] and not p['valid']
    # Exact finite symbolic ceiling is produced after neural predictions were committed.
    from runtime import executor
    for row in populations['FRESH']:
        result=executor().execute(row,lambda cur:next((f['premise_id'] for f in row['facts'] if f['child']==cur),12))
        assert result['valid'] and certificate(row,result) and result['label']==label(row)
        symbolic.append(dict(case_id=row['case_id'],**result))
    family_ids=[r['family_id'] for r in rows(OUT/'FAMILIES.jsonl')]
    family_vectors=[]
    for policy in ('R','Q'):
        for c,n in pairs():
            for view in CONDITIONS:
                surface=key(c,n);bits=[];margins=[];correct=0
                for family in family_ids:
                    ds=fresh_groups[surface,view,family,policy]
                    assert len(ds)==2
                    bits.append(all(d['correct'] for d in ds));correct+=sum(d['correct'] for d in ds);margins.extend(d['target_margin'] for d in ds)
                k=policy+'|'+surface+'|'+view;vectors[k]=bits
                matrix[k]=dict(both_correct=sum(bits),decisions_correct=correct,decisions=120,exact_95_interval=interval(sum(bits)),margin=distribution(margins))
    primary={};array={}
    for policy in ('R','Q'):
        a=np.array([vectors[policy+'|'+key(c,n)+'|mixed'] for c,n in pairs()],bool).T;array[policy]=a
        joint=a.all(1);primary[policy]=dict(all35_mixed_pairs_joint_families=int(joint.sum()),exact_95_interval=interval(int(joint.sum())),
            surface_pair_successes=int(a.sum()),surface_pairs=int(a.size))
    rng=np.random.default_rng(stable([NAMESPACE,'bootstrap']));draw=rng.integers(0,60,(5000,60))
    change=(array['Q'].mean(1)-array['R'].mean(1));boot=change[draw].mean(1)
    effect=dict(Q_minus_R_mixed_mean_surface_pair_rate=float(change.mean()),family_cluster_95_interval=np.quantile(boot,[.025,.975]).tolist(),
        resamples=5000,unit='60families,siblings/surfaces/grammars kept together')
    for j,family in enumerate(family_ids):family_vectors.append(dict(family_id=family,success={k:v[j] for k,v in vectors.items()}))
    # Canonical raw policy must reproduce sealed parent scores and certificates exactly.
    parent={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB50/'REQUESTS.jsonl') if r['domain']!='FRESH'}
    exact=0
    for r in records:
        if r['domain']!='FRESH' and r['policy']=='R':
            old=parent[r['domain'],r['condition'],r['case_id'],r['current']]
            assert r['scores']==old['scores'] and r['selected_action']==old['choice'];exact+=len(r['scores'])
    oldproofs={(r['domain'],r['condition'],r['case_id']):r for r in rows(UB50/'PROOFS.jsonl') if r['domain']!='FRESH'}
    for p in proofs:
        if p['domain']!='FRESH' and p['policy']=='R':assert {k:v for k,v in p.items() if k!='policy'}==oldproofs[p['domain'],p['condition'],p['case_id']]
    probe_truth={r['probe_id']:r for r in rows(OUT/'PROBE-ORACLE.jsonl')};pd=[]
    for p in rows(OUT/'PROBE-PUBLIC.jsonl'):
        r=probe_index[p['probe_id']];truth=probe_truth[p['probe_id']]['applicable']
        pd.append(dict(probe_id=p['probe_id'],applicable=truth,question_role=p['question_role'],inspected_witness=p['inspected_witness'],
            R_correct=(r['R_action']==0)==truth,Q_correct=(r['Q_action']==0)==truth,**{k:r[k] for k in ('score','STOP_score','alternate_score','contrast')}))
    probes={}
    for scope in ('CURRENT','ALL'):
        ds=[d for d in pd if scope=='ALL' or d['question_role']==scope]
        probes[scope]=dict(packets=len(ds),R_correct=sum(d['R_correct'] for d in ds),Q_correct=sum(d['Q_correct'] for d in ds),
            valid=sum(d['applicable'] for d in ds),Q_false_positive=sum(not d['applicable'] and not d['Q_correct'] for d in ds),
            Q_false_negative=sum(d['applicable'] and not d['Q_correct'] for d in ds))
    witness=next(d for d in pd if d['inspected_witness']);old=read(UB50/'METRICS.json')['probe_metrics']
    assert witness['score']==old['witness_score'] and witness['STOP_score']==old['STOP_score']
    disposition='RELATIVE_EVIDENCE_OPERATIONAL_TRANSFER_SUPPORTED' if primary['Q']['all35_mixed_pairs_joint_families']==60 else 'PAIRWISE_SIGNAL_INSUFFICIENT_FOR_FULL_MENU_POLICY'
    initial={}
    for policy in ('R','Q'):
        ds=[d for d in details if d['domain']=='FRESH' and d['initial'] and d['policy']==policy]
        initial[policy]=dict(decisions=len(ds),correct=sum(d['correct'] for d in ds),STOP_correct=sum(d['correct'] for d in ds if d['target']==12),
            CONTINUE_correct=sum(d['correct'] for d in ds if d['target']!=12),margin=distribution([d['target_margin'] for d in ds]))
    return dict(disposition=disposition,primary=primary,paired_effect=effect,matrix=matrix,initial=initial,semantics=semantics,
        unrelated=dict(unrelated),probe_metrics=probes,inspected_witness=witness,raw_historical_exact_score_elements=exact,
        symbolic_siblings=len(symbolic),symbolic_all_correct=True,protected_evaluation_opened=False),details,errors,pd,family_vectors,symbolic

def main():
    check_freeze();m,d,e,p,f,s=metrics()
    write(OUT/'METRICS.json',m)
    for name,value in (('LOCAL-DECISION-LEDGER.jsonl',d),('EXECUTION-ERRORS.jsonl',e),('PROBE-DECISION-LEDGER.jsonl',p),('FAMILY-SUCCESS.jsonl',f),('SYMBOLIC-CERTIFICATES.jsonl',s)):jsonl(OUT/name,value)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-51',
        predictions_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),metrics_sha256=sha(OUT/'METRICS.json'),protected_evaluation='CLOSED'))
    print('FF51_METRICS',m['disposition'],m['primary'],m['initial'],flush=True)

if __name__=='__main__':main()

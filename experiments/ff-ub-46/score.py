"""Separate post-commit metric worker with independent local and graph checks."""
import sys
from collections import Counter
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from infer import panels
from verify import label,certificate
from surfaces import SURFACES

def committed():
    for n,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/n)==h,n

def summary(values):
    a=np.asarray(values,np.float64)
    return dict(minimum=float(a.min()),p05=float(np.quantile(a,.05)),median=float(np.median(a)),
        p95=float(np.quantile(a,.95)),maximum=float(a.max())) if len(a) else None

def exact_interval(success,n=60):
    return [float(beta.ppf(.025,success,n-success+1)) if success else 0.,float(beta.ppf(.975,success+1,n-success)) if success<n else 1.]

def disposition(matrix):
    a,b,c,d=[matrix[s+'|mixed']['both_correct']==60 for s in SURFACES]
    if not a:return 'QUERY_ANCHOR_CONTROL_FAILURE'
    if b and c and d:
        return 'QUERY_ANCHOR_RELEASE_SUPPORTED' if all(v['both_correct']==60 for v in matrix.values()) else 'QUERY_ANCHOR_GRAMMAR_INTERACTION'
    if not b and c:return 'CURRENT_ANCHOR_SENSITIVITY'
    if b and not c:return 'GOAL_ANCHOR_SENSITIVITY'
    if b and c and not d:return 'JOINT_QUERY_ANCHOR_INTERACTION'
    if not b and not c and d:return 'NONADDITIVE_QUERY_ANCHOR_SENSITIVITY'
    return 'QUERY_ROLE_INTERFACE_DEPENDENCE'

def metrics():
    committed();populations=panels();records=list(rows(OUT/'REQUESTS.jsonl'));proofs=list(rows(OUT/'PROOFS.jsonl'))
    public={d:{r['case_id']:r for r in p} for d,p in populations.items()}
    oracle={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    for row in populations['FRESH']:
        outgoing=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
        assert len(outgoing)<=1
        assert oracle[row['case_id']]['local_target']==(outgoing[0] if outgoing else 12)
        assert label(row)==oracle[row['case_id']]['label']==1
    initial={(r['surface'],r['condition'],r['case_id']):r for r in records if r['domain']=='FRESH' and r['initial']}
    assert len(initial)==1920
    catalog=list(rows(OUT/'CATALOG.jsonl'))
    audit={(r['surface'],r['condition'],r['case_id'],r['premise_id']):r for r in rows(OUT/'PUBLIC-PACKET-AUDIT.jsonl')}
    details=[];matrix={};vectors={};errors=[];unchanged=0
    for surface in SURFACES:
        for condition in CONDITIONS:
            corrects=[];signed=[];stop=[];continuing=[];errors_by_kind=Counter()
            for row in populations['FRESH']:
                r=initial[(surface,condition,row['case_id'])];t=oracle[row['case_id']];scores=r['scores'];target=t['local_target']
                assert len(scores)==13 and r['choice']==max(range(13),key=lambda j:scores[j])
                margin=scores[target]-max(v for i,v in enumerate(scores) if i!=target)
                correct=r['choice']==target;corrects.append(correct);signed.append(margin)
                (stop if t['state']=='STOP' else continuing).append(margin)
                wrong=max((j for j in range(13) if j!=target),key=lambda j:scores[j])
                failure=None if correct else 'STOP_WHEN_OUTGOING' if r['choice']==12 else 'INVALID_PREMISE_SELECTED'
                if failure:errors_by_kind[failure]+=1
                detail=dict(surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],state=t['state'],
                    target=target,choice=r['choice'],correct=correct,failure=failure,signed_margin=margin,
                    STOP_score=scores[-1],goal_trap_score=scores[t['trap_slot']],edited_score=scores[t['edited_slot']],
                    strongest_wrong=wrong,strongest_wrong_form='STOP' if wrong==12 else catalog[r['feature_ids'][wrong]]['form'],
                    edited_feature_id=r['feature_ids'][t['edited_slot']],
                    tokenization_stratum=audit[(surface,condition,row['case_id'],t['edited_slot'])]['tokenization_stratum'])
                details.append(detail)
                if not correct:errors.append(dict(kind='INITIAL_ACTION_ERROR',**detail))
            for i in range(0,120,2):
                a,b=[initial[(surface,condition,populations['FRESH'][j]['case_id'])] for j in (i,i+1)]
                edit=oracle[a['case_id']]['edited_slot']
                for j in range(13):
                    if j!=edit:assert a['scores'][j]==b['scores'][j];unchanged+=1
                assert all(a['feature_ids'][j]==b['feature_ids'][j] for j in range(12) if j!=edit)
            paired=[corrects[i] and corrects[i+1] for i in range(0,120,2)];key=surface+'|'+condition;vectors[key]=paired
            matrix[key]=dict(states=120,states_correct=sum(corrects),STOP_correct=sum(corrects[::2]),CONTINUE_correct=sum(corrects[1::2]),
                families=60,both_correct=sum(paired),exact_95_interval=exact_interval(sum(paired)),signed_margins=summary(signed),
                STOP_margins=summary(stop),CONTINUE_margins=summary(continuing),errors_by_kind=dict(errors_by_kind))
    family_vectors=[dict(family_id=f['family_id'],success={k:v[i] for k,v in vectors.items()}) for i,f in enumerate(rows(OUT/'FAMILIES.jsonl'))]
    rng=np.random.default_rng(read(OUT/'DESIGN-FREEZE.json')['statistics']['seed']);resamples=rng.integers(0,60,(5000,60))
    effects={};mixed={s:np.array(vectors[s+'|mixed'],int) for s in SURFACES}
    for name in ('B-A','C-A','D-A','D-B','D-C','D-B-C+A'):
        if name=='D-B-C+A':delta=mixed['D']-mixed['B']-mixed['C']+mixed['A']
        else:a,b=name.split('-');delta=mixed[a]-mixed[b]
        boot=delta[resamples].mean(1)
        effects[name]=dict(proportion_difference=float(delta.mean()),bootstrap_95=list(map(float,np.quantile(boot,[.025,.975]))),
            resamples=5000,degenerate=bool(np.all(boot==boot[0])),caveat='Repeated views remain clustered; all-pass zero difference does not establish zero error')
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r');scaler=np.load(OUT/'SELECTOR-SCALER.npz')
    bydetail={(d['surface'],d['condition'],d['case_id']):d for d in details};differences=[]
    for condition in CONDITIONS:
        for row in populations['FRESH']:
            for a,b in (('A','B'),('A','C'),('A','D'),('B','D'),('C','D')):
                ra,rb=[initial[(s,condition,row['case_id'])] for s in (a,b)]
                x,y=raw[ra['feature_ids']],raw[rb['feature_ids']];delta=x.astype(np.float64)-y
                scaled=(x-scaler['mean'])/scaler['std']-(y-scaler['mean'])/scaler['std']
                da,db=[bydetail[(s,condition,row['case_id'])] for s in (a,b)]
                differences.append(dict(comparison=a+'->'+b,condition=condition,case_id=row['case_id'],
                    raw_max_abs=float(np.abs(delta).max()),scaled_max_abs=float(np.abs(scaled).max()),
                    question_l2=float(np.linalg.norm(delta[:,:768])),premise_l2=float(np.linalg.norm(delta[:,768:])),
                    signed_margin_change=db['signed_margin']-da['signed_margin'],goal_trap_score_change=db['goal_trap_score']-da['goal_trap_score'],
                    STOP_score_identical=da['STOP_score']==db['STOP_score']))
    semantics={};later=[]
    for domain,pop in populations.items():
        for surface in (SURFACES if domain=='FRESH' else ('LEGACY',)):
            for condition in CONDITIONS:
                ps=[p for p in proofs if (p['domain'],p['surface'],p['condition'])==(domain,surface,condition)]
                valid=0;correct=0;later_count=0
                for p in ps:
                    row=public[domain][p['case_id']];assert certificate(row,p)
                    valid+=bool(p['valid']);correct+=bool(p['valid'] and p['label']==label(row))
                    if domain=='FRESH' and not p['valid']:
                        first=initial[(surface,condition,row['case_id'])]
                        if first['choice']==oracle[row['case_id']]['local_target']:
                            later_count+=1;later.append(dict(kind='DOWNSTREAM_OPERATION_ERROR',**p))
                semantics[domain+'|'+surface+'|'+condition]=dict(roots=len(ps),valid_certificates=valid,oracle_correct_roots=correct,
                    rejected_executions=len(ps)-valid,downstream_errors_after_correct_initial=later_count)
    parent={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB45/'REQUESTS.jsonl') if r['domain']!='FRESH'}
    parentproof={(p['domain'],p['condition'],p['case_id']):p for p in rows(UB45/'PROOFS.jsonl') if p['domain']!='FRESH'}
    exact=0
    for r in records:
        if r['domain']=='FRESH':continue
        previous=parent[(r['domain'],r['condition'],r['case_id'],r['current'])]
        assert r['scores']==previous['scores'] and r['choice']==previous['choice'];exact+=len(r['scores'])
    for p in proofs:
        if p['domain']=='FRESH':continue
        previous=parentproof[(p['domain'],p['condition'],p['case_id'])]
        assert all(p[k]==previous[k] for k in ('steps','supporting','visited','valid','label','reason'))
    strata={}
    for s in SURFACES:
        for stratum in ('SAME_COUNT_SIGNATURE','CHANGED_COUNT_SIGNATURE'):
            ds=[d for d in details if d['surface']==s and d['tokenization_stratum']==stratum]
            strata[s+'|'+stratum]=dict(states=len(ds),correct=sum(d['correct'] for d in ds),signed_margins=summary([d['signed_margin'] for d in ds]))
    strong=all(matrix[s+'|mixed']['both_correct']==60 for s in SURFACES)
    return dict(identity='FF-UB-46',disposition=disposition(matrix),primary_D_mixed=matrix['D|mixed'],
        A_control_pass=matrix['A|mixed']['both_correct']==60,strong_bounded_transfer_pass=strong,
        all_surface_grammar_cells_pass=all(v['both_correct']==60 for v in matrix.values()),matrix=matrix,
        family_level_effects=effects,tokenization_strata=strata,semantics=semantics,
        initial_errors=len(errors),later_errors=len(later),invalid_initial_actions=len(errors),
        exact_unchanged_sibling_scores=unchanged,historical_bit_exact_score_elements=exact,
        semantic_label_changes_across_surfaces=0,independent_families=60,primary_decisions=1920,
        symbolic_rule_ceiling_correct=1920,predictions_committed_before_oracle=True,protected_evaluation_opened=False),details,differences,errors+later,family_vectors

def main():
    check_freeze();m,d,f,e,v=metrics();write(OUT/'METRICS.json',m)
    for name,values in (('LOCAL-DECISION-LEDGER.jsonl',d),('MATCHED-DIFFERENCES.jsonl',f),('ERRORS.jsonl',e),('FAMILY-SUCCESS.jsonl',v)):
        jsonl(OUT/name,values)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-46',
        prediction_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),terminal_evaluation='After committed predictions',
        fitting=False,thresholding=False,diagnostic_inspection='No post-result repair',protected_evaluation='CLOSED'))
    print('FF46_SCORED',m['disposition'],{k:v['both_correct'] for k,v in m['matrix'].items()},flush=True)

if __name__=='__main__':main()

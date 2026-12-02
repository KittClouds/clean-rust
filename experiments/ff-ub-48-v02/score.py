"""Post-commit oracle worker, family-cluster effects and explicit preservation."""
import sys
from collections import Counter
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from infer import panels
from surfaces import mapping
from verify import label,certificate

def summary(values):
    x=np.asarray(values,np.float64)
    return dict(minimum=float(x.min()),p05=float(np.quantile(x,.05)),median=float(np.median(x)),maximum=float(x.max())) if len(x) else None

def interval(k,n=60):return [float(beta.ppf(.025,k,n-k+1)) if k else 0.,float(beta.ppf(.975,k+1,n-k)) if k<n else 1.]

def metrics():
    for name,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/name)==h
    populations=panels();public={d:{r['case_id']:r for r in pop} for d,pop in populations.items()}
    oracle={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    records=list(rows(OUT/'REQUESTS.jsonl'));proofs=list(rows(OUT/'PROOFS.jsonl'))
    initial={(r['arm'],r['condition'],r['case_id']):r for r in records if r['domain']=='FRESH' and r['initial']}
    assert len(initial)==4800
    for row in populations['FRESH']:
        out=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
        assert oracle[row['case_id']]['local_target']==(out[0] if out else 12) and label(row)==1
    catalog=list(rows(OUT/'EVAL-CATALOG.jsonl'));details=[];vectors={};matrix={};effects={};family_rows=[]
    rng=np.random.default_rng(stable([NAMESPACE,'bootstrap']));resamples=rng.integers(0,60,(5000,60))
    for group,anchor in GROUPS.items():
        pop=[r for r in populations['FRESH'] if r['group']==group]
        for arm in MODELS:
            for condition in CONDITIONS:
                success=[];margins=[];decoy_choices=0;strata={}
                for row in pop:
                    r=initial[arm,condition,row['case_id']];t=oracle[row['case_id']];scores=r['scores'];target=t['local_target']
                    assert len(scores)==13 and r['choice']==int(np.argmax(scores))
                    margin=scores[target]-max(s for j,s in enumerate(scores) if j!=target);correct=r['choice']==target
                    success.append(correct);margins.append(margin)
                    m=mapping(row,row['start'],anchor)
                    decoys=[j for j,f in enumerate(row['facts']) if m[f['child']]=='Entity0' and f['child']!=row['start']]
                    if anchor:assert decoys
                    picked=r['choice'] in decoys;decoy_choices+=picked
                    critical=t['edited_slot'];tok=catalog[r['feature_ids'][critical]]['tokenization'];signature=str(tok['signature'])
                    bucket=strata.setdefault(signature,dict(states=0,correct=0));bucket['states']+=1;bucket['correct']+=correct
                    details.append(dict(arm=arm,group=group,anchor=anchor,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                        state=t['state'],target=target,choice=r['choice'],correct=correct,signed_margin=margin,
                        STOP_score=scores[-1],edited_score=scores[critical],trap_score=scores[t['trap_slot']],
                        Entity0_decoy_slots=decoys,Entity0_decoy_selected=picked,critical_signature=tok['signature'],
                        critical_historical_packet=catalog[r['feature_ids'][critical]]['historical']))
                paired=[success[i] and success[i+1] for i in range(0,120,2)];key=arm+'|'+group+'|'+condition;vectors[key]=paired
                matrix[key]=dict(families=60,both_correct=sum(paired),exact_95_interval=interval(sum(paired)),
                    STOP_correct=sum(success[::2]),CONTINUE_correct=sum(success[1::2]),states_correct=sum(success),
                    signed_margins=summary(margins),Entity0_decoy_selections=decoy_choices,tokenization_strata=strata)
        for condition in CONDITIONS:
            delta=np.array(vectors['MOVING|'+group+'|'+condition],int)-np.array(vectors['CONTROL|'+group+'|'+condition],int)
            boot=delta[resamples].mean(1);effects[group+'|'+condition]=dict(paired_proportion_difference=float(delta.mean()),
                family_bootstrap_95=list(map(float,np.quantile(boot,[.025,.975]))),resamples=5000,degenerate=bool(np.all(boot==boot[0])))
        for i in range(60):family_rows.append(dict(family_id=pop[2*i]['family_id'],group=group,
            success={arm+'|'+c:vectors[arm+'|'+group+'|'+c][i] for arm in MODELS for c in CONDITIONS}))
    semantics={};later=[]
    for arm in MODELS:
        for domain,pop in populations.items():
            for condition in CONDITIONS:
                ps=[p for p in proofs if (p['arm'],p['domain'],p['condition'])==(arm,domain,condition)]
                valid=correct=downstream=0
                for p in ps:
                    row=public[domain][p['case_id']];assert certificate(row,p)
                    valid+=bool(p['valid']);correct+=bool(p['valid'] and p['label']==label(row))
                    if domain=='FRESH' and not p['valid'] and initial[arm,condition,row['case_id']]['choice']==oracle[row['case_id']]['local_target']:
                        downstream+=1;later.append(dict(arm=arm,condition=condition,case_id=row['case_id'],reason=p['reason'],steps=p['steps']))
                semantics[arm+'|'+domain+'|'+condition]=dict(roots=len(ps),valid=valid,oracle_correct=correct,rejected=len(ps)-valid,
                    later_failures_after_correct_initial=downstream)
    previous={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB47/'REQUESTS.jsonl') if r['domain']!='FRESH'}
    exact=0;preservation={}
    for arm in MODELS:
        changed=0
        for r in records:
            if r['domain']=='FRESH' or r['arm']!=arm:continue
            p=previous.get((r['domain'],r['condition'],r['case_id'],r['current']))
            if p is not None:
                changed+=r['choice']!=p['choice']
                if arm=='CONTROL':assert r['scores']==p['scores'];exact+=len(r['scores'])
        preservation[arm]=dict(changed_choices_on_shared_visited_states=changed,
            roots_oracle_correct=sum(v['oracle_correct'] for k,v in semantics.items() if k.startswith(arm+'|') and '|FRESH|' not in k),
            roots_total=sum(v['roots'] for k,v in semantics.items() if k.startswith(arm+'|') and '|FRESH|' not in k))
    assert preservation['CONTROL']['roots_oracle_correct']==preservation['CONTROL']['roots_total']
    canonical=matrix['MOVING|CANONICAL|mixed']['both_correct']==60
    taught=all(matrix['MOVING|'+g+'|mixed']['both_correct']==60 for g in ('TAUGHT_FAMILIAR','TAUGHT_UNSEEN'))
    held=all(matrix['MOVING|'+g+'|mixed']['both_correct']==60 for g in ('HELDOUT_FAMILIAR','HELDOUT_UNSEEN'))
    preserved=preservation['MOVING']['roots_oracle_correct']==preservation['CONTROL']['roots_oracle_correct']
    decoys=sum(d['Entity0_decoy_selected'] for d in details if d['arm']=='MOVING')
    if not canonical or not preserved:disposition='CANONICAL_PRESERVATION_REGRESSION'
    elif taught and held and not decoys:disposition='GENERALIZED_MOVING_CURRENT_REPAIR_SUPPORTED'
    elif taught and not held:disposition='TAUGHT_ANCHOR_REPAIR_ONLY'
    elif any(matrix['MOVING|'+g+'|mixed']['both_correct']>matrix['CONTROL|'+g+'|mixed']['both_correct'] for g in GROUPS if g!='CANONICAL'):
        disposition='PARTIAL_MOVING_CURRENT_REPAIR'
    else:disposition='HEAD_ONLY_REPAIR_UNSUCCESSFUL'
    # Exact local-text overlap distinguishes novel worlds from novel features.
    train_text={r['text'] for r in rows(OUT/'TRAIN-CATALOG.jsonl')};novelty={}
    for group in GROUPS:
        ds=[d for d in details if d['arm']=='MOVING' and d['group']==group];count=Counter()
        for d in ds:
            r=initial['MOVING',d['condition'],d['case_id']];t=oracle[d['case_id']]
            for j,fid in enumerate(r['feature_ids']):
                p=catalog[fid];kind='critical' if j==t['edited_slot'] else 'other'
                count[kind+'|'+('TRAIN_exact_match' if p['text'] in train_text else 'TRAIN_novel')]+=1
                count[kind+'|'+('historical_match' if p['historical'] else 'historical_novel')]+=1
        novelty[group]=dict(count)
    m=dict(identity='FF-UB-48',disposition=disposition,matrix=matrix,family_cluster_arm_effects=effects,
        historical_preservation=preservation,control_exact_score_elements=exact,novelty=novelty,
        initial_errors_by_arm={a:sum(not d['correct'] for d in details if d['arm']==a) for a in MODELS},
        later_errors_by_arm={a:sum(p['arm']==a for p in later) for a in MODELS},
        strong_pass=canonical and taught and held and preserved and not decoys,
        all_MOVING_grammar_groups_pass=all(v['both_correct']==60 for k,v in matrix.items() if k.startswith('MOVING|')),
        semantics=semantics,protected_evaluation_opened=False,predictions_committed_before_oracle=True)
    return m,details,family_rows,later

def main():
    check_freeze();m,d,f,l=metrics();write(OUT/'METRICS.json',m)
    for name,data in (('LOCAL-DECISION-LEDGER.jsonl',d),('FAMILY-SUCCESS.jsonl',f),('LATER-ERRORS.jsonl',l)):
        jsonl(OUT/name,data)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-48',
        prediction_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),thresholding=False,post_result_repair=False,protected_evaluation='CLOSED'))
    print('FF48_SCORED',m['disposition'],{k:v['both_correct'] for k,v in m['matrix'].items()},flush=True)

if __name__=='__main__':main()

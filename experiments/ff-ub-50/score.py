"""Post-commit fixed-score boundary analysis and paired graph certificates."""
import re
import sys
from collections import Counter
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from surfaces import pairs,key
from infer import panels
from verify import label,certificate

def summary(values):
    a=np.asarray(values,np.float64)
    return dict(minimum=float(a.min()),median=float(np.median(a)),maximum=float(a.max()),p05=float(np.quantile(a,.05))) if len(a) else None

def interval(k,n=60):return [float(beta.ppf(.025,k,n-k+1)) if k else 0.,float(beta.ppf(.975,k+1,n-k)) if k<n else 1.]

def probe_metrics():
    public=list(rows(OUT/'PROBE-PUBLIC.jsonl'));truth={r['probe_id']:r for r in rows(OUT/'PROBE-ORACLE.jsonl')}
    score={r['probe_id']:r for r in rows(OUT/'PROBE-SCORES.jsonl')};details=[]
    for p in public:
        r=score[p['probe_id']];numbers=list(map(int,re.findall(r'Entity(\d+)',p['fact'])))
        if p['form']=='contains':numbers.reverse()
        q=int(re.findall(r'Entity(\d+)',p['question'])[0]);applicable=numbers[0]==q
        assert truth[p['probe_id']]['applicable']==applicable
        wins=r['score']>=r['STOP_score']
        details.append(dict(p,applicable=applicable,**{k:r[k] for k in ('score','STOP_score','margin')},
            premise_wins_two_action_argmax=wins,correct=wins==applicable))
    scopes={
        'CURRENT17_ORIGINAL_QUERY':[d for d in details if d['current_alias']==17 and d['question_role']=='CURRENT'],
        'ALL_CURRENTS_ORIGINAL_QUERY':[d for d in details if d['question_role']=='CURRENT'],
        'ALL_QUESTION_ROLES':details}
    distributions={}
    for name,ds in scopes.items():
        valid=[d for d in ds if d['applicable']];invalid=[d for d in ds if not d['applicable']]
        lo=min(valid,key=lambda d:d['score']);hi=max(invalid,key=lambda d:d['score'])
        distributions[name]=dict(probes=len(ds),valid=len(valid),invalid=len(invalid),
            valid_margin_summary=summary([d['margin'] for d in valid]),invalid_margin_summary=summary([d['margin'] for d in invalid]),
            valid_at_or_above_STOP=sum(d['premise_wins_two_action_argmax'] for d in valid),
            invalid_at_or_above_STOP=sum(d['premise_wins_two_action_argmax'] for d in invalid),
            min_valid_score=lo['score'],max_invalid_score=hi['score'],min_valid_minus_max_invalid=lo['score']-hi['score'],
            lowest_valid_probe=lo['probe_id'],highest_invalid_probe=hi['probe_id'],ties_with_STOP=sum(d['margin']==0 for d in ds))
    index={(d['current_alias'],d['neighbor_alias'],d['form'],d['direction'],d['question_role']):d for d in details}
    direction=[];question=[]
    for c,n in pairs():
        for form in FORMS:
            a=index[c,n,form,'IN','CURRENT'];b=index[c,n,form,'OUT','CURRENT']
            direction.append(dict(current=c,neighbor=n,form=form,incoming_score=a['score'],outgoing_score=b['score'],
                incoming_margin=a['margin'],outgoing_margin=b['margin'],both_directions_correct=a['correct'] and b['correct'],
                outgoing_minus_incoming=b['score']-a['score'],witness_pair=(c,n)==(17,16)))
            for edge in ('IN','OUT'):
                child='CURRENT' if edge=='OUT' else 'NEIGHBOR';parent='NEIGHBOR' if edge=='OUT' else 'CURRENT'
                a=index[c,n,form,edge,child];b=index[c,n,form,edge,parent];third=index[c,n,form,edge,'THIRD']
                question.append(dict(current=c,neighbor=n,form=form,direction=edge,child_query_probe=a['probe_id'],parent_query_probe=b['probe_id'],
                    child_minus_parent_score=a['score']-b['score'],child_minus_third_score=a['score']-third['score'],
                    child_query_correct=a['correct'],parent_query_correct=b['correct'],third_query_correct=third['correct']))
    falsepositives=[d for d in details if not d['applicable'] and d['premise_wins_two_action_argmax']]
    false_negatives=[d for d in details if d['applicable'] and not d['premise_wins_two_action_argmax']]
    witness=next(d for d in details if d['inspected_witness']);old=read(OUT/'INSPECTED-WITNESS.json')['occurrences'][0]
    witness_exact=witness['score']==old['score'] and witness['STOP_score']==old['STOP_score']
    return dict(distributions=distributions,probe_count=len(details),false_positives=len(falsepositives),false_negatives=len(false_negatives),
        inspected_witness_score_exact=witness_exact,witness_score=witness['score'],STOP_score=witness['STOP_score']),details,direction,question

def metrics():
    for n,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/n)==h
    selection=read(OUT/'ALIAS-SELECTION.json');pm,pd,direction,question=probe_metrics()
    probe_index={(d['current_alias'],d['neighbor_alias'],d['form'],d['direction']):d for d in pd if d['question_role']=='CURRENT'}
    populations=panels();public={d:{r['case_id']:r for r in pop} for d,pop in populations.items()}
    oracle={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')};records=list(rows(OUT/'REQUESTS.jsonl'));proofs=list(rows(OUT/'PROOFS.jsonl'))
    req={(r['domain'],r['surface'],r['condition'],r['case_id'],r['current']):r for r in records};assert len(req)==len(records)
    catalog=list(rows(OUT/'EVAL-CATALOG.jsonl'));matrix={};vectors={};details=[];score_checks=0;bad_score_checks=0
    for row in populations['FRESH']:
        t=oracle[row['case_id']];out=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
        assert t['local_target']==(out[0] if out else 12) and label(row)==1
    invariant_checks=invariant_bad=0
    for c,n in pairs():
        for condition in CONDITIONS:
            for i in range(60):
                a,b=populations['FRESH'][2*i:2*i+2];slot=oracle[a['case_id']]['edited_slot']
                ra=req['FRESH',key(c,n),condition,a['case_id'],a['start']]
                rb=req['FRESH',key(c,n),condition,b['case_id'],b['start']]
                for j in range(13):
                    if j==slot:continue
                    invariant_checks+=1;invariant_bad+=ra['scores'][j]!=rb['scores'][j]
            if n!=selection['neighbors'][0]:
                for row in populations['FRESH']:
                    slot=oracle[row['case_id']]['edited_slot']
                    a=req['FRESH',key(c,selection['neighbors'][0]),condition,row['case_id'],row['start']]
                    b=req['FRESH',key(c,n),condition,row['case_id'],row['start']]
                    for j in range(13):
                        if j==slot:continue
                        invariant_checks+=1;invariant_bad+=a['scores'][j]!=b['scores'][j]
    for c,n in pairs():
        surface=key(c,n)
        for condition in CONDITIONS:
            correct=[];margins=[]
            for row in populations['FRESH']:
                r=req['FRESH',surface,condition,row['case_id'],row['start']];t=oracle[row['case_id']];scores=r['scores'];target=t['local_target']
                assert r['choice']==int(np.argmax(scores));ok=r['choice']==target
                margin=scores[target]-max(v for j,v in enumerate(scores) if j!=target)
                correct.append(ok);margins.append(margin);slot=t['edited_slot']
                form=row['public_statement_forms'][slot] if condition=='mixed' else condition
                d='IN' if t['state']=='STOP' else 'OUT';probe=probe_index[c,n,form,d]
                exact=scores[slot]==probe['score'] and scores[-1]==probe['STOP_score'] and r['feature_ids'][slot]==probe['feature_id']
                score_checks+=1;bad_score_checks+=not exact
                details.append(dict(surface=surface,current_alias=c,neighbor_alias=n,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                    state=t['state'],target=target,choice=r['choice'],correct=ok,signed_target_margin=margin,edited_score=scores[slot],
                    STOP_score=scores[-1],edited_form=form,world_probe_score_exact=exact,inspected_witness_pair=(c,n)==(17,16)))
            pair=[correct[i] and correct[i+1] for i in range(0,120,2)];vectors[surface+'|'+condition]=pair
            matrix[surface+'|'+condition]=dict(families=60,both_correct=sum(pair),exact_95_interval=interval(sum(pair)),STOP_correct=sum(correct[::2]),
                CONTINUE_correct=sum(correct[1::2]),signed_target_margins=summary(margins),inspected_witness_recombination=(c,n)==(17,16))
    primary={}
    groups={
        'matched_familiar_neighbor_joint':[(17,n) for n in selection['exact_matched_familiar_neighbors']],
        'matched_unseen_neighbor':[(17,selection['exact_matched_unseen_neighbor'])],
        'changed_signature_unseen_neighbor':[(17,selection['changed_signature_unseen_neighbor'])],
        'matched_current_joint':[(c,16) for c in selection['exact_matched_currents']]}
    for name,ps in groups.items():
        vec=[all(vectors[key(c,n)+'|contains'][i] for c,n in ps) for i in range(60)]
        primary[name]=dict(active_paired_families=sum(vec),families=60,exact_95_interval=interval(sum(vec)),surfaces=[key(c,n) for c,n in ps])
    rng=np.random.default_rng(stable([NAMESPACE,'bootstrap']));samples=rng.integers(0,60,(5000,60));effects={}
    ref=np.asarray(vectors['C17_N16|mixed'],int)
    for c,n in pairs():
        delta=np.array(vectors[key(c,n)+'|mixed'],int)-ref;boot=delta[samples].mean(1)
        effects[key(c,n)]=dict(mean_paired_difference_vs_witness=float(delta.mean()),family_bootstrap_95=list(map(float,np.quantile(boot,[.025,.975]))),degenerate=bool(np.all(boot==boot[0])))
    semantics={};later=[];failures=[]
    for domain in populations:
        ps=[p for p in proofs if p['domain']==domain];counter=Counter()
        for p in ps:
            row=public[domain][p['case_id']];assert certificate(row,p)
            counter['roots']+=1;counter['valid']+=p['valid'];counter['oracle_correct']+=p['valid'] and p['label']==label(row)
            if domain=='FRESH' and not p['valid']:
                first=req[domain,p['surface'],p['condition'],p['case_id'],row['start']]
                initial_correct=first['choice']==oracle[row['case_id']]['local_target'];counter['later_errors' if initial_correct else 'initial_errors']+=1
                s=p['steps'][-1];r=req[domain,p['surface'],p['condition'],p['case_id'],s['current']]
                fid=None if s['choice']==12 else r['feature_ids'][s['choice']]
                error=dict(case_id=p['case_id'],family_id=row['family_id'],surface=p['surface'],condition=p['condition'],
                    phase='LATER' if initial_correct else 'INITIAL',reason=p['reason'],choice=s['choice'],feature_id=fid,
                    packet=None if fid is None else catalog[fid]['text'],scores=r['scores'])
                failures.append(error)
                if initial_correct:later.append(error)
        semantics[domain]=dict(counter)
    previous={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB49/'REQUESTS.jsonl') if r['domain']not in ('FRESH','INSPECTED')}
    previousproof={(p['domain'],p['condition'],p['case_id']):p for p in rows(UB49/'PROOFS.jsonl') if p['domain']not in ('FRESH','INSPECTED')}
    exact=0
    for r in records:
        if r['domain']=='FRESH':continue
        old=previous[r['domain'],r['condition'],r['case_id'],r['current']]
        assert old['scores']==r['scores'] and old['choice']==r['choice'];exact+=len(r['scores'])
    for p in proofs:
        if p['domain']=='FRESH':continue
        old=previousproof[p['domain'],p['condition'],p['case_id']]
        assert all(p[k]==old[k] for k in ('steps','supporting','visited','valid','label','reason'))
    scope=pm['distributions']['ALL_CURRENTS_ORIGINAL_QUERY']
    nonwitness_fp=[p for p in pd if p['question_role']=='CURRENT' and not p['applicable'] and p['premise_wins_two_action_argmax'] and not p['inspected_witness']]
    if bad_score_checks or invariant_bad or not pm['inspected_witness_score_exact']:disposition='SCORE_OR_RENDERING_INTERFACE_MISMATCH'
    elif scope['min_valid_minus_max_invalid']<=0:disposition='FINITE_LOCAL_SCORE_OVERLAP'
    elif not nonwitness_fp:disposition='ISOLATED_FALSE_POSITIVE_WITHIN_TESTED_GRID'
    else:disposition='BROADER_FALSE_POSITIVE_BOUNDARY'
    fam=[dict(family_id=r['family_id'],success={k:v[i] for k,v in vectors.items()}) for i,r in enumerate(rows(OUT/'FAMILIES.jsonl'))]
    m=dict(identity='FF-UB-50',disposition=disposition,primary=primary,matrix=matrix,probe_metrics=pm,
        exact_world_probe_score_checks=score_checks,world_probe_score_mismatches=bad_score_checks,semantics=semantics,
        unchanged_counterfactual_score_checks=invariant_checks,unchanged_counterfactual_score_mismatches=invariant_bad,
        historical_exact_score_elements=exact,family_cluster_effects=effects,late_errors=len(later),independent_families=60,
        witness_cell_excluded_from_fresh_primary=True,training_updates=0,backbone_updates=0,no_calibration=True,protected_evaluation_opened=False)
    return m,details,pd,direction,question,fam,failures

def main():
    check_freeze();m,d,p,edge,q,f,err=metrics();write(OUT/'METRICS.json',m)
    for name,value in (('LOCAL-DECISION-LEDGER.jsonl',d),('PROBE-DECISION-LEDGER.jsonl',p),('DIRECTION-FLIPS.jsonl',edge),
                       ('QUESTION-ONLY-EFFECTS.jsonl',q),('FAMILY-SUCCESS.jsonl',f),('EXECUTION-ERRORS.jsonl',err)):jsonl(OUT/name,value)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-50',
        commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),fitting=False,thresholding=False,post_result_repair=False,protected_evaluation='CLOSED'))
    print('FF50_SCORED',m['disposition'],'PRIMARY',m['primary'],'PROBES',m['probe_metrics'],flush=True)

if __name__=='__main__':main()

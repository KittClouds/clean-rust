"""Independent metrics worker; EVAL annotations are opened only after commitment."""
from collections import Counter
import numpy as np
from scipy.stats import beta
from common import *
from infer import panels
from verify import label,certificate

def committed():
    for n,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items(): assert sha(OUT/n)==h,n

def summary(values):
    v=np.asarray(values,np.float64)
    return dict(minimum=float(v.min()),p05=float(np.quantile(v,.05)),median=float(np.median(v)),
        p95=float(np.quantile(v,.95)),maximum=float(v.max()))

def exact_interval(success,n):
    return [float(beta.ppf(.025,success,n-success+1)) if success else 0.,
            float(beta.ppf(.975,success+1,n-success)) if success<n else 1.]

def metrics():
    committed(); populations=panels(); requests=list(rows(OUT/'REQUESTS.jsonl')); proofs=list(rows(OUT/'PROOFS.jsonl'))
    catalog=list(rows(OUT/'CATALOG.jsonl')); bycase={d:{r['case_id']:r for r in p} for d,p in populations.items()}
    annotations={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    for row in populations['FRESH']: assert label(row)==annotations[row['case_id']]['label']==1
    initial={(r['surface'],r['condition'],r['case_id']):r for r in requests if r['domain']=='FRESH' and r['initial']}
    packet_audit={(r['surface'],r['condition'],r['case_id'],r['premise_id']):r for r in rows(OUT/'PUBLIC-PACKET-AUDIT.jsonl')}
    details=[]; errors=[]; matrix={}; family_vectors=[]; scores_bycell={}
    for surface in ('A','B','C'):
        for condition in CONDITIONS:
            local=[]; signed=[]; stop_margins=[]; continue_margins=[]; pair=[]; trap_pairs=0
            for row in populations['FRESH']:
                r=initial[(surface,condition,row['case_id'])]; t=annotations[row['case_id']]
                target=t['local_target']; scores=np.array(r['scores'],np.float32); n=len(row['facts'])
                assert len(scores)==13; margin=float(scores[target])-float(np.delete(scores,target).max())
                correct=r['choice']==target; local.append(correct); signed.append(margin)
                (stop_margins if t['state']=='STOP' else continue_margins).append(margin)
                wrong=[i for i in range(13) if i!=target]; strongest=max(wrong,key=lambda i:scores[i])
                feat=catalog[r['feature_ids'][t['edited_slot']]]
                stratum=packet_audit[(surface,condition,row['case_id'],t['edited_slot'])]['tokenization_stratum']
                detail=dict(surface=surface,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                    state=t['state'],target=target,choice=r['choice'],correct=correct,signed_margin=margin,
                    STOP_score=float(scores[-1]),goal_trap_score=float(scores[t['trap_slot']]),
                    edited_score=float(scores[t['edited_slot']]),edited_feature_id=feat['feature_id'],
                    strongest_wrong=strongest,strongest_wrong_form='STOP' if strongest==12 else catalog[r['feature_ids'][strongest]]['form'],
                    tokenization_stratum=stratum,critical_identifier_pieces=feat['tokenization']['count_signature'])
                details.append(detail)
                if not correct: errors.append(dict(kind='INITIAL_ACTION_ERROR',**detail))
            for i in range(0,120,2):
                a,b=[initial[(surface,condition,populations['FRESH'][j]['case_id'])] for j in (i,i+1)]
                trap=annotations[a['case_id']]['trap_slot']
                assert a['feature_ids'][trap]==b['feature_ids'][trap]
                assert a['scores'][trap]==b['scores'][trap] and a['scores'][-1]==b['scores'][-1]
                pair.append(local[i] and local[i+1]); trap_pairs+=1
            key=surface+'|'+condition; scores_bycell[key]=pair
            matrix[key]=dict(states_correct=sum(local),states=120,STOP_correct=sum(local[::2]),CONTINUE_correct=sum(local[1::2]),
                both_correct=sum(pair),families=60,exact_95_interval=exact_interval(sum(pair),60),
                signed_margins=summary(signed),STOP_margins=summary(stop_margins),CONTINUE_margins=summary(continue_margins),
                goal_trap_sibling_score_identity_pairs=trap_pairs)
    for i,f in enumerate(rows(OUT/'FAMILIES.jsonl')):
        family_vectors.append(dict(family_id=f['family_id'],success={k:bool(v[i]) for k,v in scores_bycell.items()}))
    rng=np.random.default_rng(read(OUT/'DESIGN-FREEZE.json')['statistics']['seed'])
    samples=rng.integers(0,60,(5000,60)); effects={}
    for a,b in (('C','B'),('B','A'),('C','A')):
        v=np.array(scores_bycell[a+'|mixed'],int)-np.array(scores_bycell[b+'|mixed'],int)
        boot=v[samples].mean(1)
        effects[a+'-'+b]=dict(proportion_difference=float(v.mean()),bootstrap_95=list(map(float,np.quantile(boot,[.025,.975]))),
            whole_family_resamples=5000,degenerate_bootstrap=bool(np.all(boot==boot[0])),
            caveat='All-pass zero differences do not establish zero population error')
    # Representation movement is descriptive and never used to change decisions or thresholds.
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); scaler=np.load(OUT/'SELECTOR-SCALER.npz')
    differences=[]; bydetail={(r['surface'],r['condition'],r['case_id']):r for r in details}
    for condition in CONDITIONS:
        for row in populations['FRESH']:
            for a,b in (('A','B'),('B','C'),('A','C')):
                ra,rb=[initial[(s,condition,row['case_id'])] for s in (a,b)]
                x,y=raw[ra['feature_ids']],raw[rb['feature_ids']]
                d=x.astype(np.float64)-y; dx=(x-scaler['mean'])/scaler['std']-(y-scaler['mean'])/scaler['std']
                da,db=[bydetail[(s,condition,row['case_id'])] for s in (a,b)]
                differences.append(dict(comparison=a+'->'+b,condition=condition,case_id=row['case_id'],
                    raw_max_abs=float(np.abs(d).max()),scaled_max_abs=float(np.abs(dx).max()),
                    question_l2=float(np.linalg.norm(d[:,:768])),premise_l2=float(np.linalg.norm(d[:,768:])),
                    signed_margin_change=db['signed_margin']-da['signed_margin'],
                    goal_trap_score_change=db['goal_trap_score']-da['goal_trap_score'],
                    STOP_score_identical=da['STOP_score']==db['STOP_score']))
    semantics={}; invalid_primary=0; later_errors=[]
    for domain,pop in populations.items():
        for surface in (('A','B','C') if domain=='FRESH' else ('A',)):
            for condition in CONDITIONS:
                ps=[p for p in proofs if (p['domain'],p['surface'],p['condition'])==(domain,surface,condition)]
                valid=0; correct=0; later_fail=0
                for p in ps:
                    row=bycase[domain][p['case_id']]; assert certificate(row,p),'INVALID_ACCEPTED_CERTIFICATE'
                    valid+=bool(p['valid']); correct+=bool(p['valid'] and p['label']==label(row))
                    if domain=='FRESH':
                        r=initial[(surface,condition,row['case_id'])]; t=annotations[row['case_id']]
                        first_correct=r['choice']==t['local_target']
                        invalid_primary+=int(not p['valid'] and not first_correct)
                        if first_correct and not p['valid']:
                            later_fail+=1; later_errors.append(dict(kind='DOWNSTREAM_OPERATION_ERROR',**p))
                semantics[domain+'|'+surface+'|'+condition]=dict(roots=len(ps),valid_certificates=valid,
                    oracle_correct_roots=correct,later_errors_after_correct_initial=later_fail)
    errors+=later_errors
    parent={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB44/'R-REQUESTS.jsonl') if r['domain']!='FRESH'}
    checked=0
    for r in requests:
        if r['domain']=='FRESH': continue
        old=parent[(r['domain'],r['condition'],r['case_id'],r['current'])]
        assert old['scores']==r['scores'] and old['choice']==r['choice'],'HISTORICAL_ARITHMETIC_DRIFT'
        checked+=len(r['scores'])
    # Conditioned metrics use prespecified critical-packet strata; also retain all per-packet signatures.
    strata={}
    for surface in ('A','B','C'):
        for stratum in ('SAME_COUNT_SIGNATURE','CHANGED_COUNT_SIGNATURE'):
            ds=[d for d in details if d['surface']==surface and d['tokenization_stratum']==stratum]
            strata[surface+'|'+stratum]=dict(states=len(ds),correct=sum(d['correct'] for d in ds),
                signed_margins=summary([d['signed_margin'] for d in ds]) if ds else None)
    mixed={s:matrix[s+'|mixed']['both_correct'] for s in ('A','B','C')}
    fullC=all(matrix['C|'+f]['both_correct']==60 for f in CONDITIONS)
    if mixed['A']<60: disposition='CANONICAL_CONTROL_FAILURE'
    elif mixed['B']<60: disposition='IDENTIFIER_ASSIGNMENT_SENSITIVITY'
    elif mixed['C']<60: disposition='OUT_OF_CATALOG_IDENTIFIER_TRANSFER_LIMIT'
    elif any(v['both_correct']<60 for v in matrix.values()): disposition='SURFACE_GRAMMAR_INTERACTION'
    else: disposition='UNSEEN_IDENTIFIER_SURFACE_TRANSFER_SUPPORTED'
    strong=all(n==60 for n in mixed.values()) and invalid_primary==0 and read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json')['all_critical_C_novel']
    result=dict(identity='FF-UB-45',disposition=disposition,strong_bounded_transfer_pass=strong,
        all_C_grammar_views_60_of_60=fullC,primary_C_mixed=matrix['C|mixed'],matrix=matrix,
        family_level_effects=effects,tokenization_strata=strata,semantics=semantics,
        invalid_initial_actions=invalid_primary,initial_errors=sum(d['kind']=='INITIAL_ACTION_ERROR' for d in errors),
        later_errors=len(later_errors),historical_bit_exact_score_elements=checked,
        semantic_label_changes_across_surfaces=0,independent_units=60,primary_decisions=1440,
        oracle_ceiling=1440,predictions_committed_before_oracle=True,protected_evaluation_opened=False)
    return result,details,differences,errors,family_vectors

def main():
    check_freeze(); m,d,f,e,v=metrics(); write(OUT/'METRICS.json',m)
    jsonl(OUT/'LOCAL-DECISION-LEDGER.jsonl',d); jsonl(OUT/'MATCHED-DIFFERENCES.jsonl',f)
    jsonl(OUT/'ERRORS.jsonl',e); jsonl(OUT/'FAMILY-SUCCESS.jsonl',v)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-45',prediction_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),
        terminal_evaluation='Complete after committed predictions',fitting=False,thresholding=False,
        diagnostic_inspection='All errors and scores retained; no redesign',protected_evaluation='CLOSED'))
    print('FF45_SCORED',m['disposition'],{k:v['both_correct'] for k,v in m['matrix'].items()},flush=True)

if __name__=='__main__': main()

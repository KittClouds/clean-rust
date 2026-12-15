"""Post-commit graph oracle, matched entry audit and identifier score diagnostics."""
import sys
from collections import Counter,defaultdict
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from infer import panels
from verify import label,certificate
from surfaces import mapping,packets,decoy

def summary(values):
    a=np.asarray(values,np.float64)
    return dict(minimum=float(a.min()),median=float(np.median(a)),maximum=float(a.max()),p05=float(np.quantile(a,.05))) if len(a) else None

def interval(k,n=60):return [float(beta.ppf(.025,k,n-k+1)) if k else 0.,float(beta.ppf(.975,k+1,n-k)) if k<n else 1.]

def metrics():
    for name,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/name)==h
    populations=panels();records=list(rows(OUT/'REQUESTS.jsonl'));proofs=list(rows(OUT/'PROOFS.jsonl'))
    catalog=list(rows(OUT/'EVAL-CATALOG.jsonl'));groups=list(rows(OUT/'EVAL-SOURCE-BATCHES.jsonl'))
    oracle={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    req={(r['domain'],r['anchor'],r['condition'],r['case_id'],r['route'],r['current']):r for r in records}
    assert len(req)==len(records)
    for row in populations['FRESH']:
        t=oracle[row['case_id']];assert t['terminal']==row['terminal_entry'] and t['terminal_target']==12
        assert label(row)==1 and not any(f['child']==t['terminal'] for f in row['facts'])
    details=[];identities=[];vectors={};matrix={};errors=[];packet_failures=defaultdict(list);deltas=[]
    for domain in ('FRESH','INSPECTED'):
        pop=populations[domain];n=len(pop)
        for anchor in ANCHORS:
            for condition in CONDITIONS:
                correct=[];margins=[];reached_correct=coverage=joint=0
                for row in pop:
                    terminal=row['terminal_entry'];base=(domain,anchor,condition,row['case_id'])
                    d=req[(*base,'DIRECT',terminal)];r=req.get((*base,'ROLLOUT',terminal))
                    initial=req[(*base,'ROLLOUT',row['start'])];margin=d['scores'][12]-max(d['scores'][:12]);ok=d['choice']==12
                    correct.append(ok);margins.append(margin);coverage+=r is not None
                    if r is not None:
                        expected_d=packets(dict(row,start=terminal),terminal,anchor,condition)
                        expected_r=packets(row,terminal,anchor,condition)
                        text_equal=expected_d==expected_r;features_equal=d['feature_ids']==r['feature_ids']
                        provenance_equal=all((groups[catalog[a]['source_group']]['identity'],catalog[a]['source_slot'])==
                            (groups[catalog[b]['source_group']]['identity'],catalog[b]['source_slot']) for a,b in zip(d['feature_ids'],r['feature_ids']))
                        bits_equal=np.array_equal(np.asarray(d['scores'],np.float32).view(np.uint32),np.asarray(r['scores'],np.float32).view(np.uint32))
                        identities.append(dict(domain=domain,anchor=anchor,condition=condition,case_id=row['case_id'],
                            rendered_packets_equal=text_equal,feature_ids_equal=features_equal,source_provenance_equal=provenance_equal,
                            all13_scores_bit_equal=bits_equal,choices_equal=d['choice']==r['choice']))
                        reached_correct+=r['choice']==12;joint+=ok and r['choice']==12
                    strongest=int(np.argmax(d['scores'][:12]));feature=catalog[d['feature_ids'][strongest]]
                    frame=mapping(row,terminal,anchor);decoys=[f['premise_id'] for f in row['facts'] if frame[f['child']]=='Entity0' and f['child']!=terminal]
                    detail=dict(domain=domain,case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,condition=condition,
                        direct_correct=ok,reached=r is not None,reached_correct=None if r is None else r['choice']==12,
                        initial_correct=initial['choice']==next(f['premise_id'] for f in row['facts'] if f['child']==row['start']),
                        direct_choice=d['choice'],STOP_score=d['scores'][12],STOP_margin=margin,strongest_premise=strongest,
                        strongest_premise_score=d['scores'][strongest],strongest_feature_id=feature['feature_id'],strongest_packet_text=feature['text'],
                        strongest_form=(row['public_statement_forms'][strongest] if condition=='mixed' else condition),
                        strongest_token_signature=feature['tokenization']['signature'],strongest_historical=feature['historical'],
                        strongest_source_batch=groups[feature['source_group']]['identity'],strongest_source_slot=feature['source_slot'],
                        Entity0_decoy_slots=decoys,Entity0_decoy_selected=d['choice'] in decoys)
                    details.append(detail)
                    if not ok:
                        errors.append(detail);packet_failures[(domain,feature['text'])].append(dict(case_id=row['case_id'],anchor=anchor,condition=condition,
                            score=d['scores'][strongest],STOP_score=d['scores'][12]))
                    if domain=='FRESH' and anchor!=0:
                        ref=req[(domain,0,condition,row['case_id'],'DIRECT',terminal)]
                        a=catalog[ref['feature_ids'][strongest]];b=feature
                        deltas.append(dict(case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,condition=condition,
                            reference_feature_id=a['feature_id'],intervention_feature_id=b['feature_id'],
                            same_token_count_signature=a['tokenization']['signature']==b['tokenization']['signature'],
                            STOP_margin_change=margin-(ref['scores'][12]-max(ref['scores'][:12])),
                            strongest_comparable_score_change=d['scores'][strongest]-ref['scores'][strongest]))
                key=domain+'|'+str(anchor)+'|'+condition;vectors[key]=correct
                matrix[key]=dict(families=n,direct_STOP_correct=sum(correct),direct_exact_95_interval=interval(sum(correct),n),
                    reached_terminal_coverage=coverage,reached_STOP_correct=reached_correct,both_entry_STOP_correct=joint,
                    STOP_margins=summary(margins))
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');scale=np.load(OUT/'SELECTOR-SCALER.npz')
    for d in deltas:
        a=raw[d['reference_feature_id']];b=raw[d['intervention_feature_id']]
        delta=b.astype(np.float64)-a;sd=(b-scale['mean'])/scale['std']-(a-scale['mean'])/scale['std']
        d.update(raw_max_abs=float(np.abs(delta).max()),scaled_max_abs=float(np.abs(sd).max()),
            question_half_l2=float(np.linalg.norm(delta[:768])),premise_half_l2=float(np.linalg.norm(delta[768:])))
    identity_bad=[v for v in identities if not all(v[k] for k in ('rendered_packets_equal','feature_ids_equal','source_provenance_equal','all13_scores_bit_equal','choices_equal'))]
    # Validate all accepted proofs independently. Rejected decisions remain rejected.
    public={d:{r['case_id']:r for r in pop} for d,pop in populations.items()};semantics={}
    for domain in populations:
        subset=[p for p in proofs if p['domain']==domain];count=Counter()
        for p in subset:
            row=dict(public[domain][p['case_id']])
            if p['route']=='DIRECT':row['start']=row['terminal_entry']
            assert certificate(row,p);count['roots']+=1;count['valid']+=p['valid'];count['oracle_correct']+=p['valid'] and p['label']==label(row)
        semantics[domain]=dict(count)
    parent_req={(r['domain'],r['condition'],r['case_id'],r['current']):r for r in rows(UB48/'REQUESTS.jsonl') if r['arm']=='MOVING'}
    parentproof={(p['domain'],p['condition'],p['case_id']):p for p in rows(UB48/'PROOFS.jsonl') if p['arm']=='MOVING'}
    exact=inspected_exact=inspected_rejected=0
    for r in records:
        if r['domain']=='FRESH':continue
        if r['domain']=='INSPECTED':
            if r['anchor']==17:
                p=parent_req['FRESH',r['condition'],r['case_id'],r['current']]
                assert p['scores']==r['scores'] and p['choice']==r['choice'];inspected_exact+=len(r['scores'])
            continue
        p=parent_req[r['domain'],r['condition'],r['case_id'],r['current']]
        assert p['scores']==r['scores'] and p['choice']==r['choice'];exact+=len(r['scores'])
    for p in proofs:
        domain=p['domain']
        if domain=='FRESH':continue
        if domain=='INSPECTED':
            if p['route']!='ROLLOUT' or p['anchor']!=17:continue
            olddomain='FRESH';inspected_rejected+=not p['valid']
        else:olddomain=domain
        old=parentproof[olddomain,p['condition'],p['case_id']]
        assert all(p[k]==old[k] for k in ('steps','supporting','visited','valid','label','reason'))
        if domain!='INSPECTED':assert p['valid'] and p['label']==old['label']
    assert inspected_rejected==3
    rng=np.random.default_rng(stable([NAMESPACE,'bootstrap']));resamples=rng.integers(0,60,(5000,60));effects={}
    detail_lookup={(d['domain'],d['anchor'],d['condition'],d['case_id']):d for d in details}
    for anchor in ANCHORS:
        if anchor==0:continue
        for condition in CONDITIONS:
            delta=np.array(vectors['FRESH|'+str(anchor)+'|'+condition],int)-np.array(vectors['FRESH|0|'+condition],int)
            boot=delta[resamples].mean(1)
            effects[str(anchor)+'-0|'+condition]=dict(mean_proportion_difference=float(delta.mean()),family_cluster_95=list(map(float,np.quantile(boot,[.025,.975]))),degenerate=bool(np.all(boot==boot[0])))
            md=np.array([detail_lookup['FRESH',anchor,condition,r['case_id']]['STOP_margin']-
                detail_lookup['FRESH',0,condition,r['case_id']]['STOP_margin'] for r in populations['FRESH']],np.float64)
            effects[str(anchor)+'-0|'+condition].update(mean_margin_change=float(md.mean()),
                margin_change_family_cluster_95=list(map(float,np.quantile(md[resamples].mean(1),[.025,.975]))))
    if identity_bad:disposition='ENTRY_ROUTE_OR_INTERFACE_MISMATCH'
    elif any(matrix['FRESH|'+str(a)+'|'+c]['reached_terminal_coverage']<60 for a in ANCHORS for c in CONDITIONS):disposition='INITIAL_REACH_COVERAGE_LIMIT'
    elif all(matrix['FRESH|'+str(a)+'|'+c]['both_entry_STOP_correct']==60 for a in ANCHORS for c in CONDITIONS):
        disposition='TERMINAL_REBINDING_SUPPORTED_ON_FRESH_PANEL'
    elif all(matrix['FRESH|0|'+c]['direct_STOP_correct']==60 for c in CONDITIONS):disposition='IDENTIFIER_DEPENDENT_TERMINAL_SCORE_BOUNDARY'
    else:disposition='TERMINAL_POLICY_GENERALIZATION_LIMIT'
    packet_rows=[dict(domain=domain,text=text,occurrences=values) for (domain,text),values in sorted(packet_failures.items())]
    family_rows=[dict(family_id=row['family_id'],success={str(a)+'|'+c:vectors['FRESH|'+str(a)+'|'+c][i] for a in ANCHORS for c in CONDITIONS}) for i,row in enumerate(populations['FRESH'])]
    m=dict(identity='FF-UB-49',disposition=disposition,matrix=matrix,semantics=semantics,entry_identity_comparisons=len(identities),
        entry_identity_failures=len(identity_bad),fresh_direct_terminal_errors=sum(d['domain']=='FRESH' and not d['direct_correct'] for d in details),
        inspected_Current17_rejected_rollouts=inspected_rejected,canonical_historical_exact_score_elements=exact,inspected_exact_score_elements=inspected_exact,
        family_cluster_anchor_effects=effects,fresh_independent_families=60,new_training_updates=0,backbone_updates=0,
        no_action_correction=True,protected_evaluation_opened=False)
    return m,details,identities,deltas,packet_rows,family_rows

def main():
    check_freeze();m,d,i,delta,packets,families=metrics();write(OUT/'METRICS.json',m)
    for name,data in (('TERMINAL-DECISION-LEDGER.jsonl',d),('ENTRY-IDENTITY-LEDGER.jsonl',i),('IDENTIFIER-FEATURE-DIFFERENCES.jsonl',delta),
                      ('FAILING-PACKETS.jsonl',packets),('FAMILY-SUCCESS.jsonl',families)):jsonl(OUT/name,data)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-49',commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),
        fitting=False,post_result_repair=False,protected_evaluation='CLOSED'))
    print('FF49_SCORED',m['disposition'],{k:v['direct_STOP_correct'] for k,v in m['matrix'].items()},flush=True)

if __name__=='__main__':main()

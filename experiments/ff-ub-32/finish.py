"""Fresh-process replay and independent input/direction/graph verification."""
import time
import numpy as np
from common import *

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    valid=[j for j in (0,1) if reach[row['edges'][j]['destination'],row['goal']]]
    assert len(valid)==1; return valid[0]

def replay():
    from graphs import generate
    from prepare import catalog,audit
    from extract import encode
    from predict import compute
    from score import committed,calculate,load_predictions
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and texts==list(rows(OUT/'TEXTS.jsonl'))
    assert receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    for v in VIEWS: assert np.array_equal(ids[v],np.load(OUT/'FEATURE-IDS.npz')[v])
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    assert sha(OUT/'SCORER-head.pt')==sha(UB31/'LOOKAHEAD-head.pt')
    assert sha(OUT/'TRAIN-SCALER.npz')==sha(UB31/'TRAIN-SCALER.npz')
    old=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    sample=sorted(range(len(old)),key=lambda i:stable(['UB32-replay',i]))[:32]
    fresh,lengths,_=encode(sample); delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample)
    assert delta<=1e-4; assert np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    pred,_=compute(); saved=load_predictions(); differences={}
    for v in VIEWS:
        differences[v]={}
        for k,value in pred[v].items():
            d=float(np.max(np.abs(value-saved[v][k]))); assert d<=1e-6
            differences[v][k]=d
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    # Independent accuracy,paired correctness and goal-name trap arithmetic.
    for v in VIEWS:
        for condition in CONDITIONS:
            targets=[t for t in truth if t['condition']==condition]; correct=both=bothwrong=switches=direction=goal=0
            margins=[]
            for t in targets:
                i=t['world_index']; y=t['correct_candidate']; z=pred[v]['scores'][i]
                correct+=int(pred[v]['choice'][i]==y); direction+=int(pred[v]['direction_rule'][i]==y)
                goal+=int(pred[v]['goal_name_rule'][i]==y); margins.append(float(z[y]-z[1-y]))
                if condition=='INCIDENT': assert pred[v]['goal_name_flags'][i].tolist()==[1,1]
            for j in range(0,len(targets),2):
                a,b=targets[j:j+2]; i,k=a['world_index'],b['world_index']
                flags=[pred[v]['choice'][i]==a['correct_candidate'],pred[v]['choice'][k]==b['correct_candidate']]
                both+=int(all(flags)); bothwrong+=int(not any(flags)); switches+=int(pred[v]['choice'][i]!=pred[v]['choice'][k])
            target=m['views'][v][condition]
            assert (correct,both,bothwrong,switches)==(target['correct'],target['both_correct_pairs'],target['both_wrong_pairs'],target['choice_changed_pairs'])
            assert min(margins)==target['margins']['minimum'] and direction==120
            assert goal==target['baselines']['goal_name_rule']['correct']==(60 if condition=='INCIDENT' else 120)
    # Independent same-candidate forward-minus-backward response by continuation syntax.
    for v in VIEWS:
        grouped={}
        for start in range(0,len(worlds),4):
            i,k=start+2,start+3
            for candidate in (0,1):
                forward=i if candidate==0 else k; backward=k if candidate==0 else i
                form=texts[int(ids[v][forward,candidate])]['continuation_form']
                grouped.setdefault(form,[]).append(float(pred[v]['scores'][forward,candidate]-pred[v]['scores'][backward,candidate]))
        for form,values in grouped.items():
            r=m['views'][v]['INCIDENT']['forward_minus_backward_score_by_continuation_form'][form]
            assert len(values)==r['support'] and min(values)==r['minimum']
            assert sum(x>0 for x in values)/len(values)==r['positive_fraction']
    return dict(status='PASS',fresh_process=True,public_worlds_regenerated=240,
        independent_transitive_closure_oracle_agreements=240,all_retrievals_and_pair_invariants_replayed=True,
        paired_word_multiset_and_goal_mention_checks=True,feature_rows_replayed=32,feature_max_abs_difference=delta,
        frozen_prediction_max_abs_differences=differences,all_metrics_errors_and_bootstraps_exact=True,
        independent_condition_view_pair_checks=8,independent_direction_response_view_checks=4,
        scorer_scaler_and_parent_bytes_unchanged=True,training_updates=0,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); extraction=read(OUT/'EXTRACTION.json')
    primary=m['views']['mixed']['INCIDENT']; ref=m['views']['mixed']['REFERENCE']
    lines=['# FF-UB-32: the goal-name trap','',
        'The sealed UB31 LOOKAHEAD scorer and its TRAIN-only scaler remain frozen. This inference-only experiment changes the retrieval ABI and the downstream population. No head,probe,threshold,normalizer or backbone parameter is trained. Failures are transfer results under that prospective change,not a reversal of UB31’s original result.','',
        '## New incident-edge contract','',
        'INCIDENT-CONTINUATION-ABI-v1 retrieves observed noninitial edges touching candidate.destination as either source or destination. Initial candidate edges are excluded because they are already supplied in the packet. This population guarantees exactly one remaining incident edge. There is no direction preference,goal test,reachability check or label in retrieval.','',
        'The task remains fully observed directed reachability with a unique two-edge path from current Entity0 to goal Entity1. In each incident world,both initial candidates are outgoing and valid locally. One continuation points from the branch destination to goal;the other points from goal to the other branch destination. Reversing both downstream edges swaps which first choice is correct. Both retrieved packets mention the goal exactly once.','',
        'There are60 fresh independent families. Each supplies120 incident-world observations in total across families and120 matched reference-world observations. Reference graphs use UB31-style outgoing retrieval:the correct branch reaches goal,the other a dead end. Initial candidates,names,coordinates,nuisance facts and syntax assignments match across conditions. Both graph types have40 vertices and12 facts. Incoming goal edges do not create cycles,and a separate graph oracle verifies unique reachability.','',
        'The exact UB31 statement grammar,question,pooling,98433parameter scorer and feature scaler are unchanged. The historical containment phrases remain explicit aliases for directed edges. Candidate and retrieved fact are jointly encoded;final question768D plus mean candidate/continuation768D feed the frozen head. Full graphs and diagnostic direction labels are excluded from inference.','',
        'Mixed syntax is primary;three uniform taught constructions are fixed diagnostic controls. All four views reuse the same60 families. Within every incident pair,each candidate packet has an identical word multiset and character length while the continuation argument order reverses. This is a visible sequence-order distinction,not the identical-sequence impossibility from UB30.','',
        f"Unique input texts:{audit['unique_texts']};exact UB31 cached text matches:{audit['exact_UB31_text_matches']};matches to the UB31 LOOKAHEAD head’s actual TRAIN texts:0. Nonquery coordinates26–39 retain the UB31 evaluation range. Family seeds are new;some exact old evaluation-local inputs recur and are disclosed by cache provenance.",'',
        '## Frozen transfer results','',
        '| View | Reference correct /120 | Incident correct /120 | Incident both-correct /60 | Incident both-wrong /60 | Incident choice changes /60 |',
        '|---|---:|---:|---:|---:|---:|']
    for v in VIEWS:
        r=m['views'][v]['REFERENCE']; i=m['views'][v]['INCIDENT']
        lines.append(f"| {v} | {r['correct']} | {i['correct']} | {i['both_correct_pairs']} | {i['both_wrong_pairs']} | {i['choice_changed_pairs']} |")
    lines+=['','Choice changes include both correct switches and inverted switches;both-correct pairs are the decisive endpoint. The metric separates them. Correct-minus-other margins,full confusion matrices,per-syntax support/margins,all pair records and failure inputs are in METRICS.json and ERRORS.jsonl.','',
        '## Visible-text controls','',
        '| View | Incident goal-name /120 | Incident direction checker /120 | Reference goal-name /120 |',
        '|---|---:|---:|---:|']
    for v in VIEWS:
        i=m['views'][v]['INCIDENT']; r=m['views'][v]['REFERENCE']
        lines.append(f"| {v} | {i['baselines']['goal_name_rule']['correct']} | {i['baselines']['direction_rule']['correct']} | {r['baselines']['goal_name_rule']['correct']} |")
    lines+=['','The goal-name rule ties on both incident candidates and deterministically chooses candidate0,giving50% on the balanced paired panel. Any rule using only each packet’s preserved word multiset likewise cannot distinguish the paired labels. The separate direction checker parses the visible finite grammar and checks candidate.destination=continuation.source and continuation.destination=goal. It supplies the correctness ceiling and never enters neural scores. Input sufficiency therefore differs from frozen learned-policy success.','',
        '## Paired effects and direction response','']
    for v in VIEWS:
        e=m['paired_incident_minus_reference'][v]; b=m['paired_incident_minus_goal_name'][v]
        lines.append(f"- {v}:incident minus reference {100*e['estimate']:+.2f}pp,95% family-bootstrap interval[{100*e['lo95']:+.2f},{100*e['hi95']:+.2f}];incident minus goal-name {100*b['estimate']:+.2f}pp,interval[{100*b['lo95']:+.2f},{100*b['hi95']:+.2f}].")
    lines+=['','Each interval uses60 paired family units and5000replicates;views are not independent replications. The primary mixed-form contrast was declared before inference.','',
        '| View / continuation form | Matched candidate packets | Mean forward-minus-backward score | Fraction positive |',
        '|---|---:|---:|---:|']
    for v in VIEWS:
        for form,r in m['views'][v]['INCIDENT']['forward_minus_backward_score_by_continuation_form'].items():
            lines.append(f"| {v} / {form} | {r['support']} | {r['mean']:+.6f} | {r['positive_fraction']:.2%} |")
    lines+=['','These compare the same initial candidate and syntax under its forward and backward continuation,not different entities. They show bounded score sensitivity to the changed packet;they do not identify an internal causal mechanism or establish that the representation lacks/contains linearly accessible direction. Two candidate responses per family are descriptive dependent measurements.','',
        '## Disposition','']
    if primary['correct']==120: disposition='GOAL_NAME_TRAP_TRANSFER_SURVIVES'
    elif m['paired_incident_minus_goal_name']['mixed']['lo95']>0: disposition='PARTIAL_DIRECTION_SENSITIVE_TRANSFER'
    else: disposition='FROZEN_INCIDENT_ABI_TRANSFER_LIMIT'
    lines.append('**'+disposition+'**')
    if disposition=='GOAL_NAME_TRAP_TRANSFER_SURVIVES':
        lines.append('The frozen UB31 scorer selects the goal-reaching branch despite equal goal mentions and preserved word multisets on the primary fresh panel. This is evidence of a direction-related distinction in this assembled interface. It does not establish general relational reasoning,unseen grammar,learned search or a unique implementation mechanism.')
    elif disposition=='PARTIAL_DIRECTION_SENSITIVE_TRANSFER':
        lines.append('The primary frozen scorer exceeds the tied goal-name baseline but does not solve all paired direction reversals. It shows partial direction-related transfer under the incident ABI. The remaining errors are retained;no further teaching or probing is performed.')
    else:
        lines.append('Reliable primary transfer beyond the tied goal-name baseline is not established under the new incident contract. The direction rule proves that the supplied text is sufficient;this does not prove that encoded direction is inaccessible or that the scorer uses only goal presence. A later information ledger can separate representation accessibility from learned-policy use. No probe or teaching repair is run here.')
    lines+=['','The matched reference identifies whether fresh worlds alone degrade the inherited outgoing-retrieval behavior. The incident test changes both retrieval scope and the negative-continuation population,so it should be described as contract transfer,not a single isolated neuronal intervention.','',
        '## Costs,provenance and fresh replay','',
        f"Exact raw cache hits:{extraction['cache_hits']};newly encoded input texts:{extraction['newly_encoded']};feature reuse/extraction time:{extraction['seconds']:.3f}s. The151032576parameter UltraBERT and98433parameter scorer remain frozen. INFERENCE-COST.json records scalar scoring latency. No optimizer is instantiated.",'',
        'Fresh-process replay regenerates graphs,labels,retrievals,forms,word-multiset invariants and input mappings. Independent transitive closure agrees on all240 graphs. It re-encodes32 cached feature rows,replays all neural and rule outputs,recomputes every metric/error/bootstrap and independently checks eight condition/view pair groups plus four matched direction-response groups. REPLAY.json records all differences. Old releases remain byte-for-byte unchanged;protected evaluation stays unopened.','',
        f'Frozen UB31 manifest:`{UB31_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json binds the package;RELEASE-IDENTITY.json binds that manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,primary_view='mixed',scope='Frozen incident-retrieval transfer with equal goal mentions;matched outgoing reference',
        training_updates=0,probe_trained=False,old_or_new_executor_run=False,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-32',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB31_MANIFEST,files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-32-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

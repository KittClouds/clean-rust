"""Independent graph oracle, local-observation ceiling and frozen replay seal."""
import time
from collections import defaultdict,Counter
import numpy as np
from common import *

def independent_graph_truth(world):
    reach=np.zeros((40,40),bool)
    for e in world['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach |= reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any(),'new contract requires a DAG'
    out=[]
    for pid in world['initial_candidate_ids']:
        edge=world['edges'][pid]
        assert edge['source']==world['current']
        if edge['destination']==world['goal'] or reach[edge['destination'],world['goal']]: out.append(pid)
    assert len(out)==1
    return out[0]

def replay():
    from graphs import generate
    from prepare import catalog,audit
    from extract import encode
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and np.array_equal(ids,np.load(OUT/'LOCAL-FEATURE-IDS.npy'))
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'LOCAL-VIEW-AUDIT.json')
    for world,target in zip(worlds,truth):
        assert independent_graph_truth(world)==target['correct_initial_candidate']
        current=world['current']
        for pid in target['reaching_path']:
            e=world['edges'][pid]; assert e['source']==current; current=e['destination']
        assert current==world['goal']
    assert sha(OUT/'SELECTOR-head.pt')==sha(UB28/'TEACHING-head.pt')
    assert sha(OUT/'SELECTOR-SCALER.npz')==sha(UB28/'SELECTOR-SCALER.npz')
    assert sha(HERE/'executor.py')==sha(UB25/'source'/'executor.py')
    features={}
    for a in ARMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        old=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(old)),key=lambda i:stable(['UB30-replay',a,i]))[:24]
        fresh,_=encode(a,sample); delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample)
        assert delta<=1e-4; features[a]=dict(replayed=len(sample),max_abs_difference=delta)
    pred,scores,_=compute(); deltas={}
    for a in ARMS:
        assert pred[a]==list(rows(OUT/(a+'-PREDICTIONS.jsonl')))
        delta=float(np.max(np.abs(scores[a]-np.load(OUT/(a+'-SCORES.npy')))))
        assert delta<=1e-6; deltas[a]=delta
    m=calculate(truth,pred,scores); assert m==read(OUT/'METRICS.json')
    # Independent input-equivalence counting, accuracy and pair-change arithmetic.
    for a in ARMS:
        groups=defaultdict(list); nc=fc=bc=changes=0
        for i,t in enumerate(truth):
            p=pred[a][i]; y=t['correct_initial_candidate']; nc+=int(p['native_choice']==y); fc+=int(p['forced_two_choice']==y)
            groups[p['ordered_feature_packet_sha256']].append(y)
        for i in range(0,len(truth),2):
            assert np.array_equal(scores[a][i],scores[a][i+1])
            bc+=int(pred[a][i]['native_choice']==truth[i]['correct_initial_candidate'] and pred[a][i+1]['native_choice']==truth[i+1]['correct_initial_candidate'])
            changes+=int(pred[a][i]['native_choice']!=pred[a][i+1]['native_choice'])
        ceiling=sum(max(values.count(0),values.count(1)) for values in groups.values())
        r=m['arms'][a]['ALL']
        assert nc==r['native_correct'] and fc==r['forced_two_correct']
        assert bc==r['native_both_correct_pairs']==0 and changes==0
        assert ceiling==r['identical_input_class_ceiling_correct']==60
    return dict(status='PASS',fresh_process=True,public_graphs_regenerated=120,independent_Floyd_Warshall_oracle_agreements=120,
        all_oracle_witness_paths_valid=True,paired_input_and_label_replay=True,
        feature_replay=features,score_max_abs_replay_differences=deltas,all_predictions_and_metrics_exact=True,
        independent_equivalence_class_ceiling_checks=3,parent_weights_scaler_executor_unchanged=True,
        old_executor_run=False,training_updates=0,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); checks=read(OUT/'LOCAL-VIEW-AUDIT.json'); extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-30: the first fork, an input-visibility boundary','',
        'This is a new directed-reachability first-step diagnostic. The sealed UB-28 teaching selector remains frozen. It is not a branching extension executed by the old containment engine, and its accuracy is not directly comparable with the old functional-containment task.','',
        '## New prospective semantic contract','',
        '`DIRECTED-REACHABILITY-FORK-v1` allows multiple outgoing edges in a fully observed finite DAG. A valid first choice is the unique initial edge whose destination can reach the goal. Both initial edges exist and are locally outgoing. All graph facts are observable at the task level, but the existing scorer receives only one initial premise plus its fixed current/goal question. This is omitted component context, not hidden canonical truth.','',
        'The historical local inside/contains/contained-by English ABI is explicitly used as an edge-text projection to avoid adding a new-language confound. It is an alias within this diagnostic, not a redefinition of physical containment. The old question, scaler and head are unchanged. Both branches satisfy the old local-validity question; choosing the goal-reaching branch is a new endpoint requiring a downstream dependency. TASK-CONTRACT.json declares this change prospectively.','',
        'The original functional-containment contract and executor remain byte-for-byte unchanged. No executor, proof rollout, retrieval, lookahead or frontier search is run. The old executor source is vendored solely because the frozen Selector module imports it. Its functions are never called.','',
        '## Matched worlds and model-facing boundary','',
        'There are60 independent family pairs/120 worlds:20 pairs at each complete goal-path depth3,4,5. Each public graph has40 vertices and12 observed edges. Current Entity0,goal Entity1,the two initial candidates, their order, names and coordinates are identical across each pair. Only two downstream destinations are exchanged: branch0 reaches the goal in world0,branch1 in world1. The full-graph oracle verifies exactly one goal-reaching initial edge in every world and supplies a diagnostic witness path.','',
        f"There are {checks['unique_candidate_local_texts_per_form']} distinct initial premise texts per supported form. Original wording is primary; reversed-active and passive are fixed controls. Three forms reuse the same60 family pairs,not180 independent pairs. Local texts and scaled two-candidate feature packets are exactly equal within every pair.",'',
        'The input-only worker reads local feature IDs and frozen raw features. It never reads PUBLIC-GRAPHS.jsonl,the reachability oracle,witness paths or a world label. It scores both initial candidates and the unchanged learned STOP; forced two-candidate argmax is separately reported. Candidate order resolves exact ties. Full graphs are used only for preparation controls and post-commit scoring. All predictions were committed before new oracle scoring.','',
        '## First-step results','',
        '| Supported form | Native correct /120 | Forced two-choice /120 | Native both-correct /60 | Changed choice /60 | Maximum paired score difference |',
        '|---|---:|---:|---:|---:|---:|']
    for a in ARMS:
        r=m['arms'][a]['ALL']; lines.append(f"| {a} | {r['native_correct']} | {r['forced_two_correct']} | {r['native_both_correct_pairs']} | {r['native_choice_changed_pairs']} | {r['score_max_abs_pair_difference']:.1f} |")
    lines+=['','| Goal-path depth | Pairs | Original native correct | Original both-correct |',
        '|---|---:|---:|---:|']
    for d in ('3','4','5'):
        r=m['arms']['original'][d]; lines.append(f"| {d} | {r['pairs']} | {r['native_correct']}/{r['worlds']} | {r['native_both_correct_pairs']}/{r['pairs']} |")
    lines+=['','Every form has a full-graph oracle ceiling of120/120 worlds and60/60 pairs. The native STOP counts,branch-score ties,full confusion matrices,feature-equivalence counts,paired scores and per-family outcomes are retained in METRICS.json and the raw prediction files. STOP is an incorrect first choice in this task; no legacy FALSE/UNKNOWN semantics are applied. No full-chain neural result is claimed.','',
        '## What this establishes','',
        'For each pair the local input X is identical while the required output differs. A deterministic scorer f therefore gives f(X) in both worlds and cannot choose correctly in both. In the balanced panel,every identical-input equivalence class has equal numbers of target0 and target1. Its best possible deterministic local-input-only accuracy is50%;the both-correct pair ceiling is0. Randomizing without downstream information cannot improve expected balanced accuracy,although individual stochastic finite samples could fluctuate.','',
        'These equalities and ceilings are constructed controls,not surprising new empirical discoveries or an estimate of neural mutual information. The run confirms that the actual frozen pipeline respects its declared input boundary. It does not show that UltraBERT cannot represent the graph or that the selector ignores downstream information encoded in its features: those relations were never supplied to its encoder input. Adding capacity or more examples cannot resolve this paired ambiguity while the input contract stays identical.','',
        'Disposition: **LOCAL_INTERFACE_MISSING_DOWNSTREAM_DEPENDENCY**.','',
        'The old engine’s successful operation remains intact. A future goal-conditioned fork controller needs a changed information path,such as access to downstream premises,lookahead or a frontier. This phase implements none of those repairs. The independent graph oracle remains scoring-only and never substitutes a step for the learned selector.','',
        '## Cost, artifacts and replay','',
        f"Raw feature reuse took {extraction['seconds']:.3f}s;all local texts came from the sealed cache. The151032576-parameter encoder and98434-parameter selector are frozen. INFERENCE-COST.json records local scalar scoring. No training occurred and protected evaluation remained unopened.",'',
        'Fresh-process replay regenerates all graphs,labels and paired local views;an independent Floyd-Warshall implementation agrees with the BFS oracle on all120 worlds and validates witness paths. It re-encodes up to24 local features per form,reproduces scores/predictions,checks feature equality and independently reconstructs the exact50% equivalence-class ceiling. REPLAY.json records all differences. This package contains graph observations,local texts,raw feature caches,weights/scaler bindings,committed scores and target witnesses.','',
        f'Frozen UB-28 manifest:`{UB28_MANIFEST}`. UB-29 manifest:`{UB29_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json binds every release file;RELEASE-IDENTITY.json binds that manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status='LOCAL_INTERFACE_MISSING_DOWNSTREAM_DEPENDENCY',
        task='DIRECTED-REACHABILITY-FORK-v1',scope='Constructed paired first-step input-visibility test,not a new containment benchmark or a substrate incapacity result',
        executor_run=False,training_updates=0,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-30',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parents=dict(UB28=UB28_MANIFEST,UB29=UB29_MANIFEST),
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-30-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

"""Independent graph/proof replay, exact frozen inference replay and seal."""
import time
import numpy as np
from common import *

def closure_choice(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    result=[c for c in (0,1) if reach[row['edges'][c]['destination'],row['goal']]]
    assert len(result)==1; return result[0]

def check_certificate(world,branch):
    if not branch['valid']: assert branch['label']==3; return False
    start=world['current']; prefix=[branch['initial_premise_id']]+branch['supporting']; visited={start}; current=start
    for pid in prefix:
        edge=world['edges'][pid]
        assert edge['source']==current and edge['destination'] not in visited
        current=edge['destination']; visited.add(current)
    if branch['label']==0: assert current==world['goal']
    else:
        assert branch['label']==1 and current!=world['goal']
        assert not any(e['source']==current for e in world['edges'])
    return True

def replay():
    from data import generate,local_catalog,pooled_catalog,audit
    from extract import encode,encode_pooled
    from predict import compute
    from score import calculate,committed
    check_freeze(); verify_parent(); committed()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    w,t,f=generate(); texts,ids=local_catalog(w); pooled,pids=pooled_catalog(w)
    assert w==list(rows(OUT/'PUBLIC-GRAPHS.jsonl')) and t==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert f==list(rows(OUT/'FAMILIES.jsonl')) and pooled==list(rows(OUT/'TEXTS.jsonl'))
    assert np.array_equal(ids,np.load(OUT/'STATE-FEATURE-IDS.npy'))
    saved=np.load(OUT/'FEATURE-IDS.npz')
    for name in pids: assert np.array_equal(pids[name],saved[name])
    assert audit(w,t,f,texts,ids,pooled,pids)==read(OUT/'INPUT-AUDIT.json')
    for world,target in zip(w,t): assert closure_choice(world)==target['correct_candidate']
    differences={}; extraction=read(OUT/'EXTRACTION.json')
    for a in FORMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); prior=np.load(UB28/(a+'-FEATURES.npy'),mmap_mode='r')
        for i,j in extraction['local'][a]['cache_rows'].items(): assert np.array_equal(raw[int(i)],prior[j])
        sample=sorted(range(len(raw)),key=lambda i:stable(['UB39-replay',a,i]))[:24]
        fresh,_=encode(a,sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
        assert delta<=1e-4; differences[a]=delta
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); sample=sorted(range(len(raw)),key=lambda i:stable(['pooled-replay',i]))[:16]
    fresh,lengths,_=encode_pooled(sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy')); differences['pooled']=delta
    pred,logits,catalog,z,_=compute()
    logit_delta={}
    assert np.array_equal(catalog,np.load(OUT/'CATALOG-SCORES.npy'))
    assert np.array_equal(z,np.load(OUT/'POOLED-SCORES.npy'))
    certificates=operation_groups=0
    for c in CONDITIONS:
        assert pred[c]==list(rows(OUT/(c+'-PREDICTIONS.jsonl')))
        saved=np.load(OUT/(c+'-LOGITS.npy')); diff=float(np.max(np.abs(saved-logits[c])))
        assert diff<=1e-6; logit_delta[c]=diff
        for row,p in zip(w,pred[c]):
            for branch in p['branches']: certificates+=int(check_certificate(row,branch))
            if p['valid']: assert p['selected_candidate']==closure_choice(row)
        # Independent next-step audit uses visible edges,not prepared oracle targets.
        edge_good=stop_good=edge_n=stop_n=0
        for wi,row in enumerate(w):
            for initial in (0,1):
                current=row['edges'][initial]['destination']; seen=set()
                while current!=row['goal']:
                    assert current not in seen; seen.add(current)
                    outgoing=[j for j,e in enumerate(row['edges']) if e['source']==current]; assert len(outgoing)<=1
                    y=outgoing[0] if outgoing else 12; chosen=int(logits[c][wi,current].argmax())
                    if y==12: stop_n+=1; stop_good+=int(chosen==y); break
                    edge_n+=1; edge_good+=int(chosen==y); current=row['edges'][y]['destination']
        operation_groups+=1
        actual=read(OUT/'METRICS.json')['results'][c]['operations']['teacher_forced']
        assert (edge_good,edge_n,stop_good,stop_n)==(actual['EDGE']['correct'],actual['EDGE']['support'],actual['STOP']['correct'],actual['STOP']['support'])
    m,e=calculate(pred,logits,z)
    assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    online=read(OUT/'ONLINE-COST.json'); assert len(online['measurements'])==48 and online['independent_families']==6
    for cell in online['measurements']:
        assert cell['committed_choices_reproduced']
        assert cell['sequential']['encoded_sequences']==12*cell['sequential']['decision_calls']
        assert cell['sequential']['encoder_batches']==3*cell['sequential']['decision_calls']
        assert cell['pooled']['encoded_sequences']==2 and cell['pooled']['encoder_batches']==1
        assert cell['local_choices']==[dict(current=s['current'],choice=s['choice']) for b in pred[cell['condition']][cell['world_index']]['branches'] for s in b['steps']]
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,worlds_regenerated=120,independent_transitive_closure_agreements=120,
        accepted_branch_certificates_independently_checked=certificates,independent_nextstep_groups=operation_groups,
        exact_old_executor_bytes=True,feature_max_abs_differences=differences,logit_max_abs_differences=logit_delta,
        all_cached_raw_feature_rows_verified=True,all_rollouts_and_catalog_scores_exact=True,
        all_metrics_errors_and_family_bootstraps_exact=True,online_uncached_choices_and_pass_counts_verified=48,
        all_parent_model_head_and_scaler_bytes_unchanged=True,training_updates=0,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); costs=read(OUT/'ONLINE-COST.json'); ext=read(OUT/'EXTRACTION.json')
    primary=m['results']['mixed']; q=primary['sequential']; p=primary['pooled']['INPUT_ORDER']; operations=primary['operations']['teacher_forced']
    if q['both_correct_pairs']==60: disposition='FROZEN_LOCAL_OPERATION_REUSE_SOLVES_ALL_FRESH_PAIRED_WORLDS'
    else: disposition='SEQUENTIAL_REUSE_HAS_LOCAL_TRANSFER_OR_EXECUTION_RESIDUAL'
    lines=['# FF-UB-39: the reusable join','', '**'+disposition+'**','',
        f"On the same60 fresh counterfactual families, sequential UB28 reuse solves {q['correct']}/120 worlds and {q['both_correct_pairs']}/60 complete pairs. Frozen UB37 SHARED_POOL solves {p['correct']}/120 worlds and {p['both_correct_pairs']}/60 pairs in the primary mixed INPUT_ORDER view. No fitting, architecture expansion, scaler refit, threshold change or backbone update occurs.",'',
        '## Exact local ABI and global contract boundary','',
        'The global problem is THREE-TRANSITION-TWO-BRANCH directed reachability, inherited from UB37. It permits two outgoing edges at Start, so it is not the old globally functional-containment task. The outer program enumerates those two initial edges, starts each rollout at the edge destination, and never asks UB28 to choose at the fork. No graph edge returns to Start. Every subsequently queried non-goal state has at most one outgoing edge. This preserves a unique immediate-parent local decision without claiming that the old global semantic contract was unchanged.','',
        'The selector receives exactly the UB28 question: `Which premise gives the immediate container of Entity0? The goal is Entity1.` The exact old coordinate function places current first, goal second, then remaining public ordinal IDs in ascending order. Every one of the12 visible premises is rewritten consistently in that frame and independently encoded with the question. Nothing selects a matching continuation, filters candidates, supplies a join, masks applicability or inserts a proof. All12 scores compete with the original learned scalar STOP.','',
        'Frozen UltraBERT provides the original final-layer question768D plus single-premise768D. The old98434-parameter direction-taught selector, including STOP, and its TRAIN scaler are copied byte-for-byte. UB37’s98433-parameter shared-pool head and scaler are also byte-identical. Its comparison input remains one initial edge plus the same four continuation facts for both candidates, pooled with the original five-statement1536D ABI. Thus both systems operate on the same underlying worlds, while their evidence presentations, supervision histories and compute budgets differ.','',
        'The exact old rejecting executor applies only the selected operation, checks its source and visited set, records support, updates current and detects Goal. A premature STOP, incoming/unrelated edge or cycle is rejected without correction. Goal detection avoids an unnecessary learned STOP at Goal. The false branch must produce a valid learned STOP at its complete terminal. Both branch results must be valid before the outer program chooses the uniquely goal-reaching initial branch; otherwise the world is INVALID. Initial-branch enumeration, memory, transitivity, verification, closure and endpoint comparison are programmed. This is bounded sequential learned selection, not learned branching search or planning.','',
        '## Prospective population and contact','',
        'The panel has60 new independent seed families and120 paired worlds, each with40 public entities and12 visible edges. Paired worlds change only two terminal directions and switch the successful initial branch. The four-fact pooled order is input-only and covers all24 permutations across families. This phase is not an exhaustive24-orders-per-family sweep. All four conditions reuse the same60 independent units.','',
        'Primary mixed syntax uses four premises of each taught form: original inside, reversed-active contains and passive contained-by. Assignment is fixed from public names and unchanged initial/middle facts, independent of terminal direction, path and winner, and identical across paired worlds. Three uniform grammar conditions are prespecified controls. The sequential scorer sees each premise independently; changing the four-fact pooled order cannot alter its local inputs. That invariance is mechanical, not learned order robustness.','',
        f"Exact local cache catalog: {a['local_unique_contexts_per_form']} contexts per form. Matches with UB28’s full catalog: {a['UB28_exact_local_text_matches']}; matches with contexts actually used in the old TRAIN decision menus: {a['UB28_TRAIN_exact_local_text_matches']}. Historical TRAIN has {a['UB28_TRAIN_contexts_per_form']} distinct contexts per form. These are intentionally reusable local situations, not evidence of new-grammar or arbitrary local-role transfer. Complete world families and branch combinations are fresh; full graph/seed collisions with prior panels are zero.",'',
        'All38 public non-Start/non-Goal currents are precomputed independently of any oracle path. This supports exact input-only scoring and error traces for states that an erroneous rollout might visit. All12 premises remain present at every such state. No TRAIN or new probe is fitted. Sources, panel, ABI, benchmark sample and analysis were frozen before new inference; every public-state logit and branch trace was committed before the scoring worker read EVAL labels. Protected evaluation stays unopened.','',
        '## Full-world and paired results','',
        '| Condition | Sequential /120 | Sequential pairs /60 | Pooled input /120 | Pooled input pairs /60 | Pooled reversed /120 |',
        '|---|---:|---:|---:|---:|---:|']
    for c,r in m['results'].items():
        lines.append(f"| {c} | {r['sequential']['correct']} | {r['sequential']['both_correct_pairs']} | {r['pooled']['INPUT_ORDER']['correct']} | {r['pooled']['INPUT_ORDER']['both_correct_pairs']} | {r['pooled']['REVERSED_ORDER']['correct']} |")
    effect=primary['sequential_minus_pooled']['INPUT_ORDER']; ci=effect['accuracy_CI']; pci=effect['pair_CI']
    lines+=['',f"Primary sequential-minus-pooled accuracy {100*ci['estimate']:+.2f}pp,95% paired-family bootstrap [{100*ci['lo95']:+.2f},{100*ci['hi95']:+.2f}]. Complete-pair rate {100*pci['estimate']:+.2f}pp,[{100*pci['lo95']:+.2f},{100*pci['hi95']:+.2f}]. Intervals use5,000 resamples of60 whole families. Perfect panel performance is not a zero-population-error bound.",'',
        '## Local operations and inspectable failures','',
        '| Condition | First join /240 | Second operation /240 | Edge choices /360 | Terminal STOP /120 | Correct branches /240 | Invalid worlds |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for c,r in m['results'].items():
        o=r['operations']; v=o['teacher_forced']
        lines.append(f"| {c} | {v['FIRST_JOIN']['correct']} | {v['SECOND_OPERATION']['correct']} | {v['EDGE']['correct']} | {v['STOP']['correct']} | {o['branches_correct']} | {r['sequential']['invalid_worlds']} |")
    lines+=['',f"Primary first-failure categories: `{primary['operations']['first_failures']}`. Teacher-forced decision counts include both joins/terminal states even if execution previously failed; actual executed calls are reported separately ({primary['operations']['actual_decision_calls']} mixed calls). Every accepted branch certificate includes its programmed initial-edge prefix and learned supporting choices and is independently checked. Raw logits, all branch traces, grammar/margin diagnostics and ERRORS.jsonl remain available. The independent finite-grammar subject/direction rule and graph evaluator solve120/120 and60/60 pairs; neural computation is not necessary for this finite task.",'',
        '## Computation and latency','',
        'State precomputation and exact-text cache reuse are offline engineering costs, not online latency claims. ONLINE-COST.json instead measures uncached encoder+head+rollout operation on the first six prespecified families /12 worlds, under all four grammar conditions. One shared loaded frozen encoder is used, batch size4, FP32 with TF32 disabled, fixed warmup and no feature cache. Each world is checked against committed predictions. These measurements include rendering, tokenization, encoding, readout and rejecting execution; model load is separate. Other workloads are present, so this is a bounded local receipt.','',
        '| Condition | Sequential median ms | Pooled median ms | Sequential encoded sequences /12 worlds | Pooled sequences /12 | Sequential encoder batches /12 | Pooled batches /12 |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for c in CONDITIONS:
        s=costs['summary'][c]['sequential']; p=costs['summary'][c]['pooled']
        lines.append(f"| {c} | {1000*s['median_seconds']:.3f} | {1000*p['median_seconds']:.3f} | {s['encoded_sequences']} | {p['encoded_sequences']} | {s['encoder_batches']} | {p['encoder_batches']} |")
    lines+=['',f"Benchmark model load {costs['model_load_seconds']:.3f}s. Offline feature preparation {ext['total_seconds']:.3f}s; local exact-cache reuse and newly encoded counts are recorded per form. Per-world padded token counts, median/p95 times and all raw timings are retained. A correct four-decision sequential rollout scores48 individual premise/query sequences in12 batches, versus2 longer five-statement sequences in1 batch for one pooled menu. Thus this is more inference computation and explicit execution structure, not a free parameter-only improvement.",'',
        '## Disposition','',
        'If sequential reuse succeeds where the simultaneous pooled scorer struggles, the result supports decomposition for this bounded three-transition task. The learned operation is reused after an explicit state update, while the program supplies branch enumeration and endpoint logic. Different intermediate supervision, encodings, familiar local contexts, engineered coordinates and inference budgets prevent a causal claim that recurrence alone is superior or a claim of learned general planning. If it fails, first-operation, second-operation and STOP traces localize the failure before any repair. No post-EVAL rescue is performed.','',
        'Fresh-process replay regenerates all graphs/texts/mappings, independently verifies directed reachability and every accepted prefix+branch certificate, re-encodes24 local contexts per form plus16 pooled rows, rescores both frozen heads, reproduces every trace/metric/error/bootstrap, and checks live benchmark choices and encoder pass counts. Original heads, scalers, executor and backbone remain byte-identical.','',
        f'Model revision `{REVISION}`; selector parent `{UB28_MANIFEST}`; pooled parent `{UB37_MANIFEST}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind this release.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,mixed_sequential_correct=q['correct'],mixed_sequential_pairs=q['both_correct_pairs'],
        mixed_pooled_correct=primary['pooled']['INPUT_ORDER']['correct'],mixed_pooled_pairs=primary['pooled']['INPUT_ORDER']['both_correct_pairs'],
        learned_search_or_neural_necessity_established=False,training_updates=0,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-39',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parents=dict(UB28=UB28_MANIFEST,UB37=UB37_MANIFEST,UB38=UB38_MANIFEST),training_updates=0,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-39-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

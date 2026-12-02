"""Fresh-process feature, frozen inference, certificate and metric replay; seal."""
import time
from collections import defaultdict
import numpy as np
from common import *

def replay():
    from worlds import generate
    from prepare import catalog,preflight,novelty
    from language import test
    from oracle import solve
    from extract import encode
    from predict import compute
    from score import committed,calculate,interval
    check_freeze(); verify_parent(); committed(); test()
    public,truth,families=generate(); checks=preflight(public,truth)
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    texts,ids=catalog(public); assert np.array_equal(ids,np.load(OUT/'STATE-FEATURE-IDS.npy'))
    assert novelty(texts,public,ids)==read(OUT/'NOVELTY-AUDIT.json')
    for a in ARMS: assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
    saved=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    regenerated=[]
    for i,(row,t) in enumerate(zip(public,truth)):
        label,trace=solve(row); regenerated.append({**t,'world_index':i,'label':label,'oracle_trace':trace})
    assert saved==regenerated
    extraction=read(OUT/'EXTRACTION.json'); feature_deltas={}
    for a in ARMS:
        old=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(old)),key=lambda i:stable(['UB26-replay',a,i]))[:24]
        fresh,cost=encode(a,sample)
        delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample); assert delta<=1e-4,delta
        groups={tuple(g['indices']):g for g in extraction[a]['batch_groups']}
        assert all(groups[tuple(g['indices'])]==g for g in cost['batch_groups'])
        feature_deltas[a]=delta
    preds,logits,_=compute(); logit_deltas={}
    for a in ARMS:
        assert preds[a]==list(rows(OUT/(a+'-PREDICTIONS.jsonl')))
        delta=float(np.max(np.abs(logits[a]-np.load(OUT/(a+'-LOGITS.npy'))))); assert delta<=1e-6
        logit_deltas[a]=delta
    m,errors=calculate(public,saved,preds,logits)
    assert m==read(OUT/'METRICS.json') and errors==list(rows(OUT/'ERRORS.jsonl'))
    # Independently recompute every depth confusion, next-step denominator and pair count.
    for a in ARMS:
        for d in (3,4,5):
            cm=[[0]*4 for _ in range(3)]; steps=defaultdict(int); families=defaultdict(dict)
            for t in saved:
                if t['depth']!=d: continue
                wi=t['world_index']; p=preds[a][wi]; ok=p['label']==t['label']
                cm[t['label']][p['label']]+=1; families[t['family_id']][(t['kind'],t['contract'])]=ok
                for s in t['oracle_trace']:
                    k='STOP' if s['stop'] else 'edge'; steps[k+'_support']+=1
                    steps[k+'_correct']+=int(np.argmax(logits[a][wi,s['current']])==s['target'])
            target=m['arms'][a][str(d)]
            assert cm==target['confusion_TFU_by_TFU_INVALID'] and dict(steps)==target['teacher_forced_nextsteps']
            assert sum(v['unreachable_goal','complete'] and v['unreachable_goal','partial'] for v in families.values())==target['completeness_pairs_both_correct']
    return dict(status='PASS',fresh_process=True,public_root_replays=720,semantic_preflight=checks,
        novel_context_gate_replayed=True,feature_rows_replayed_per_arm=24,feature_max_abs_differences=feature_deltas,
        logit_max_abs_differences=logit_deltas,all_rollout_traces_exact=True,
        all_metrics_errors_and_bootstraps_exact=True,independent_depth_confusions_and_step_denominators=9,
        parent_bytes_unchanged=True,training_updates=0,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); n=read(OUT/'NOVELTY-AUDIT.json'); costs=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-26: unfamiliar premise wording','',
        'The UB-25 encoder, selector, scaler, learned STOP bias, canonical coordinate rule and deterministic executor remain frozen. This experiment changes only premise wording. No fitting, selection, applicability masks, oracle reranking or fallback occurs. All logits and rollout traces were committed before scoring the new public synthetic oracle. Protected evaluation remains unopened.','',
        '## Prospective panel and interface','',
        'There are 720 roots in 180 independent seed families, 60 families at each queried depth 3,4,5. Each family supplies a positive complete/partial control and an unreachable complete/partial pair. Every world has 40 public entities and all 12 shuffled candidate facts, including an incoming-edge wrong turn. The original UB-25 functional graph motifs are retained; these are independent worlds, not novel relation semantics or branching search. Family IDs, seeds and full ordinal-world records are disjoint from UB-25.','',
        'Three fixed arms use `A is immediately inside B.`, `B immediately contains A.`, and `A is immediately contained by B.` The word immediately preserves the precise immediate-parent meaning. Argument direction is checked by a separate finite parser. Parsing is an audit instrument, not a neural applicability feature. Candidate IDs/order, query and execution records are identical across arms. All 39 non-goal current states are catalogued without a gold path.','',
        'The encoder still jointly represents each single premise and fixed question. Final question mean768D and whole-premise mean768D feed the unchanged 98,434-parameter selector, using the exact parent TRAIN scaler. Wording changes token order/length and contextual representations; this tests the entire frozen interface under those controlled changes.','',
        '## Local-context novelty','',
        '| Arm | Unique contexts | Actual TRAIN text matches | Novel fraction | Familiar coordinate pairs |',
        '|---|---:|---:|---:|---:|']
    for a in ARMS:
        r=n['arms'][a]; lines.append(f"| {a} | {r['unique_contexts']} | {r['TRAIN_text_matches']} | {r['novel_fraction']:.1%} | {r['coordinate_pair_matches']} |")
    lines+=['','Both novel arms passed the pre-inference gate: zero exact TRAIN text matches and at least 300 distinct new contexts. Coordinate-pair familiarity is explicitly separate: novel English does not imply novel semantic configurations. ON-PATH-NOVELTY.json records the realized teacher-state subset after prediction commitment.','',
        '## Full valid-chain success','',
        '| Query transitions | Roots / families | Original | Contains | Passive |','|---|---:|---:|---:|---:|']
    for g in ('3','4','5','ALL'):
        s=m['arms']['original'][g]
        cells=[f"{m['arms'][a][g]['correct']}/{s['roots']} ({m['arms'][a][g]['accuracy']:.1%})" for a in ARMS]
        lines.append(f"| {g} | {s['roots']} / {s['families']} | "+' | '.join(cells)+' |')
    lines+=['','| Arm | Edge choices | STOP choices | FALSE/UNKNOWN pairs | TRUE controls | Valid proof coverage |',
        '|---|---:|---:|---:|---:|---:|']
    for a in ARMS:
        r=m['arms'][a]['ALL']; s=r['teacher_forced_nextsteps']; p=r['valid_proof_coverage']
        lines.append(f"| {a} | {s['edge_correct']}/{s['edge_support']} | {s['STOP_correct']}/{s['STOP_support']} | {r['completeness_pairs_both_correct']}/180 | {r['positive_controls_both_correct']}/180 | {p['valid']}/{p['total']} |")
    lines+=['','Teacher-forced choices include gold intermediate states even when an actual rollout fails earlier. Full-chain success uses only actual autonomous rollouts. Invalid choices are counted incorrect; certificate checking rejects rather than repairs them. Closure-based FALSE/UNKNOWN and transitivity remain programmed. Conditional certificate validity is guaranteed by the executor; valid proof coverage is the empirical endpoint.','',
        '## Paired effects and failures','']
    for a in ARMS[1:]:
        e=m['paired_comparisons'][a]['ALL']['accuracy_difference']; r=m['arms'][a]['ALL']
        lines.append(f"- {a} minus original: {100*e['estimate']:+.2f} percentage points, family-bootstrap 95% interval [{100*e['lo95']:+.2f}, {100*e['hi95']:+.2f}], 180 families / 5,000 replicates.")
        lines.append(f"  First rollout failures: {r['first_failure_type']}; decision-position counts: {r['first_failure_decision_position']}.")
    lines+=['','ERRORS.jsonl retains every failed root, its public world, complete chosen trace and canonical gold trace. METRICS.json retains depth-specific confusion matrices, family accuracies, positive controls, closure pairs, teacher-forced position curves, margins and all denominators. Unreachable goals occur in unrelated candidate premises, so merely finding the goal token does not solve the task.','',
        '## Interpretation','']
    original=m['arms']['original']['ALL']['accuracy']; weakest=min(m['arms'][a]['ALL']['accuracy'] for a in ARMS[1:])
    disposition='PREMISE_WORDING_TRANSFER_SURVIVES' if weakest>=.95 and original>=.95 else 'FROZEN_PREMISE_WORDING_TRANSFER_LIMIT'
    lines.append('Disposition: **'+disposition+'**.')
    if disposition=='FROZEN_PREMISE_WORDING_TRANSFER_LIMIT':
        lines.append('The frozen assembly does not reliably transfer its learned premise selection to both tested unfamiliar constructions. This closes these tested wording surfaces only. It does not show absence of applicability information or general inability of UltraBERT. No new probe, tuning or repair is performed inside this inference-only experiment.')
    else:
        lines.append('The frozen learned selector remains effective under both tested unfamiliar immediate-containment constructions. This strengthens bounded operation-transfer evidence; it does not establish unrestricted reasoning, learned transitivity, superiority to lexical rules, or applicability to branching choices.')
    lines+=['','## Cost, provenance and replay','']
    for a in ARMS:
        c=costs[a]; lines.append(f"- {a}: {c['seconds_excluding_model_load']:.2f}s frozen feature extraction (model loading excluded), peak CUDA allocation {c['peak_cuda_allocated_bytes']/2**20:.1f}MiB; token range {c['token_length_min_max']}.")
    lines+=['','No optimizer or training run was used. Dense feature caches, exact text catalogs, all public-state logits and full proof records are retained. INFERENCE-COST.json reports head/rollout timing. REPLAY.json records fresh-process 24-feature checks per arm, all logit/trace replays, independent depth confusions/step denominators, regenerated semantics/novelty and exact metric/bootstrap replay. Parent manifest and model hashes are verified before freezing and at replay.','',
        f'Parent UB-25 manifest SHA256: `{UB25_MANIFEST}`. Model revision: `{REVISION}`. RUN-MANIFEST.json binds every release file; RELEASE-IDENTITY.json binds that manifest. This release adds no new model capability claim beyond the measured frozen construction.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,scope='Two predeclared finite-English premise constructions on fresh public functional-containment worlds; no tuning',
        parent_retained=True,training_updates=0,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r); report(); verify_parent(); check_freeze()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-26',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB25_MANIFEST,files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-26-20261016-v01',
        run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

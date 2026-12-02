"""Fresh-process extraction,matched-fit,pair and independent graph replay."""
import time
import numpy as np
from common import *

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    chosen=[pid for pid in (0,1) if reach[row['edges'][pid]['destination'],1]]
    assert len(chosen)==1; return chosen[0]

def replay():
    from graphs import generate
    from prepare import catalog,audit
    from extract import encode
    from run import scaler,fit
    from predict import compute
    from score import committed,calculate,load_predictions
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    assert texts==list(rows(OUT/'TEXTS.jsonl')) and receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    assert [t for t in truth if t['split']=='TRAIN']==list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    assert [t for t in truth if t['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    for a in ARMS: assert np.array_equal(ids[a],np.load(OUT/'FEATURE-IDS.npz')[a])
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    expected=np.stack([np.random.default_rng(stable([NAMESPACE,'epoch',e])).permutation(200).astype(np.int32) for e in range(200)])
    assert np.array_equal(expected,np.load(OUT/'FAMILY-SCHEDULE.npy'))
    original=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    sample=sorted(range(len(original)),key=lambda i:stable(['UB31-replay',i]))[:32]
    fresh,lengths,cost=encode(sample)
    delta=max(float(np.max(np.abs(fresh[i]-original[i]))) for i in sample); assert delta<=1e-4
    assert np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    oldgroups={tuple(g['indices']):g for g in read(OUT/'EXTRACTION.json')['batch_groups']}
    assert all(oldgroups[tuple(g['indices'])]==g for g in cost['batch_groups'])
    scale=scaler(); savedscale=np.load(OUT/'TRAIN-SCALER.npz')
    assert all(np.array_equal(v,savedscale[k]) for k,v in scale.items())
    fits={a:fit(a,replay=True) for a in ARMS}
    pred,_=compute(); savedpred=load_predictions(); differences={}
    for a in ARMS:
        differences[a]={}
        for k,v in pred[a].items():
            d=float(np.max(np.abs(v-savedpred[a][k]))); assert d<=1e-6
            differences[a][k]=d
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    ev=[t for t in truth if t['split']=='EVAL']
    for a in ARMS:
        correct=sum(int(pred[a]['choice'][t['world_index']]==t['correct_candidate']) for t in ev)
        both=switches=0; margins=[]
        for j in range(0,len(ev),2):
            x,y=ev[j:j+2]; i=x['world_index']; k=y['world_index']
            both+=int(pred[a]['choice'][i]==x['correct_candidate'] and pred[a]['choice'][k]==y['correct_candidate'])
            switches+=int(pred[a]['choice'][i]!=pred[a]['choice'][k])
            if a=='CONTROL': assert np.array_equal(pred[a]['scores'][i],pred[a]['scores'][k])
        for t in ev:
            z=pred[a]['scores'][t['world_index']]; y=t['correct_candidate']; margins.append(float(z[y]-z[1-y]))
        target=m['arms'][a]; assert correct==target['correct'] and both==target['both_correct_pairs']
        assert switches==target['choice_changed_pairs'] and min(margins)==target['margin_minimum']
    assert sha(OUT/'SCORER-INITIAL.pt')==sha(UB25/'SELECTOR-INITIAL.pt')
    return dict(status='PASS',fresh_process=True,public_worlds_regenerated=520,independent_graph_oracle_agreements=520,
        retrieval_and_input_texts_exact=True,TRAIN_EVAL_text_disjointness_replayed=True,
        shared_TRAIN_scaler_exact=True,family_schedule_exact=True,feature_rows_replayed=32,
        feature_max_abs_difference=delta,training_replays=fits,prediction_max_abs_differences=differences,
        all_metrics_errors_and_bootstraps_exact=True,independent_pair_accuracy_switch_and_margin_checks=2,
        original_models_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); extraction=read(OUT/'EXTRACTION.json')
    fits={a:read(OUT/(a+'-FIT.json')) for a in ARMS}
    lines=['# FF-UB-31: one-hop evidence access','',
        'This is one matched training comparison on exactly two-transition directed-reachability forks. LOOKAHEAD receives each initial edge plus its observed immediate successor. CONTROL receives the same initial edge plus one unrelated observed fact,with identical sentence-form assignments and the same fact-count budget. Both use a frozen UltraBERT and an identical small newly trained scorer. No old engine,full search,frontier or multistep executor is run.','',
        '## Observations and retrieval attribution','',
        'The task retains DIRECTED-REACHABILITY-FORK-v1 from UB30,but selects the minimal horizon where one-hop access is sufficient. Each fully observed DAG has40 vertices and12 facts. Both initial edges are locally outgoing;only one reaches goal Entity1 after exactly one further edge. The paired world exchanges the two branch destinations while preserving all other facts,coordinates,names and initial candidates. Disconnected goal mentions are included. There is no hidden-world uncertainty or FALSE/UNKNOWN endpoint in this test.','',
        'LOOKAHEAD retrieves every observed edge whose source equals the candidate destination;this population guarantees exactly one. The query goal and oracle reachability are not consulted. CONTROL excludes current and both initial destinations as retrieval sources,then picks one public unrelated fact by a stable hash of the unchanged initial edge and unchanged nuisance pool. Its selected fact remains identical across each paired swap. Both arms receive exactly one additional fact. This programmed structural join supplies real relational information and must receive credit.','',
        'Candidate and continuation facts independently use the three already supported finite English forms. Assignments depend only on public names/initial edges and candidate ID,and are identical between arms and between paired worlds. Existing inside/contains/contained-by statements remain explicit directed-edge aliases,not a physical containment reinterpretation. The fixed query asks which initial edge reaches Entity1 after one additional transition.','',
        'Each input jointly encodes candidate sentence+retrieved sentence+goal query. Final query-token mean768D is concatenated with the mean over both fact spans768D. No parsed role,retrieval flag,label,path,world ID or reachability bit enters the head. TASK-CONTRACT.json and RETRIEVAL-RECEIPT.jsonl document actual observable selections.','',
        '## Matched fitting and fresh evaluation','',
        f"TRAIN has200 independent pairs/400 worlds. Evaluation has60 independent pairs/120 worlds. TRAIN uses nonquery coordinates2–19,evaluation26–39;exact local text overlap is0. Unique TRAIN texts:{audit['TRAIN_unique_texts']};evaluation:{audit['EVAL_unique_texts']}. All nine candidate/continuation syntax combinations have support recorded in INPUT-AUDIT.json. These are taught forms,not unseen grammar.",'',
        'Both heads are1536->64 GELU/dropout0.1->1,98433 parameters. STOP is omitted because the new two-valid-choice task always has a unique reachable branch. The two-way CE objective,initial random net weights,seed,paired-family batch schedule,AdamW lr0.001/weight decay0.01 and200 epochs match. Each arm receives1400 updates,40000 family exposures,80000 world exposures and160000 candidate exposures. Both siblings always occur in the same minibatch. A single shared TRAIN-only scaler pools equally weighted candidate features from both arms;no evaluation labels or feature-selection procedure contribute. Final epoch200 is fixed.','',
        'The CONTROL population contains identical input menus with opposite labels. Its deterministic50% TRAIN/evaluation ceiling is designed into the comparison,not evidence of failed optimization. Both final heads and cheap-rule outputs are committed before new evaluation oracle labels are parsed.','',
        '## Heldout paired first-step results','',
        '| Arm | Correct /120 | Both-correct /60 | Choice switches /60 | Minimum correct-minus-other score |',
        '|---|---:|---:|---:|---:|']
    for a in ARMS:
        r=m['arms'][a]; lines.append(f"| {a} | {r['correct']} | {r['both_correct_pairs']} | {r['choice_changed_pairs']} | {r['margin_minimum']:.6f} |")
    e=m['paired_lookahead_minus_control']
    lines+=['',f"LOOKAHEAD minus CONTROL per-world accuracy:{100*e['estimate']:+.2f}pp;paired family-bootstrap95% interval[{100*e['lo95']:+.2f},{100*e['hi95']:+.2f}],60 family units/5000replicates.",'',
        'METRICS.json includes full confusion matrices,per-syntax support/margins,pair records,score changes and all denominators. ERRORS.jsonl retains wrong choices with exact two-candidate inputs and scorer-only witnesses. Neural results here are first-step decisions;the oracle verifies the full two-edge path.','',
        '## Cheap input-only controls','',
        '| Arm | Goal-name rule /120 | Shortest-token rule /120 | Longest-token rule /120 | Full-graph oracle /120 |',
        '|---|---:|---:|---:|---:|']
    for a in ARMS:
        r=m['arms'][a]['cheap_controls']; lines.append(f"| {a} | {r['goal_name_rule']['correct']} | {r['shortest_rule']['correct']} | {r['longest_rule']['correct']} | 120 |")
    lines+=['','The goal-name rule simply prefers a retrieved fact containing the exact Entity1 token. In this minimal population,the retrieval join already ensures that the relevant continuation is attached to the candidate,so goal mention suffices to identify its immediate outcome. The experiment cannot establish learned planning,deep composition or an advantage over a finite symbolic rule. Token-budget rules are fixed descriptive controls,not chosen using evaluation. Equal fact-count and width do not imply identical subword lengths;the recorder makes that visible.','',
        '## Disposition','']
    look=m['arms']['LOOKAHEAD']; control=m['arms']['CONTROL']
    disposition='ONE_HOP_ACCESS_REPAIR_SURVIVES' if look['accuracy']>=.95 and look['both_correct_pairs']>=54 and look['accuracy']-control['accuracy']>=.3 else 'BOUNDED_ONE_HOP_ACCESS_REPAIR_INSUFFICIENT'
    lines.append('**'+disposition+'**')
    if disposition=='ONE_HOP_ACCESS_REPAIR_SURVIVES':
        lines.append('The matched learned scorer can use supplied relevant downstream evidence to switch first choice when the unique goal-reaching branch changes. The equal-width unrelated-fact control remains bounded by its missing dependency. The result supports repairing this information path for two-step forks. It does not establish learned retrieval or learned search;the join is programmed and an exact goal-name rule is sufficient here. No three-to-five-step fork claim is made.')
    else:
        lines.append('This one bounded joint encoding/readout does not demonstrate a strong preserved one-hop repair on the paired evaluation population. The available input and cheap rules distinguish observability from representation/readout accessibility;no unreported rescue architecture or evaluation-tuned selection is used.')
    lines+=['','## Costs,provenance and replay','']
    for a,r in fits.items():
        lines.append(f"- {a}:training{r['seconds']:.3f}s;peak CUDA allocation{r['peak_cuda_allocated_bytes']/2**20:.1f}MiB;final TRAIN accuracy{r['training_curve'][-1]['TRAIN_accuracy']:.2%};initial digest`{r['initial_state_sha256']}`.")
    lines+=['',f"Frozen feature extraction took{extraction['seconds_excluding_load']:.3f}s excluding model load,peak CUDA allocation{extraction['peak_cuda_allocated_bytes']/2**20:.1f}MiB,token range{extraction['token_length_min_max']}. The151032576-parameter backbone is unchanged. INFERENCE-COST.json records head latency. Shared scaler,initial weights,training curves,checkpoints,feature rows and prediction commitments are retained.",'',
        'Fresh-process replay regenerates graphs,targets,retrievals,local texts,split disjointness and schedules;independent transitive closure agrees on all520 worlds. It re-encodes32 cached rows in the original padding groups,recomputes the shared TRAIN-only scaler,retrains both arms with exact checkpoint/curve comparison,replays all predictions and independently counts paired switches,accuracy and margins. REPLAY.json records differences. Original sealed models remain unchanged and protected evaluation stays unopened.','',
        f'Frozen ancestor UB30 manifest:`{UB30_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json binds all release files;RELEASE-IDENTITY.json binds the manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,scope='One-hop retrieved evidence versus matched unrelated evidence on fully observed two-step forks',
        retrieval_learned=False,planning_claim=False,old_executor_run=False,backbone_modified=False,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-31',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB30_MANIFEST,files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-31-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

"""Fresh replay, exact metrics/cost report and immutable experiment seal."""
import time
from collections import defaultdict
import numpy as np
from common import *

def replay():
    from panel import generate
    from prepare import catalog,audit
    from extract import encode
    from fit import fit
    from predict import compute
    from score import committed,calculate,load_predictions
    check_freeze(); verify_parent(); committed()
    menus,families,probe,truth=generate(); texts,ids=catalog(menus)
    assert menus==list(rows(OUT/'PUBLIC-MENUS.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    assert truth==list(rows(OUT/'MENU-TRUTH.jsonl')) and np.array_equal(ids,np.load(OUT/'MENU-FEATURE-IDS.npy'))
    assert [r for r in probe if r['split']=='TRAIN']==list(rows(OUT/'TRAIN-PROBE-TEACHER.jsonl'))
    assert [r for r in probe if r['split']=='EVAL']==list(rows(OUT/'EVAL-PROBE-TRUTH.jsonl'))
    assert audit(menus,families,probe,truth,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    deltas={}
    for a in ARMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(raw)),key=lambda i:stable(['UB27-replay',a,i]))[:24]
        fresh,_=encode(a,sample)
        delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample); assert delta<=1e-4,delta
        deltas[a]=delta
    params,fitreceipt=fit(); saved=np.load(OUT/'LINEAR-PROBE.npz')
    pd={k:float(np.max(np.abs(v-saved[k]))) for k,v in params.items()}
    assert max(pd.values())<=1e-8
    predictions,logits,_=compute(); savedpred=load_predictions(); maxdiff=0
    for a in ARMS:
        for k,v in predictions[a].items():
            delta=float(np.max(np.abs(v-savedpred[a][k]))); maxdiff=max(maxdiff,delta)
            assert delta<=1e-8,(a,k,delta)
        assert np.max(np.abs(logits[a]-savedpred[a]['linear_logits']))<=1e-8
    m,errors=calculate(predictions)
    assert m==read(OUT/'METRICS.json') and errors==list(rows(OUT/'ERRORS.jsonl'))
    # Independent local confusion, full-menu exactness, next-step and paired-family arithmetic.
    held=[r for r in probe if r['split']=='EVAL']; mt=[r for r in truth if r['split']=='EVAL']
    for a in ARMS:
        p=predictions[a]; cm=np.zeros((3,3),int)
        for t in held: cm[t['label'],p['roles'][t['menu_index'],t['candidate']]]+=1
        assert cm.tolist()==m['arms'][a]['balanced_local_roles']['confusion']
        exact=0; pc=0; sc=0
        for t in mt:
            i=t['menu_index']; exact+=int(all(int(x)==y for x,y in zip(p['roles'][i],t['roles'])))
            pc+=int(p['probe_choice'][i]==t['selected']); sc+=int(p['production_choice'][i]==t['selected'])
        target=m['arms'][a]['full_menus']
        assert exact==target['counts']['exact_role_vectors']
        assert pc/len(mt)==target['probe_nextstep_accuracy'] and sc/len(mt)==target['production_nextstep_accuracy']
    return dict(status='PASS',fresh_process=True,regenerated_menus=360,disjoint_graph_and_text_checks=True,
        sampled_features_per_syntax=24,feature_max_abs_differences=deltas,probe_parameter_replay_differences=pd,
        all_prediction_max_abs_difference=maxdiff,all_metrics_errors_and_bootstraps_exact=True,
        independent_confusion_and_menu_checks=3,production_and_parent_bytes_unchanged=True,
        protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); fit=read(OUT/'FIT.json')
    extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-27: the direction ledger','',
        'One linear diagnostic probe tests whether the unchanged frozen UltraBERT question-plus-premise surface exposes OUTGOING, INCOMING and UNRELATED roles. The UB-25 production selector, scaler, STOP bias and executor remain unchanged. This is a diagnostic readout, not a repaired reasoning engine.','',
        '## Prospective split and information boundary','',
        'TRAIN has120 independent seed families, evaluation60. Each family contributes one candidate from each of the three roles under all three sentence constructions:1080 balanced TRAIN cases and540 balanced evaluation cases. The syntax forms are original inside, reversed-active contains, and passive contained by. All syntax forms are taught to the probe; this is not an unseen-grammar claim.','',
        'TRAIN worlds are12-edge path forests; evaluation worlds are12-edge converging forests. Exact rooted-forest isomorphism codes, family IDs and seeds are disjoint. Multiple incoming alternatives are distractors; each current state still has at most one outgoing step. No branching search has been introduced. Every family also has a terminal-current menu to test STOP. There are120 complete evaluation menus per syntax, each retaining all12 premises.','',
        'Nonquery coordinates2–19 appear in TRAIN;26–39 appear in evaluation. Entity0 remains the current entity and Entity1 the fixed goal coordinate. This makes every evaluation local text novel relative to probe TRAIN. The encoder input contains one premise and the exact UB-25 question, not the whole graph. Therefore graph holdout prevents world/family reuse but cannot establish graph reasoning. Finite coordinate contexts recur across families; unique-context counts below make that limitation visible.','',
        f"Exact graph-shape overlap:0; TRAIN shape classes:{audit['TRAIN_graph_shapes']}; evaluation shape classes:{audit['EVAL_graph_shapes']}. Unique coordinate pairs TRAIN:{audit['TRAIN_unique_coordinate_pairs']}; evaluation:{audit['EVAL_unique_coordinate_pairs']}; text overlap:0.",'',
        'Only final contextual question768D+whole-premise768D raw frozen features enter the probe. Parsed roles, graph shape, labels and applicability do not enter either head. Exact-text feature caches are reused from sealed UB-26; missing contexts are encoded with the same frozen kernel. The original UB-25 TRAIN scaler is reused exactly. One multinomial linear probe has4611 parameters, with mean cross-entropy plus0.5||W||²/N, fixed C=1. CPU FP64 LBFGS uses one fixed fit, no validation selection or hyperparameter search.','',
        f"TRAIN accuracy:{fit['TRAIN_accuracy']:.2%}; optimizer iterations:{fit['optimizer_iterations']}; closure evaluations:{fit['closure_evaluations']}; last objective:{fit['curve'][-1]['loss']:.6f}; last maximum gradient:{fit['curve'][-1]['gradient_max']:.3g}.",'',
        '## Balanced local role decoding','',
        '| Syntax | Correct /180 | Accuracy / BA | Macro F1 | Unique OUT / IN / unrelated contexts | First-mention-rule accuracy |',
        '|---|---:|---:|---:|---|---:|']
    for a in ARMS:
        r=m['arms'][a]['balanced_local_roles']; u=r['unique_contexts_by_role']; lex=m['arms'][a]['first_mention_rule']
        lines.append(f"| {a} | {r['correct']}/{r['support']} | {r['accuracy']:.2%} / {r['BA']:.2%} | {r['macro_F1']:.4f} | {u['0']} / {u['1']} / {u['2']} | {lex['accuracy']:.2%} |")
    lines+=['','Class frequencies are balanced within each syntax. The untrained first-mention rule calls first-position Entity0 OUTGOING and second-position Entity0 INCOMING; the finite semantic parser is the100% instrument ceiling. These are descriptive controls, not additional fitted models. Full confusion matrices, per-role precision/recall/F1 and family-bootstrap intervals are retained in METRICS.json.','',
        '## Matched complete-menu choices','',
        '| Syntax | Probe supported /60 | Frozen selector supported /60 | Probe STOP /60 | Frozen selector STOP /60 | Exact12-role menus /120 | Outgoing MRR |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for a in ARMS:
        r=m['arms'][a]['full_menus']; c=r['counts']
        lines.append(f"| {a} | {c['supported_probe_correct']}/60 | {c['supported_production_correct']}/60 | {c['terminal_probe_correct']}/60 | {c['terminal_production_correct']}/60 | {c['exact_role_vectors']}/120 | {r['outgoing_MRR']:.4f} |")
    lines+=['','The diagnostic menu rule selects maximum P(OUTGOING) over the unmasked menu when any candidate has OUTGOING as its predicted role; otherwise it declares STOP. No threshold is fitted, no gold legal count is used, and there is no post-hoc fallback. Unrestricted outgoing top1 and rank histograms are also reported. The production comparator uses its unchanged12 scalar scores and learned STOP. These are single-operation snapshot diagnostics, not long-chain runs of a new engine.','']
    for a in ARMS:
        e=m['arms'][a]['full_menus']['probe_minus_production']
        lines.append(f"- {a}: probe minus production next-step accuracy {100*e['estimate']:+.2f}pp, paired family-bootstrap95% interval [{100*e['lo95']:+.2f},{100*e['hi95']:+.2f}],60 family units/5000replicates.")
    active=m['arms']['contains']; decoded=active['balanced_local_roles']['BA']>=.9
    disposition='DIRECTION_LINEARLY_ACCESSIBLE_POLICY_RESIDUAL' if decoded else 'BOUNDED_LINEAR_DIRECTION_ACCESSIBILITY_LIMIT'
    lines+=['','## Disposition','',f'**{disposition}**','']
    if decoded:
        lines.append('Reversed-active direction is recoverable by a newly trained linear observer on the same frozen feature surface despite disjoint coordinate values and graph families. Comparing the frozen selector on these same menus localizes a readout/teaching-policy residual when it fails. This is accessibility evidence, not causal use by the old selector, proof of unrestricted grammar or proof that explicit teaching will repair the production engine. No repair is trained in this phase.')
    else:
        lines.append('The tested linear diagnostic does not establish strong role accessibility under reversed-active wording. This closes this probe family and surface only. It does not establish absence of direction information or justify modifying the production engine without further localization.')
    lines+=['','A successful local probe does not automatically imply reliable menu selection: the separate menu columns test that operational gap. Deterministic role labels are derived only for supervision and scoring; no parser output reaches the learned readouts. Protected evaluation remains unopened.','',
        '## Cost and replay','',f"One probe fit took{fit['seconds']:.3f}s on CPU,4611 trainable parameters. Frozen feature reuse/extraction took{extraction['total_seconds']:.3f}s. The151032576-parameter backbone was never updated. INFERENCE-COST.json records per-syntax CPU head/menu latency; EXTRACTION.json records cache provenance, new encoder calls, token bounds and peak CUDA allocation where needed.",'',
        'Fresh-process replay regenerates the worlds, role derivations, structural/text holdouts and exact menu mappings; re-encodes24 feature rows per syntax; refits the fixed TRAIN-only linear probe; replays every production/probe prediction; independently recomputes confusion matrices and menu denominators; and reproduces metrics, errors and bootstraps. Replay values and tolerances are in REPLAY.json. The encoder replay tolerance1e-4 accommodates reused features extracted under different padding groups.','',
        f'Frozen UB-25 manifest:`{UB25_MANIFEST}`. Frozen UB-26 manifest:`{UB26_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json binds the complete package; RELEASE-IDENTITY.json binds the manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,scope='One linear role diagnostic,all three taught finite syntaxes,coordinate- and graph-disjoint public families',
        production_modified=False,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-27',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=dict(UB25=UB25_MANIFEST,UB26=UB26_MANIFEST),
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-27-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

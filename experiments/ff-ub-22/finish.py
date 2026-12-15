"""Fresh replay of selection, ancestry, encoding, single fit and all predictions."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    from transformers import AutoTokenizer
    import panel
    from relevant import catalog
    from extract import LEGACY,relevant_encode,relevant_features
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root in (UB14,LEDGER,UB15,UB17,UB18,UB19,UB20,UB21): verify_parent(root,full=True)
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    worlds,cases,locks,eligibility=panel.build(tokenizer)
    train=list(rows(OUT/'TRAIN.jsonl'))
    unique,links,traces=catalog(train,cases)
    relevant_train=set(links['TRAIN'])
    for i,r in enumerate(cases): r['relevant_context_seen_in_train']=links['EVAL'][i] in relevant_train
    for name,rr in (('FAMILIES.jsonl',worlds),('EVAL.jsonl',cases),('TOKEN-LOCKS.jsonl',locks),
        ('ELIGIBILITY.jsonl',eligibility),('RELEVANT-TEXTS.jsonl',unique),('SELECTION-TRACES.jsonl',traces)):
        assert list(rows(OUT/name))==rr,name
    assert links==read(OUT/'RELEVANT-LINKS.json')
    for n in ('TRAIN.jsonl','TRAIN-SCHEDULE.npy','INITIAL-head.pt','TRAIN-CONTEXT.npy','TRAIN-LABELS.npy'):
        assert sha(OUT/n)==sha(UB21/n),n
    samples=sorted(range(len(cases)),key=lambda i:stable(['UB22-full-replay',i]))[:24]
    fresh,iso,cost=LEGACY.encode(samples)
    context=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r')
    fd=max(float(np.max(np.abs(fresh[i]-context[i]))) for i in samples); assert fd<=1e-4
    q=np.load(OUT/'RELEVANT-Q.npy',mmap_mode='r')
    qsamples=sorted(range(len(q)),key=lambda i:stable(['UB22-relevant-replay',i]))[:24]
    qfresh,qcost=relevant_encode(qsamples)
    qd=max(float(np.max(np.abs(qfresh[i]-q[i]))) for i in qsamples); assert qd<=1e-4
    extraction=read(OUT/'EXTRACTION.json')
    for name,receipt in (('full_context',cost),('relevant_question',qcost)):
        groups={tuple(g['indices']):g for g in extraction[name]['batch_groups']}
        assert all(groups[tuple(g['indices'])]==g for g in receipt['batch_groups'])
    raw=relevant_features('TRAIN',np.load(OUT/'TRAIN-CONTEXT.npy',mmap_mode='r'),q)
    y=np.load(OUT/'TRAIN-LABELS.npy')
    fit=frozen('finish',UB21).replay_fit('RELEVANT',raw,y)
    scaler=np.load(OUT/'RELEVANT-SCALER.npz')
    for arm in ('CONTEXT','ISOLATED'):
        prior=np.load(UB21/(arm+'-SCALER.npz'))
        for n in ('mean','std'): assert np.array_equal(scaler[n][768:],prior[n][768:])
    m=read(OUT/'METRICS.json'); pdeltas={}
    for arm in ('CONTEXT','ISOLATED','RELEVANT'):
        p,_=infer(arm,cases,context); saved=np.load(OUT/(arm+'-PROBABILITIES.npy'))
        delta=float(np.max(np.abs(p-saved))); assert delta<=1e-6; pdeltas[arm]=delta
        pred=p.argmax(1); family=defaultdict(dict)
        for view in ('base','paraphrase','D','L'):
            cm=np.zeros((3,3),int); values=defaultdict(list); pairs=defaultdict(dict)
            for i,r in enumerate(cases):
                if r['variant']!=view or (view in ('D','L') and not r['locked_family_eligible']): continue
                cm[r['label'],pred[i]]+=1; ok=int(r['label']==pred[i]); values[r['family_id']].append(ok)
                pairs[r['family_id'],r['kind']][r['contract']]=ok
            assert cm.tolist()==m['arms'][arm]['by_view'][view]['confusion_TRUE_FALSE_UNKNOWN']
            for kind in ('unlisted_holder','positive_fact_control'):
                assert sum(all(v.values()) for (f,k),v in pairs.items() if k==kind)==m['arms'][arm]['pairs'][view+':'+kind]['both_correct']
            for f,v in values.items(): family[f][view]=sum(v)/len(v)
        assert dict(family)==m['arms'][arm]['family_accuracy']
    a=m['arms']['RELEVANT']['family_accuracy']
    for other,effects in m['paired_comparisons'].items():
        b=m['arms'][other]['family_accuracy']
        for key,effect in effects.items():
            suffix=key.split(':')[1]
            if suffix in ('base','paraphrase','D','L'):
                v=np.array([a[f][suffix]-b[f][suffix] for f in sorted(a) if suffix in a[f] and suffix in b[f]])
            else:
                view,ref=('L','D') if suffix.startswith('locked') else ('paraphrase','base')
                v=np.array([a[f][view]-a[f][ref]-b[f][view]+b[f][ref]
                    for f in sorted(a) if view in a[f] and view in b[f]])
            rng=np.random.default_rng(stable([SEED,key])); res=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
            for name,value in (('estimate',v.mean()),('lo95',np.quantile(res,.025)),('hi95',np.quantile(res,.975))):
                assert abs(float(value)-effect[name])<1e-12
    return dict(status='PASS',fresh_process=True,reconstructed_families=120,
        replayed_selection_traces=len(traces),replayed_token_locks=len(locks),
        full_encoder_rows=len(samples),full_encoder_max_abs_delta=fd,
        relevant_encoder_rows=len(qsamples),relevant_encoder_max_abs_delta=qd,
        original_padding_replayed=True,training_replay=fit,head_probability_deltas=pdeltas,
        independent_confusion_checks=12,independent_contract_pair_checks=24,
        independent_paired_intervals=12,evidence_scaler_exact=True,
        frozen_comparators_unchanged=True,protected_evaluation_opened=False)


def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); fit=read(OUT/'RELEVANT-FIT.json')
    extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-22: give the question relevant context','',
        'One new98,563-parameter head uses Q pooled from selected possession facts, the same three public closure spans used by the evidence selector, and the compiled question. The evidence768D is the unchanged full-observation+question contextual pool. Frozen UltraBERT, compiler, query-role coordinates, item selector and deterministic logic remain unchanged. UB21 CONTEXT and ISOLATED heads/scalers are frozen comparators, scored on the same new panel.','',
        '## Selection and matching','',
        'Selection receives observable text and the queried item spelling. Every observed HOLDS statement about that item is retained regardless of proposed holder. Coordinates are assigned using the original full observation before filtering; filtering never renumbers participants. Selected fact and closure wording/source order are preserved. Introduction and other facts are omitted from Q input. Inventory lists remain verbatim, including entries for other entities; this tests the existing bounded public closure interface rather than an answer-conditioned completeness parser.','',
        'The new head receives the exact UB21 TRAIN population, initial state and225×448 schedule:900updates and100,800exposures. AdamW.001/weight decay.01, ordinary positive-proposition cross entropy, identical98563-parameter head and fixed final epoch. Q mean/std are fitted on scheduled TRAIN exposures only. E mean/std are copied from frozen UB21 and verified numerically identical to both frozen comparator scalers. No evaluation statistics, checkpoint selection or threshold fitting.','',
        f"Fresh panel:120 independent families,40 each at1/2/3 generator regions;1,920 rows across original, full paraphrase, D and L. Independent component seeds:{audit['independent_component_seeds']}, no overlap with{audit['historical_seeds_compared']} enumerated historical seeds. Full TRAIN overlap:0; historical full-input collisions:{len(audit['historical_full_input_collisions'])}.",'',
        f"Filtered relevant-context TRAIN/EVAL exact overlaps:{audit['relevant_train_eval_exact_overlaps']} rows. These equivalences are retained and flagged, not discarded to manufacture novelty. Metrics include seen/novel filtered-context strata. All{audit['locked_pairs']} D/L pairs have byte-identical relevant input and the same cached Q vector by construction. That is engineered invariance, not independently learned robustness.",'',
        '## Fresh-family accuracy','',
        '| View | Frozen contextual | Frozen isolated | Relevant context |',
        '|---|---:|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        r=[m['arms'][a]['by_view'][v]['accuracy'] for a in ('CONTEXT','ISOLATED','RELEVANT')]
        lines.append('| '+v+' | '+' | '.join(f'{x:.2%}' for x in r)+' |')
    lines+=['','| View / endpoint | Contextual | Isolated | Relevant |','|---|---:|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        for endpoint,kind in (('F→U pairs','unlisted_holder'),('TRUE controls','positive_fact_control')):
            pairs=[m['arms'][a]['pairs'][v+':'+kind] for a in ('CONTEXT','ISOLATED','RELEVANT')]
            lines.append('| '+v+' '+endpoint+' | '+' | '.join(f"{p['both_correct']}/{p['pairs']}" for p in pairs)+' |')
        vals=[m['arms'][a]['by_view'][v]['recall'][2] for a in ('CONTEXT','ISOLATED','RELEVANT')]
        lines.append('| '+v+' UNKNOWN recall | '+' | '.join(f'{x:.2%}' for x in vals)+' |')
    lines+=['','## Family-paired effects','','| Contrast | Estimate (pp) | 95% family-bootstrap interval (pp) |','|---|---:|---|']
    for arm in ('CONTEXT','ISOLATED','RELEVANT'):
        for k in ('locked_loss','paraphrase_loss'):
            r=m['arms'][arm][k]
            lines.append(f"| {arm} {k} | {100*r['estimate']:+.2f} | [{100*r['lo95']:+.2f}, {100*r['hi95']:+.2f}] |")
    for other,effects in m['paired_comparisons'].items():
        for key,r in effects.items():
            lines.append(f"| {key} | {100*r['estimate']:+.2f} | [{100*r['lo95']:+.2f}, {100*r['hi95']:+.2f}] |")
    lines+=['','Intervals use5,000 paired resamples of independent families, preserving correlated views/contracts. Positive difference-in-differences indicates a smaller wording penalty, not automatic competence. Single fixed fit per architecture: training-seed uncertainty is not measured. Historical UB21 percentages are not reused as results on this fresh population.','',
        '## Interpretation and scope','',
        'This experiment changes only the new head’s Q interface and its TRAIN scaling; the E interface and scaling match the frozen comparators. Relevant Q is protected from the excluded D/L text by exact input identity. E remains globally contextual, so the full system can still change under the rewrite. High accuracy would support this controlled selection/encoding/readout package, not neural extraction of arbitrary English or a unique internal causal mechanism. A performance tradeoff must be judged across original competence, positive TRUE controls, uncertainty, hybrid reference and rewritten observations.','',
        'METRICS.json retains per-view class confusion, TRUE/FALSE/UNKNOWN recall and precision, false certainty/abstention, high-confidence errors, region slices, paired transitions and filtered-context novelty strata. SELECTION-TRACES.jsonl records every public source span and actual relevant input. All original sealed heads and historical artifacts remain unchanged.','',
        '## Cost, replay and seal','',
        f"New head TRAIN accuracy:{fit['training_curve'][-1]['train_accuracy']:.2%}; fitting{fit['seconds']:.3f}s for900updates. Full frozen extraction{extraction['full_context']['seconds_excluding_model_load']:.2f}s; relevant Q extraction{extraction['relevant_question']['seconds_excluding_model_load']:.2f}s excluding loads. Relevant unique contexts:{audit['relevant_unique_texts']}. Encoder151,032,576 frozen parameters; new trained parameters98,563.",'',
        'Fresh-process replay regenerates all public families, tokenizer locks and input-only selections; re-encodes fixed samples of full and relevant contexts in original padded groups; replays exact TRAIN ancestry/scalers; retrains the single new head from the frozen initial state; replays all three prediction arrays; independently recounts class/contract metrics and recomputes paired intervals. The final manifest binds sources, freezes, inputs, features, scalers, checkpoint, predictions, errors and report. Protected evaluation stays unopened.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(identity='FF-UB-22',
        response_vector={a:{v:x['accuracy'] for v,x in r['by_view'].items()} for a,r in m['arms'].items()},
        scope='one fixed new head against two frozen comparators on fresh public families',
        D_L_Q_invariance='engineered',automatic_promotion=False,protected_evaluation_opened=False))


def verify_seal():
    m=read(OUT/'RUN-MANIFEST.json'); assert m['status']=='COMPLETE_AND_REPLAYED'
    for n,d in m['files'].items(): assert sha(OUT/n)==d,n
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    print('SEALED_VERIFIED',len(m['files']),sha(OUT/'RUN-MANIFEST.json'),flush=True)


def main():
    if '--verify-seal' in sys.argv: verify_seal(); return
    assert not (OUT/'RUN-MANIFEST.json').exists()
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r); report()
    files={p.relative_to(OUT).as_posix():sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-22',status='COMPLETE_AND_REPLAYED',
        model_revision=REVISION,files=files,
        parent_manifest_sha256=read(OUT/'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        protected_evaluation_opened=False))
    verify_seal()


if __name__=='__main__': main()

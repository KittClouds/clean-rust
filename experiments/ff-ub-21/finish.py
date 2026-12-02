"""Independent replay of inputs, sampled encoding, scaling, fits and metrics; seal."""
import sys
import time
from collections import defaultdict

import numpy as np
import torch

from common import *


def replay_fit(arm,raw,y):
    from extract import configure
    from run import head_class,state_digest
    configure(); order=np.load(OUT/'TRAIN-SCHEDULE.npy')
    scale=np.load(OUT/(arm+'-SCALER.npz'))
    counts=np.bincount(order.ravel(),minlength=len(y)).astype(np.float64)
    # Independent expression for weighted moments, with the same arithmetic order.
    z=np.asarray(raw,dtype=np.float64)
    mean=np.sum(z*counts[:,None],axis=0)/counts.sum()
    variance=np.sum((z-mean)**2*counts[:,None],axis=0)/counts.sum()
    std=np.sqrt(variance); std[std<1e-6]=1
    assert np.array_equal(mean.astype(np.float32),scale['mean'])
    assert np.array_equal(std.astype(np.float32),scale['std'])
    x=torch.as_tensor((raw-scale['mean'])/scale['std'],device='cuda')
    yt=torch.as_tensor(y,device='cuda')
    initial=torch.load(OUT/'INITIAL-head.pt',map_location='cpu',weights_only=True)['state']
    torch.manual_seed(SEED)
    model=head_class()().to('cuda'); model.load_state_dict(initial)
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01)
    steps=0
    for epoch in order:
        model.train()
        for start in range(0,448,128):
            ids=torch.as_tensor(epoch[start:start+128].astype(np.int64),device='cuda')
            opt.zero_grad(set_to_none=True)
            loss=torch.nn.functional.cross_entropy(model(x[ids]),yt[ids])
            loss.backward(); opt.step(); steps+=1
    saved=torch.load(OUT/(arm+'-head.pt'),map_location='cpu',weights_only=True)['state']
    current=model.cpu().state_dict()
    delta=max(float((saved[k]-current[k]).abs().max()) for k in saved)
    assert delta==0.,(arm,delta)
    assert state_digest(initial)==read(OUT/(arm+'-FIT.json'))['initial_state_sha256']
    return dict(updates=steps,parameter_max_abs_delta=delta,train_scaler_exact=True,
                same_initial_state=True)


def replay():
    from transformers import AutoTokenizer
    import panel
    from extract import encode,train_raw,isolated_features
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root in (UB15,UB17,UB18,UB19,UB20): verify_parent(root,full=True)
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    worlds,cases,locks,eligibility=panel.build(tokenizer)
    for name,values in (('FAMILIES.jsonl',worlds),('EVAL.jsonl',cases),
                        ('TOKEN-LOCKS.jsonl',locks),('ELIGIBILITY.jsonl',eligibility)):
        assert list(rows(OUT/name))==values,name
    for name,digest in read(OUT/'EXTRACTION.json')['feature_sha256'].items(): assert sha(OUT/name)==digest
    sampled=sorted(range(len(cases)),key=lambda i:stable(['UB21-encoder-replay',i]))[:24]
    f,q,cost=encode(sampled)
    context=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r'); questions=np.load(OUT/'ISOLATED-QUESTIONS.npy')
    feature_delta=max(float(np.max(np.abs(f[i]-context[i]))) for i in sampled)
    qdelta=float(np.max(np.abs(q-questions)))
    assert feature_delta<=1e-4 and qdelta<=1e-4
    oldgroups={tuple(g['indices']):g for g in read(OUT/'EXTRACTION.json')['batch_groups']}
    assert all(oldgroups[tuple(g['indices'])]==g for g in cost['batch_groups'])
    raw,y=train_raw()
    assert np.array_equal(raw,np.load(OUT/'TRAIN-CONTEXT.npy'))
    assert np.array_equal(y,np.load(OUT/'TRAIN-LABELS.npy'))
    train=list(rows(OUT/'TRAIN.jsonl'))
    isolated=isolated_features(train,raw,q)
    fits={a:replay_fit(a,x,y) for a,x in (('CONTEXT',raw),('ISOLATED',isolated))}
    m=read(OUT/'METRICS.json'); pdelta={}
    for arm in ('CONTEXT','ISOLATED'):
        p,_=infer(arm,cases,context); saved=np.load(OUT/(arm+'-PROBABILITIES.npy'))
        pdelta[arm]=float(np.max(np.abs(p-saved))); assert pdelta[arm]<=1e-6
        pred=p.argmax(1); family=defaultdict(dict)
        for view in ('base','paraphrase','D','L'):
            cm=np.zeros((3,3),int); pairs=defaultdict(dict); values=defaultdict(list)
            for i,r in enumerate(cases):
                if r['variant']!=view or (view in ('D','L') and not r['locked_family_eligible']): continue
                cm[r['label'],pred[i]]+=1; ok=int(r['label']==pred[i])
                pairs[r['family_id'],r['kind']][r['contract']]=ok
                values[r['family_id']].append(ok)
            assert cm.tolist()==m['arms'][arm]['by_view'][view]['confusion_TRUE_FALSE_UNKNOWN']
            for kind in ('unlisted_holder','positive_fact_control'):
                assert sum(all(x.values()) for (f,k),x in pairs.items() if k==kind)==m['arms'][arm]['pairs'][view+':'+kind]['both_correct']
            for fid,v in values.items(): family[fid][view]=sum(v)/len(v)
        assert dict(family)==m['arms'][arm]['family_accuracy']
    # Independently replay all between-arm and difference-in-differences intervals.
    a=m['arms']['ISOLATED']['family_accuracy']; b=m['arms']['CONTEXT']['family_accuracy']
    for key,effect in m['paired_comparisons'].items():
        if key.startswith('ISOLATED_minus_CONTEXT:'):
            view=key.split(':')[1]
            v=np.array([a[f][view]-b[f][view] for f in sorted(a) if view in a[f] and view in b[f]])
        else:
            view,ref=('L','D') if key.startswith('locked') else ('paraphrase','base')
            v=np.array([a[f][view]-a[f][ref]-b[f][view]+b[f][ref] for f in sorted(a)
                        if view in a[f] and view in b[f]])
        rng=np.random.default_rng(stable([SEED,key]))
        res=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
        for name,value in (('estimate',v.mean()),('lo95',np.quantile(res,.025)),('hi95',np.quantile(res,.975))):
            assert abs(float(value)-effect[name])<1e-12
    # Isolation is engineered identity reuse; do not interpret it as learned invariance.
    iso_eval=isolated_features(cases,context,q)
    assert np.array_equal(iso_eval[:,768:],context[:,768:])
    lookup={r['canonical_question']:i for i,r in enumerate(cases)}
    assert all(np.array_equal(iso_eval[i,:768],iso_eval[lookup[r['canonical_question']],:768])
               for i,r in enumerate(cases))
    return dict(status='PASS',fresh_process=True,regenerated_families=len(worlds),
        replayed_semantic_token_locks=len(locks),replayed_encoder_rows=len(sampled),
        encoder_max_abs_delta=feature_delta,isolated_question_max_abs_delta=qdelta,
        preserved_replay_padding=True,training_replays=fits,head_probability_deltas=pdelta,
        independent_confusion_checks=8,independent_contract_pair_checks=16,
        independent_paired_intervals=6,isolated_question_invariance_exact=True,
        no_protected_evaluation=True)


def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-21: the isolated question','','One matched, fixed-budget interface comparison. The contextual control and isolated-question arm share frozen UltraBERT, compiler, query-role coordinates, item selector, contextual evidence features, head architecture, initial head state, labels, exposure schedule, optimizer, RNG seed and900updates. The changed input is the separately pooled question representation and its corresponding TRAIN-only scaling.','','## Population and ABI','',
        'TRAIN is the exact UB15 teaching campaign:448 original and480 completeness-teaching cases, using the same225×448 exposure schedule. Both heads start from the exact historical initial state, not from an already-trained champion. No historical evaluation family becomes training. The head is1536→64 GELU dropout.1→3 with98,563 parameters; the151,032,576-parameter encoder stays frozen. Final-epoch selection is prospective; there is no evaluation-driven tuning.','',
        'The fresh public panel contains120 independently seeded families, balanced40 each at1/2/3 generator regions. Each family provides a wrong-holder FALSE/UNKNOWN contract pair and observed-holder TRUE/TRUE control. Original wording, full observation paraphrase, D (selected fact and closure paraphrased only), and L (position-locked unrelated-fact rewrites of D) yield1,920 dependent rows. These views are not independent trials.','',
        f"All {audit['locked_pairs']}/480 potential D/L pairs passed tokenizer eligibility before fitting. Canonical TRAIN overlap:0. Historical canonical input collisions:{len(audit['historical_canonical_collisions'])}. New independent component seeds:{audit['independent_component_seeds']}; no overlap with the enumerated historical component seeds. INPUT-AUDIT.json retains question forms and collision records.",'',
        'The isolated stream encodes the bare compiled positive question alone, pooling final non-special question tokens. Its exact vector is reused by question-text identity. The evidence stream is unchanged: joint observation+question contextual encoding, half selected-fact mean plus half completeness-token mean. Thus E can still contain query/world interactions and contextual sensitivity; this is not independent evidence encoding.','',
        f"TRAIN question forms:{audit['train_questions']}. EVAL question forms:{audit['eval_questions']}. If the question is constant after role normalization, invariance is engineered and it carries no varying world information. It must not be counted as learned robustness.",'',
        '## Scaling and matching','',
        'Both scalers use the same exposure-weighted TRAIN-only population mean and standard deviation, computed in float64 then stored float32. Coordinates with std<1e-6 use scale1. Evidence means/std are bytewise equal across arms. Isolated constant-Q coordinates consequently center to zero. No EVAL statistics are fitted. The contextual scaler is refitted relative to UB15, so comparisons concern the two complete interface packages rather than exact reproduction of the old UB15 head.','',
        '## Fresh-family results','',
        '| View | Context accuracy | Isolated accuracy | Context UNKNOWN recall | Isolated UNKNOWN recall |',
        '|---|---:|---:|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        a=m['arms']['CONTEXT']['by_view'][v]; b=m['arms']['ISOLATED']['by_view'][v]
        lines.append(f"| {v} | {a['accuracy']:.2%} | {b['accuracy']:.2%} | {a['recall'][2]:.2%} | {b['recall'][2]:.2%} |")
    lines+=['','| View | Context F→U both correct | Isolated F→U both correct | Context TRUE controls | Isolated TRUE controls |',
            '|---|---:|---:|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        pairs=[m['arms'][a]['pairs'][v+':'+k] for k in ('unlisted_holder','positive_fact_control') for a in ('CONTEXT','ISOLATED')]
        lines.append('| '+v+' | '+' | '.join(f"{p['both_correct']}/{p['pairs']}" for p in pairs)+' |')
    lines+=['','## Family-paired effects','','| Contrast | Estimate (pp) | 95% family-bootstrap interval (pp) |','|---|---:|---|']
    for a in ('CONTEXT','ISOLATED'):
        for k in ('locked_loss','paraphrase_loss'):
            r=m['arms'][a][k]
            lines.append(f"| {a} {k} | {100*r['estimate']:+.2f} | [{100*r['lo95']:+.2f}, {100*r['hi95']:+.2f}] |")
    for k,r in m['paired_comparisons'].items():
        lines.append(f"| {k} | {100*r['estimate']:+.2f} | [{100*r['lo95']:+.2f}, {100*r['hi95']:+.2f}] |")
    lines+=['','Loss is L−D or paraphrase−base. Positive difference-in-differences means isolation reduces that accuracy penalty; it does not by itself show useful task competence. Intervals use5,000 resamples of independent families, retaining all correlated cases/views. One fit/seed per arm: training-seed variability is not measured.','',
        'Full class confusion/precision/recall, false certainty/abstention, high-confidence errors, contract-pair support, per-region results, paired transitions and raw predictions are retained in METRICS.json/PREDICTIONS.jsonl/ERRORS.jsonl. No composite success score is used.','',
        '## Interpretation','']
    ctx=m['arms']['CONTEXT']; iso=m['arms']['ISOLATED']
    base_delta=iso['by_view']['base']['accuracy']-ctx['by_view']['base']['accuracy']
    did=m['paired_comparisons']['locked_difference_in_differences']
    lines.append(f"Original competence changes by{100*base_delta:+.2f}pp. The locked-rewrite difference-in-differences is{100*did['estimate']:+.2f}pp. These two endpoints must be interpreted together: a flat low-performing observer is not a successful robustness repair.")
    lines+=['','The isolated question cannot carry observation wording because observation text never enters that encoder call. This mechanically removes Q-context dependence. Any remaining failure belongs to the assembled evidence/readout interface under this experiment; it does not prove that E lacks the relevant semantic information or localize a unique neural cause. The matched comparison includes TRAIN scaling and refitting, rather than isolating one causal mechanism inside UltraBERT. No old champion is overwritten.','',
        '## Cost and replay','',
        f"Frozen extraction took{extraction['seconds_excluding_model_load']:.2f}s excluding load; peak allocation{extraction['peak_cuda_allocated_bytes']/1048576:.1f}MiB. Isolated-question encodings:{extraction['isolated_question_encodings']}. This deduplicates the question channel and is specific to the controlled compiler, not a general natural-language cost claim."]
    for a in ('CONTEXT','ISOLATED'):
        fit=read(OUT/(a+'-FIT.json'))
        lines.append(f"{a}: training{fit['seconds']:.3f}s;900updates/100,800exposures; head inference{m['costs'][a]['seconds']:.4f}s. Final TRAIN accuracy{fit['training_curve'][-1]['train_accuracy']:.2%}.")
    lines+=['','Fresh-process replay regenerates all120 public families and token locks, re-encodes a fixed sample in original padded groups and all distinct isolated questions, checks cached TRAIN ancestry and TRAIN-only scalers, retrains both heads from the exact initial state to verify final parameter equality, replays all predictions, independently recounts class/contract outcomes and recomputes paired comparison intervals. Protected evaluation stays unopened. All source, input, feature, model, prediction and report bytes are bound by the final manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(identity='FF-UB-21',
        original_accuracy_delta=base_delta,locked_difference_in_differences=did,
        final_context_train_accuracy=read(OUT/'CONTEXT-FIT.json')['training_curve'][-1]['train_accuracy'],
        final_isolated_train_accuracy=read(OUT/'ISOLATED-FIT.json')['training_curve'][-1]['train_accuracy'],
        automatic_promotion=False,scope='fresh public-family comparison, one fixed fit per arm',
        protected_evaluation_opened=False))


def verify_seal():
    m=read(OUT/'RUN-MANIFEST.json'); assert m['status']=='COMPLETE_AND_REPLAYED'
    for n,d in m['files'].items(): assert sha(OUT/n)==d,n
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    print('SEALED_VERIFIED',len(m['files']),sha(OUT/'RUN-MANIFEST.json'),flush=True)


def main():
    if '--verify-seal' in sys.argv: verify_seal(); return
    assert not (OUT/'RUN-MANIFEST.json').exists()
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start
    write(OUT/'REPLAY.json',r); report()
    files={p.relative_to(OUT).as_posix():sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-21',status='COMPLETE_AND_REPLAYED',
        model_revision=REVISION,files=files,
        parent_manifest_sha256=read(OUT/'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        protected_evaluation_opened=False))
    verify_seal()


if __name__=='__main__': main()

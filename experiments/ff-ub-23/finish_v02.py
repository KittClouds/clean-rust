"""Fresh-process semantic/extraction/fit/metric replay and sealed comparison."""
import sys
import time
from collections import defaultdict

import numpy as np
import torch

from common import *


def replay_fit(raw,y):
    from extract import configure
    from run import head_class,state_digest
    configure(); schedule=np.load(OUT/'TRAIN-SCHEDULE.npy'); scale=np.load(OUT/'LOCAL-SCALER.npz')
    reference=np.load(UB22/'RELEVANT-SCALER.npz')
    assert np.array_equal(scale['mean'][:768],reference['mean'][:768])
    assert np.array_equal(scale['std'][:768],reference['std'][:768])
    z=raw[:,768:].astype(np.float64); w=np.bincount(schedule.ravel(),minlength=len(y)).astype(np.float64)
    mean=(z*w[:,None]).sum(0)/w.sum(); std=np.sqrt(((z-mean)**2*w[:,None]).sum(0)/w.sum())
    std[std<1e-6]=1
    assert np.array_equal(mean.astype(np.float32),scale['mean'][768:])
    assert np.array_equal(std.astype(np.float32),scale['std'][768:])
    x=torch.as_tensor((raw-scale['mean'])/scale['std'],device='cuda'); yt=torch.as_tensor(y,device='cuda')
    initial=torch.load(OUT/'INITIAL-head.pt',weights_only=True,map_location='cpu')['state']
    torch.manual_seed(SEED); model=head_class()().to('cuda'); model.load_state_dict(initial)
    opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.01); updates=0
    for order in schedule:
        model.train()
        for start in range(0,448,128):
            ids=torch.as_tensor(order[start:start+128].astype(np.int64),device='cuda')
            opt.zero_grad(set_to_none=True)
            loss=torch.nn.functional.cross_entropy(model(x[ids]),yt[ids]); loss.backward(); opt.step(); updates+=1
    saved=torch.load(OUT/'LOCAL-head.pt',weights_only=True,map_location='cpu')['state']
    current=model.cpu().state_dict(); delta=max(float((saved[k]-current[k]).abs().max()) for k in saved)
    assert delta==0
    assert state_digest(initial)==read(OUT/'LOCAL-FIT.json')['initial_state_sha256']
    return dict(updates=updates,parameter_max_abs_delta=delta,question_scaler_exact=True,
                train_only_evidence_scaler_exact=True,same_initial_state=True)


def replay():
    from transformers import AutoTokenizer
    import panel
    from relevant import catalog
    from extract import LEGACY,local_encode,local_features
    from run import infer
    check_freeze(); verify_inputs(full=True)
    for root in (UB14,LEDGER,UB15,UB17,UB18,UB19,UB20,UB21,UB22): verify_parent(root,full=True)
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    worlds,cases,locks,eligibility=panel.build(tokenizer); train=list(rows(OUT/'TRAIN.jsonl'))
    unique,links,traces=catalog(train,cases); seen=set(links['TRAIN'])
    for i,r in enumerate(cases): r['relevant_context_seen_in_train']=links['EVAL'][i] in seen
    for n,rr in (('FAMILIES.jsonl',worlds),('EVAL.jsonl',cases),('TOKEN-LOCKS.jsonl',locks),
        ('ELIGIBILITY.jsonl',eligibility),('RELEVANT-TEXTS.jsonl',unique),('SELECTION-TRACES.jsonl',traces)):
        assert list(rows(OUT/n))==rr,n
    assert links==read(OUT/'RELEVANT-LINKS.json')
    for n in ('TRAIN.jsonl','TRAIN-SCHEDULE.npy','INITIAL-head.pt','TRAIN-LABELS.npy'):
        assert sha(OUT/n)==sha(UB22/n)
    sample=sorted(range(len(cases)),key=lambda i:stable(['UB23-global-replay',i]))[:24]
    fresh,_,cost=LEGACY.encode(sample); full=np.load(OUT/'EVAL-CONTEXT.npy',mmap_mode='r')
    fd=max(float(np.max(np.abs(fresh[i]-full[i]))) for i in sample); assert fd<=1e-4
    local=np.load(OUT/'LOCAL-QE.npy',mmap_mode='r')
    samplelocal=sorted(range(len(local)),key=lambda i:stable(['UB23-local-replay',i]))[:24]
    lf,lcost=local_encode(samplelocal)
    ld=max(float(np.max(np.abs(lf[i]-local[i]))) for i in samplelocal); assert ld<=1e-4
    extraction=read(OUT/'EXTRACTION.json')
    for name,receipt in (('full_context_comparator_only',cost),('local_candidate',lcost)):
        groups={tuple(g['indices']):g for g in extraction[name]['batch_groups']}
        assert all(groups[tuple(g['indices'])]==g for g in receipt['batch_groups'])
    fit=replay_fit(local_features('TRAIN',local),np.load(OUT/'TRAIN-LABELS.npy'))
    m=read(OUT/'METRICS.json'); pdelta={}
    for arm in ('UB22','LOCAL'):
        p,_=infer(arm,cases,full); saved=np.load(OUT/(arm+'-PROBABILITIES.npy'))
        delta=float(np.max(np.abs(p-saved))); assert delta<=1e-6; pdelta[arm]=delta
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
        # Independently pair D/L and check changes, including engineered exact local reuse.
        lookup={(r['family_id'],r['kind'],r['contract'],r['variant']):i for i,r in enumerate(cases)}
        paired=[(i,lookup[(*k[:3],'L')]) for k,i in lookup.items() if k[-1]=='D' and cases[i]['locked_family_eligible']]
        stability_record=m['arms'][arm]['D_L_stability']
        assert sum(pred[i]!=pred[j] for i,j in paired)==stability_record['changed_predictions']
        assert max(float(np.max(np.abs(p[i]-p[j]))) for i,j in paired)==stability_record['max_probability_delta']
    a=m['arms']['LOCAL']['family_accuracy']; b=m['arms']['UB22']['family_accuracy']
    for key,effect in m['paired_comparisons'].items():
        suffix=key.split(':')[1]
        if suffix in ('base','paraphrase','D','L'):
            v=np.array([a[f][suffix]-b[f][suffix] for f in sorted(a) if suffix in a[f] and suffix in b[f]])
        else:
            view,ref=('L','D') if suffix.startswith('locked') else ('paraphrase','base')
            v=np.array([a[f][view]-a[f][ref]-b[f][view]+b[f][ref]
                        for f in sorted(a) if view in a[f] and view in b[f]])
        rng=np.random.default_rng(stable_seed([SEED,key])); res=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
        for n,value in (('estimate',v.mean()),('lo95',np.quantile(res,.025)),('hi95',np.quantile(res,.975))):
            assert abs(float(value)-effect[n])<1e-12
    return dict(status='PASS',fresh_process=True,reconstructed_families=120,replayed_selection_traces=len(traces),
        replayed_token_locks=len(locks),full_encoder_rows=len(sample),full_encoder_max_abs_delta=fd,
        local_encoder_rows=len(samplelocal),local_encoder_max_abs_delta=ld,original_padding_replayed=True,
        training_replay=fit,head_probability_deltas=pdelta,independent_confusion_checks=8,
        independent_contract_pair_checks=16,independent_paired_intervals=6,
        frozen_comparator_unchanged=True,protected_evaluation_opened=False)


def stable_seed(value): return stable(value)


def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); fit=read(OUT/'LOCAL-FIT.json')
    e=read(OUT/'EXTRACTION.json'); q=m['arms']['LOCAL']; b=m['arms']['UB22']
    lines=['# FF-UB-23: fully relevant-context encoding','',
        'One new98,563-parameter head receives both feature halves from the same selected-context UltraBERT encoder forward: question-token mean768D, plus half selected-fact-token mean and half public-closure-token mean768D (closure only when no selected fact exists). Frozen UB22 keeps relevant Q plus full-context E and is the comparator. No backbone, selector, compiler, coordinate, target, head-width or reasoning-module change.','',
        '## Prospective contract','',
        'The exact UB22 teaching population, initial state and225×448 schedule are reused:900updates,100,800exposures, AdamW.001/weight decay.01, ordinary positive-proposition cross entropy and fixed final epoch. Q scaling is copied exactly from UB22. Only changed E statistics are fitted on scheduled TRAIN exposures. Re-encoded TRAIN Q is checked against sealed UB22 Q before fitting; floating batch drift is recorded. Both arms share the newly extracted Q on EVAL.','',
        'Item-conditioned selection retains every observed possession fact about the item and the same three public closure spans. Entity coordinates are assigned from the full observation before filtering. No re-numbering, proposed-holder answer matching, hidden identities or truth-directed pruning. Full inventory-list wording is retained; a finite public parser supplies real structural information. Local fact/closure offsets are rebuilt from the selected public strings and checked against their bytes.','',
        f"The prospective fresh public panel contains120 families and1,920 dependent rows,40 families per1/2/3 generator regions. All{audit['locked_pairs']} D/L pairs pass token locks and have identical selected inputs. Full historical input collisions:{len(audit['historical_full_input_collisions'])}; TRAIN overlap:0. Component seeds:{audit['independent_component_seeds']} with zero overlap against{audit['historical_seeds_compared']} historical seeds. Filtered TRAIN-context overlaps:{audit['relevant_train_eval_exact_overlaps']} rows; retained and flagged, with novel/seen strata in METRICS.json.",'',
        '## Fresh-family competence','',
        '| View | Frozen UB22 | Fully local UB23 | UB22 UNKNOWN recall | UB23 UNKNOWN recall |',
        '|---|---:|---:|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        x=b['by_view'][v]; y=q['by_view'][v]
        lines.append(f"| {v} | {x['accuracy']:.2%} | {y['accuracy']:.2%} | {x['recall'][2]:.2%} | {y['recall'][2]:.2%} |")
    lines+=['','| View / endpoint | UB22 | UB23 |','|---|---:|---:|']
    for v in ('base','paraphrase','D','L'):
        for endpoint,kind in (('F→U pairs','unlisted_holder'),('TRUE controls','positive_fact_control')):
            vals=[r['pairs'][v+':'+kind] for r in (b,q)]
            lines.append('| '+v+' '+endpoint+' | '+' | '.join(f"{p['both_correct']}/{p['pairs']}" for p in vals)+' |')
    lines+=['','## Paired family effects','','| Contrast | Change (pp) | 95% family-bootstrap interval (pp) |','|---|---:|---|']
    for key,r in m['paired_comparisons'].items():
        lines.append(f"| {key} | {100*r['estimate']:+.2f} | [{100*r['lo95']:+.2f}, {100*r['hi95']:+.2f}] |")
    lines+=['','Intervals use5,000 paired resamples of independent families, preserving all correlated contracts/views. One fit per construction: training-seed variability is not measured. Old UB22 panel percentages are historical context, not reused as this comparison.','',
        '## Engineered stability and interpretation','',
        f"UB22 D/L stability:{b['D_L_stability']}. UB23 D/L stability:{q['D_L_stability']}. Exact local input/feature equality is engineered by selection and identity reuse. Stability alone is not success; competence, TRUE recognition, UNKNOWN and completeness-pair correctness are the substantive outcomes.",'',
        'A retained accuracy level would support removing the full-context evidence dependency for this controlled HOLDS interface. A regression would show that this bounded replacement does not preserve useful behavior; it would not prove that the local representation lacks the lost information. The comparison includes new E scaling and a refitted head. This does not establish arbitrary-English grounding or a unique internal causal mechanism. Frozen UB22 remains unchanged.','',
        '## Cost and replay','',
        f"Candidate-only selected-context extraction:{e['local_candidate']['seconds_excluding_model_load']:.2f}s excluding load over{e['local_candidate']['unique_contexts']} deduplicated TRAIN/EVAL contexts; peak allocated{e['local_candidate']['peak_cuda_allocated_bytes']/1048576:.1f}MiB. Comparator-only full-context extraction:{e['full_context_comparator_only']['seconds_excluding_model_load']:.2f}s; this pass is not required by candidate deployment.",
        f"TRAIN Q maximum difference from sealed UB22:{e['TRAIN_Q_max_abs_delta_from_UB22']:.3g} against the prospective1e-4 feature tolerance. New head fitting:{fit['seconds']:.3f}s; final TRAIN accuracy{fit['training_curve'][-1]['train_accuracy']:.2%}. Encoder151,032,576 frozen parameters; new trained parameters98,563.",'',
        'Fresh-process replay regenerates all public families, selections, local span offsets and token locks; re-encodes fixed samples in original padded groups; verifies inherited TRAIN/initial/schedule bytes, frozen Q scaling and TRAIN-only E statistics; retrains the single head to exact final parameters; replays both prediction arrays, class/pair counts, D/L stability and family-bootstrap comparisons. The manifest binds all source, inputs, features, scaler, checkpoint, predictions, errors and report. Protected evaluation stays unopened.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(identity='FF-UB-23',
        response_vector={a:{v:x['accuracy'] for v,x in r['by_view'].items()} for a,r in m['arms'].items()},
        stability='engineered input/feature invariance; competence assessed separately',
        scope='single fixed head versus frozen UB22 on fresh public families',automatic_promotion=False,
        protected_evaluation_opened=False))


def verify_seal():
    m=read(OUT/'RUN-MANIFEST.json'); assert m['status']=='COMPLETE_AND_REPLAYED'
    for n,d in m['files'].items(): assert sha(OUT/n)==d,n
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    print('SEALED_VERIFIED',len(m['files']),sha(OUT/'RUN-MANIFEST.json'),flush=True)


def main():
    repair=read(OUT/'CORRECTION-FREEZE-v02.json')
    assert sha(HERE/'finish_v02.py')==sha(OUT/'source/finish_v02.py')==repair['repair_source_sha256']
    assert sha(OUT/'DESIGN-FREEZE.json')==repair['original_design_sha256']
    if '--verify-seal' in sys.argv: verify_seal(); return
    assert not (OUT/'RUN-MANIFEST.json').exists()
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r); report()
    files={p.relative_to(OUT).as_posix():sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-23',status='COMPLETE_AND_REPLAYED',
        model_revision=REVISION,files=files,parent_manifest_sha256=read(OUT/'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        protected_evaluation_opened=False))
    verify_seal()


if __name__=='__main__': main()

"""Independent feature/fit/inference/proof replay and bounded reasoning report."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    from worlds import generate,direct_input
    from oracle import solve
    from prepare import feature_catalog,tests
    from extract import encode
    from run import fit
    from predict import compute
    from executor import verify_proof
    check_freeze(); verify_inputs(full=True); verify_parent(UB23,full=True)
    public,truth,families=generate(); preflight=tests(public,truth)
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    texts,ids=feature_catalog(public)
    assert texts==list(rows(OUT/'PREMISE-TEXTS.jsonl'))
    assert np.array_equal(ids,np.load(OUT/'STATE-FEATURE-IDS.npy'))
    assert [direct_input(r) for r in public]==list(rows(OUT/'DIRECT-TEXTS.jsonl'))
    for split,name in (('TRAIN','TRAIN-TEACHER.jsonl'),('EVAL','EVAL-ORACLE.jsonl')):
        saved=list(rows(OUT/name)); regenerated=[]
        for i,(r,t) in enumerate(zip(public,truth)):
            if r['split']!=split: continue
            label,trace=solve(r); regenerated.append({**t,'world_index':i,'label':label,'oracle_trace':trace})
        assert saved==regenerated
    extraction=read(OUT/'EXTRACTION.json'); deltas={}
    for kind in ('premise','direct'):
        old=np.load(OUT/(kind.upper()+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(old)),key=lambda i:stable(['UB25-replay',kind,i]))[:24]
        fresh,cost=encode(kind,sample)
        delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample); assert delta<=1e-4
        groups={tuple(g['indices']):g for g in extraction[kind]['batch_groups']}
        assert all(groups[tuple(g['indices'])]==g for g in cost['batch_groups']); deltas[kind]=delta
    fits={a:fit(a,replay=True) for a in ('SELECTOR','DIRECT')}
    preds,logits,_=compute(); ldeltas={}
    for arm,values in preds.items(): assert values==list(rows(OUT/(arm+'-PREDICTIONS.jsonl')))
    for arm,value in logits.items():
        delta=float(np.max(np.abs(value-np.load(OUT/(arm+'-LOGITS.npy'))))); assert delta<=1e-6; ldeltas[arm]=delta
    m=read(OUT/'METRICS.json'); oracle=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    # Independent full-chain, certificate and step-selection arithmetic.
    for arm in ('SELECTOR','DIRECT','UNTRAINED','RANDOM'):
        for d in (1,2,3,4,5):
            rr=[r for r in oracle if r['depth']==d]; cm=np.zeros((3,4),int); steps=defaultdict(int); fam=defaultdict(list)
            for r in rr:
                wi=r['world_index']; p=preds[arm][wi]; cm[r['label'],p['label']]+=1
                fam[r['family_id']].append(int(r['label']==p['label']))
                if arm!='DIRECT':
                    assert verify_proof(public[wi],p)
                    if p['valid']: assert p['label']==r['label']
                if arm in ('SELECTOR','UNTRAINED'):
                    for s in r['oracle_trace']:
                        k='STOP' if s['stop'] else 'edge'; steps[k+'_support']+=1
                        steps[k+'_correct']+=int(logits[arm][wi,s['current']].argmax()==s['target'])
            target=m['arms'][arm][str(d)]
            assert cm.tolist()==target['confusion_TFU_by_TFU_INVALID']
            assert dict(steps)==target['teacher_forced_nextsteps']
            assert sum(all(x) for x in fam.values())==target['all_four_cases_correct']
    for group,effect in m['paired_comparisons'].items():
        a=m['arms']['SELECTOR'][group]['family_accuracy']; b=m['arms']['DIRECT'][group]['family_accuracy']
        v=np.array([a[f]-b[f] for f in sorted(a)]); rng=np.random.default_rng(stable([SEED,'SELECTOR_minus_DIRECT:'+group]))
        samples=v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
        for k,value in (('estimate',v.mean()),('lo95',np.quantile(samples,.025)),('hi95',np.quantile(samples,.975))):
            assert abs(float(value)-effect[k])<1e-12
    return dict(status='PASS',fresh_process=True,regenerated_public_roots=len(public),preflight=preflight,
        all_public_current_feature_ids_exact=True,feature_replay_deltas=deltas,feature_rows_replayed_per_surface=24,
        training_replays=fits,inference_logit_deltas=ldeltas,all_proof_traces_replayed=True,
        independent_depth_confusions=20,independent_nextstep_depth_checks=10,
        independent_paired_bootstrap_checks=6,protected_evaluation_opened=False)


def report():
    m=read(OUT/'METRICS.json'); s=m['arms']['SELECTOR']; d=m['arms']['DIRECT']
    lines=['# FF-UB-25: a first bounded external reasoning engine','',
        'A frozen UltraBERT representation feeds one learned premise scorer reused at every step. A deterministic executor keeps current entity, goal, visited entities and supporting premise IDs; it applies strict functional containment and checks the selected step. The selector receives no gold path, depth, remaining distance, answer or applicability mask. Wrong choices and premature STOP yield INVALID with no fallback or reranking.','',
        '## Task, population and attribution','',
        'This new task defines strict acyclic immediate containment with at most one parent per entity, and transitive ancestry as the query. It does not redefine BANK containment. A closed terminal excludes a goal not reached; an open terminal leaves it UNKNOWN. Compatible positive/negative completions witness UNKNOWN. FALSE/UNKNOWN logic, transitivity, public identity normalization and memory bookkeeping are programmed; the learned operation is premise selection and unsupported-step detection. This is not evidence that the backbone learned transitivity or unrestricted reasoning.','',
        'TRAIN has200 independent families/800 roots requiring1 or2 supported transitions. Fresh EVAL has60 families/240 roots at each depth1–5. STOP is reported separately from inference transitions. Every world has40 entities and12 shuffled observed premises, including an incoming-edge wrong turn and an unrelated goal occurrence. Complete/partial siblings share facts; positive controls stay TRUE under either contract. Whole TRAIN/EVAL rendered inputs are disjoint. All39 public non-goal current entities are enumerated before inference, never selected from oracle trajectories.','',
        'The selector independently scores every premise from final question768D+fact768D frozen contextual features, then adds one jointly learned constant STOP logit. It has98,434 parameters. A direct-answer baseline on the exact same roots uses final full-observation query768D+fact/closure768D and98,563 parameters. Both use200epochs, the same root batches,2,600updates,160,000root exposures, AdamW.001/weight decay.01 and fixed final checkpoints. Selector supervision is root-normalized CE across teacher steps; direct supervision is one answer CE per root. Their intermediate label budgets and encoder costs differ by design. All normalization statistics use TRAIN only.','',
        'The input-only worker commits all public-state logits and rollout traces before new synthetic EVAL-oracle scoring. The deterministic graph evaluator is a correctness ceiling; exact lexical subject matching also solves the local operation. The neural pipeline is not asserted to outperform rules or to need a pretrained encoder.','',
        '## Full-chain success','',
        '| Query transitions | Roots / families | Learned selector + executor | Direct answer | Untrained selector | Uniform selector | Graph ceiling |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for depth in ('1','2','3','4','5','OOD_3_5'):
        r=s[depth]; vals=[m['arms'][a][depth]['accuracy'] for a in ('SELECTOR','DIRECT','UNTRAINED','RANDOM','ORACLE')]
        lines.append('| '+depth+f" | {r['roots']}/{r['families']} | "+' | '.join(f'{v:.2%}' for v in vals)+' |')
    lines+=['','INVALID predictions count as failures. These are exact on-policy completed chains, not teacher-forced accuracy or conditional accuracy after rejecting errors.','',
        '## Reusable step selection and epistemic endpoints','',
        '| Depth | Edge choices correct / support | STOP correct / support | All four family cases correct | FALSE/UNKNOWN pairs correct | TRUE controls correct |',
        '|---|---:|---:|---:|---:|---:|']
    for depth in ('1','2','3','4','5','OOD_3_5'):
        r=s[depth]; x=r['teacher_forced_nextsteps']
        lines.append(f"| {depth} | {x.get('edge_correct',0)}/{x.get('edge_support',0)} | {x.get('STOP_correct',0)}/{x.get('STOP_support',0)} | {r['all_four_cases_correct']}/{r['families']} | {r['completeness_pairs']}/{r['families']} | {r['positive_controls']}/{r['families']} |")
    lines+=['','Teacher-forced step metrics use oracle states only after prediction commitment for evaluation. Proof validity among accepted conclusions is guaranteed by the executor contract and independently checked; valid-proof coverage remains a substantive endpoint and equals full-chain accuracy here because accepted certificates are sound. The evaluator retains first failed decision/reason, class confusion including INVALID, all step traces and exact denominators. FALSE versus UNKNOWN is the executor’s declared completeness algebra, not a newly learned epistemic head.','',
        f"Local candidate-context reuse:{m['local_candidate_contexts']}. The intended transfer is reuse of an operation in new whole worlds and longer queried chains, not necessarily novelty of each canonical local input.",'',
        '## Paired family comparison','','| Depth | Selector minus direct (pp) | 95% family-bootstrap interval (pp) |','|---|---:|---|']
    for depth,e in m['paired_comparisons'].items():
        lines.append(f"| {depth} | {100*e['estimate']:+.2f} | [{100*e['lo95']:+.2f}, {100*e['hi95']:+.2f}] |")
    lines+=['','Intervals resample independent families5,000times, preserving all four dependent siblings. One training seed per arm; seed-to-seed uncertainty is not measured. Longer-chain success supports bounded external reuse of learned selection plus programmed composition. Failure localizes through first-step errors and teacher-forced versus on-policy results. No architecture rescue, wider head or backbone adaptation is performed.','',
        '## Cost, replay and provenance','']
    extraction=read(OUT/'EXTRACTION.json')
    for kind in ('premise','direct'):
        c=extraction[kind]; lines.append(f"{kind} frozen extraction:{c['seconds_excluding_model_load']:.2f}s excluding load; peak allocated{c['peak_cuda_allocated_bytes']/1048576:.1f}MiB.")
    for arm in ('SELECTOR','DIRECT'):
        f=read(OUT/(arm+'-FIT.json')); lines.append(f"{arm}: training{f['seconds']:.3f}s; parameters{f['parameters']}; final TRAIN teacher-forced accuracy{f['training_curve'][-1]['TRAIN_accuracy']:.2%}.")
    lines+=['','Candidate-context feature caching is possible because this finite role-normalized grammar has a small dictionary; it is not a general deployment latency claim. Raw feature arrays, train curves, scalers, checkpoints, all public-state logits, direct outputs, memory/proof traces and errors are retained.','',
        'Fresh-process replay regenerates worlds, all public-current candidate IDs and teacher records; re-encodes fixed feature samples in original padded groups; re-fits both heads to exact parameters; replays all predictions and proof traces; independently recounts depth confusions, edge/STOP metrics and family-bootstrap effects. The manifest binds source, semantic contract, pre-contact freeze, features, training, model freeze, prediction commitment, scoring, report and replay. Existing protected evaluation remains unopened.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(identity='FF-UB-25',
        OOD_full_chain_accuracy=s['OOD_3_5']['accuracy'],OOD_direct_accuracy=d['OOD_3_5']['accuracy'],
        scope='bounded reusable learned premise selection with programmed transitivity, validation and epistemic closure',
        no_backbone_training=True,protected_evaluation_opened=False))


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
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-25',status='COMPLETE_AND_REPLAYED',
        model_revision=REVISION,files=files,parent_manifest_sha256=read(OUT/'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        protected_evaluation_opened=False))
    verify_seal()


if __name__=='__main__': main()

"""Fresh-process replay and bounded scientific release, no post-result repair."""
import shutil
import time
import numpy as np
from common import *

def replay():
    from engine import Engine
    from infer import decisions
    from population import generate,train_states,audit
    from catalog import training,evaluation
    from train import fit
    from score import metrics
    check_freeze()
    fits={arm:fit(arm,replay=True) for arm in MODELS}
    e=Engine();public,truth,families=generate();states,schedule=train_states()
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and states==list(rows(OUT/'TRAIN-DERIVED-STATES.jsonl'))
    assert np.array_equal(schedule,np.load(OUT/'ANCHOR-SCHEDULE.npy'))
    assert audit(public,truth,families,states,schedule)==read(OUT/'INPUT-AUDIT.json')
    tc,tg,ids=training(e.tokenizer,states);ec,eg=evaluation(e.tokenizer,public)
    assert tc==list(rows(OUT/'TRAIN-CATALOG.jsonl')) and ec==list(rows(OUT/'EVAL-CATALOG.jsonl'))
    assert canonical_sha(tg)==canonical_sha(list(rows(OUT/'TRAIN-SOURCE-BATCHES.jsonl')))
    assert canonical_sha(eg)==canonical_sha(list(rows(OUT/'EVAL-SOURCE-BATCHES.jsonl')))
    assert np.array_equal(ids,np.load(OUT/'MOVING-STATE-IDS.npy'))
    checks={};sample=read(OUT/'REPLAY-SAMPLE.json')
    for domain,groups in (('TRAIN',tg),('EVAL',eg)):
        raw=np.load(OUT/(domain+'-FEATURES.npy'),mmap_mode='r');targets=0
        witness={r['group_id']:r['all_rows_sha256'] for r in rows(OUT/(domain+'-BATCH-WITNESSES.jsonl'))}
        for gid in sample[domain]:
            group=groups[gid];value=e.batch(group)
            assert hashlib.sha256(value.tobytes()).hexdigest()==witness[gid]
            for target in group['targets']:
                assert np.array_equal(value[target['slot']].view(np.uint32),raw[target['feature_id']].view(np.uint32));targets+=1
        checks[domain]=dict(complete_batches=len(sample[domain]),target_packets=targets,bit_exact=True)
    e.raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');records,proofs=decisions(e)
    assert records==list(rows(OUT/'REQUESTS.jsonl')) and proofs==list(rows(OUT/'PROOFS.jsonl'))
    m,d,f,l=metrics();assert m==read(OUT/'METRICS.json')
    assert d==list(rows(OUT/'LOCAL-DECISION-LEDGER.jsonl')) and f==list(rows(OUT/'FAMILY-SUCCESS.jsonl'))
    assert l==list(rows(OUT/'LATER-ERRORS.jsonl'))
    for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,exact_training_replay=fits,encoder_sample=checks,
        regenerated_all_populations_mappings_schedules_and_manifests=True,all_requests_replayed=len(records),all_proofs_replayed=len(proofs),
        all_scores_decisions_certificates_metrics_and_bootstraps_exact=True,
        scope='Prespecified sampled complete encoder batches,all head outputs and both complete training runs;remaining feature arrays hash-verified',
        protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');audit=read(OUT/'INPUT-AUDIT.json');rep=read(OUT/'REPLAY.json')
    lines=['# FF-UB-48: The Moving-Current Lesson','',f"**{m['disposition']}**",'',
        'One matched-budget, head-only teaching experiment. UltraBERT, the UB28 TRAIN-only scaler, initialization, optimizer, menu objective and rejecting executor were preserved. No auxiliary role labels, backbone updates, threshold changes or corrected actions. Protected evaluation remained closed.','',
        '| Evaluation group | Current | Control mixed pairs /60 | Moving mixed pairs /60 | Moving exact 95% interval |',
        '|---|---:|---:|---:|---|']
    for group,anchor in GROUPS.items():
        c=m['matrix']['CONTROL|'+group+'|mixed'];v=m['matrix']['MOVING|'+group+'|mixed'];ci=v['exact_95_interval']
        lines.append(f"| {group} | Entity{anchor} | {c['both_correct']} | {v['both_correct']} | {ci[0]:.3%} to {ci[1]:.3%} |")
    lines+=['',
        'Current0, Current9 and Current80 occupied predetermined training exposures. Current17 and Current90 query inputs were excluded from the training derivations. The primary transfer endpoints are the two held-out groups, not taught-anchor accuracy. Each group contains60 independent fresh families; siblings and grammar views remain correlated within family. Different groups use independent worlds, so comparisons between groups are descriptive rather than matched surface effects.','',
        '| Arm / group | Original pairs /60 | Active /60 | Passive /60 | Mixed /60 |',
        '|---|---:|---:|---:|---:|']
    for arm in MODELS:
        for group in GROUPS:lines.append('| '+arm+' / '+group+' | '+' | '.join(str(m['matrix'][arm+'|'+group+'|'+c]['both_correct']) for c in CONDITIONS)+' |')
    lines+=['','## Local decisions and certificates','',
        '| Arm / group / grammar | STOP /60 | CONTINUE /60 | Minimum target margin | Median target margin | Entity0 decoy selections |',
        '|---|---:|---:|---:|---:|---:|']
    for key,v in m['matrix'].items():
        lines.append(f"| {key.replace('|',' / ')} | {v['STOP_correct']} | {v['CONTINUE_correct']} | {v['signed_margins']['minimum']:.6f} | {v['signed_margins']['median']:.6f} | {v['Entity0_decoy_selections']} |")
    lines+=['',
        'In every shifted-Current frame, Entity0 is assigned to a public nuisance subject using fact order only. It is a valid noncurrent distractor, not an applicability mask. Under Current0, the same semantic distractor retains a canonical nonzero name: injectivity forbids making Entity0 simultaneously Current and noncurrent. Query frames are rebuilt at every visited state. Incoming goal traps and all semantic targets are preserved across renderings.','',
        '| Arm | Initial local errors /2400 | Later errors after correct initial action | Historical correct roots | Historical shared-state choice changes |',
        '|---|---:|---:|---:|---:|']
    for arm in MODELS:
        h=m['historical_preservation'][arm]
        lines.append(f"| {arm} | {m['initial_errors_by_arm'][arm]} | {m['later_errors_by_arm'][arm]} | {h['roots_oracle_correct']}/{h['roots_total']} | {h['changed_choices_on_shared_visited_states']} |")
    lines+=['',
        'Local correctness and full execution are separate. Premature STOP and wrong-subject selections remain rejected; they are never converted into valid FALSE conclusions. METRICS.json includes certified-root counts by domain and grammar. Historical720 functional-containment roots and UB42 menus are preservation evidence, not independent new generalization.','',
        '## Matched-budget training custody','',
        'Both arms used800 original TRAIN roots,1,600 teacher states,200 epochs,2,600 AdamW updates,160,000 root exposures and320,000 teacher-decision exposures. The terminal-direction curriculum retained its40,000 replaced STOP exposures. The moving arm changed only the rendering supplied at those existing exposures. Root/epoch anchor rotation uses public case identity without STOP/CONTINUE labels; all teacher states in a root share its anchor. Final epoch200 was prespecified, with no EVAL checkpoint selection.','',
        f"Root render exposure counts: `{audit['root_render_exposures']}`. The control reproduced UB40 TEACHING with zero parameter difference and an identical training curve. Its historical R inference retained **{m['control_exact_score_elements']}** bit-identical score elements.",'',
        'The moving curriculum supplies both positive and negative Current-role supervision using the existing menu target only. Success would demonstrate a bounded learned repair on these taught grammar forms; taught-anchor improvement alone does not establish generalized variable binding. A failure does not establish that UltraBERT lacks role information.','',
        '## Novelty and tokenization','',
        '| Group | Critical TRAIN matches | Critical TRAIN novel | Critical cumulative-historical novel |',
        '|---|---:|---:|---:|']
    for group,n in m['novelty'].items():
        lines.append(f"| {group} | {n.get('critical|TRAIN_exact_match',0)} | {n.get('critical|TRAIN_novel',0)} | {n.get('critical|historical_novel',0)} |")
    lines+=['',
        'Counts above are correlated critical-packet occurrences across siblings and views. Fresh graph identities do not imply unseen local features. Taught-anchor packets may overlap prior inspected catalogs; that exposure is recorded rather than represented as independent lexical novelty. Held-out refers to training Current-question anchors, not to an identifier being absent from every nonquery role or prior vocabulary. Full rendered text, token IDs, offsets, identifier segmentation and per-signature errors remain in the catalogs and metrics. No alias range was searched after fitting or scoring.','',
        '## Arithmetic and replay','',
        'Canonical R arithmetic only: existing packets inherit exact historical source batches and target positions; new inputs use one prespecified four-row source-batch layout. FP32 and TF32 disabled, unchanged pooling and scaler, original64-row inference head. Every known feature was re-encoded and verified bit-exact. The independent control reproduction also validates the original training arithmetic.','',
        'TRAIN features were extracted before fitting. Both final checkpoints were committed before any new EVAL encoding. All logits, action choices and uncorrected traces were committed before the separate metric worker opened EVAL labels. Preparation used graph labels only to validate semantics; the inference worker received no targets, applicability flags, joins or gold paths. A finite graph-rule evaluator remains an exact ceiling, so neural necessity and learned planning are not claimed.','',
        f"Fresh-process replay reproduced both full2,600-update training runs with zero parameter differences, regenerated all families, mappings and schedules, re-encoded **{sum(v['complete_batches'] for v in rep['encoder_sample'].values())}** predeclared complete batches, and reproduced all **{rep['all_requests_replayed']}** head requests and **{rep['all_proofs_replayed']}** uncorrected executions. Unsampled encoder arrays are hash-verified; this is not a second complete encoder campaign.",'',
        'Arm differences use5,000 whole-family bootstrap resamples within each group, keeping both arms, siblings and grammar together. Family-success vectors and exact binomial intervals are retained. Degenerate all-pass bootstrap intervals do not imply zero population error. Margins are descriptive; no post-result threshold was chosen.','',
        'No automatic teaching extension, feature probe, adapter or backbone-plasticity experiment is authorized by this result. The original UB40 controller remains the canonical reference; the two newly fitted heads are separately versioned descendants.','',
        f'Parent manifest: `{UB47_MANIFEST}`. Backbone revision: `{REVISION}`. See RUN-MANIFEST.json for the complete sealed inventory.','']
    width=None
    for line in lines:
        if line.startswith('|'):
            count=line.count('|')
            if width is None:width=count
            assert count==width,('Markdown table width',line)
        else:width=None
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as handle:handle.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],strong_pass=m['strong_pass'],protected_evaluation_opened=False,
        backbone_updates=0,updates_per_arm=2600,no_automatic_next_experiment=True))

def main():
    started=time.perf_counter();r=replay();r['seconds']=time.perf_counter()-started;write(OUT/'REPLAY.json',r)
    report();check_freeze();ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-48',status='REPLAY_PASSED',replay_sha256=sha(OUT/'REPLAY.json'),protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in ledger.glob(NAMESPACE+'-*.json'):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-48',status='COMPLETE_AND_REPLAYED',parent=UB47_MANIFEST,
        updates_per_arm=2600,backbone_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-48-20261018-v02',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF48_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()

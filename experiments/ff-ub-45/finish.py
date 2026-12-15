"""Fresh-process replay, bounded report and immutable release."""
import time
import numpy as np
from common import *

def replay():
    from population import generate,audit
    from precontact import build_catalog,packet_audit
    from engine import Engine
    from infer import decisions
    from score import metrics
    check_freeze(); p,t,f=generate()
    assert p==list(rows(OUT/'PUBLIC.jsonl')) and t==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert f==list(rows(OUT/'FAMILIES.jsonl')) and audit(p,t,f)==read(OUT/'INPUT-AUDIT.json')
    e=Engine(); catalog,batches,sample=build_catalog(e.tokenizer)
    assert catalog==list(rows(OUT/'CATALOG.jsonl'))
    assert canonical_sha(batches)==canonical_sha(list(rows(OUT/'SOURCE-BATCHES.jsonl')))
    assert sorted(sample)==read(OUT/'REPLAY-SAMPLE.json')['group_ids']
    ar,nov=packet_audit(p,t,catalog)
    assert ar==list(rows(OUT/'PUBLIC-PACKET-AUDIT.jsonl')) and nov==read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json')
    assert e.environment==read(OUT/'ENVIRONMENT.json')['runtime']
    saved=np.load(OUT/'FEATURES.npy',mmap_mode='r'); witnesses={r['group_id']:r for r in rows(OUT/'BATCH-WITNESSES.jsonl')}
    checks=0
    for group_id in sorted(sample):
        g=e.groups[group_id]; value=e.batch(g)
        assert hashlib.sha256(value.tobytes()).hexdigest()==witnesses[group_id]['all_rows_sha256']
        for target in g['targets']:
            assert np.array_equal(value[target['slot']].view(np.uint32),saved[target['feature_id']].view(np.uint32)); checks+=1
    print('REPLAY_ENCODER_SAMPLE_PASS',len(sample),checks,flush=True)
    e.raw=saved; r,p=decisions(e)
    assert r==list(rows(OUT/'REQUESTS.jsonl')) and p==list(rows(OUT/'PROOFS.jsonl'))
    m,d,f,e2,v=metrics()
    assert m==read(OUT/'METRICS.json') and d==list(rows(OUT/'LOCAL-DECISION-LEDGER.jsonl'))
    assert f==list(rows(OUT/'MATCHED-DIFFERENCES.jsonl')) and e2==list(rows(OUT/'ERRORS.jsonl'))
    assert v==list(rows(OUT/'FAMILY-SUCCESS.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    for n,h in read(BASE/'EXTRACTION.json')['model_files'].items(): assert sha(MODEL/n)==h
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    return dict(status='PASS',fresh_process=True,regenerated_inputs_maps_semantics_and_novelty=True,
        reencoded_complete_batches=len(sample),reencoded_target_packets=checks,
        reencoded_batch_companion_rows=len(sample)*4,encoder_sample_bit_exact=True,
        replay_scope='Prespecified128 complete batches; all remaining features hash-verified; all logits regenerated from archived raw features',
        all_requests_replayed=len(r),all_proofs_replayed=len(p),all_scores_decisions_margins_and_metrics_exact=True,
        all_certificates_independently_checked=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); nov=read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json'); replay_receipt=read(OUT/'REPLAY.json')
    lines=['# FF-UB-45: The Unseen Entity Surface','',f"**{m['disposition']}**",'',
        'Frozen UB40 TEACHING, the unchanged UB28 TRAIN-only scaler, original pointwise question/premise pooling and rejecting executor. No training, calibration, threshold changes or backbone updates. Protected evaluation remained closed.','',
        '| Surface | Original pairs /60 | Reversed active /60 | Passive /60 | Mixed /60 |',
        '|---|---:|---:|---:|---:|']
    for s in ('A','B','C'):
        counts=[m['matrix'][s+'|'+f]['both_correct'] for f in CONDITIONS]
        lines.append('| '+s+' | '+' | '.join(map(str,counts))+' |')
    c=m['primary_C_mixed']
    lines+=['',f"Primary C mixed result: **{c['both_correct']}/60** families, both sibling actions correct. Exact 95% binomial interval: **{c['exact_95_interval'][0]:.3%}–{c['exact_95_interval'][1]:.3%}**. Strong bounded-transfer gate: **{m['strong_bounded_transfer_pass']}**. All four C views pass jointly: **{m['all_C_grammar_views_60_of_60']}**.",'',
        'A keeps the historical query-relative coordinates. B holds Current/Goal at Entity0/1 and applies a public-family/query-frame nonzero rotation to Entity2…39. Every nonquery assignment changes. C preserves B identities and shifts only nonquery strings to Entity42…79. These ranges and algorithms were fixed before inference. Neither B nor C is canonicalized back before tokenization.','',
        'The 60 independent fresh families contribute 1,440 correlated local decisions across two siblings, three surfaces and four views. Exactly one non-goal edge reverses between siblings, while the incoming goal trap is fixed. Both graphs remain functional, acyclic and unable to reach Goal. CONTINUE means a locally supported move, not eventual goal reachability.','',
        '## Novelty and tokenization','',
        f"All **{nov['critical_C_packets']}** critical C packet occurrences are historically novel. Novelty is exact full question/premise text membership, not merely identifier membership. The fixed Entity1→Entity0 goal trap remains familiar. Critical and distractor membership are separated in NOVELTY-TOKENIZATION-AUDIT.json; every rendered text, token ID, offset and identifier-piece count is retained in CATALOG.jsonl and PUBLIC-PACKET-AUDIT.jsonl.",'',
        '| Surface / critical-packet B–C signature stratum | States | Correct | Minimum signed margin |',
        '|---|---:|---:|---:|']
    for k,v in m['tokenization_strata'].items():
        margin=str(round(v['signed_margins']['minimum'],6)) if v['signed_margins'] else 'N/A'
        lines.append(f"| {k} | {v['states']} | {v['correct']} | {margin} |")
    lines+=['',
        'Strata were fixed as equality of total token count plus the ordered piece counts of every identifier mention. Empty strata are reported; no alternate range was sought. A failed C result would concern this combined surface intervention, not uniquely unfamiliar numerals or tokenization. Independent round trips verify every rendered direction against the underlying semantic edge at every possible local query frame. The historical parser already accepts arbitrary numeric suffixes and was not changed.','',
        '## Scores, execution and preservation','',
        '| Surface / grammar | STOP correct /60 | CONTINUE correct /60 | Minimum signed margin | Median signed margin |',
        '|---|---:|---:|---:|---:|']
    for k,v in m['matrix'].items():
        lines.append(f"| {k} | {v['STOP_correct']} | {v['CONTINUE_correct']} | {v['signed_margins']['minimum']:.6f} | {v['signed_margins']['median']:.6f} |")
    lines+=['',f"Initial action errors: **{m['initial_errors']}**. Later errors after a correct initial action: **{m['later_errors']}**. Invalid initial actions: **{m['invalid_initial_actions']}**. Full per-condition certified rollout counts are in METRICS.json. No corrected action or oracle fallback was allowed.",'',
        f"Canonical UB42 and historical functional-containment regressions retained **{m['historical_bit_exact_score_elements']}** bit-exact score elements against sealed UB44, in addition to independent graph/certificate validation. These are preservation data, not new generalization samples.",'',
        'The learned STOP scalar is fixed. Identical goal-trap packet scores remain exact within siblings. Full 13-way score vectors, chosen premise IDs, strongest incorrect competitors, signed margins, raw/scaled feature movement and first errors are preserved. Scores across different texts are not required to be equal.','',
        '## Numerical provenance','',
        'Primary inference uses canonical R arithmetic only: complete historical four-row source batches, original target slots and natural padding, then the original zero-padded 64-row head after unchanged scaling. For novel C text there is no historical source batch. The one prospectively frozen extension transports the corresponding B complete source batch by shifting every nonquery alias +40, retaining the target slot and applying natural padding. Historically familiar packets, including the goal trap, retain their original provenance. The transport and changed padding/token counts are explicit; no compact K/G runtime is used.','',
        'Every old catalog feature was independently re-encoded and required bit identity with sealed UB44 before scientific inference proceeded. The preparation worker validated semantics but no oracle file, applicability mask or path entered the inference worker. All model outputs and uncorrected traces were committed before the separate scoring process opened annotations.','',
        '## Statistical and custody limits','',
        'The family is the statistical unit. C−B, B−A and C−A mixed paired effects use 5,000 prospectively seeded family-cluster resamples. Exact individual binomial intervals and complete family vectors are retained. A degenerate zero-difference bootstrap from all-pass observations does not establish zero population error.','',
        f"Fresh-process replay regenerated graphs, all mappings, tokenization, novelty, source identities, labels and statistics. It re-encoded the prespecified **{replay_receipt['reencoded_complete_batches']}** complete old/new source batches ({replay_receipt['reencoded_target_packets']} target packets), including companion rows, with bit-exact results. All other archived features were hash-verified; every head output, decision, margin and uncorrected trace was regenerated from those features. This is a sampled encoder replay, not a claim of full-catalog re-encoding during replay.",'',
        'This experiment tests a bounded learned local applicability operation under a declared identifier surface. The finite symbolic parser/graph rule solves the task exactly; neural necessity, unrestricted name transfer, novel grammar, global planning and a unique internal mechanism are not established. No next teaching, adaptation, unfreezing or runtime promotion is authorized by this release.','',
        f'Parent UB44 manifest: `{UB44_MANIFEST}`. Revision: `{REVISION}`. Full release identities are in RUN-MANIFEST.json and RELEASE-IDENTITY.json.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],strong_bounded_transfer_pass=m['strong_bounded_transfer_pass'],
        all_C_views_joint_pass=m['all_C_grammar_views_60_of_60'],canonical_controller_unchanged=True,
        no_automatic_next_experiment=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r); report(); check_freeze()
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-45',status='REPLAY_PASSED',
        replay_sha256=sha(OUT/'REPLAY.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    import shutil
    for file in sorted(ledger.glob(NAMESPACE+'-*.json')): shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-45',status='COMPLETE_AND_REPLAYED',parent=UB44_MANIFEST,
        revision=REVISION,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-45-20261018-v01',
        run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF45_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

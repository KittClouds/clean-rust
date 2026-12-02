"""Fresh-process replay and final seal. No fitting, repair or runtime promotion."""
import time
import shutil
import numpy as np
from common import *

def replay():
    from population import generate,audit
    from precontact import build_catalog,packet_audit
    from engine import Engine
    from infer import decisions
    from score import metrics
    check_freeze();public,truth,families=generate()
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and audit(public,truth,families)==read(OUT/'INPUT-AUDIT.json')
    e=Engine();catalog,batches,sample=build_catalog(e.tokenizer)
    assert catalog==list(rows(OUT/'CATALOG.jsonl'))
    assert canonical_sha(batches)==canonical_sha(list(rows(OUT/'SOURCE-BATCHES.jsonl')))
    assert sample==read(OUT/'REPLAY-SAMPLE.json')['group_ids']
    packet_rows,novelty=packet_audit(public,truth,catalog)
    assert packet_rows==list(rows(OUT/'PUBLIC-PACKET-AUDIT.jsonl')) and novelty==read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json')
    assert e.environment==read(OUT/'ENVIRONMENT.json')['runtime']
    saved=np.load(OUT/'FEATURES.npy',mmap_mode='r');witness={r['group_id']:r for r in rows(OUT/'BATCH-WITNESSES.jsonl')};checks=0
    for group_id in sample:
        group=e.groups[group_id];value=e.batch(group)
        assert hashlib.sha256(value.tobytes()).hexdigest()==witness[group_id]['all_rows_sha256']
        for target in group['targets']:
            assert np.array_equal(value[target['slot']].view(np.uint32),saved[target['feature_id']].view(np.uint32));checks+=1
    print('REPLAY_ENCODER_SAMPLE_PASS',len(sample),checks,flush=True)
    e.raw=saved;records,proofs=decisions(e)
    assert records==list(rows(OUT/'REQUESTS.jsonl')) and proofs==list(rows(OUT/'PROOFS.jsonl'))
    m,d,f,err,v=metrics()
    assert m==read(OUT/'METRICS.json') and d==list(rows(OUT/'LOCAL-DECISION-LEDGER.jsonl'))
    assert f==list(rows(OUT/'MATCHED-DIFFERENCES.jsonl')) and err==list(rows(OUT/'ERRORS.jsonl'))
    assert v==list(rows(OUT/'FAMILY-SUCCESS.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    dependency=read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')
    for name,h in dependency['files'].items():assert sha(DEPENDENCIES/name)==h
    return dict(status='PASS',fresh_process=True,regenerated_graphs_surfaces_queries_tokenization_and_novelty=True,
        reencoded_complete_batches=len(sample),reencoded_target_packets=checks,companion_rows_reencoded=len(sample)*4,
        sampled_encoder_outputs_bit_exact=True,all_requests_replayed=len(records),all_proofs_replayed=len(proofs),
        all_logits_choices_margins_statistics_and_traces_exact=True,
        replay_scope='Prespecified320 complete batches across5 provenances;all remaining features hash-verified;all head outputs regenerated',
        accepted_certificates_independently_verified=True,rejections_preserved_without_fallback=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');nov=read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json');r=read(OUT/'REPLAY.json')
    lines=['# FF-UB-46: The Query Anchor Release','',f"**{m['disposition']}**",'',
        'Frozen UB40 TEACHING, frozen UltraBERT and the original UB28 TRAIN-only scaler. Zero training, calibration or threshold changes. Protected evaluation stayed closed. The intervention intentionally changes the query-role rendering ABI.','',
        '| Surface | Current | Goal | Original pairs /60 | Reversed active /60 | Passive /60 | Mixed /60 |',
        '|---|---|---|---:|---:|---:|---:|']
    anchors={'A':(0,1),'B':(80,1),'C':(0,81),'D':(80,81)}
    for s,(c,g) in anchors.items():
        counts=[m['matrix'][s+'|'+f]['both_correct'] for f in CONDITIONS]
        lines.append(f'| {s} | Entity{c} | Entity{g} | '+' | '.join(map(str,counts))+' |')
    d=m['primary_D_mixed']
    lines+=['',f"Primary D mixed paired result: **{d['both_correct']}/60**. Exact 95% binomial interval: **{d['exact_95_interval'][0]:.3%}–{d['exact_95_interval'][1]:.3%}**. Required A mixed control passes: **{m['A_control_pass']}**. Strong all-surface mixed transfer gate: **{m['strong_bounded_transfer_pass']}**.",'',
        'All 38 nonquery aliases remain identical across A/B/C/D, using the FF45 assignment algorithm and Entity42…79 range. Only the declared Current and Goal strings change. Every affected premise and every question is rerendered consistently before tokenization. Current/Goal are rebound at each visited rollout state; no shifted input is silently recanonicalized. A retains the query anchors, with unseen-range nonquery aliases; historical canonical preservation uses a separate LEGACY surface.','',
        '## Local decisions and complete execution','',
        '| Surface / grammar | STOP correct /60 | CONTINUE correct /60 | Paired /60 | Minimum signed target margin |',
        '|---|---:|---:|---:|---:|']
    for k,v in m['matrix'].items():
        lines.append(f"| {k} | {v['STOP_correct']} | {v['CONTINUE_correct']} | {v['both_correct']} | {v['signed_margins']['minimum']:.6f} |")
    lines+=['',f"Initial local errors: **{m['initial_errors']}**; downstream errors after a correct initial action: **{m['later_errors']}**. Errors are retained without correction. A rejected operation is not an accepted proof or a correct FALSE conclusion. Full score vectors and first-failure types appear in REQUESTS.jsonl, LOCAL-DECISION-LEDGER.jsonl and ERRORS.jsonl.",'',
        '| Surface / grammar | Certified correct final roots /120 | Rejected executions | Later errors |',
        '|---|---:|---:|---:|']
    for s in anchors:
        for f in CONDITIONS:
            v=m['semantics']['FRESH|'+s+'|'+f]
            lines.append(f"| {s} / {f} | {v['oracle_correct_roots']} | {v['rejected_executions']} | {v['downstream_errors_after_correct_initial']} |")
    lines+=['',
        'Each family supplies a STOP state with Goal→Current and Other→Current and a CONTINUE state reversing only the latter edge. The goal trap, other facts, premise slots and syntax assignments are fixed between siblings. Both complete functional DAGs are globally FALSE; the valid local continuation does not imply reaching Goal. The independent graph verifier checks local targets separately from final reachability and checks every accepted certificate.','',
        'The correct local action depends on Current, not the eventual Goal value. Goal-only success therefore establishes preservation under the changed Goal wording, not evidence that the controller uses Goal. Jointly changing an identifier in facts and question is a surface-transfer test, not a causal demonstration that the readout reads the question to bind that role.','',
        f"All **{m['exact_unchanged_sibling_scores']}** unchanged within-sibling score comparisons were exact. Across anchor surfaces the question changes, so premise logits are not expected to remain identical. STOP is the unchanged learned constant. Matched raw/scaled feature changes, goal-trap score shifts and target-margin changes are retained without post-hoc thresholding.",'',
        '## Novelty, tokenization and numerical provenance','',
        f"All shifted B/C/D full question-premise packets are absent from the sealed UB45 catalog. The panel contains **{nov['primary_packet_occurrences']}** pointwise packet occurrences for **1,920** initial decisions. Repeated texts and grammar views are not independent samples. CATALOG.jsonl retains exact text, token IDs, offsets, identifier pieces, feature identities and source provenance. PUBLIC-PACKET-AUDIT.jsonl links every primary occurrence to its signature and semantic frame. There is no truncation.",'',
        '| Surface / critical-packet A-versus-surface token-count stratum | States | Correct | Minimum signed margin |',
        '|---|---:|---:|---:|']
    for k,v in m['tokenization_strata'].items():
        minimum=f"{v['signed_margins']['minimum']:.6f}" if v['signed_margins'] else 'N/A'
        lines.append(f"| {k} | {v['states']} | {v['correct']} | {minimum} |")
    lines+=['',
        'Signature strata were fixed before neural scoring: equality of total token length and the ordered piece counts of all identifier mentions relative to A. Anchor changes can alter token IDs, length and padding. This is a combined declared surface intervention; a failure does not uniquely identify missing numeral knowledge or an internal binding mechanism. Semantic round trips independently verify every direction and question role at every possible local state.','',
        'Canonical R arithmetic is retained: inherit each old packet\'s exact UB45 complete source batch, target row and natural padding; for a new B/C/D packet, apply the prescribed anchor substitution to every row of its corresponding A source batch, in both fact and question. Keep the target row and natural padding. The original FP32 pooler, unchanged scaler and 64-row head remain fixed; TF32 is disabled. Companions are computational provenance, not facts shown together to the pointwise scorer. No compact K/G lane is used.','',
        'All 9,354 old catalog features were re-encoded and required bit identity before proceeding. The legacy UB42 and functional-containment regressions retain bit-exact scores and exact uncorrected traces; these preservation checks are not fresh transfer evidence.','',
        '## Interpretation and custody','']
    interpretation={
        'QUERY_ANCHOR_RELEASE_SUPPORTED':'The bounded local operation survives all declared anchor substitutions. This strengthens evidence for query-role transfer under this exact template and taught grammar; it does not establish general language variable binding.',
        'CURRENT_ANCHOR_SENSITIVITY':'The retained-anchor control and Goal-only intervention pass the primary comparison, while Current-only transfer is incomplete. This localizes an observed sensitivity to the Current-anchor intervention under the frozen interface; it does not establish that the encoder lacks accessible role information.',
        'GOAL_ANCHOR_SENSITIVITY':'The Current-only intervention passes while Goal-only transfer is incomplete. The boundary concerns the declared Goal-anchor intervention and its tokenization/context effects, not a uniquely identified neural mechanism.',
        'JOINT_QUERY_ANCHOR_INTERACTION':'Each isolated anchor intervention passes, but the combined shift does not. The result exposes a bounded joint-intervention interaction, not proof of a capacity limit.',
        'QUERY_ROLE_INTERFACE_DEPENDENCE':'Shifted query surfaces do not retain the primary paired behavior. The original frozen policy remains dependent on its trained query-role interface under this test; a new teaching or diagnostic experiment would require separate authorization.',
        'NONADDITIVE_QUERY_ANCHOR_SENSITIVITY':'The combined shift behaves differently from both isolated shifts. Preserve the complete matrix rather than attributing failure to one anchor independently.',
        'QUERY_ANCHOR_CONTROL_FAILURE':'The required retained-anchor primary control fails. Shifted-surface differences cannot support a clean transfer conclusion.',
        'QUERY_ANCHOR_GRAMMAR_INTERACTION':'Mixed views pass but at least one uniform grammar condition fails; transfer is construction-dependent on this panel.'}
    lines+=[interpretation[m['disposition']],'',
        'Sixty independent families contribute 1,920 correlated local decisions. Five thousand prespecified whole-family bootstrap resamples retain all sibling/surface/grammar dependence; B−A, C−A, D−A, D−B, D−C and the D−B−C+A interaction are reported. Exact individual binomial intervals and complete family vectors are retained. Degenerate all-pass bootstrap differences do not imply zero population error.','',
        'The preparation worker independently validates graphs and renderings. The model worker receives public packets and frozen artifacts without applicability masks, paths or EVAL oracle labels. Features, all logits, choices and uncorrected rollouts were committed before the separate scoring worker opened annotations. Program-wide exposure records distinguish generation, fitting, selection, thresholding, inspection and scoring.','',
        f"Fresh-process replay regenerated the population, surfaces, questions, tokenization, novelty and statistics. The prespecified **{r['reencoded_complete_batches']}** complete old/new source batches ({r['reencoded_target_packets']} target packets) re-encoded bit-exactly. Remaining feature bytes were hash-verified; all head outputs, choices, margins and traces were regenerated. This is sampled encoder replay, not a claim of a second full-catalog encoding.",'',
        'The finite parser/graph rule is an exact correctness ceiling; neural computation is not necessary for this grammar. No evidence here authorizes unfreezing, adaptation, a teaching repair, runtime promotion or protected evaluation contact. Preserve the sealed outcome even if a shifted surface fails.','',
        f'Parent UB45 manifest: `{UB45_MANIFEST}`. Frozen model revision: `{REVISION}`. Release identity is bound by RUN-MANIFEST.json and RELEASE-IDENTITY.json.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f:f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],strong_bounded_transfer_pass=m['strong_bounded_transfer_pass'],
        canonical_controller_unchanged=True,no_automatic_next_experiment=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter();r=replay();r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r);report();check_freeze()
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-46',status='REPLAY_PASSED',
        replay_sha256=sha(OUT/'REPLAY.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in sorted(ledger.glob(NAMESPACE+'-*.json')):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-46',status='COMPLETE_AND_REPLAYED',parent=UB45_MANIFEST,
        revision=REVISION,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-46-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF46_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()

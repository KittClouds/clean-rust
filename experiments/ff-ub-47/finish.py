"""Fresh-process replay, world/probe separation and immutable release."""
import time
import shutil
import numpy as np
from common import *

def replay():
    from population import generate,audit
    from surfaces import select_familiar
    from catalog import build
    from precontact import packet_audit
    from engine import Engine
    from infer import decisions
    from score import metrics
    from probe_analysis import probe_metrics
    check_freeze();e=Engine();selection=select_familiar(e.tokenizer)
    assert selection==read(OUT/'FAMILIAR-ANCHOR-SELECTION.json');familiar=selection['selected_alias']
    public,truth,families=generate()
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and audit(public,truth,families,familiar)==read(OUT/'INPUT-AUDIT.json')
    catalog,batches,probes,probe_truth,sample=build(e.tokenizer,public,familiar)
    assert catalog==list(rows(OUT/'CATALOG.jsonl'))
    assert canonical_sha(batches)==canonical_sha(list(rows(OUT/'SOURCE-BATCHES.jsonl')))
    assert probes==list(rows(OUT/'PROBE-PUBLIC.jsonl')) and probe_truth==list(rows(OUT/'PROBE-ORACLE.jsonl'))
    assert sample==read(OUT/'REPLAY-SAMPLE.json')['group_ids']
    packet_rows,novelty=packet_audit(public,truth,catalog,familiar)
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
    expected=list(rows(OUT/'PROBE-SCORES.jsonl'));pr=np.load(OUT/'PROBE-RAW-FEATURES.npy',mmap_mode='r')
    ps=np.load(OUT/'PROBE-SCALED-FEATURES.npy',mmap_mode='r')
    for i,row in enumerate(probes):
        score,stop,raw,scaled=e.probe(row['feature_id'],row['head_slot']);r=expected[i]
        assert r['probe_id']==row['probe_id'] and r['premise_score']==score and r['STOP_score']==stop and r['score_minus_STOP']==score-stop
        assert np.array_equal(raw.view(np.uint32),pr[i].view(np.uint32))
        assert np.array_equal(scaled.view(np.uint32),ps[i].view(np.uint32))
    m,d,f,err,v=metrics()
    assert m==read(OUT/'METRICS.json') and d==list(rows(OUT/'LOCAL-DECISION-LEDGER.jsonl'))
    assert f==list(rows(OUT/'MATCHED-DIFFERENCES.jsonl')) and err==list(rows(OUT/'ERRORS.jsonl'))
    assert v==list(rows(OUT/'FAMILY-SUCCESS.jsonl'))
    pm,pd=probe_metrics();assert pm==read(OUT/'PROBE-METRICS.json') and pd==list(rows(OUT/'PROBE-PAIRED-EFFECTS.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    return dict(status='PASS',fresh_process=True,regenerated_inputs_F_selection_N_identity_and_all_score_probes=True,
        reencoded_complete_batches=len(sample),reencoded_target_packets=checks,sampled_encoder_outputs_bit_exact=True,
        all_world_requests_replayed=len(records),all_world_proofs_replayed=len(proofs),all_score_only_probe_occurrences_replayed=len(probes),
        full_probe_raw_and_scaled_features_exact=True,all_head_scores_choices_margins_statistics_and_traces_exact=True,
        replay_scope='Prespecified up to64 complete batches per provenance;other archived features hash-verified;all world/probe head outputs regenerated',
        no_probe_world_accuracy_claimed=True,protected_evaluation_opened=False)

def report():
    from surfaces import SURFACES,CELLS
    m=read(OUT/'METRICS.json');pm=read(OUT/'PROBE-METRICS.json');f=read(OUT/'FAMILIAR-ANCHOR-SELECTION.json')
    nov=read(OUT/'NOVELTY-TOKENIZATION-AUDIT.json');rep=read(OUT/'REPLAY.json')
    lines=['# FF-UB-47: The Current-Anchor Attribution Test','',f"**{m['disposition']}**",'',
        'Frozen FF-UB-40 TEACHING, UltraBERT and original UB28 TRAIN-only scaler. No fitting of any kind, no calibration, no adapter, no corrected actions. Protected evaluation remained closed.','',
        f"Tokenizer-only selection chose **Entity{f['selected_alias']}** for F. Its nine audit templates have **{f['selected_criteria']['signature_mismatches']}** count-signature mismatches and total token-length difference **{f['selected_criteria']['total_token_length_difference']}** relative to Entity0. The full38-candidate ranking and tie rule were frozen before model contact.",'',
        '| Surface | Current | Nonquery intervention | Original pairs /60 | Active /60 | Passive /60 | Mixed /60 |',
        '|---|---|---|---:|---:|---:|---:|']
    descriptions={'A':('Entity0','None'),'F':('Entity'+str(f['selected_alias']),'None'),'U':('Entity80','None'),'N':('Entity0','First visible nonquery identity becomes Entity82')}
    for s in SURFACES:
        ca,n=descriptions[s];counts=[m['matrix'][s+'|'+c]['both_correct'] for c in CONDITIONS]
        lines.append(f'| {s} | {ca} | {n} | '+' | '.join(map(str,counts))+' |')
    lines+=['',
        'All surfaces keep Goal at Entity1 and use the same semantic graphs, fact IDs, positions and grammar schedules. The baseline nonquery range is Entity42…79; it is held fixed in A/F/U. N changes the first visible entity other than Current and Goal, selected solely from public fact order. This rule is sibling-invariant and ensures novel-identifier exposure in every N menu. Query frames are rebuilt at each visited state.','',
        'F is a familiar identifier from the original2…39 vocabulary, but its Current-question packets can be new. U is a replication of the training-unseen Current80 boundary; its packets are now in the cumulative UB46 catalog. N82 is absent from that cumulative catalog. Exact input membership is separately recorded against the original UB44 and cumulative UB46 catalogs. Do not equate a familiar identifier with a previously seen complete question-premise packet.','',
        '## World action and execution results','',
        '| Surface / grammar | STOP correct /60 | CONTINUE correct /60 | Paired /60 | Exact paired 95% interval | Minimum signed target margin |',
        '|---|---:|---:|---:|---|---:|']
    for s in SURFACES:
        for c in CONDITIONS:
            v=m['matrix'][s+'|'+c];ci=v['exact_95_interval']
            lines.append(f"| {s} / {c} | {v['STOP_correct']} | {v['CONTINUE_correct']} | {v['both_correct']} | {ci[0]:.3%}–{ci[1]:.3%} | {v['signed_margins']['minimum']:.6f} |")
    lines+=['',f"Initial local errors: **{m['initial_errors']}**. Downstream errors after a correct initial operation: **{m['later_errors']}**. All rejected executions remain rejected; no premature STOP is silently converted into a valid FALSE conclusion. METRICS.json separates local errors, certified roots and later failures.",'',
        f"Canonical historical regressions retain **{m['historical_bit_exact_score_elements']}** exact score elements and unchanged traces against UB46. There are60 independent fresh families, not1,920 independent trials. All sibling, grammar and surface views remain clustered in the5,000 predeclared bootstrap resamples. Individual paired-success intervals are exact Clopper-Pearson intervals.",'',
        '## Crossed question/premise score probes','',
        'These960 occurrences are score-only diagnostics:60 families ×4 grammar views ×4 crossed cells. They are not complete graph-world examples, and no executor or complete-world accuracy is assigned to mismatched cells. The frozen STOP value is the only score comparison; there is no fitted diagnostic classifier or new threshold.','',
        '| Question Current / premise child | Expected local relation | Original above STOP /60 | Active /60 | Passive /60 | Mixed /60 |',
        '|---|---|---:|---:|---:|---:|']
    for cell in CELLS:
        values=[pm['cells'][c+'|'+cell]['score_above_STOP'] for c in CONDITIONS]
        relation='Applicable' if cell in ('Q0_P0','Q80_P80') else 'Not applicable;score-only mismatch'
        lines.append('| '+cell+' | '+relation+' | '+' | '.join(map(str,values))+' |')
    lines+=['',
        '| Grammar / cell | Minimum premise score | Median premise score | Maximum premise score | Median score minus STOP |',
        '|---|---:|---:|---:|---:|---:|']
    for c in CONDITIONS:
        for cell in CELLS:
            v=pm['cells'][c+'|'+cell];s=v['premise_scores']
            lines.append(f"| {c} / {cell} | {s['minimum']:.6f} | {s['median']:.6f} | {s['maximum']:.6f} | {v['STOP_differences']['median']:.6f} |")
    lines+=['',
        'The P0 alignment effect is score(Q0,P0)−score(Q80,P0). The P80 alignment effect is score(Q80,P80)−score(Q0,P80). Positive values favor the question/premise identity match on that premise. Both effects, their half-sum and the P0-versus-P80 preference under Q80 are preserved separately; a combined number must not hide opposed effects. Family-level grammar means receive5,000 whole-family bootstrap resamples.','',
        '| Effect | Family mean logit effect | Family bootstrap 95% interval |',
        '|---|---:|---|']
    for name,v in pm['family_level_effects'].items():
        ci=v['family_cluster_bootstrap_95'];lines.append(f"| {name} | {v['family_mean']:.6f} | {ci[0]:.6f}…{ci[1]:.6f} |")
    lines+=['',
        'The count of families where the mismatched Q80/P0 premise scores above STOP while matched Q80/P80 does not is retained per grammar in PROBE-METRICS.json. This is an observable score preference, not identification of a unique transformer mechanism or proof that the question has no influence. The full effect vector remains in PROBE-PAIRED-EFFECTS.jsonl.','',
        f"All **{pm['matched_world_score_identity_checks']}** matched-cell comparisons reproduce the corresponding A/U world outward score exactly at its original64-row head position. Probe raw and standardized1536D vectors are stored without rounding in separate NPY arrays, along with all target scores and STOP margins.",'',
        '## Tokenization, arithmetic and custody','',
        '| Surface / critical-packet signature stratum relative to A | States | Correct | Minimum signed target margin |',
        '|---|---:|---:|---:|']
    for key,v in m['tokenization_strata'].items():
        minimum=f"{v['signed_margins']['minimum']:.6f}" if v['signed_margins'] else 'N/A'
        lines.append(f"| {key.replace('|',' / ')} | {v['states']} | {v['correct']} | {minimum} |")
    lines+=['',
        f"Every one of the **{nov['N_menus_with_Entity82']}** primary N menus contains Entity82. Exact rendered text, token IDs, offsets, identifier piece counts, truncation checks, source slots and batch identities are preserved. Counts in this table are correlated state/view observations, not independent confidence samples. No identifier range was searched after results.",'',
        'Primary execution is canonical R. Known packets retain exact UB46 source provenance. New F packets use an injective simultaneous0↔F permutation of the entire corresponding A source batch; N swaps its public selected alias with82. The two mismatch probe packets separately change only the question identifier or only the premise identifier in every source row. Each target keeps its source position and natural padding. The original FP32 pooler, scaler and64-row head remain unchanged; TF32 is disabled. No compact K/G execution is used.','',
        'Each score-only target occupies its original premise row in a zero-padded64-row standardized head block. Other standardized rows are zero; pointwise MLP scores do not receive a menu applicability flag. Complete source-batch content and head-row provenance are retained. Different text can change both pooled halves, tokenization, positions and logits.','',
        'The inference catalog enumerates all public current frames, not a successful path. All world predictions, probe scores, full features and uncorrected traces were committed before the independent scoring worker opened either oracle. The symbolic parser/graph rule remains an exact correctness ceiling; neural necessity is not claimed.','',
        f"Fresh-process replay regenerated graphs, all mappings, tokenizer-only F selection, N selection, both sets of semantic annotations and all input provenance. It re-encoded the prespecified **{rep['reencoded_complete_batches']}** complete batches ({rep['reencoded_target_packets']} target packets) bit-exactly. Other archived features were hash-verified; every world and probe head score, decision, margin, feature array and trace was regenerated. This is sampled encoder replay, not a second full-catalog encoding.",'',
        'The result diagnoses the existing frozen policy under these declared inputs. Neither a failed world nor a crossed-score pattern proves that role information is absent from UltraBERT. No teaching repair, trained probe, backbone adaptation, adapter deployment or protected-evaluation contact is authorized by this release.','',
        f'Parent UB46 manifest: `{UB46_MANIFEST}`. Revision: `{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json identify this sealed result.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f:f.write('\n'.join(lines))
    # Markdown integrity check before sealing; labels containing pipes are rendered with slashes.
    columns=None
    for line in lines:
        if line.startswith('|'):
            count=line.count('|')
            if columns is None:columns=count
            assert count==columns,('Markdown table width',line)
        else:columns=None
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],familiar_anchor=f['selected_alias'],
        canonical_controller_unchanged=True,no_automatic_next_experiment=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter();r=replay();r['seconds']=time.perf_counter()-started
    write(OUT/'REPLAY.json',r);report();check_freeze()
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-47',status='REPLAY_PASSED',
        replay_sha256=sha(OUT/'REPLAY.json'),fitting=False,thresholding=False,protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in sorted(ledger.glob(NAMESPACE+'-*.json')):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-47',status='COMPLETE_AND_REPLAYED',parent=UB46_MANIFEST,
        revision=REVISION,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-47-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF47_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()

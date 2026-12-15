"""Fresh-process replay, bounded report, immutable release; no scientific repairs."""
import shutil
import time
import numpy as np
from common import *

def replay():
    from engine import Engine
    from population import generate,probes,audit
    from catalog import build
    from features import witness,context,cache_key
    from precontact import packet_occurrences
    from infer import decisions,score_probes
    from score import metrics
    from timing import summarize
    check_freeze();verify_parent();e=Engine();selection=read(UB50/'ALIAS-SELECTION.json')
    assert selection==read(OUT/'ALIAS-SELECTION.json')
    public,truth,families=generate();ps,pt=probes(selection)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('PROBE-ORACLE.jsonl',pt)):assert value==list(rows(OUT/name))
    assert audit(public,truth,families,selection)==read(OUT/'INPUT-AUDIT.json')
    cat,groups,ps,sample=build(e.tokenizer,public,ps,selection)
    assert cat==list(rows(OUT/'EVAL-CATALOG.jsonl')) and ps==list(rows(OUT/'PROBE-PUBLIC.jsonl'))
    assert groups==list(rows(OUT/'EVAL-SOURCE-BATCHES.jsonl')) and sample==read(OUT/'REPLAY-SAMPLE.json')['known_R_group_ids']
    archived=iter(rows(OUT/'PUBLIC-PACKET-LEDGER.jsonl'));count=0;lookup={r['text']:r for r in cat}
    for p in packet_occurrences(public,selection,lookup):assert p==next(archived);count+=1
    assert next(archived,None) is None
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');targets=0;source_count=0
    for w in rows(OUT/'ENCODER-WITNESSES.jsonl'):
        value,h=witness(e,groups[w['group_id']]);assert h==w['all_rows_sha256'];source_count+=1
        for t in groups[w['group_id']]['targets']:
            assert np.array_equal(value[t['slot']].view(np.uint32),raw[t['feature_id']].view(np.uint32));targets+=1
    old={origin:np.load(root/'EVAL-FEATURES.npy',mmap_mode='r') for origin,root in PARENTS.items()}
    cache={r['feature_id']:r for r in rows(OUT/'CACHE-IDENTITIES.jsonl')};ctx=context()
    for r in cat:
        if r['historical']:
            assert np.array_equal(raw[r['feature_id']].view(np.uint32),old[r['origin']][r['parent_feature_id']].view(np.uint32))
            assert cache[r['feature_id']]['cache_identity']==cache_key(r,groups[r['source_group']],ctx)
    e.raw=raw;records,proofs,cost=decisions(e);probes=score_probes(e)
    assert records==list(rows(OUT/'REQUESTS.jsonl')) and proofs==list(rows(OUT/'PROOFS.jsonl'))
    assert probes==list(rows(OUT/'PROBE-SCORES.jsonl')) and cost==read(OUT/'INFERENCE-COST.json')
    m,d,err,p,f,s=metrics();assert m==read(OUT/'METRICS.json')
    for name,value in (('LOCAL-DECISION-LEDGER.jsonl',d),('EXECUTION-ERRORS.jsonl',err),('PROBE-DECISION-LEDGER.jsonl',p),('FAMILY-SUCCESS.jsonl',f),('SYMBOLIC-CERTIFICATES.jsonl',s)):assert value==list(rows(OUT/name))
    assert summarize(list(rows(OUT/'TIMING-ROWS.jsonl')))==read(OUT/'TIMING.json')['summary']
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    from runtime import executor as active_executor
    active=Path(active_executor().__file__)
    canonical=UB25/'source/executor.py'
    assert active.resolve()==canonical.resolve()
    assert sha(active)==read(UB25/'RUN-MANIFEST.json')['files']['source/executor.py']
    assert (HERE/'executor.py').read_bytes().replace(b'\r\n',b'\n')==canonical.read_bytes().replace(b'\r\n',b'\n')
    return dict(status='PASS',fresh_process=True,source_groups_reencoded_twice=source_count,target_vectors_reencoded=targets,
        all_known_vectors_exact=True,cache_identities_exact=True,public_packet_occurrences=count,head_request_records=len(records),
        execution_certificates=len(proofs),probe_scores=len(probes),all_predictions_and_traces_exact=True,all_metrics_and_bootstraps_exact=True,
        timing_raw_aggregation_exact=True,wallclock_reproduction_not_required=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');ex=read(OUT/'EXTRACTION.json');timing=read(OUT/'TIMING.json');replay=read(OUT/'REPLAY.json')
    lines=['# FF-UB-51: The Relative Evidence Test','',f"**{m['disposition']}**",'',
        'Frozen FF-UB-48 Moving-Current scorer,98,434 parameters. No training, threshold search, checkpoint change, backbone adaptation or post-evaluation repair. UB40 remains canonical; the relative policy is an experimental decision interface. Protected evaluation remained closed.','',
        'R uses the original raw premise logits versus learned STOP. Q subtracts a second logit for the same premise with the question asking about its other named entity. A generic two-entity span extractor constructs that question without parsing relationship direction. Q selects the largest strictly positive contrast; otherwise STOP. STOP wins zero ties; lower premise ID wins positive ties.','',
        '**Engineering contribution:** Q excludes premises that do not name Current, using an exact identifier-incidence check. Their contrast is recorded as null, and they cannot win. This is programmed relevance filtering, not evidence that the neural contrast rejects unrelated statements. Direction, valid applicability and the correct action are never supplied to Q. Goal is unchanged even when the alternate question asks about Goal itself.','',
        '## Prospective fresh graph endpoints','',
        '| Policy | Joint mixed success across all35 surfaces /60 families | Exact95% interval | Mixed surface-pairs correct /2100 |',
        '|---|---:|---|---:|']
    for policy in ('R','Q'):
        v=m['primary'][policy];ci=v['exact_95_interval']
        lines.append(f"| {policy} | {v['all35_mixed_pairs_joint_families']} | {ci[0]:.3%} to {ci[1]:.3%} | {v['surface_pair_successes']} |")
    lines+=['',
        f"Across all grammar views, R made **{m['initial']['R']['correct']}/{m['initial']['R']['decisions']}** correct initial actions; Q made **{m['initial']['Q']['correct']}/{m['initial']['Q']['decisions']}**. The QÃ¢Ë†â€™R mean mixed surface-pair difference was **{100*m['paired_effect']['Q_minus_R_mixed_mean_surface_pair_rate']:.3f} percentage points**, with a whole-family95% bootstrap interval of **{100*m['paired_effect']['family_cluster_95_interval'][0]:.3f} to {100*m['paired_effect']['family_cluster_95_interval'][1]:.3f}**. All60families are the independent units; sibling, surface and grammar repetitions are correlated.",'',
        'The panel reuses the sealed FF50 alias grid: seven Current aliases and five neighbor aliases,35matched surfaces. Sixty independently seeded fresh graph families supply STOP/CONTINUE siblings. Grammar and backgrounds are input-only; each sibling reverses exactly one edge while holding the incoming goal trap fixed. Freshness concerns complete graph families. The aliases and630finite-grid probe packets are already inspected evidence, including the Entity17/Entity16 witness. No new-identifier or novel-local-packet claim is made.','',
        '| Current/neighbor | R original | Q original | R active | Q active | R passive | Q passive | R mixed | Q mixed |',
        '|---|---:|---:|---:|---:|---:|---:|---:|---:|']
    from surfaces import pairs,key
    for c,n in pairs():
        values=[str(m['matrix'][policy+'|'+key(c,n)+'|'+view]['both_correct']) for view in CONDITIONS for policy in ('R','Q')]
        lines.append('| '+str(c)+'/'+str(n)+(' (inspected witness)' if (c,n)==(17,16) else '')+' | '+' | '.join(values)+' |')
    lines+=['','Each cell counts families with both sibling local actions correct /60. FAMILY-SUCCESS.jsonl retains the complete family vectors. Degenerate bootstrap intervals do not imply zero population error.','',
        '## Pairwise diagnostics versus operational menus','',
        '| Inspected finite probe scope | Packets | R correct | Q correct | Q false positives | Q false negatives |',
        '|---|---:|---:|---:|---:|---:|']
    for scope,v in m['probe_metrics'].items():lines.append(f"| {scope} | {v['packets']} | {v['R_correct']} | {v['Q_correct']} | {v['Q_false_positive']} | {v['Q_false_negative']} |")
    w=m['inspected_witness']
    lines+=['',f"The inspected witness retained raw score **{w['score']:.9f}** versus raw STOP **{w['STOP_score']:.9f}**. Its fixed question contrast was **{w['contrast']:.9f}**. This is a historical diagnostic, not a fresh independent success.",'',
        'The ALL scope includes third-entity question probes; Q rejects those by its incidence gate. CURRENT covers the original declared question only. Probe correctness alone does not establish operational menu correctness. Full-menu errors and their selected statement/question are retained in EXECUTION-ERRORS.jsonl; no error was corrected or used to select a new rule.','',
        f"The fresh initial menus contained **{m['unrelated']['Q_occurrences']}** unrelated candidate occurrences under Q, with **{m['unrelated']['Q_selected']}** selected. Their exclusion is mechanical. Raw R selected **{m['unrelated']['R_selected']}** unrelated candidates. Complete raw and alternate logits, contrast vectors, eligibility, feature IDs and choices are in REQUESTS.jsonl. Raw encoder features and source positions are bound by EVAL-FEATURES.npy and the source-batch catalog; the frozen scaler reconstructs standardized features.",'',
        '## Uncorrected execution and preservation','',
        '| Domain/policy | Roots | Valid | Oracle-correct | Initial failures | Later failures |',
        '|---|---:|---:|---:|---:|---:|']
    for domain,v in m['semantics'].items():lines.append(f"| {domain.replace('|','/')} | {v['roots']} | {v['valid']} | {v['oracle_correct']} | {v['initial_errors']} | {v['later_errors']} |")
    lines+=['',
        f"The unchanged raw policy reproduced **{m['raw_historical_exact_score_elements']}** canonical historical score elements and the historical raw execution traces exactly. Historical Q results measure preservation by the new interface and are reported separately. The independent symbolic rule produced **{m['symbolic_siblings']}/{m['symbolic_siblings']}** valid oracle-correct fresh semantic executions; it was run only after neural prediction commitment. It is an exact finite-rule ceiling, not assistance to either learned policy.",'',
        'Rejected executions remain failures of the learned decision policy. Executor rejection is a safeguard, not a successful learned conclusion. Initial choices and later termination errors are separate. No unrestricted planning, neural necessity or unique internal mechanism is established.','',
        '## Computational cost','',
        '| Measured workload | Policy | Requests | Median ms | p95 ms | Encoder batches total | Sequences total | Padded tokens total |',
        '|---|---|---:|---:|---:|---:|---:|---:|']
    for k,v in timing['summary'].items():
        workload,policy=k.split('|');lines.append(f"| {workload} | {policy} | {v['requests']} | {v['median_ms']:.3f} | {v['p95_ms']:.3f} | {v['actual_encoder_batches']} | {v['actual_sequences']} | {v['actual_padded_tokens']} |")
    lines+=['',
        'Timing used12input-hash selected families, both siblings, C18/N96mixed, three measured repetitions after one fixed warmup per lane/workload. Lane order alternated. Resident weights, FP32, TF32off and synchronized CUDA boundaries were held fixed. Model loading is excluded and recorded separately. GPU/display processes and hardware state are retained in TIMING.json. No other workload was stopped.','',
        'Cold source replay encodes the full canonical companion batches required for every requested packet. Q retains all12original scores and adds the eligible alternate-question scores; no compact runtime or packing search is used. Feature-cache timings deliberately exclude neural extraction and cache population: they measure cached-feature head/contrast work, not genuine first-use reasoning. Source groups are deduplicated within a request only; no cross-request memoization is charged as cold savings. Peak CUDA allocations, actual packet counts, companion rows and all individual timings remain in TIMING-ROWS.jsonl.','',
        f"Preparation reused **{ex['known_exact_reused_features']}** exact parent vectors and extracted **{ex['new_features']}** new vectors. The predeclared extraction/replay witnesses encoded **{ex['source_groups_twice']}** full source groups twice during extraction. These preparation costs are separate from per-request timing. Identical state scores were shared between R/Q during experiment collection; that collection reuse is not presented as a cold-inference speedup.",'',
        '## Custody and interpretation','',
        'Generator, alias inventory, span rules, contrast sign, zero boundary, ties, source batching, timing selection and statistics were sealed before neural contact. All neural predictions and uncorrected traces were committed before the separate metric worker opened evaluation oracles. The full finite grid and the known witness remained explicitly inspected history. No fitting, calibration, post-EVAL rule change or alternate alias search occurred.','',
        f"Fresh-process replay regenerated all populations, catalogs, source batches and **{replay['public_packet_occurrences']}** packet occurrences; re-encoded **{replay['source_groups_reencoded_twice']}** source groups twice; reproduced all **{replay['head_request_records']}** request records, **{replay['execution_certificates']}** traces and630probe scores; and recomputed family statistics and timing aggregation exactly. Wall-clock durations are environment-dependent and were not required to recur identically.",'',
        'The result applies to the fixed relative-evidence interface and tested controlled language. A successful Q result would show that inference-time comparison plus programmed incidence filtering can operationalize frozen scores in this bounded setting. Failure would distinguish successful inspected pairwise comparisons from unsuccessful complete-menu arbitration. Neither outcome authorizes training, unfreezing or replacement of the scientific reference.','',
        f'Parent manifest: `{UB50_MANIFEST}`. Encoder revision: `{REVISION}`. RUN-MANIFEST.json binds this release.','']
    width=None
    for line in lines:
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width,('Markdown width',line)
        else:width=None
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f:f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],training_updates=0,backbone_updates=0,no_threshold_search=True,
        no_post_eval_repair=True,reference_not_promoted=True,protected_evaluation_opened=False))

def main():
    check_freeze()
    guard=read(OUT/'ENGINEERING-CORRECTION-v03.json')
    for name,h in guard['locked_artifact_sha256'].items():assert sha(OUT/name)==h
    result=read(OUT/'REPLAY.json')
    assert result['status']=='PASS' and result['fresh_process'] and result['all_predictions_and_traces_exact'] and result['all_metrics_and_bootstraps_exact']
    report();check_freeze();ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-51',status='PASS',replay_sha256=sha(OUT/'REPLAY.json'),protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in ledger.glob(NAMESPACE+'-*.json'):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-51',status='COMPLETE_AND_REPLAYED',parent=UB50_MANIFEST,training_updates=0,
        backbone_updates=0,protected_evaluation_opened=False,files=files))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-51-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF51_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()

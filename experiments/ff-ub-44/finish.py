"""Full fresh-process numerical replay and immutable release custody."""
import time
import numpy as np
from common import *

def replay():
    from data import generate,catalogs,audit
    from engine import Engine
    from panels import public_panels
    from infer import audit_lane
    from score import metrics
    check_freeze(); verify_parent()
    p,t,f=generate(); x,i=catalogs(p)
    assert f==list(rows(OUT/'FAMILIES.jsonl'))
    assert audit(p,t,f,x,i)==read(OUT/'INPUT-AUDIT.json')
    for n in COUNTS:
        assert p[n]==list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl')))
        assert t[n]==list(rows(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl')))
    for a in FORMS: assert x[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
    e=Engine(); env=read(OUT/'ENVIRONMENT.json'); assert canonical_sha(e.identity)==canonical_sha(env['identity'])
    raw,_=e.prepare_reference(); saved=np.load(OUT/'REFERENCE-FEATURES.npy',mmap_mode='r')
    assert np.array_equal(raw.view(np.uint32),saved.view(np.uint32))
    lane_results={}
    for lane in ('R','S','G'):
        e.witnesses={}; r,p,c=audit_lane(e,lane,public_panels())
        assert r==list(rows(OUT/(lane+'-REQUESTS.jsonl'))),(lane,'score/raw/scaled replay')
        assert p==list(rows(OUT/(lane+'-PROOFS.jsonl'))),(lane,'proof replay')
        if lane!='R':
            witness=[dict(key=k,**v) for k,v in sorted(e.witnesses.items())]
            assert witness==list(rows(OUT/(lane+'-SHAPE-WITNESSES.jsonl')))
            binary=np.memmap(OUT/(lane+'-BATCH-FEATURES.bin'),dtype=np.uint8,mode='r'); batches=0
            for b in rows(OUT/(lane+'-BATCH-INDEX.jsonl')):
                count=int(np.prod(b['shape']))*4
                assert hashlib.sha256(binary[b['offset']:b['offset']+count]).hexdigest()==b['raw_sha256']; batches+=1
        else: batches=0
        lane_results[lane]=dict(requests=len(r),proofs=len(p),raw_batches_hash_checked=batches,all_outputs_exact=True)
        del r,p
    m,errors=metrics(); assert m==read(OUT/'METRICS.json'); assert errors==list(rows(OUT/'DISCREPANCIES.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,all_reference_features_bit_exact=True,lanes=lane_results,
        inputs_regenerated=True,metrics_and_timing_aggregation_verified=True,wall_clock_not_rerun=True,
        protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); eq=m['equivalence']; timing=m['timing']; g=eq['G']; s=eq['S']
    numerical=g['strict_fresh_numerical_gate'] and timing['maximum_score_drift']['G']<=1e-4
    behavior=g['fresh_decision_gate'] and timing['changed_actions']['G']==0
    success=numerical and behavior and timing['material_efficiency_gate']
    status='ALL_THREE_GATES_PASSED' if success else 'BOUNDED_SHAPE_EXPERIMENT_COMPLETE_GATES_REPORTED_SEPARATELY'
    lines=['# FF-UB-44: The Arithmetic Shape Witness','',f'**{status}**','',
        'One frozen inference experiment, with no training, calibration, threshold changes or backbone modifications. UB40 TEACHING and the UB28 TRAIN-only scaler remain unchanged. The numerical threshold was fixed at 1e-4 before contact. The canonical reference is retained; no runtime is silently promoted.','',
        '## Numerical and behavioral results','',
        '| Lane | Fresh initial actions | Changed actions | Raw feature max drift | Scaled max drift | Score max drift | Strict numerical pass |',
        '|---|---:|---:|---:|---:|---:|---|']
    for lane in ('R','S','G'):
        v=eq[lane]['numerical']['FRESH']
        lines.append(f"| {lane} | {v['initial_decisions']} | {v['changed_initial_actions']} | {v['raw_max_abs']:.9g} | {v['scaled_max_abs']:.9g} | {v['score_max_abs']:.9g} | {v['strict_numerical_pass']} |")
    lines+=['',
        'R replays original complete source batches and the original padded 64-row head. S replaces only unrequested companion contents, using the lexicographically next distinct public canonical packet with the same tokenizer length. Every target row, source slot, padded length and every attention mask remain fixed. S therefore tests companion content at fixed shapes and masks.','',
        'G is the single prospectively fixed packing algorithm: bucket requested packets by original padded length and four-row batch size; queue them by original source slot in stable premise-ID order; zip those queues. Empty slots duplicate the lowest-ID requested packet in that batch. Every target retains its original row position and token/padding coordinates. Companion masks may differ. Both S and G retain the original 64-row head arrangement. No alternative packing was tried after evaluation.','',
        'The numerical ledger retains max/mean/P99 score drift, exact bit counts, raw and scaled feature differences, and winning-margin changes. S/G actual pooled batch outputs, ordered texts, lengths and shape witnesses are preserved. R raw features were compared bit-for-bit with sealed UB43. No semantic labels, applicability masks or oracle paths select batches or replacement text.','',
        '## Cold inference','',
        '| Lane / size | Median ms | P95 ms | Batches / request | Sequences / request | Companions / request | Peak CUDA bytes |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        for lane in ('R','S','G'):
            r=timing['summary'][lane+'|cold|'+str(n)]; count=r['requests']; z=r['latency_ms']
            lines.append(f"| {lane} / {n} | {z['median']:.3f} | {z['p95']:.3f} | {r['encoder_batches']/count:.3f} | {r['encoder_sequences']/count:.3f} | {r['companion_packets']/count:.3f} | {r['cuda_peak_allocated_bytes']} |")
    lines+=['',f"G cold36 speedup: **{timing['cold36_speedup_R_over_G']:.3f}x**. P95 no worse: **{timing['G_p95_not_worse']}**. Prespecified efficiency gate: **{timing['material_efficiency_gate']}**.",'',
        'Twelve families were selected by an input-only hash before contact. Both siblings and all three menu sizes use primary mixed grammar, three measured repetitions, one warmup per lane, input-only counterbalanced lane order, the same resident RTX 3080 model, FP32 and disabled TF32. Every request performs real inference: no audit memo or result cache is enabled. CUDA boundaries are synchronized. Model loading and deterministic replacement-table construction are reported separately.','',
        'Raw timing includes rendering, tokenization, encoding, pooling, scaling and scoring; true/padded tokens and companion work are counted. Nested cumulative and incremental times, repeated identical/reordered requests, preparation rows and hardware occupancy are retained in TIMING-ROWS.jsonl and METRICS.json. This is shared-workstation evidence, not a production SLA. Reference cost includes companion replay required by the sealed arithmetic layout. Executor bookkeeping is measured separately with committed decisions, excludes neural inference and is explicitly not end-to-end latency.','',
        '## Independent semantics and preservation','',
        '| Lane | Fresh correct roots /1440 | UB42 correct roots /1440 | Historical correct roots /2880 | Trace changes | Rejected certificates |',
        '|---|---:|---:|---:|---:|---:|']
    for lane in ('R','S','G'):
        sem=eq[lane]['semantic']; sums=[sum(v['correct'] for k,v in sem.items() if k.startswith(prefix)) for prefix in ('FRESH','UB42','HISTORY')]
        lines.append(f"| {lane} | {sums[0]} | {sums[1]} | {sums[2]} | {sum(v['trace_changes'] for v in sem.values())} | {sum(v['invalid_certificates'] for v in sem.values())} |")
    lines+=['',
        'Sixty fresh independent families provide 120 STOP/CONTINUE sibling states, nested menus and four grammatical views: 1,440 initial decisions. Seeds and complete graph keys do not match prior populations. All 1,560 ordered non-self canonical entity pairs per grammar already appeared in the sealed catalog: this tests fresh graph recombination, not a novel local representational surface. Family-level paired counts are retained for every size and grammar; the 60 families are the independent units.','',
        'The independent graph oracle checks correctness separately from reference agreement. All uncorrected rollout certificates are independently verified; no fallback or corrected action is permitted. Historical preservation data are not fresh generalization evidence. All predictions, including timing scores, were committed before oracle metric exposure.','',
        '## Custody and interpretation','',
        'Fresh-process replay regenerated inputs, source identities, replacement and grouping procedures, R raw features, all S/G scored outputs, raw/scaled difference ledgers, shape witnesses, decisions and proof traces. Actual raw batch files were hash checked. Timing rows and aggregations were verified without requiring identical wall-clock repetitions. Audit-only complete-batch memoization removes identical recomputation, is input/provenance-based and is disabled in serving timing. Audit pools all four rows for reuse; serving pools requested rows only, with score agreement checked.','',
        'The earlier failed UB42 compact attempt is preserved, and sealed UB43 remains unchanged. A failed numerical or efficiency gate is a valid result; no threshold relaxation or post-evaluation redesign occurred. Protected evaluation remains unopened. No adapter, unfreezing, deployment or next scientific experiment is authorized by this release.','',
        f'Parent UB43 manifest: `{UB43_MANIFEST}`. Model revision: `{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json identify the sealed release.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f:f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=status,G_numerical=numerical,G_behavioral=behavior,
        G_efficiency=timing['material_efficiency_gate'],all_gates_pass=success,S_raw_bit_exact=s['numerical']['FRESH']['raw_max_abs']==0,
        canonical_controller_unchanged=True,runtime_not_automatically_promoted=True,training_updates=0,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-44',status='COMPLETE_AND_REPLAYED',parent=UB43_MANIFEST,
        model_revision=REVISION,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-44-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF44_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

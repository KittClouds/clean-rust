"""Fresh-process numerical/key/proof replay, timing aggregation and final custody."""
import time
import numpy as np
from common import *

def replay():
    from data import generate,catalogs,audit
    from engine import Engine
    from panels import public_panels
    from infer import audit_lane
    from score import committed,equivalence,timing_metrics
    check_freeze(); verify_parent(); committed()
    public,truth,families=generate(); texts,ids=catalogs(public)
    assert families==list(rows(OUT/'FAMILIES.jsonl'))
    for n in COUNTS:
        assert public[n]==list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl')))
        assert truth[n]==list(rows(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl')))
    assert audit(public,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for a in FORMS: assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
    for source,target in (('TEACHING-head.pt','UB40-head.pt'),('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        assert sha(UB40/source)==sha(OUT/target)
    e=Engine(); e.audit_memo=True
    assert canonical_sha(dict(identity=e.identity,sha256=e.abi))==canonical_sha(read(OUT/'RUNTIME-CACHE-IDENTITY.json'))
    raw,c=e.prepare_reference(); delta=float(np.abs(raw-np.load(OUT/'REFERENCE-FEATURES.npy')).max()); assert delta<=1e-4
    panels=public_panels(); lane_replay={}
    for lane in ('R','C','K'):
        r,p,h,c=audit_lane(e,lane,panels,replay=True)
        saved=list(rows(OUT/(lane+'-REQUESTS.jsonl')))
        assert r==saved,(lane,'numerical request replay')
        assert p==list(rows(OUT/(lane+'-PROOFS.jsonl')))
        assert h==list(rows(OUT/(lane+'-CACHE-LEDGER.jsonl')))
        lane_replay[lane]=dict(requests=len(r),proofs=len(p),cache_key_events=len(h),all_exact=True)
        del r,p,h,saved
    binary=np.memmap(OUT/'K-BATCH-FEATURES.bin',dtype=np.uint8,mode='r'); batches=0
    for row in rows(OUT/'K-BATCH-INDEX.jsonl'):
        n=int(np.prod(row['shape']))*4; view=binary[row['offset']:row['offset']+n]
        assert hashlib.sha256(view).hexdigest()==row['raw_sha256']; batches+=1
    eq,errors=equivalence(); timing=timing_metrics(); m=read(OUT/'METRICS.json')
    assert eq==m['equivalence'] and timing==m['timing']
    assert errors==list(rows(OUT/'NUMERICAL-OR-ACTION-DISCREPANCIES.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,regenerated_inputs_and_cache_identities=True,reference_raw_max_abs=delta,
        lanes=lane_replay,raw_K_encoder_batches_hash_checked=batches,all_numerical_outputs_reproduced=True,
        all_certificates_independently_validated=True,raw_timing_dataset_and_aggregations_verified=True,
        wall_clock_times_rerun=False,all_ancestors_model_head_scaler_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); t=m['timing']; eq=m['equivalence']
    if m['K_primary_decision_pass'] and m['K_strict_numerical_pass']:
        status='COMPACT_NUMERICAL_AND_DECISION_COMPATIBILITY_OBSERVED'
    elif m['K_primary_decision_pass']:
        status='COMPACT_DECISION_COMPATIBLE_STRICT_NUMERICAL_PRESERVATION_FAILED'
    else: status='COMPACT_NOT_QUALIFIED_DECISIONS_CHANGED'
    lines=['# FF-UB-43: the arithmetic-preservation tax','',f'**{status}**','',
        'This is a frozen implementation experiment. No weights, tokenizer, question, coordinates, scaler, precision policy, target, threshold or training objective changed. The canonical UB40 controller remains the scientific reference.','',
        '## Fresh prospective equivalence','',
        '| Lane | Initial decisions compared | Changed initial actions | Maximum score drift | Mean drift | P99 drift | Strict 1e-4 pass |',
        '|---|---:|---:|---:|---:|---:|---|']
    for lane in ('R','C','K'):
        r=eq[lane]['numerical']['FRESH']
        lines.append(f"| {lane} | {r['initial_decisions']} | {r['changed_initial_actions']} | {r['score_max_abs']:.9g} | {r['score_mean_abs']:.9g} | {r['score_p99_abs']:.9g} | {r['strict_numerical_pass']} |")
    lines+=['',
        'Sixty independently seeded families supply STOP/CONTINUE siblings under nested 12/24/36-premise menus and four grammatical views: 1,440 initial decisions. Every graph is acyclic and functional over forty public entities. The incoming goal trap, existing packets and coordinates remain fixed across nested menus; one edge reverses between siblings. Whole graphs and family seeds are new. All 1,560 canonical ordered non-self entity pairs per grammar already occur in the sealed feature catalog: fresh graph identity does not imply novel local encoder text. The 60 families are the independent statistical units.','',
        'R restores sealed source encoder batches, their public companion packets, and the padded 64-row head. C is a two-level exact-result cache: immutable encoder/scaler output entries and exact full-head-block output entries. The feature key contains the complete visible entity mapping, premise/question, source batch and position, precision/runtime/kernel identities and model/head/scaler/tokenizer hashes. The head key includes the entire standardized 64-row input bytes. Full key preimages are checked on hits; forced collision and incompatible-provenance tests refuse reuse. Cache eligibility never uses semantic targets.','',
        'K follows one prespecified compact implementation: stable token-length/premise-ID sorting, maximum microbatch 12, only requested packets, and the same variable-N head formula. Its changed tensor shapes and padding are permitted to change FP32 arithmetic. The 1e-4 threshold was fixed before contact and was not relaxed. Decision agreement and numerical preservation are separate gates.','',
        '## Numerical localization and exact reuse','',
        '| Lane | Raw-feature max drift | Standardized max drift | Same R features through K head: max drift | Exact score elements / total |',
        '|---|---:|---:|---:|---:|']
    for lane in ('C','K'):
        r=eq[lane]['numerical']['FRESH']
        lines.append(f"| {lane} | {r['raw_max_abs']:.9g} | {r['scaled_max_abs']:.9g} | {r['same_raw_head_shape_max_abs']:.9g} | {r['exact_score_elements']}/{r['score_elements']} |")
    lines+=['',
        'Mean and per-request P99 feature/scaled differences and winning-margin changes are retained in METRICS.json. Score mean/P99 values are pooled across actual score elements. Raw pooled feature means and maxima are exact; feature P99 summaries describe the distribution of per-request P99 values. The frozen same-input/different-head-shape diagnostic localizes an arithmetic contribution without installing a new implementation. K-BATCH-FEATURES.bin and its index retain actual compact encoder outputs.','',
        'The equivalence audit evaluates each unique R source batch once and reuses its committed pointwise result. C audit misses are seeded from these previously committed R results; this validates exact lookup and key behavior, not cold speed. K audit may reuse only an identical complete ordered encoder batch with a 128 MiB LRU. All such audit reuse is explicitly disabled in the timing experiment. R commits before C/K reuse, and all three lanes commit before oracle scoring.','',
        '## Cold inference and material efficiency','',
        '| Lane / cold size | Median ms | P95 ms | Encoder sequences | Encoder batches | Companions | True / padded tokens |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        for lane in ('R','C','K'):
            r=t['summary'][lane+'|cold|'+str(n)]; z=r['latency_ms']
            lines.append(f"| {lane} / {n} | {z['median']:.3f} | {z['p95']:.3f} | {r['encoder_sequences']} | {r['encoder_batches']} | {r['companions']} | {r['true_tokens']}/{r['padded_tokens']} |")
    lines+=['',f"Cold 36-premise median speedup R/K: {t['cold36_median_speedup_R_over_K']:.3f}x. K P95 no worse: {t['K_p95_not_worse']}. Prespecified material-efficiency gate (at least 2x and no worse P95): {t['compact_material_efficiency_pass']}.",'',
        'Counts in these rows are totals across 72 timed requests per size/lane. Reference cost includes companion work and is not an optimized lower bound. Cold C starts empty and performs real R arithmetic on every miss; misses are not credited as cache speedups.','',
        '## Nested and repeated requests','',
        '| Lane | Nested 36 incremental median ms | Nested 12+24+36 cumulative median ms | Repeat 36 median ms | Repeat feature hit rate | Cache payload peak bytes |',
        '|---|---:|---:|---:|---:|---:|']
    for lane in ('R','C','K'):
        n=t['summary'][lane+'|nested|36']; r=t['summary'][lane+'|repeat|36']
        rate=r['hit_rate']
        lines.append(f"| {lane} | {n['latency_ms']['median']:.3f} | {n['cumulative_ms']['median']:.3f} | {r['latency_ms']['median']:.3f} | {rate} | {r['cache_payload_peak_bytes']} |")
    lines+=['',
        'Repeated workloads include both identical and reordered presentations. Stable premise IDs restore the same head arrangement. Cache preparation is measured once per family/state/size and reported separately from three warm identical/reordered repeats. Cache memory is exact retained identity/array payload, excluding Python allocator overhead; CUDA peak allocation is reported per lane/workload/size. Nested rows retain both incremental and cumulative times.','',
        '| Size | C preparation median ms | Warm saving per request ms | Repeats amortizing full C preparation | Repeats amortizing extra cache tax |',
        '|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        r=t['cache_break_even'][str(n)]
        lines.append(f"| {n} | {r['C_preparation_ms']:.3f} | {r['warm_saving_ms']:.3f} | {r['repeats_amortizing_full_C_preparation']} | {r['repeats_amortizing_extra_cache_preparation']} |")
    lines+=['',
        'Full-preparation break-even is ceil(C preparation / warm saving). Incremental break-even subtracts the R first-request cost before amortizing. These are descriptive estimates from matched workload medians, not production service guarantees.','',
        '## Independent semantics, traces and preservation','',
        '| Lane | Fresh correct roots /1,440 | UB42 regression correct roots /1,440 | Historical correct roots /2,880 | Changed rollout traces |',
        '|---|---:|---:|---:|---:|']
    for lane in ('R','C','K'):
        s=eq[lane]['semantic']; fresh=sum(v['correct'] for k,v in s.items() if k.startswith('FRESH'))
        old=sum(v['correct'] for k,v in s.items() if k.startswith('UB42'))
        history=sum(v['correct'] for k,v in s.items() if k.startswith('HISTORY'))
        lines.append(f"| {lane} | {fresh} | {old} | {history} | {sum(v['trace_changes'] for v in s.values())} |")
    lines+=['',
        'Semantic correctness is scored against an independent directed-graph closure/walk oracle and separately compared with sealed annotations. Every accepted uncorrected execution certificate is independently verified. R agreement alone is not a correctness claim. The unchanged rejecting executor never replaces a failed action. Historical roots and UB42 menus are regression evidence, not new generalization data. All preservation numerical and decision metrics remain separate in METRICS.json.','',
        '## Timing method and custody','',
        'Twelve families were selected by an input-only hash before model contact. Both siblings and all sizes use primary mixed grammar with three measured repetitions per workload and one fixed warmup per lane. Lane order is input-only counterbalanced. The same resident FP32/TF32-disabled model runs all lanes on the shared RTX 3080. CUDA boundaries synchronize requests. Rendering, tokenization, encoding, pooling, scaling, head and cache stage clocks are recorded. Timed work is local selection; full execution is independently tested in the equivalence audit. Model loading and runtime metadata setup are reported separately. Hardware occupancy receipts preserve concurrent-workload context.','',
        'TIMING-ROWS.jsonl retains all raw requests, preparation rows, incremental/cumulative times, operation counts, padding workload, cache size/hits, score vectors, changed actions and peak CUDA allocation. TIMING-CACHE-LEDGER.jsonl retains all timing key events. The old failed UB42 compact attempt remains preserved as PARENT-COMPACT-FAILURE.json. No runtime is silently promoted to replace the canonical scorer.','',
        'Fresh-process replay regenerates the panel and exact cache identities, repeats the reference source arithmetic and C/K equivalence computations, reproduces numerical outputs and keys, recomputes all comparisons and validates every certificate. Raw compact feature batches are hash checked. Timing rows and aggregations are verified rather than requiring identical wall-clock durations. Protected evaluation remains unopened. No training, calibration, adapter or plasticity is authorized by this experiment.','',
        f'Parent UB42 manifest: `{UB42_MANIFEST}`. Backbone revision: `{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json seal this release.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=status,cache_exact=m['C_exact_score_pass'],compact_strict_numerical=m['K_strict_numerical_pass'],
        compact_fresh_decisions=m['K_primary_decision_pass'],material_efficiency=t['compact_material_efficiency_pass'],
        canonical_controller_unchanged=True,experimental_runtime_not_promoted=True,training_updates=0,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-43',status='COMPLETE_AND_REPLAYED',parent=UB42_MANIFEST,
        model_revision=REVISION,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-43-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF43_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()

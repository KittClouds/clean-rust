"""Fresh-process semantic, token-lock, encoder, head and metric verification."""
import sys
import time
from collections import defaultdict

import numpy as np

from common import *


def replay():
    from transformers import AutoTokenizer
    import prepare
    from run import encode, geometry, infer
    check_freeze(); verify_inputs(full=True)
    for root, expected in ((UB15,UB15_MANIFEST), (UB17,UB17_MANIFEST),
                           (UB18,UB18_MANIFEST), (UB19,UB19_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        verify_parent(root, full=True)
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True)
    c, locks, eligibility = prepare.build(tokenizer)
    cases = list(rows(OUT / 'CASES.jsonl'))
    assert c == cases
    assert locks == list(rows(OUT / 'TOKEN-LOCKS.jsonl'))
    assert eligibility == list(rows(OUT / 'ELIGIBILITY.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    assert np.isfinite(features).all()
    # Deterministic sample independent of predictions, retaining original padding batches.
    pair_ids = sorted(range(len(locks)), key=lambda i: stable(['UB20-replay',i]))[:16]
    sample = [j for p in pair_ids for j in (2*p, 2*p+1)]
    fresh_features, cost = encode(cases, sample)
    fd = max(float(np.max(np.abs(v-features[i]))) for i,v in fresh_features.items())
    assert fd <= 1e-4
    extraction = read(OUT / 'EXTRACTION.json')
    groups = {tuple(g['indices']):g for g in extraction['batch_groups']}
    for g in cost['batch_groups']:
        assert groups[tuple(g['indices'])] == g
    fresh, _ = infer(cases, features)
    saved = np.load(OUT / 'PROBABILITIES.npy')
    pd = float(np.max(np.abs(fresh-saved))); assert pd <= 1e-6
    records, summary = geometry(cases, features)
    assert records == list(rows(OUT / 'FEATURE-CHANGES.jsonl'))
    assert summary == read(OUT / 'GEOMETRY-SUMMARY.json')
    m = read(OUT / 'METRICS.json'); pred = fresh.argmax(1)
    families = defaultdict(dict)
    for condition in ('D','L'):
        cm = np.zeros((3,3),int); values = defaultdict(list); pairs = defaultdict(dict)
        for i,r in enumerate(cases):
            if r['condition'] != condition:
                continue
            ok = int(r['label'] == pred[i]); cm[r['label'],pred[i]] += 1
            values[r['family_id']].append(ok)
            pairs[r['family_id'],r['kind']][r['contract']] = ok
        assert cm.tolist() == m['by_condition'][condition]['confusion_TRUE_FALSE_UNKNOWN']
        assert abs(float(cm.trace()/cm.sum())-m['by_condition'][condition]['accuracy']) < 1e-12
        for fid,v in values.items():
            assert len(v) == 4
            families[fid][condition] = sum(v)/4
        for kind in ('unlisted_holder','positive_fact_control'):
            exact = sum(all(v.values()) for (fid,k),v in pairs.items() if k == kind)
            assert exact == m['pairs'][condition+':'+kind]['both_correct']
    v = np.array([r['L']-r['D'] for fid,r in sorted(families.items())])
    rng = np.random.default_rng(stable([SEED,'L_minus_D']))
    sampled = v[rng.integers(0,len(v),size=(5000,len(v)))].mean(1)
    effect = m['contrasts']['L_minus_D']
    for k,x in (('estimate',v.mean()),('lo95',np.quantile(sampled,.025)),('hi95',np.quantile(sampled,.975))):
        assert abs(float(x)-effect[k]) < 1e-12
    return {'status':'PASS', 'fresh_process':True, 'reconstructed_eligibility_cases':len(eligibility),
        'semantic_and_unpadded_position_locks_replayed':len(locks),
        'encoder_feature_rows_replayed':len(sample), 'encoder_max_abs_delta':fd,
        'replay_encoding_cost':cost, 'all_head_probabilities_replayed':len(cases),
        'probability_max_abs_delta':pd, 'independent_confusion_matrices':2,
        'independent_contract_pair_counts':4, 'family_bootstrap_recomputed':True,
        'all_geometry_rows_recomputed':len(records), 'training':False,
        'protected_evaluation_opened':False}


def report():
    a = read(OUT / 'INPUT-AUDIT.json'); m = read(OUT / 'METRICS.json')
    g = read(OUT / 'GEOMETRY-SUMMARY.json'); e = read(OUT / 'EXTRACTION.json')
    n = m['families']; effect = m['contrasts']['L_minus_D']
    lines = ['# FF-UB-20: position-locked context rewrites', '',
        'Inference-only diagnosis on the already-inspected UB15/UB18 family population. The frozen UB15 teaching head, inherited UB12 scaler, UltraBERT revision, compiler, participant mapping, item selector and pooling rule remain unchanged. No training, thresholds, checkpoint selection, new worlds or protected evaluation.', '',
        '## Prospective input preparation', '',
        f'All {n}/120 families qualified before encoder/head inference, with {4*n} cases per condition. Each retained family has both queried-holder cases under complete and partial inventories: TRUE2/FALSE1/UNKNOWN1. Eligibility requires at least one valid changed sentence in all four cases. ELIGIBILITY.jsonl retains every accepted/rejected template attempt and exclusion decision.', '',
        'D is the existing reference with passive selected possession and paraphrased completeness. L changes only other factual sentences using a finite controlled-English grammar. No filler is inserted. Fixed-priority candidates include locative inversion, possession verbs, containment alternatives and shut/closed. Longer legacy paraphrases are rejected when the full-input tokenizer lock fails. These are public-text semantic equivalences verified by an explicit audit parser, not learned unrestricted English extraction.', '',
        f"An average of {a['mean_changed_sentences_per_case']:.2f} sentences and {a['mean_changed_token_ids_per_case']:.2f} token IDs changed per matched case. Rendered-case predicate counts: {a['changed_predicate_counts_rendered_cases_not_independent']}. Counts are not independent learning opportunities.", '',
        '## Exact tokenizer and runtime controls', '',
        'Every corresponding sentence has identical token boundaries and token count. Total unpadded length, special-token masks, type masks and attention masks are identical. All token IDs outside rewritten sentences are unchanged. Question, selected fact and closure tokens have identical token IDs at identical positions. Introduction, completeness block, sentence order, canonical entity mapping, public semantic facts and targets are fixed. Argument-token order can change inside an edited sentence; the experiment does not freeze the roles of the edited tokens themselves.', '',
        'Both D and L are re-encoded together in the same padded batch, using two matched pairs per batch of four. The actual runtime tensors are rechecked before each encoder forward. Final question-token mean and half selected-fact/half closure-token mean are concatenated in the inherited 1,536D interface. FP32, TF32 off, no truncation.', '',
        '## Frozen-head behavior', '',
        '| Condition | Accuracy | TRUE recall | FALSE recall | UNKNOWN recall | F→U pairs both correct | TRUE controls both correct |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for condition in ('D','L'):
        r = m['by_condition'][condition]
        f = m['pairs'][condition+':unlisted_holder']['both_correct']
        t = m['pairs'][condition+':positive_fact_control']['both_correct']
        lines.append(f"| {condition} | {r['accuracy']:.2%} | {r['recall'][0]:.2%} | {r['recall'][1]:.2%} | {r['recall'][2]:.2%} | {f}/{n} | {t}/{n} |")
    lines += ['',f"L−D accuracy: **{100*effect['estimate']:+.2f} percentage points**, 95% paired-family bootstrap [{100*effect['lo95']:+.2f}, {100*effect['hi95']:+.2f}] using 5,000 resamples. Families, not renderings or candidates, are the resampling units. These are exploratory descriptive intervals on inspected families.", '',
        '## Representation movement', '',
        '| Stream | Mean raw RMS change | Mean frozen-scaled RMS change | Mean cosine |',
        '|---|---:|---:|---:|']
    for name in ('question','evidence'):
        r = g[name]
        lines.append(f"| {name} | {r['raw_delta_rms']['mean']:.6f} | {r['standardized_delta_rms']['mean']:.6f} | {r['cosine_similarity']['mean']:.6f} |")
    if n < 60:
        finding = 'UNDERPOWERED_LENGTH_MATCHED_DIAGNOSTIC: fewer than the prospectively declared 60 eligible families; descriptive results only.'
    elif effect['hi95'] < 0:
        finding = 'CONTEXT_WORDING_SENSITIVITY_SURVIVES_POSITION_LOCK: accuracy damage remains with fixed pooled-token positions and masks for this finite intervention.'
    elif effect['lo95'] > 0:
        finding = 'NO_DAMAGE_UNDER_TESTED_POSITION_LOCKED_REWRITES: this intervention improves accuracy; the older variable-length effect is not reproduced.'
    else:
        finding = 'NO_RESOLVED_ACCURACY_EFFECT_UNDER_TESTED_POSITION_LOCKED_REWRITES: the family interval crosses zero.'
    lines += ['', '## Disposition and limits', '', finding, '',
        'The earlier UB18 variable-length rewrite scored D72.7% versus E49.0% on its full 120-family cohort. The present equal-token grammar changes the wording and intervention strength as well as locking positions. Therefore a smaller or absent effect here cannot establish that token shifts caused the older collapse. Conversely a measured effect here establishes system sensitivity to the tested other-fact rewrite despite fixed question/evidence positions, not a unique internal pathway, lost semantic information or general language incapacity.', '',
        'No head or interface is promoted or repaired by this diagnostic. UB15 remains the completeness-teaching component; all historical artifacts stay unchanged. Raw vectors, predictions, confidence, errors, token locks and complete eligibility attempts are retained.', '',
        '## Cost and verification', '',
        f"Paired encoding: {e['seconds_excluding_model_load']:.2f}s excluding model load; peak allocation {e['peak_cuda_allocated_bytes']/1048576:.1f}MiB. Head inference: {m['cost']['seconds']:.4f}s. Encoder151,032,576 frozen parameters; head98,563 frozen parameters; trainable parameters0.", '',
        f"New D versus sealed cached D: max feature difference {e['parent_reference_feature_max_abs_delta']:.3g}; probability comparison {m['reference_parity']}. Matched runtime padding removes a batch-mask confound between D and L.", '',
        'Fresh-process replay reconstructs all semantic rewrites and tokenizer eligibility, verifies every unpadded lock, re-encodes a fixed score-independent sample in identical padded batches, replays all frozen-head predictions and geometry, independently recounts confusion and contract pairs, recomputes the family bootstrap, and checks all parent hashes. The final manifest binds every output and source file. Protected evaluation stayed unopened.', '']
    with (OUT / 'REPORT.md').open('x',encoding='utf-8') as stream:
        stream.write('\n'.join(lines))
    write(OUT / 'DISPOSITION.json', {'identity':'FF-UB-20','finding':finding,
        'scope':'exploratory inspected-family diagnostic only','no_training':True,
        'protected_evaluation_opened':False})


def verify_seal():
    m = read(OUT / 'RUN-MANIFEST.json')
    assert m['status'] == 'COMPLETE_AND_REPLAYED'
    for name,digest in m['files'].items():
        assert sha(OUT / name) == digest, name
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    print('SEALED_VERIFIED',len(m['files']),sha(OUT / 'RUN-MANIFEST.json'),flush=True)


def main():
    if '--verify-seal' in sys.argv:
        verify_seal(); return
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    start = time.perf_counter(); r = replay(); r['seconds'] = time.perf_counter()-start
    write(OUT / 'REPLAY.json',r); report()
    files = {p.relative_to(OUT).as_posix():sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT / 'RUN-MANIFEST.json',{'identity':'FF-UB-20','status':'COMPLETE_AND_REPLAYED',
        'model_revision':REVISION,'files':files,
        'parent_manifest_sha256':read(OUT / 'DESIGN-FREEZE.json')['parent_manifest_sha256'],
        'protected_evaluation_opened':False})
    verify_seal()


if __name__ == '__main__':
    main()

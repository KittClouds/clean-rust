"""Fresh-process feature, head, metric replay; then seal and verify the ledger."""
from collections import Counter, defaultdict
import sys
import time

import numpy as np
import torch
import torch.nn.functional as F
from torch import nn

from common import *
import intervene as intervention_module
import extract as extraction_module


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(),
                                 nn.Dropout(0.1), nn.Linear(64, 3))

    def forward(self, value):
        return self.net(value)


def span_mask(offsets, special, attention, spans):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        a = len('Observation: ') + span['start']
        b = len('Observation: ') + span['end']
        mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
    return mask & attention & ~special


def fresh_feature_rows(group_ids, unique, tokenizer, encoder):
    items = [unique[i] for i in group_ids]
    batch = tokenizer([x['text'] for x in items], padding=True, truncation=False,
                      return_offsets_mapping=True, return_special_tokens_mask=True,
                      return_tensors='pt')
    offsets = batch.pop('offset_mapping').numpy()
    special = batch.pop('special_tokens_mask').numpy().astype(bool)
    attention = batch['attention_mask'].numpy().astype(bool)
    captured = {}
    handles = []
    for depth in DEPTHS:
        def capture(_module, _inputs, output, target=depth):
            captured[target] = output[0] if isinstance(output, tuple) else output
        handles.append(encoder.layers[depth - 1].register_forward_hook(capture))
    with torch.inference_mode():
        final_output = encoder(**{k: v.to('cuda') for k, v in batch.items()}).last_hidden_state.float()
    for handle in handles:
        handle.remove()
    assert set(captured) == set(DEPTHS)
    depth_values = {}
    for depth in DEPTHS:
        value = captured[depth].float()
        if depth == 24:
            value = encoder.norm(value)
            assert torch.allclose(value, final_output, atol=1e-5, rtol=1e-5)
        depth_values[depth] = value
    pooled_output, token_output = {}, {}
    selector = frozen('selector', UB09)
    for slot, (unique_index, item) in enumerate(zip(group_ids, items)):
        valid = attention[slot] & ~special[slot]
        qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
        qmask = (offsets[slot, :, 1] > qstart) & valid
        trace = item['selection_trace']
        fmask = span_mask(offsets[slot], special[slot], attention[slot],
                          trace['candidate_fact_spans'])
        cmask = span_mask(offsets[slot], special[slot], attention[slot],
                          trace['closure_spans'])
        control_mask = span_mask(offsets[slot], special[slot], attention[slot],
                                 trace['paired_control_fact_spans'])
        inventory_mask, marker_mask = extraction_module.inventory_and_marker(
            tokenizer, offsets[slot], special[slot], attention[slot], item)
        assert (qmask.any() and fmask.any() and cmask.any() and control_mask.any() and
                inventory_mask.any() and marker_mask.any())
        vectors_by_depth = []
        for depth in DEPTHS:
            hidden = depth_values[depth][slot]
            vectors = (
                extraction_module.tensor_mean(hidden, marker_mask),
                extraction_module.tensor_mean(hidden, inventory_mask),
                extraction_module.tensor_mean(hidden, cmask),
                extraction_module.tensor_mean(hidden, fmask),
                extraction_module.tensor_mean(hidden, control_mask),
                extraction_module.tensor_mean(hidden, qmask),
                extraction_module.tensor_mean(hidden, valid))
            vectors_by_depth.append(torch.stack(vectors).cpu().numpy())
            if depth == 24:
                q = vectors[5]
                fact = vectors[3]
                closure = vectors[2]
        token_output[unique_index] = np.stack(vectors_by_depth)
        pooled_output[unique_index] = torch.cat((q, 0.5 * fact + 0.5 * closure)).cpu().numpy()
    return pooled_output, token_output, int(batch['input_ids'].shape[1])


def softmax(logits):
    shifted = logits - logits.max(axis=-1, keepdims=True)
    exp = np.exp(shifted)
    return exp / exp.sum(axis=-1, keepdims=True)


def bootstrap_ci(values, seed):
    values = np.asarray(values, dtype=np.float64)
    rng = np.random.default_rng(seed)
    draws = values[rng.integers(0, len(values), size=(5000, len(values)))].mean(axis=1)
    return {'estimate': float(values.mean()), 'lo95': float(np.quantile(draws, .025)),
            'hi95': float(np.quantile(draws, .975)), 'families': len(values)}


def classify_metrics(records):
    k = len(records[0]['probabilities'])
    cm = np.zeros((k, k), dtype=np.int64)
    for row in records:
        cm[int(row['target']), int(row['prediction'])] += 1
    recalls = [float(cm[i, i] / cm[i].sum()) for i in range(k)]
    precision = [float(cm[i, i] / cm[:, i].sum()) if cm[:, i].sum() else 0.0
                 for i in range(k)]
    f1 = [2 * recalls[i] * precision[i] / (recalls[i] + precision[i])
          if recalls[i] + precision[i] else 0.0 for i in range(k)]
    true_probs = [row['probabilities'][int(row['target'])] for row in records]
    support = np.bincount([int(r['target']) for r in records], minlength=k).tolist()
    return {'rows': len(records), 'accuracy': float(np.mean([
                int(r['target']) == int(r['prediction']) for r in records])),
            'balanced_accuracy': float(np.mean(recalls)), 'macro_f1': float(np.mean(f1)),
            'confusion_true_rows_pred_columns': cm.tolist(), 'recall_by_class': recalls,
            'precision_by_class': precision, 'mean_true_class_probability': float(np.mean(true_probs)),
            'support': support}


def paired_metrics(records, model_key, split_name, task):
    pairs = defaultdict(dict)
    for row in records:
        pairs[(row['family_id'], row['style'], row['kind'])][row['contract']] = row
    grouped = defaultdict(list)
    for (family, style, kind), pair in pairs.items():
        if set(pair) != {'complete', 'partial'}:
            continue
        pc, pp = int(pair['complete']['prediction']), int(pair['partial']['prediction'])
        if task == 'completeness_bit':
            value, metric = float(pc == 1 and pp == 0), 'both_contract_bits_correct'
        elif kind == 'unlisted_holder':
            value, metric = float(pc == 1 and pp == 2), 'false_to_unknown_pair_exact'
        else:
            value, metric = float(pc == 0 and pp == 0), 'true_control_pair_preserved'
        grouped[(style, metric)].append((family, value))
    out = {}
    for (style, metric), entries in grouped.items():
        by_family = defaultdict(list)
        for family, value in entries:
            by_family[family].append(value)
        values = [float(np.mean(v)) for _, v in sorted(by_family.items())]
        key = f'{style}:{metric}'
        out[key] = bootstrap_ci(values, SEED + stable([model_key, split_name, key]) % 100000)
    return out


def probe_metric_replay():
    saved = read(OUT / 'PROBE-METRICS.json')
    predictions = list(rows(OUT / 'PROBE-PREDICTIONS.jsonl'))
    grouped = defaultdict(list)
    for row in predictions:
        grouped[(row['model_key'], row['split'])].append(row)
    checks = 0
    for model_key, split_metrics in saved['models'].items():
        task = model_key.rsplit('_', 1)[-1]
        for split_name, expected in split_metrics.items():
            actual_rows = grouped[(model_key, split_name)]
            core = classify_metrics(actual_rows)
            paired = paired_metrics(actual_rows, model_key, split_name, task)
            for field, value in core.items():
                assert close_value(value, expected[field], 1e-12), (model_key, split_name, field)
                checks += 1
            assert nested_close(paired, expected['paired_family_metrics'], 1e-12), (
                model_key, split_name, 'paired_family_metrics')
            checks += 1
    return {'models': len(saved['models']), 'split_groups': len(grouped),
            'metric_fields_replayed': checks, 'prediction_rows': len(predictions)}


def close_value(a, b, tol):
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return abs(float(a) - float(b)) <= tol
    return a == b


def nested_close(a, b, tol):
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(nested_close(a[k], b[k], tol) for k in a)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(nested_close(x, y, tol) for x, y in zip(a, b))
    return close_value(a, b, tol)


def intervention_replay():
    saved = read(OUT / 'INTERVENTION-METRICS.json')
    rows_all = list(rows(OUT / 'INTERVENTIONS.jsonl'))
    summary = intervention_module.summarize_interventions(rows_all)
    paired = intervention_module.paired_cis(rows_all)
    for row in rows_all:
        expected_basis = ('matched_opposite_contract_donor'
                          if row['variant'] in ('counterpart_closure', 'full_counterpart')
                          else 'recipient_truth_for_control')
        assert row['evaluation_target_basis'] == expected_basis
        expected_label = (row['donor_label'] if expected_basis ==
                          'matched_opposite_contract_donor' else row['recipient_label'])
        assert row['expected_prediction_label'] == expected_label
    assert nested_close(summary, saved['summary'], 1e-12)
    assert nested_close(paired, saved['paired_family_cis'], 1e-12)
    assert len(rows_all) == 1920
    return {'intervention_rows': len(rows_all), 'summary_groups': len(summary),
            'paired_ci_groups': len(paired), 'summary_and_ci_replay': True}


def fresh_numerical_replay():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    tokenizer, encoder, _loading = frozen('extract', BASE).load_model()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    panel_rows = list(rows(OUT / 'PANEL-EVAL-INPUTS.jsonl'))
    panel_by_index = defaultdict(list)
    for row in panel_rows:
        panel_by_index[int(row['unique_index'])].append(row)
    extraction = read(OUT / 'EXTRACTION.json')
    groups = extraction['batch_groups']
    padded_lengths = extraction['padded_batch_lengths']
    panel_groups = [i for i, ids in enumerate(groups)
                    if any(int(value) in panel_by_index for value in ids)]
    sample_count = min(12, len(panel_groups))
    slots = np.linspace(0, len(panel_groups) - 1, sample_count, dtype=int)
    selected_groups = [panel_groups[i] for i in slots]
    saved_pool = np.load(OUT / 'PRODUCTION-Q-E.npy', mmap_mode='r')
    saved_features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    baseline = {row['case_id']: row for row in rows(OUT / 'PANEL-HEAD-PREDICTIONS.jsonl')}
    head_bundle = torch.load(UB12 / 'candidate-head.pt', map_location='cpu', weights_only=True)
    head = EvidenceHead()
    head.load_state_dict(head_bundle['state'])
    head.eval().to('cuda')
    scaler = np.load(UB12 / 'TRAIN-SCALER.npz')
    mean_t = torch.as_tensor(scaler['mean'], dtype=torch.float32, device='cuda')
    std_t = torch.as_tensor(scaler['std'], dtype=torch.float32, device='cuda')
    max_feature_delta = 0.0
    max_pooled_delta = 0.0
    max_surface_delta = 0.0
    max_probability_delta = 0.0
    result = []
    for group_id in selected_groups:
        ids = groups[group_id]
        fresh, token_features, padded = fresh_feature_rows(ids, unique, tokenizer, encoder)
        assert padded == padded_lengths[group_id], (group_id, padded, padded_lengths[group_id])
        deltas = []
        for unique_id, vector in fresh.items():
            delta = float(np.max(np.abs(vector - saved_pool[unique_id])))
            deltas.append(delta)
            max_pooled_delta = max(max_pooled_delta, delta)
            max_feature_delta = max(max_feature_delta, delta)
            surface_delta = float(np.max(np.abs(
                token_features[unique_id] - saved_features[:, :, unique_id, :])))
            max_surface_delta = max(max_surface_delta, surface_delta)
            max_feature_delta = max(max_feature_delta, surface_delta)
            for row in panel_by_index.get(int(unique_id), []):
                value = torch.as_tensor(vector[None], dtype=torch.float32, device='cuda')
                with torch.inference_mode():
                    probs = torch.softmax(head((value - mean_t) / std_t), dim=-1).cpu().numpy()[0]
                expected = np.asarray(baseline[row['case_id']]['probabilities'], dtype=np.float64)
                probability_delta = float(np.max(np.abs(probs - expected)))
                max_probability_delta = max(max_probability_delta, probability_delta)
                assert probability_delta <= 1e-6, (row['case_id'], probability_delta)
        result.append({'batch_group': group_id, 'unique_indices': ids,
                       'padded_length': padded, 'max_pooled_feature_abs_delta': max(deltas),
                       'max_token_surface_feature_abs_delta': max(
                           float(np.max(np.abs(token_features[i] - saved_features[:, :, i, :])))
                           for i in token_features)})
    assert max_feature_delta <= 1e-4, max_feature_delta
    return {'fresh_process': True, 'replayed_parent_panel_batches': len(result),
            'replayed_unique_inputs': sum(len(x['unique_indices']) for x in result),
            'same_original_padded_batch_shapes': True,
            'feature_max_abs_delta': max_feature_delta,
            'pooled_feature_max_abs_delta': max_pooled_delta,
            'token_surface_feature_max_abs_delta': max_surface_delta,
            'probability_max_abs_delta': max_probability_delta,
            'tolerance_feature': 1e-4, 'tolerance_probability': 1e-6,
            'batch_details': result}


def file_hashes():
    files = {}
    for path in OUT.rglob('*'):
        if path.is_file() and path.name != 'RUN-MANIFEST.json':
            files[path.relative_to(OUT).as_posix()] = sha(path)
    return dict(sorted(files.items()))


def write_costs():
    preparation = read(OUT / 'PREPARATION.json')
    extraction = read(OUT / 'EXTRACTION.json')
    receipts = list(rows(OUT / 'PROBE-RECEIPTS.jsonl'))
    intervention = read(OUT / 'INTERVENTION-METRICS.json')
    output_bytes = sum(p.stat().st_size for p in OUT.rglob('*') if p.is_file())
    write(OUT / 'COSTS.json', {
        'preparation_seconds': preparation['seconds'],
        'feature_extraction_seconds_excluding_load': extraction['seconds_excluding_model_load'],
        'feature_extraction_cuda_peak_allocated_bytes': extraction['cuda_peak_allocated_bytes'],
        'feature_extraction_cuda_peak_reserved_bytes': extraction['cuda_peak_reserved_bytes'],
        'probe_fit_seconds_total': float(sum(r['seconds'] for r in receipts)),
        'probe_models': len(receipts),
        'intervention_seconds': intervention['elapsed_seconds'],
        'intervention_cuda_peak_allocated_bytes': intervention['cuda_peak_allocated_bytes'],
        'output_bytes_before_seal': output_bytes,
        'max_feature_inputs': 1440, 'truncation': False,
        'protected_evaluation_opened': False})


def write_report():
    probe = read(OUT / 'PROBE-METRICS.json')['models']
    intervention = read(OUT / 'INTERVENTION-METRICS.json')
    receipts = list(rows(OUT / 'PROBE-RECEIPTS.jsonl'))
    train_balanced = [r['train_balanced_accuracy'] for r in receipts]
    budget_exhausted = sum(bool(r['iteration_budget_exhausted']) for r in receipts)
    gradient_not_met = sum(not bool(r['gradient_tolerance_met']) for r in receipts)
    lines = [
        '# FF-UB-14 Information Ledger', '',
        'This is a bounded diagnostic of public completeness-bit accessibility, pooling survival, and use by the frozen UB12 head. It is not a conditional-MI estimate or evidence that a feature is absent when a probe fails.', '',
        'The FIT set contains 120 fresh families split 72/24/24 by family and region. The parent panel supplies 60 held-out families; direct wording is primary and paraphrase wording is secondary, with all rows clustered by family. No parent-panel score informed a probe, threshold, normalization value, or patch definition.', '',
        '## Probe results', '',
        'Balanced accuracy on unseen FIT families and the external panel. The completeness-bit task asks whether the public inventory contract is complete. The label task includes unlisted-holder FALSE/UNKNOWN cases and observed-holder TRUE controls, so it tests the conditional epistemic consequence as well as surface contract decoding. TRAIN-only fit accuracy, balanced accuracy, confusion, final gradient norm, and iteration-limit status are retained in `PROBE-RECEIPTS.jsonl` to expose diagnostic underfit.', '',
        '| Depth | Surface | FIT holdout bit | FIT holdout label | Panel bit | Panel label | Direct F→U pair exact | Direct TRUE control exact |',
        '|---:|---|---:|---:|---:|---:|---:|---:|']
    report_surfaces = [(d, s) for d in DEPTHS for s in TOKEN_SURFACES]
    report_surfaces.append((24, 'production_q_e'))
    for depth, surface in report_surfaces:
        bit_key = f'd{depth:02d}_{surface}_completeness_bit'
        label_key = f'd{depth:02d}_{surface}_observable_label'
        hb = probe[bit_key]['HOLDOUT']['balanced_accuracy']
        hl = probe[label_key]['HOLDOUT']['balanced_accuracy']
        pb = probe[bit_key]['PANEL']['balanced_accuracy']
        pl = probe[label_key]['PANEL']['balanced_accuracy']
        pair = probe[label_key]['PANEL']['paired_family_metrics']
        fu = pair['direct:false_to_unknown_pair_exact']['estimate']
        tt = pair['direct:true_control_pair_preserved']['estimate']
        lines.append(f'| {depth} | {surface} | {hb:.3f} | {hl:.3f} | {pb:.3f} | {pl:.3f} | {fu:.3f} | {tt:.3f} |')
    cue_bit = probe['d00_length_position_cues_completeness_bit']['PANEL']['balanced_accuracy']
    cue_label = probe['d00_length_position_cues_observable_label']['PANEL']['balanced_accuracy']
    lines += ['', f'The fixed length/position cue probe reached panel balanced accuracy {cue_bit:.3f} for contract bit and {cue_label:.3f} for observable label. These cues are controls for simple token count and span positions, not a learned text representation.', '',
              '## Frozen readout interventions', '',
              f"The frozen UB12 head scored {intervention['panel_rows']} parent-panel rows at baseline with accuracy {intervention['base_accuracy']:.3f}; the ledger reconstruction matched all {intervention['parent_argmax_rows']} sealed parent argmaxes. Maximum pooled-feature difference from the parent cache was {intervention['parent_cache_instrumentation']['maximum_feature_abs_delta']:.2e} (limit 1e-4).", '',
              '| Variant | Style | Kind | Mean abs probability change | Mean target logit change | Mean feature update RMS | Family estimate (95% CI) |',
              '|---|---|---|---:|---:|---:|---|']
    for variant, style, kind, ci_name in (
        ('counterpart_closure', 'direct', 'unlisted_holder', 'counterfactual_both_directions_correct'),
        ('counterpart_closure', 'direct', 'positive_fact_control', 'counterfactual_true_control_both_correct'),
        ('full_counterpart', 'direct', 'unlisted_holder', 'counterfactual_both_directions_correct'),
        ('unrelated_token_delta', 'direct', 'positive_fact_control', 'true_control_argmax_stability'),
        ('unrelated_family_closure', 'direct', 'unlisted_holder', 'same_contract_truth_preserved')):
        mkey = f'{variant}:{style}:{kind}'
        ckey = f'{variant}:{style}:{kind}:{ci_name}'
        m = intervention['summary'][mkey]
        c = intervention['paired_family_cis'][ckey]
        ci = f"{c['estimate']:.3f} [{c['lo95']:.3f},{c['hi95']:.3f}]"
        lines.append(f"| {variant} | {style} | {kind} | {m['mean_absolute_probability_change']:.4f} | {m['mean_expected_logit_change']:.4f} | {m['mean_feature_update_rms']:.4f} | {ci} |")
    lines += ['',
              f'The closure patch keeps recipient q and selected fact fixed while substituting the matched opposite-contract closure contribution. Counterfactual outcomes are scored against the donor contract target; direction-wise and paired results are reported without requiring a correct baseline, with baseline-qualified paired rates kept separately. The full paired donor is a positive reference. The unrelated-token delta uses one pair-invariant public noncandidate fact selected by the hash of canonical question, exact sentence text, and local sentence index; it may still carry contextual information. The unrelated-family closure is a same-contract truth-preservation control. Contextual spans share upstream information, so these are component sensitivity results and can be off-manifold. Probe fits had TRAIN balanced accuracy {min(train_balanced):.3f}–{max(train_balanced):.3f}; {budget_exhausted} reached the iteration cap and {gradient_not_met} ended above the fixed gradient tolerance.', '',
              'Standardization has a finite positive scale in every dimension and is an invertible affine transform. The ledger therefore attributes no information loss to scaling alone; it reports the scale range and the frozen head’s response to matched pooled-feature changes.', '',
              '## Provenance and limits', '',
              'The frozen encoder is UltraBERT revision `f821af159246ab4ac84669d42533281366bc55ab` (151,032,576 parameters). Token surfaces were read at layers 6, 12, 18, and 24, with the frozen final RMSNorm at layer 24. Production pooling was reconstructed as `q` and `e=.5*fact+.5*closure`, with attention masks passed and truncation disabled.', '',
              'The small FIT probes are train-only diagnostics. Probe success establishes practical accessibility for this fixed family distribution, not a correct open-world policy. Probe failure does not establish information absence. The study opened no protected evaluation and performed no champion-head, backbone, scaler, or search training.', '',
              f"Source and output identities are sealed in `RUN-MANIFEST.json` (excluding that manifest’s self-hash). Fresh-process replay checked sampled original padded batches, feature tolerance 1e-4, probability tolerance 1e-6, probe metrics, intervention summaries, input identities, and file hashes. Total probe-fit time was {read(OUT / 'COSTS.json')['probe_fit_seconds_total']:.1f} seconds.", '']
    (OUT / 'REPORT.md').write_text('\n'.join(lines), encoding='utf-8')


def verify_sealed():
    manifest = read(OUT / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED'
    for name, digest in manifest['files'].items():
        assert sha(OUT / name) == digest, name
    replay = read(OUT / 'REPLAY.json')
    assert replay['status'] == 'PASS'
    assert replay['manifest_file_hashes_checked'] == len(manifest['files'])
    print('SEALED_REPLAY_VERIFIED', len(manifest['files']), 'files', flush=True)


def main():
    if '--verify-seal' in sys.argv:
        verify_sealed()
        return
    started = time.perf_counter()
    check_data_freeze()
    verify_inputs()
    numerical = fresh_numerical_replay()
    probe = probe_metric_replay()
    intervention = intervention_replay()
    write_costs()
    write_report()
    preseal_files = file_hashes()
    write(OUT / 'REPLAY.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER', 'status': 'PASS',
        'fresh_process': True, 'numerical_replay': numerical,
        'probe_metric_replay': probe, 'intervention_metric_replay': intervention,
        'input_freeze_verified': True, 'lineage_and_model_hashes_verified': True,
        'protected_evaluation_opened': False,
        'seconds': time.perf_counter() - started,
        'manifest_file_hashes_checked': len(preseal_files) + 1,
        'preseal_file_count_excluding_replay': len(preseal_files),
        'file_hashes_before_replay': preseal_files})
    files = file_hashes()
    assert len(files) == len(preseal_files) + 1
    parent_hashes = read(OUT / 'PLAN-FREEZE.json')['parent_manifest_sha256']
    write(OUT / 'RUN-MANIFEST.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER',
        'status': 'COMPLETE_AND_REPLAYED',
        'model_revision': REVISION,
        'protected_evaluation_opened': False,
        'parent_manifest_sha256': parent_hashes,
        'parent_panel_manifest_sha256': PANEL_RUN_SHA256,
        'files': files})
    verify_sealed()


if __name__ == '__main__':
    main()

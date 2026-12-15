"""Extract bounded-depth hidden states and exact UB12 pooling components."""
import time

import numpy as np
import torch

from common import *

TOKEN_SURFACES = SURFACES[:-1]


def span_mask(offsets, special, attention, spans):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        a = len('Observation: ') + span['start']
        b = len('Observation: ') + span['end']
        mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
    return mask & attention & ~special


def positions(mask):
    hits = np.flatnonzero(mask)
    return (int(hits[0]), int(len(hits))) if len(hits) else (-1, 0)


def inventory_and_marker(tokenizer, offsets, special, attention, item):
    selector = frozen('selector', UB09)
    sentences = selector._sentences(item['observation_text'])
    close_count = 5 if sentences[0]['text'].startswith('These are the available reports.') else 4
    inventory_sentence = sentences[-close_count]
    inv_mask = span_mask(offsets, special, attention, [inventory_sentence])
    start = inventory_sentence['start']
    end = inventory_sentence['end']
    word_at = item['observation_text'].find('complete', start, end)
    assert word_at >= 0 and item['observation_text'].find('complete', word_at + 1, end) < 0
    anchor = {'start': word_at, 'end': word_at + len('complete')}
    marker_mask = span_mask(offsets, special, attention, [anchor])
    assert inv_mask.any() and marker_mask.any()
    return inv_mask, marker_mask


def tensor_mean(hidden, mask):
    indices = torch.as_tensor(mask, dtype=torch.bool, device=hidden.device)
    assert bool(indices.any())
    return hidden[indices].mean(0)


def main():
    plan = check_plan()
    data_freeze = check_data_freeze()
    verify_inputs()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    panel_rows = list(rows(OUT / 'PANEL-EVAL-INPUTS.jsonl'))
    assert len(unique) <= plan['budget']['feature_inputs_max']
    assert not (OUT / 'FEATURES.npy').exists()
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    tokenizer, encoder, loading = frozen('extract', BASE).load_model()
    assert len(encoder.layers) == 24 and encoder.config.hidden_size == 768
    assert all(not parameter.requires_grad for parameter in encoder.parameters())
    lengths = [len(tokenizer(item['text'], truncation=False)['input_ids']) for item in unique]
    assert max(lengths) <= 2048, ('truncation is forbidden', max(lengths))
    order = sorted(range(len(unique)), key=lambda index: (lengths[index], index))
    batches = [order[i:i + 4] for i in range(0, len(order), 4)]
    n, d, s, width = len(unique), len(DEPTHS), len(TOKEN_SURFACES), 768
    features = np.lib.format.open_memmap(OUT / 'FEATURES.npy', mode='w+',
                                         dtype=np.float32, shape=(d, s, n, width))
    q_pool = np.lib.format.open_memmap(OUT / 'POOL-Q.npy', mode='w+', dtype=np.float32,
                                       shape=(n, width))
    fact_pool = np.lib.format.open_memmap(OUT / 'POOL-FACT.npy', mode='w+', dtype=np.float32,
                                          shape=(n, width))
    closure_pool = np.lib.format.open_memmap(OUT / 'POOL-CLOSURE.npy', mode='w+', dtype=np.float32,
                                             shape=(n, width))
    control_pool = np.lib.format.open_memmap(OUT / 'POOL-CONTROL-FACT.npy', mode='w+',
                                             dtype=np.float32, shape=(n, width))
    pooled = np.lib.format.open_memmap(OUT / 'PRODUCTION-Q-E.npy', mode='w+',
                                       dtype=np.float32, shape=(n, 1536))
    diagnostics = []
    started = time.perf_counter()
    torch.cuda.reset_peak_memory_stats()
    for batch_index, ids in enumerate(batches):
        items = [unique[i] for i in ids]
        batch = tokenizer([item['text'] for item in items], padding=True,
                          truncation=False, return_offsets_mapping=True,
                          return_special_tokens_mask=True, return_tensors='pt')
        offsets = batch.pop('offset_mapping').numpy()
        special = batch.pop('special_tokens_mask').numpy().astype(bool)
        attention_np = batch['attention_mask'].numpy().astype(bool)
        captured = {}
        handles = []
        for depth in DEPTHS:
            layer = encoder.layers[depth - 1]
            def capture(_module, _inputs, output, target=depth):
                captured[target] = output[0] if isinstance(output, tuple) else output
            handles.append(layer.register_forward_hook(capture))
        model_inputs = {key: value.to('cuda') for key, value in batch.items()}
        with torch.inference_mode():
            final_output = encoder(**model_inputs).last_hidden_state.float()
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
        for slot, (unique_index, item) in enumerate(zip(ids, items)):
            attention = attention_np[slot]
            offsets_row = offsets[slot]
            special_row = special[slot]
            valid = attention & ~special_row
            selector = frozen('selector', UB09)
            trace = item['selection_trace']
            qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
            qmask = (offsets_row[:, 1] > qstart) & valid
            fmask = span_mask(offsets_row, special_row, attention, trace['candidate_fact_spans'])
            cmask = span_mask(offsets_row, special_row, attention, trace['closure_spans'])
            control_mask = span_mask(offsets_row, special_row, attention,
                                     trace['paired_control_fact_spans'])
            imask, mmask = inventory_and_marker(tokenizer, offsets_row, special_row,
                                                attention, item)
            assert qmask.any() and cmask.any() and fmask.any() and control_mask.any()
            qstart_token, qcount = positions(qmask)
            invstart, invcount = positions(imask)
            clstart, clcount = positions(cmask)
            mstart, mcount = positions(mmask)
            fstart, fcount = positions(fmask)
            q24 = fact24 = closure24 = control24 = None
            for di, depth in enumerate(DEPTHS):
                hidden = depth_values[depth][slot]
                vectors = (
                    tensor_mean(hidden, mmask), tensor_mean(hidden, imask),
                    tensor_mean(hidden, cmask), tensor_mean(hidden, fmask),
                    tensor_mean(hidden, control_mask), tensor_mean(hidden, qmask),
                    tensor_mean(hidden, valid))
                for si, vector in enumerate(vectors):
                    features[di, si, unique_index] = vector.cpu().numpy()
                if depth == 24:
                    q24 = vectors[5]
                    fact24 = vectors[3]
                    closure24 = vectors[2]
                    control24 = vectors[4]
            evidence24 = 0.5 * fact24 + 0.5 * closure24
            q_pool[unique_index] = q24.cpu().numpy()
            fact_pool[unique_index] = fact24.cpu().numpy()
            closure_pool[unique_index] = closure24.cpu().numpy()
            control_pool[unique_index] = control24.cpu().numpy()
            pooled[unique_index] = torch.cat((q24, evidence24)).cpu().numpy()
            diagnostics.append({
                'unique_index': unique_index, 'text_sha256': item['text_sha256'],
                'tokens': int(attention.sum()), 'padded_tokens': int(len(attention)),
                'question_start': qstart_token, 'question_tokens': qcount,
                'inventory_start': invstart, 'inventory_tokens': invcount,
                'closure_start': clstart, 'closure_tokens': clcount,
                'marker_start': mstart, 'marker_tokens': mcount,
                'candidate_fact_start': fstart, 'candidate_fact_tokens': fcount,
                'control_fact_start': positions(control_mask)[0],
                'control_fact_tokens': positions(control_mask)[1],
                'attention_mask_passed': True})
        if batch_index % 25 == 0:
            print('EXTRACT', batch_index, '/', len(batches), flush=True)
        del final_output, captured, depth_values, model_inputs, batch
    for array in (features, q_pool, fact_pool, closure_pool, control_pool, pooled):
        array.flush()
    del features, q_pool, fact_pool, closure_pool, control_pool, pooled
    torch.cuda.synchronize()
    jsonl(OUT / 'TOKEN-DIAGNOSTICS.jsonl', diagnostics)
    panel_text_to_index = {item['text']: item['unique_index'] for item in unique}
    assert all(row['text'] in panel_text_to_index for row in panel_rows)
    fit_unique_count = len({row['text'] for row in rows(OUT / 'CASE-INPUTS.jsonl')})
    write(OUT / 'EXTRACTION.json', {
        'identity': 'FF-UB-14-INFORMATION-LEDGER', 'status': 'FROZEN_BACKBONE_FEATURES_EXTRACTED',
        'model': 'dmis-lab/UltraBERT-150M', 'revision': REVISION,
        'model_files_sha256': read(OUT / 'PLAN-FREEZE.json')['verified_model_files_sha256'],
        'encoder_parameters': 151032576, 'layers': list(DEPTHS),
        'hidden_size': 768, 'surfaces': list(TOKEN_SURFACES),
        'pooled_surface': 'production_q_e at depth 24; [q, .5*fact+.5*closure]',
        'batch_size': 4, 'batch_groups': batches, 'batch_order': order,
        'padded_batch_lengths': [lengths[ids[-1]] for ids in batches],
        'unique_texts': n, 'fit_unique_texts': fit_unique_count,
        'external_panel_inputs': len(panel_rows), 'token_length_min_max': [min(lengths), max(lengths)],
        'no_truncation': True, 'attention_mask_passed': True,
        'FP32': True, 'TF32': False, 'encoder_frozen': True,
        'loading_info': {key: sorted(value) if isinstance(value, set) else value
                         for key, value in loading.items()},
        'seconds_excluding_model_load': time.perf_counter() - started,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'cuda_peak_reserved_bytes': torch.cuda.max_memory_reserved(),
        'files_sha256': {name: sha(OUT / name) for name in (
            'FEATURES.npy', 'POOL-Q.npy', 'POOL-FACT.npy', 'POOL-CLOSURE.npy',
            'POOL-CONTROL-FACT.npy', 'PRODUCTION-Q-E.npy', 'TOKEN-DIAGNOSTICS.jsonl')},
        'feature_max_abs_reconstruction_delta': float(np.max(np.abs(
            np.load(OUT / 'PRODUCTION-Q-E.npy', mmap_mode='r')[:, 768:] -
            (0.5 * np.load(OUT / 'POOL-FACT.npy', mmap_mode='r') +
             0.5 * np.load(OUT / 'POOL-CLOSURE.npy', mmap_mode='r'))))),
        'production_head_and_scaler_unchanged': True,
        'protected_evaluation_opened': False})
    print('EXTRACTION_COMPLETE', n, 'unique texts', flush=True)


if __name__ == '__main__':
    main()

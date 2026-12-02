"""Frozen encoder extraction; batch identities are recorded for exact replay."""
import time

import numpy as np
import torch

from common import *


def check_design():
    design = read(OUT / 'DESIGN-FREEZE.json')
    for name, digest in design['implementation_sha256'].items():
        assert sha(HERE / name) == digest, ('source changed after freeze', name)
    for name, digest in design['inputs_sha256'].items():
        assert sha(OUT / name) == digest
    return design


def span_mask(offsets, special, attention, spans):
    mask = np.zeros(len(offsets), dtype=bool)
    for span in spans:
        a, b = len('Observation: ') + span['start'], len('Observation: ') + span['end']
        mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
    return mask & attention & ~special


def encode(unique, samples=None):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    assert torch.cuda.is_available()
    tokenizer, encoder, loading = frozen('extract', BASE).load_model()
    assert all(not p.requires_grad for p in encoder.parameters())
    lengths = [len(tokenizer(x['text'], truncation=False)['input_ids']) for x in unique]
    assert max(lengths) <= 2048, 'truncation forbidden'
    order = sorted(range(len(unique)), key=lambda i: (lengths[i], i))
    features = np.empty((len(unique), 1536), np.float32) if samples is None else {}
    torch.cuda.reset_peak_memory_stats()
    started = time.perf_counter()
    for begin in range(0, len(order), 4):
        ids = order[begin:begin + 4]
        if samples is not None and not set(ids) & set(samples):
            continue
        batch = tokenizer([unique[i]['text'] for i in ids], padding=True,
                          truncation=False, return_offsets_mapping=True,
                          return_special_tokens_mask=True, return_tensors='pt')
        offsets = batch.pop('offset_mapping').numpy()
        special = batch.pop('special_tokens_mask').numpy().astype(bool)
        attention = batch['attention_mask'].numpy().astype(bool)
        with torch.inference_mode():
            hidden = encoder(**{k: v.to('cuda') for k, v in batch.items()}).last_hidden_state.float()
        for slot, i in enumerate(ids):
            if samples is not None and i not in samples:
                continue
            item = unique[i]
            valid = attention[slot] & ~special[slot]
            qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
            qmask = (offsets[slot, :, 1] > qstart) & valid
            assert qmask.any()
            q = hidden[slot, torch.as_tensor(qmask, device='cuda')].mean(0)
            trace = item['selection_trace']
            cmask = span_mask(offsets[slot], special[slot], attention[slot], trace['closure_spans'])
            fmask = span_mask(offsets[slot], special[slot], attention[slot], trace['candidate_fact_spans'])
            assert cmask.any()
            closure = hidden[slot, torch.as_tensor(cmask, device='cuda')].mean(0)
            if fmask.any():
                fact = hidden[slot, torch.as_tensor(fmask, device='cuda')].mean(0)
                evidence = 0.5 * fact + 0.5 * closure
            else:
                evidence = closure
            features[i] = torch.cat((q, evidence)).cpu().numpy()
        if samples is None and begin % 200 == 0:
            print('EXTRACT', begin, '/', len(order), flush=True)
    torch.cuda.synchronize()
    return features, {
        'seconds_excluding_model_load': time.perf_counter() - started,
        'peak_cuda_allocated_bytes': torch.cuda.max_memory_allocated(),
        'peak_cuda_reserved_bytes': torch.cuda.max_memory_reserved(),
        'token_length_min_max': [min(lengths), max(lengths)],
        'batch_order': order, 'batch_size': 4, 'encoder_parameters': 151032576,
        'encoder_frozen': True, 'FP32': True, 'TF32': False,
        'no_truncation': True, 'model_revision': REVISION}


def main():
    verify_inputs(full=True)
    check_design()
    assert not (OUT / 'FEATURES.npy').exists()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    features, receipt = encode(unique)
    assert np.isfinite(features).all()
    save_npy(OUT / 'FEATURES.npy', features)
    receipt['feature_sha256'] = sha(OUT / 'FEATURES.npy')
    receipt['unique_texts'] = len(unique)
    receipt['protected_evaluation_opened'] = False
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTION_COMPLETE', len(unique), receipt['seconds_excluding_model_load'], flush=True)


if __name__ == '__main__':
    main()

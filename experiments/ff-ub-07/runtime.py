"""Runnable input-only frozen compiler + UB02 inference API and JSONL CLI."""
import argparse
import json
import time

import numpy as np
import torch

from common import BASE, MODEL, OUT, REVISION, UB02, frozen, read, sha
from compiler import UnsupportedQuestion, apply_operator, compile_question


def input_text(observation_text, question_text):
    if not isinstance(observation_text, str) or not isinstance(question_text, str):
        raise TypeError('observation_text and question_text must be strings')
    parsed = compile_question(question_text)
    text = 'Observation: ' + observation_text + '\nQuestion: ' + parsed['canonical_question']
    return text, parsed


def load_engine():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    if not torch.cuda.is_available():
        raise RuntimeError('frozen UB02 inference requires CUDA')
    base_extraction = read(BASE / 'EXTRACTION.json')
    ub02_manifest = read(UB02 / 'RUN-MANIFEST.json')
    assert base_extraction['revision'] == REVISION
    assert ub02_manifest['status'] == 'COMPLETE_AND_REPLAYED'
    assert ub02_manifest['model_revision'] == REVISION
    for name, digest in base_extraction['model_files'].items():
        assert sha(MODEL / name) == digest, ('frozen encoder file hash', name)
    for name in ('tiny-head.pt', 'TRAIN-SCALER.npz'):
        assert sha(UB02 / name) == ub02_manifest['files'][name], ('frozen UB02 scoring input hash', name)
    extractor = frozen('extract', BASE)
    tok, encoder, load_info = extractor.load_model()
    fit = frozen('fit', BASE)
    head = fit.Head().to('cuda')
    payload = torch.load(UB02 / 'tiny-head.pt', map_location='cuda', weights_only=True)
    head.load_state_dict(payload['state'], strict=True)
    head.eval()
    scaler_file = np.load(UB02 / 'TRAIN-SCALER.npz')
    return {'tokenizer': tok, 'encoder': encoder, 'head': head, 'mean': scaler_file['mean'],
            'std': scaler_file['std'], 'pooling': frozen('pooling', UB02),
            'load_info': load_info, 'head_sha256': sha(UB02 / 'tiny-head.pt'),
            'scaler_sha256': sha(UB02 / 'TRAIN-SCALER.npz'), 'model_revision': REVISION}


def predict_one(engine, observation_text, question_text):
    text, parsed = input_text(observation_text, question_text)
    tok = engine['tokenizer']
    length = len(tok(text, add_special_tokens=True, truncation=False)['input_ids'])
    if length > 2048:
        raise ValueError('input exceeds frozen 2048-token limit; truncation is disabled')
    example = {'text': text, 'observation_text': observation_text,
               'question': parsed['canonical_question']}
    feature, _, q_count, lengths = engine['pooling'].encode(tok, engine['encoder'], [example])
    normalized = (feature - engine['mean']) / engine['std']
    with torch.inference_mode():
        p_positive = engine['head'](torch.as_tensor(normalized, device='cuda')).softmax(-1).cpu().numpy()[0]
    p_final = np.asarray(apply_operator(p_positive, parsed['operator_id']))
    return {'status': 'OK', 'compiled_question': parsed['canonical_question'],
            'operator_id': parsed['operator_id'], 'trace': parsed,
            'positive_probabilities': [float(x) for x in p_positive],
            'probabilities': [float(x) for x in p_final],
            'prediction': int(p_final.argmax()), 'prediction_name': ('TRUE', 'FALSE', 'UNKNOWN')[int(p_final.argmax())],
            'feature_sha256': bytes_sha(feature[0].tobytes()), 'text_sha256': bytes_sha(text.encode('utf-8')),
            'token_count': int(lengths[0]), 'question_token_count': int(q_count[0])}


def bytes_sha(data):
    import hashlib
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description='Frozen FF-UB-07 question compiler and UB02 predictor')
    parser.add_argument('--input-jsonl', required=True, help='JSONL with observation_text and question fields only')
    parser.add_argument('--output-jsonl', required=True)
    args = parser.parse_args()
    engine = load_engine()
    results = []
    with open(args.input_jsonl, encoding='utf-8') as source:
        for line_no, line in enumerate(source, 1):
            if not line.strip():
                continue
            item = json.loads(line)
            if set(item) != {'observation_text', 'question'}:
                raise ValueError(f'line {line_no}: input schema must contain only observation_text and question')
            start = time.perf_counter()
            try:
                result = predict_one(engine, item['observation_text'], item['question'])
            except UnsupportedQuestion as exc:
                result = {'status': 'UNSUPPORTED', 'error': str(exc)}
            result['line'] = line_no
            result['elapsed_seconds'] = time.perf_counter() - start
            results.append(result)
    with open(args.output_jsonl, 'x', encoding='utf-8') as target:
        for result in results:
            target.write(json.dumps(result, sort_keys=True, allow_nan=False) + '\n')
    print('INPUT_ONLY_INFERENCE_COMPLETE', len(results), 'rows', flush=True)


if __name__ == '__main__':
    main()

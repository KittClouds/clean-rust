"""Run the fixed-dose D08-B predicate-anchored development diagnostic."""
from __future__ import annotations

import os
os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')

import json
import platform
import random
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SSA = HERE.parent
D03 = SSA / 'ssa-d03'
D05 = SSA / 'ssa-d05'
for path in (HERE, SSA, D03, D05):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import torch
from transformers import AutoTokenizer
import diagnostic_d02 as d02
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from d08b_features import featurize, replace_predicate
from panel_d08b import PROTOCOL
from readouts_d05 import (FEATURE_WIDTH, fit_one_epoch, make_optimizer,
                          make_projections, new_model, pair_scores)
from prepare_d08b import (D07, D07_EXPECTED_CHECKPOINTS, LOCAL_CODE, OUT,
                          UPSTREAM, _verify_d07)

SEEDS = (101, 211)
TRAIN_UPDATES = 64
FEATURE_NAMES = ('baseline', 'role_neutral', 'predicate_anchored')


def _verify_freeze() -> dict:
    freeze_path = OUT / 'PRE-FIT-FREEZE.json'
    freeze = read(freeze_path)
    if freeze.get('status') != 'PRE_FIT_FROZEN':
        raise ValueError('D08B_PREFIT_FREEZE_STATUS')
    local = {name: sha(HERE / name) for name in LOCAL_CODE}
    upstream = {str(path.relative_to(SSA)).replace('\\', '/'): sha(path)
                for path in UPSTREAM}
    if local != freeze['local_code_sha256'] or upstream != freeze['upstream_code_sha256']:
        raise ValueError('D08B_CODE_CHANGED_AFTER_FREEZE')
    for filename, expected in freeze['panel_output_sha256'].items():
        if sha(OUT / filename) != expected:
            raise ValueError('D08B_PANEL_CHANGED_AFTER_FREEZE:' + filename)
    expected_digest = digest({'protocol': local['PROTOCOL-v01.json'],
                              'code': local, 'upstream': upstream,
                              'panel': freeze['panel_output_sha256']})
    if expected_digest != freeze['freeze_digest']:
        raise ValueError('D08B_FREEZE_DIGEST')
    _verify_d07()
    return freeze


def _extract_cache() -> dict:
    train_rows = list(lines(OUT / 'TRAIN-INPUTS.jsonl'))
    train_spans = list(lines(OUT / 'TRAIN-SPANS.jsonl'))
    eval_rows = list(lines(OUT / 'EVAL-INPUTS.jsonl'))
    eval_spans = list(lines(OUT / 'EVAL-SPANS.jsonl'))
    if not (len(train_rows) == len(train_spans) == 64 and
            len(eval_rows) == len(eval_spans) == 1280):
        raise ValueError('D08B_CACHE_INPUT_CARDINALITY')
    rows = train_rows + eval_rows
    span_map = {entry['id']: entry for entry in (*train_spans, *eval_spans)}
    tokenizer = AutoTokenizer.from_pretrained(
        d02.MODEL, local_files_only=True, trust_remote_code=True)
    records = [token_record(tokenizer, row) for row in rows]
    hidden_rows = d02.extract_features(records)
    projections = make_projections()
    all_features = {}
    for row, spans, record, hidden in zip(rows,
            [*train_spans, *eval_spans], records, hidden_rows):
        all_features[row['id']] = featurize(row, spans, record, hidden, projections)
    train_ids = [row['id'] for row in train_rows]
    eval_ids = [row['id'] for row in eval_rows]
    cache = {}
    for name in FEATURE_NAMES:
        cache['train_' + name] = torch.stack([all_features[key][name] for key in train_ids])
        cache['eval_' + name] = torch.stack([all_features[key][name] for key in eval_ids])
    for component in ('predicate', 'entity0', 'entity1'):
        cache['eval_' + component] = torch.stack([all_features[key][component]
                                                  for key in eval_ids])
    cache['train_ids'] = train_ids
    cache['eval_ids'] = eval_ids

    # The baseline transform is required to reproduce the sealed D07 TRAIN cache.
    d07_cache = torch.load(D07 / 'FEATURES.pt', map_location='cpu', weights_only=True)
    high_ids = [row['id'] for row in train_rows]
    baseline_expected = d07_cache['train_x']['high_diversity']
    baseline_actual = cache['train_baseline']
    if tuple(baseline_expected.shape) != tuple(baseline_actual.shape):
        raise ValueError('D08B_D07_BASELINE_TRAIN_SHAPE')
    max_abs = float((baseline_expected.double() - baseline_actual.double()).abs().max())
    if max_abs > 1e-8:
        raise ValueError('D08B_D07_BASELINE_RECONSTRUCTION:' + str(max_abs))
    if len(high_ids) != 64:
        raise ValueError('D08B_HIGH_DIV_IDS')
    cache['baseline_reconstruction_max_abs'] = max_abs
    cache['device'] = 'cpu'
    return cache


def _fit_one(arm: str, seed: int, train_x: torch.Tensor,
             train_y: torch.Tensor) -> dict:
    if tuple(train_x.shape) != (64, 2, FEATURE_WIDTH) or train_y.shape != (64,):
        raise ValueError('D08B_FIXED_FIT_ABI')
    model = new_model(seed)
    optimizer = make_optimizer(model)
    history = []
    ckpt_dir = OUT / 'checkpoints' / arm / f'seed-{seed}'
    ckpt_dir.mkdir(parents=True, exist_ok=False)
    model.train()
    for update in range(1, TRAIN_UPDATES + 1):
        loss = fit_one_epoch(model, optimizer, train_x, train_y)
        with torch.no_grad():
            exact = int((pair_scores(model, train_x).argmax(-1) == train_y).sum())
        record = {'update': update, 'loss': loss, 'train_exact': exact,
                  'train_support': 64}
        if update % 4 == 0:
            checkpoint = {'state_dict': {key: value.detach().cpu().clone()
                                         for key, value in model.state_dict().items()},
                          'update': update, 'seed': seed, 'arm': arm}
            path = ckpt_dir / f'update-{update:02d}.pt'
            torch.save(checkpoint, path)
            record['checkpoint_sha256'] = sha(path)
        history.append(record)
    final_path = ckpt_dir / 'SELECTED.pt'
    torch.save({'state_dict': {key: value.detach().cpu().clone()
                               for key, value in model.state_dict().items()},
                'update': TRAIN_UPDATES, 'seed': seed, 'arm': arm}, final_path)
    model.eval().requires_grad_(False)
    return {'model_id': f'{arm}-seed-{seed}', 'arm': arm, 'seed': seed,
            'updates': TRAIN_UPDATES, 'training_rows': 64,
            'parameter_count': sum(p.numel() for p in model.parameters()),
            'checkpoint': str(final_path.relative_to(OUT)).replace('\\', '/'),
            'checkpoint_sha256': sha(final_path),
            'train_exact': int((pair_scores(model, train_x).argmax(-1) == train_y).sum()),
            'history': history}


def _load_new_model(fit: dict) -> torch.nn.Linear:
    path = OUT / fit['checkpoint']
    if sha(path) != fit['checkpoint_sha256']:
        raise ValueError('D08B_FIT_CHECKPOINT_HASH')
    checkpoint = torch.load(path, map_location='cpu', weights_only=True)
    if checkpoint['update'] != TRAIN_UPDATES or checkpoint['seed'] != fit['seed'] or checkpoint['arm'] != fit['arm']:
        raise ValueError('D08B_FIT_CHECKPOINT_CONTRACT')
    model = new_model(fit['seed'])
    model.load_state_dict(checkpoint['state_dict'], strict=True)
    return model.eval().requires_grad_(False)


def _load_d07_model(seed: int) -> torch.nn.Linear:
    result = next(f for f in read(D07 / 'FIT-RESULTS.json')['fits']
                  if f['arm'] == 'high_diversity' and f['seed'] == seed)
    path = D07 / result['selected_checkpoint']
    if sha(path) != D07_EXPECTED_CHECKPOINTS[seed]:
        raise ValueError('D08B_D07_MODEL_CHECKPOINT')
    checkpoint = torch.load(path, map_location='cpu', weights_only=True)
    if checkpoint['update'] != 64 or checkpoint['seed'] != seed:
        raise ValueError('D08B_D07_MODEL_CONTRACT')
    model = new_model(seed)
    model.load_state_dict(checkpoint['state_dict'], strict=True)
    return model.eval().requires_grad_(False)


def _predict_from_cache(cache: dict, fits: list[dict]) -> list[dict]:
    eval_ids = cache['eval_ids']
    if len(eval_ids) != 1280:
        raise ValueError('D08B_EVAL_FEATURE_COUNT')
    output = []
    permutation = list(range(len(eval_ids)))
    random.Random(PROTOCOL_SEED).shuffle(permutation)
    models = []
    for seed in SEEDS:
        models.append((f'd07_frozen_seed-{seed}', _load_d07_model(seed), 'baseline'))
    for fit in fits:
        models.append((fit['model_id'], _load_new_model(fit), fit['arm']))
    for model_id, model, arm in models:
        x = cache['eval_baseline'] if arm == 'baseline' else cache['eval_' + arm]
        with torch.no_grad():
            scores = pair_scores(model, x).detach().cpu().double().tolist()
        for row_id, pair_score in zip(eval_ids, scores):
            output.append({'model_id': model_id, 'condition': arm,
                           'id': row_id, 'predicted_class': int(pair_score[0] < pair_score[1]),
                           'scores': [float(pair_score[0]), float(pair_score[1])]})
        if arm == 'predicate_anchored':
            p_vectors = cache['eval_predicate']
            for ablation, mapped in (
                    ('anchored_zero_predicate', torch.zeros_like(p_vectors)),
                    ('anchored_permuted_predicate', p_vectors[permutation])):
                ablated = torch.stack([
                    replace_predicate(cache['eval_predicate_anchored'][i], mapped[i])
                    for i in range(len(eval_ids))])
                with torch.no_grad():
                    ablated_scores = pair_scores(model, ablated).detach().cpu().double().tolist()
                for row_id, pair_score in zip(eval_ids, ablated_scores):
                    output.append({'model_id': f'{model_id}:{ablation}',
                                   'condition': ablation, 'id': row_id,
                                   'predicted_class': int(pair_score[0] < pair_score[1]),
                                   'scores': [float(pair_score[0]), float(pair_score[1])]})
    return output


def build_predictions() -> list[dict]:
    cache = torch.load(OUT / 'FEATURES.pt', map_location='cpu', weights_only=True)
    fits = read(OUT / 'FIT-RESULTS.json')['fits']
    return _predict_from_cache(cache, fits)


def main() -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if (OUT / 'STARTED.json').exists() or (OUT / 'FEATURES.pt').exists():
        raise FileExistsError('D08B_RUN_ALREADY_STARTED_PRESERVE_PARTIAL')
    freeze = _verify_freeze()
    write(OUT / 'STARTED.json', {'identity': PROTOCOL['identity'],
                                 'pre_fit_freeze_sha256': sha(OUT / 'PRE-FIT-FREEZE.json'),
                                 'started_unix': time.time(),
                                 'cuda_visible_devices': os.environ.get('CUDA_VISIBLE_DEVICES'),
                                 'cuda_initialized_before_work': torch.cuda.is_initialized()})
    cache = _extract_cache()
    torch.save(cache, OUT / 'FEATURES.pt')
    feature_receipt = {'sha256': sha(OUT / 'FEATURES.pt'),
                       'train_rows': 64, 'eval_rows': 1280,
                       'feature_width': FEATURE_WIDTH,
                       'feature_shapes': {key: list(value.shape)
                                          for key, value in cache.items()
                                          if isinstance(value, torch.Tensor)},
                       'baseline_reconstruction_max_abs': cache['baseline_reconstruction_max_abs'],
                       'encoder_revision': d02.REVISION,
                       'encoder_weights_sha256': PROTOCOL['predecessor']['encoder_weights_sha256'],
                       'device': 'cpu', 'cuda_initialized': torch.cuda.is_initialized()}
    write(OUT / 'FEATURE-RECEIPT.json', feature_receipt)
    train_targets = {r['id']: r['target_class'] for r in lines(OUT / 'TRAIN-TARGETS.jsonl')}
    if list(train_targets) != cache['train_ids']:
        raise ValueError('D08B_TRAIN_TARGET_ORDER')
    train_y = torch.tensor([train_targets[row_id] for row_id in cache['train_ids']], dtype=torch.long)
    fits = []
    for arm in ('role_neutral', 'predicate_anchored'):
        for seed in SEEDS:
            fit = _fit_one(arm, seed, cache['train_' + arm], train_y)
            fits.append(fit)
    write(OUT / 'FIT-RESULTS.json', {
        'identity': PROTOCOL['identity'], 'fits': fits,
        'matched_conditions': ['role_neutral', 'predicate_anchored'],
        'fixed_updates': TRAIN_UPDATES, 'train_rows': 64,
        'seeds': list(SEEDS), 'endpoint': 'update-64 only; no selection'})
    predictions = _predict_from_cache(cache, fits)
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    pred_receipt = {'identity': PROTOCOL['identity'],
                    'predictions_sha256': sha(OUT / 'PREDICTIONS.jsonl'),
                    'prediction_rows': len(predictions),
                    'models': sorted({r['model_id'] for r in predictions}),
                    'eval_input_sha256': sha(OUT / 'EVAL-INPUTS.jsonl'),
                    'targets_opened': False}
    write(OUT / 'PREDICTION-COMMITMENT.json', pred_receipt)

    replay = subprocess.run([sys.executable, str(HERE / 'replay_d08b.py')],
                            check=False, capture_output=True, text=True,
                            env=os.environ.copy())
    if replay.returncode != 0:
        raise RuntimeError('D08B_FRESH_PROCESS_REPLAY_FAILED:' + replay.stderr[-2000:])
    # Score-side target access begins only after a fixed prediction commitment
    # and fresh-process output replay.
    if sha(OUT / 'PREDICTIONS.jsonl') != pred_receipt['predictions_sha256']:
        raise ValueError('D08B_PREDICTION_COMMITMENT_CHANGED')
    from score_d08b import score_predictions
    score = score_predictions(OUT)
    write(OUT / 'SCORED-RESULTS.json', score)
    write(OUT / 'FINISHED.json', {
        'identity': PROTOCOL['identity'], 'status': 'DEVELOPMENT_DIAGNOSTIC_COMPLETE',
        'pre_fit_freeze_sha256': sha(OUT / 'PRE-FIT-FREEZE.json'),
        'feature_sha256': sha(OUT / 'FEATURES.pt'),
        'prediction_sha256': sha(OUT / 'PREDICTIONS.jsonl'),
        'replay_sha256': sha(OUT / 'REPLAY.json'),
        'scored_results_sha256': sha(OUT / 'SCORED-RESULTS.json'),
        'elapsed_seconds': time.perf_counter() - started,
        'cuda_initialized': torch.cuda.is_initialized(),
        'targets_read_after_prediction_commitment': True,
        'pre_fit_freeze_digest': freeze['freeze_digest']})
    hashes = {}
    for path in sorted(OUT.rglob('*')):
        if path.is_file() and path.name != 'FINAL-RECEIPT.json':
            hashes[path.relative_to(OUT).as_posix()] = sha(path)
    final = {'identity': PROTOCOL['identity'], 'status': 'COMPLETE_DEVELOPMENT_ONLY',
             'output_hashes': hashes, 'interpretation_boundary':
             PROTOCOL['interpretation_boundary']}
    write(OUT / 'FINAL-RECEIPT.json', final)
    print(json.dumps({'status': final['status'], 'output': str(OUT),
                      'elapsed_seconds': time.perf_counter() - started,
                      'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json'),
                      'results': score['primary_summary']}, indent=2))


PROTOCOL_SEED = 20261018

if __name__ == '__main__':
    main()

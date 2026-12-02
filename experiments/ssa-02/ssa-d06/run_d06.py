"""Matched support-ladder fits and fresh-process replay for SSA-D06."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')
sys.dont_write_bytecode = True

import torch

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
D05 = SSA / 'ssa-d05'
D05_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
OUT = Path('C:/phoenix-target-overgraph/ssa-d06-supervision-support-20261018-v01')
for path in (HERE, SSA, D05, SSA / 'ssa-d03', SSA / 'ssa-d04'):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import diagnostic_d02 as d02
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from data_d06 import PROTOCOL, build_final_panels, build_training_specs
from readouts_d05 import (FEATURE_WIDTH, fit_one_epoch, make_optimizer, make_projections,
                          new_model, ordered_pair_features, pair_scores, text_context)

CODE_PATHS = (HERE / 'PROTOCOL-v01.json', HERE / 'data_d06.py', HERE / 'run_d06.py', HERE / 'test_data_d06.py')
UPSTREAM_PATHS = (SSA / 'common.py', SSA / 'diagnostic_d02.py', SSA / 'dag_readout_v04.py',
                  D05 / 'readouts_d05.py')
SEEDS = (101, 211)
SUPPORTS = (8, 32, 64)
ARMS = ('control', 'binding_lesson')


def _verify_d05() -> tuple[dict, dict, dict]:
    final_path = D05_OUT / 'FINAL-RECEIPT.json'
    expected = PROTOCOL['predecessor']['final_receipt_sha256']
    if sha(final_path) != expected:
        raise ValueError('D06_D05_FINAL_RECEIPT_HASH')
    final = read(final_path)
    if final.get('identity') != PROTOCOL['predecessor']['identity']:
        raise ValueError('D06_D05_IDENTITY')
    for relative, expected_hash in final['output_hashes'].items():
        if sha(D05_OUT / relative) != expected_hash:
            raise ValueError('D06_D05_MEMBER_HASH:' + relative)
    if read(D05_OUT / 'FINISHED.json').get('final_receipt_sha256') != expected:
        raise ValueError('D06_D05_FINISHED_HASH')
    d05_protocol = read(D05_OUT / 'PROTOCOL.json')
    if d05_protocol['protocol']['predecessors']['frozen_encoder_weights_sha256'] != PROTOCOL['predecessor']['encoder_weights_sha256']:
        raise ValueError('D06_ENCODER_HASH_CONTRACT')
    results = read(D05_OUT / 'RESULTS.json')
    return final, d05_protocol, results


def _train_specs() -> tuple[list[dict], dict]:
    source = list(lines(D05_OUT / 'TRAINING-EXAMPLES.jsonl'))
    return build_training_specs(source)


def _validate_name_and_frame_partitions(training: list[dict], eval_rows: list[dict]) -> dict:
    train_names = {e['name'].casefold() for item in training if 'input' in item
                   for e in item['input']['entities']}
    eval_names = {e['name'].casefold() for row in eval_rows for e in row['entities']}
    if train_names & eval_names:
        raise ValueError('D06_TRAIN_FINAL_NAME_OVERLAP')
    d02_names = {e['name'].casefold() for row in lines(d02.CORPUS / 'INPUTS.jsonl')
                 for e in row['entities']}
    d05_names = {e['name'].casefold() for row in lines(D05_OUT / 'INPUTS.jsonl')
                 for e in row['entities']}
    if eval_names & d02_names or eval_names & d05_names:
        raise ValueError('D06_FINAL_NAME_OVERLAP_ANCESTOR')
    if train_names & d02_names or train_names & d05_names:
        raise ValueError('D06_SYNTHETIC_TRAIN_NAME_OVERLAP_ANCESTOR')
    if any('confidence' in row.get('text', '').casefold() or
           'confidence' in row.get('input', {}).get('text', '').casefold()
           for row in training):
        raise ValueError('D06_LEXICAL_HOLDOUT_IN_TRAIN')
    train_frames = {item.get('construction') for item in training if item.get('construction')}
    if train_frames & {'construction_held_out', 'lexical_family_held_out'}:
        raise ValueError('D06_FINAL_FRAME_LEAKAGE')
    return {'training_synthetic_names': len(train_names), 'final_audit_names': len(eval_names),
            'training_final_name_overlap': [], 'final_D02_name_overlap': [],
            'final_D05_panel_name_overlap': [], 'training_frame_families': sorted(train_frames)}


def _feature_key(text: str, name_a: str, name_b: str) -> str:
    return text + '\0' + name_a.casefold() + '\0' + name_b.casefold()


def _new_feature_records(training: list[dict], eval_rows: list[dict]) -> tuple[list[dict], dict[str, str], dict[str, str]]:
    by_key: dict[str, dict] = {}
    train_ids: dict[str, str] = {}
    eval_ids: dict[str, str] = {}
    candidates = [row for row in training if 'input' in row]
    for row in candidates:
        inp = row['input']; a, b = (e['name'] for e in inp['entities'])
        key = _feature_key(inp['text'], a, b)
        if key not in by_key:
            by_key[key] = inp
        train_ids[row['id']] = key
    for row in eval_rows:
        a, b = (e['name'] for e in row['entities'])
        key = _feature_key(row['text'], a, b)
        if key not in by_key:
            by_key[key] = row
        eval_ids[row['id']] = key
    unique = []
    for index, (key, row) in enumerate(by_key.items()):
        unique.append(dict(row, id=f'd06-feature-{index:04d}'))
    return unique, train_ids, eval_ids


def _extract_new_features(rows: list[dict]) -> dict[str, torch.Tensor]:
    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(d02.MODEL, local_files_only=True,
                                              trust_remote_code=True)
    records = [token_record(tokenizer, row) for row in rows]
    hidden_rows = d02.extract_features(records)
    projections = make_projections()
    out = {}
    for hidden, record in zip(hidden_rows, records):
        row = record['row']; entities = row['entities']
        key = _feature_key(row['text'], entities[0]['name'], entities[1]['name'])
        out[key] = ordered_pair_features(text_context(hidden, record), hidden, record, projections)
    return out


def _read_selection_cache() -> tuple[torch.Tensor, torch.Tensor, list[dict]]:
    cache = torch.load(D05_OUT / 'PAIR-FEATURES.pt', map_location='cpu', weights_only=True)
    features = torch.stack([row['features'] for row in cache['train_val']])
    targets = torch.zeros(len(features), dtype=torch.long)
    index = list(lines(D05_OUT / 'TRAIN-VAL-INDEX.jsonl'))
    if len(features) != 18 or len(index) != 18 or len({row['family'] for row in index}) != 3:
        raise ValueError('D06_SELECTION_SUPPORT')
    return features, targets, index


def _fit(support: int, arm: str, seed: int, train_rows: list[dict],
         generated: dict[str, torch.Tensor], selection_x: torch.Tensor,
         selection_y: torch.Tensor) -> tuple[dict, list[dict]]:
    d05_cache = torch.load(D05_OUT / 'PAIR-FEATURES.pt', map_location='cpu', weights_only=True)
    anchor = [row for row in d05_cache['train'] if row['arm'] == arm]
    if len(anchor) != 32:
        raise ValueError('D06_ANCHOR_CACHE_COUNT:' + arm)
    x_parts = [torch.stack([row['features'] for row in anchor])]
    y_parts = [torch.tensor([row['target_class'] for row in anchor], dtype=torch.long)]
    if support > 8:
        extras = [row for row in train_rows if row['support'] == support
                  and row['arm'] == arm and row['source_id'].startswith(('support32-', 'support64-'))]
        if len(extras) != (support - 8) * 4:
            raise ValueError('D06_EXTRA_TRAINING_COUNT')
        x_parts.append(torch.stack([generated[_feature_key(row['text'],
            row['input']['entities'][0]['name'], row['input']['entities'][1]['name'])]
            for row in extras]))
        y_parts.append(torch.tensor([row['target_class'] for row in extras], dtype=torch.long))
    train_x, train_y = torch.cat(x_parts), torch.cat(y_parts)
    if train_x.shape != (support * 4, 2, FEATURE_WIDTH):
        raise ValueError('D06_FIT_TENSOR_SHAPE')
    model = new_model(seed)
    optimizer = make_optimizer(model)
    history, best = [], None
    checkpoint_root = OUT / 'checkpoints' / f'support-{support:02d}' / f'{arm}-seed-{seed}'
    checkpoint_root.mkdir(parents=True, exist_ok=False)
    for epoch in range(1, 65):
        loss = fit_one_epoch(model, optimizer, train_x, train_y)
        train_exact = int((pair_scores(model, train_x).argmax(-1) == train_y).sum())
        if epoch % 4:
            history.append({'epoch': epoch, 'loss': loss, 'train_exact': train_exact})
            continue
        with torch.no_grad():
            selection_exact = int((pair_scores(model, selection_x).argmax(-1) == selection_y).sum())
        checkpoint = {'state_dict': {k: v.detach().cpu().clone()
            for k, v in model.state_dict().items()}, 'epoch': epoch,
            'selection_exact': selection_exact, 'selection_support': len(selection_y)}
        path = checkpoint_root / f'epoch-{epoch:02d}.pt'
        torch.save(checkpoint, path)
        record = {'epoch': epoch, 'loss': loss, 'train_exact': train_exact,
            'train_support': len(train_y), 'selection_exact': selection_exact,
            'selection_support': len(selection_y), 'checkpoint_sha256': sha(path)}
        history.append(record)
        if best is None or selection_exact > best['selection_exact']:
            best = dict(checkpoint, path=path)
    if best is None:
        raise ValueError('D06_NO_CHECKPOINT')
    best_path = checkpoint_root / 'BEST.pt'
    torch.save({key: best[key] for key in ('state_dict', 'epoch', 'selection_exact', 'selection_support')}, best_path)
    fit_id = f'support-{support:02d}-{arm}-seed-{seed}'
    receipt = {'fit_id': fit_id, 'support_examples': support, 'source_family_count':
        6 if support == 8 else 12 if support == 32 else 20,
        'construction_family_count': 1 if support == 8 else 7 if support == 32 else 15,
        'arm': arm, 'seed': seed, 'selected_epoch': best['epoch'],
        'selection_exact': best['selection_exact'], 'selection_support': best['selection_support'],
        'train_exact_at_selected': int((pair_scores(model, train_x).argmax(-1) == train_y).sum()),
        'train_support': int(train_y.numel()), 'parameter_count': sum(p.numel() for p in model.parameters()),
        'updates': 64, 'checkpoint_dir': str(checkpoint_root.relative_to(OUT)).replace('\\', '/'),
        'best_checkpoint': str(best_path.relative_to(OUT)).replace('\\', '/'),
        'best_checkpoint_sha256': sha(best_path), 'history': history}
    model.load_state_dict(best['state_dict'], strict=True)
    return {'model': model, 'receipt': receipt}, history


def _load_model(checkpoint_path: Path, seed: int) -> torch.nn.Linear:
    model = new_model(seed)
    checkpoint = torch.load(checkpoint_path, map_location='cpu', weights_only=True)
    model.load_state_dict(checkpoint['state_dict'], strict=True)
    model.eval().requires_grad_(False)
    return model


def _all_predictions(features: torch.Tensor, rows: list[dict], targets: list[dict],
                     fit_receipts: list[dict]) -> list[dict]:
    output = []
    target_by_id = {item['id']: item for item in targets}
    models = []
    for fit in fit_receipts:
        models.append((fit['fit_id'], fit['seed'], OUT / fit['best_checkpoint']))
    d05_final, _, _ = _verify_d05()
    for model_id in ('control-seed-101', 'control-seed-211',
                     'binding_lesson-seed-101', 'binding_lesson-seed-211'):
        models.append(('D05-' + model_id, int(model_id.rsplit('-', 1)[-1]),
                       D05_OUT / 'checkpoints' / model_id / 'BEST.pt'))
    for model_id, seed, checkpoint_path in models:
        model = _load_model(checkpoint_path, seed)
        scores = pair_scores(model, features).detach().cpu().double()
        for row, score in zip(rows, scores.tolist()):
            choice = int(score.index(max(score)))
            agent, recipient = (('agent-a', 'agent-b') if choice == 0 else ('agent-b', 'agent-a'))
            target = target_by_id[row['id']]
            output.append({'model_id': model_id, 'id': row['id'], 'choice': choice,
                'predicted': {'relation': 'TRUSTS', 'arguments': {'agent': agent, 'recipient': recipient}},
                'expected': {'relation': target['relation'], 'arguments': target['arguments']},
                'stratum': target['stratum'], 'voice': target['voice'],
                'direction': target['direction'], 'scores': [float(x) for x in score]})
    return output


def _score(predictions: list[dict], targets: list[dict]) -> dict:
    target_by_id = {row['id']: row for row in targets}
    by_model: dict[str, list[dict]] = defaultdict(list)
    for row in predictions:
        by_model[row['model_id']].append(row)
    metrics = {}
    for model_id, model_rows in sorted(by_model.items()):
        pred = {row['id']: row for row in model_rows}
        exact = {item_id: pred[item_id]['predicted']['arguments'] == target['arguments']
                 for item_id, target in target_by_id.items()}
        metrics[model_id] = {}
        for stratum in ('construction_held_out', 'lexical_family_held_out'):
            local = [target for target in targets if target['stratum'] == stratum]
            squares: dict[str, list[dict]] = defaultdict(list)
            for target in local:
                squares[target['square_id']].append(target)
            voice_pairs = []
            reversal_pairs = []
            for cells in squares.values():
                by_key = {(cell['voice'], cell['direction']): cell for cell in cells}
                for direction in (0, 1):
                    a = by_key['active', direction]; p = by_key['passive', direction]
                    voice_pairs.append(exact[a['id']] and exact[p['id']] and
                        pred[a['id']]['predicted']['arguments'] == pred[p['id']]['predicted']['arguments'])
                for voice in ('active', 'passive'):
                    reversal_pairs.append(all(exact[by_key[voice, direction]['id']] for direction in (0, 1)))
            correct = sum(exact[row['id']] for row in local)
            metrics[model_id][stratum] = {
                'rows': len(local), 'row_exact': correct, 'row_accuracy': correct / len(local),
                'active_exact': sum(exact[r['id']] for r in local if r['voice'] == 'active'),
                'passive_exact': sum(exact[r['id']] for r in local if r['voice'] == 'passive'),
                'voice_equivalence_pairs_exact': sum(voice_pairs), 'voice_pair_support': len(voice_pairs),
                'reversal_pairs_exact': sum(reversal_pairs), 'reversal_pair_support': len(reversal_pairs),
                'complete_squares_exact': sum(len(cells) == 4 and all(exact[c['id']] for c in cells)
                                               for cells in squares.values()),
                'square_support': len(squares),
            }
        metrics[model_id]['combined'] = {
            'rows': 64, 'row_exact': sum(exact.values()), 'row_accuracy': sum(exact.values()) / 64,
            'complete_squares_exact': sum(v['complete_squares_exact'] for k, v in metrics[model_id].items()
                                          if k != 'combined'), 'square_support': 16,
        }
    return metrics


def _runtime_code_hashes() -> tuple[dict, dict]:
    return (
        {str(path.relative_to(HERE)).replace('\\', '/'): sha(path) for path in CODE_PATHS},
        {str(path.relative_to(SSA)).replace('\\', '/'): sha(path) for path in UPSTREAM_PATHS},
    )


def _replay() -> None:
    if (OUT / 'FINAL-RECEIPT.json').exists():
        raise ValueError('D06_REPLAY_AFTER_FINALIZATION')
    frozen = read(OUT / 'FROZEN-IMPLEMENTATION.json')
    code_hashes, upstream_hashes = _runtime_code_hashes()
    if code_hashes != frozen['code_sha256'] or upstream_hashes != frozen['upstream_code_sha256']:
        raise ValueError('D06_REPLAY_SOURCE_HASH')
    d05_final, _, _ = _verify_d05()
    if sha(D05_OUT / 'PAIR-FEATURES.pt') != frozen['selection_cache_sha256']:
        raise ValueError('D06_REPLAY_SELECTION_CACHE')
    cache = torch.load(OUT / 'FEATURES.pt', map_location='cpu', weights_only=True)
    rows = list(lines(OUT / 'INPUTS.jsonl'))
    targets = read(OUT / 'TARGETS.json')['items']
    fits = read(OUT / 'FIT-RESULTS.json')['fits']
    selection_x, selection_y = cache['selection_x'], cache['selection_y']
    regenerated = _all_predictions(cache['final_x'], rows, targets, fits)
    if digest(regenerated) != digest(read(OUT / 'PREDICTIONS.json')['items']):
        raise ValueError('D06_REPLAY_PREDICTIONS')
    replay_metrics = _score(regenerated, targets)
    if digest(replay_metrics) != digest(read(OUT / 'RESULTS.json')['metrics']):
        raise ValueError('D06_REPLAY_SCORER')
    best_replay = {}
    for fit in fits:
        candidates = []
        for item in fit['history']:
            if item['epoch'] % 4 == 0:
                path = OUT / fit['checkpoint_dir'] / f"epoch-{item['epoch']:02d}.pt"
                model = _load_model(path, fit['seed'])
                exact = int((pair_scores(model, selection_x).argmax(-1) == selection_y).sum())
                if exact != item['selection_exact']:
                    raise ValueError('D06_REPLAY_SELECTION_SCORE')
                candidates.append((exact, item['epoch']))
        selected = min(((-score, epoch) for score, epoch in candidates))[1]
        if selected != fit['selected_epoch']:
            raise ValueError('D06_REPLAY_SELECTION_RULE')
        best_replay[fit['fit_id']] = {'selected_epoch': selected, 'selection_exact': -min(
            (-score, epoch) for score, epoch in candidates)[0]}
    replay = {'status': 'PASS', 'pid': os.getpid(), 'fresh_process': True,
        'feature_cache_sha256': sha(OUT / 'FEATURES.pt'), 'prediction_digest': digest(regenerated),
        'scorer_digest': digest(replay_metrics), 'checkpoint_selection_replayed': True,
        'selected_checkpoints': best_replay, 'D05_final_receipt_sha256': sha(D05_OUT / 'FINAL-RECEIPT.json')}
    write(OUT / 'REPLAY.json', replay)


def _run() -> None:
    started = time.perf_counter()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if OUT.exists():
        raise FileExistsError('D06_OUTPUT_EXISTS_PRESERVE_AND_VERSION')
    d05_final, d05_protocol, d05_results = _verify_d05()
    training, support_receipt = _train_specs()
    eval_rows, eval_targets = build_final_panels()
    name_receipt = _validate_name_and_frame_partitions(training, eval_rows)
    train_inputs, train_ids, eval_ids = _new_feature_records(training, eval_rows)
    selection_x, selection_y, selection_index = _read_selection_cache()
    train_families = {row['source_family'] for row in training
                      if row['support'] == 8 and row['arm'] == 'binding_lesson'}
    selection_families = {row['family'] for row in selection_index}
    if train_families & selection_families:
        raise ValueError('D06_TRAIN_SELECTION_FAMILY_OVERLAP')
    code_hashes, upstream_hashes = _runtime_code_hashes()
    frozen = {
        'identity': PROTOCOL['identity'], 'status': 'FROZEN_BEFORE_FEATURE_EXTRACTION_AND_FIT',
        'protocol_sha256': sha(HERE / 'PROTOCOL-v01.json'), 'code_sha256': code_hashes,
        'upstream_code_sha256': upstream_hashes,
        'D05_final_receipt_sha256': sha(D05_OUT / 'FINAL-RECEIPT.json'),
        'D05_pair_feature_cache_sha256': sha(D05_OUT / 'PAIR-FEATURES.pt'),
        'selection_cache_sha256': sha(D05_OUT / 'PAIR-FEATURES.pt'),
        'encoder_revision': d05_protocol['protocol']['predecessors']['frozen_encoder_revision'],
        'encoder_weights_sha256': d05_protocol['protocol']['predecessors']['frozen_encoder_weights_sha256'],
        'support': support_receipt, 'name_and_frame_partition': name_receipt,
        'training_inputs_sha256': digest([row for row in training if 'input' in row]),
        'training_example_labels_sha256': digest([{k: row[k] for k in ('id', 'support', 'arm', 'source_id',
            'source_family', 'construction', 'form', 'direction', 'target_class') if k in row}
            for row in training]),
        'final_inputs_sha256': digest(eval_rows), 'final_targets_sha256': digest(eval_targets),
        'selection_rows': len(selection_y), 'selection_families': 3,
        'selection_target_order': 'Correct gold roles are ordered first in the sealed D05 TRAIN_VAL feature cache; all labels are class 0.',
        'optimizer_updates_per_fit': 64, 'device': 'cpu', 'cuda_visible_devices': '',
        'torch_version': torch.__version__,
    }
    OUT.mkdir(parents=True, exist_ok=False)
    (OUT / 'checkpoints').mkdir()
    write(OUT / 'PROTOCOL.json', PROTOCOL)
    write(OUT / 'FROZEN-IMPLEMENTATION.json', frozen)
    write(OUT / 'STARTED.json', {'status': 'FROZEN_BEFORE_FEATURE_EXTRACTION_AND_FIT',
        'frozen_sha256': sha(OUT / 'FROZEN-IMPLEMENTATION.json'),
        'started_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    jsonl(OUT / 'INPUTS.jsonl', eval_rows)
    write(OUT / 'TARGETS.json', {'status': 'LOCAL_SYNTHETIC_STIPULATED_TARGETS', 'items': eval_targets})
    jsonl(OUT / 'TRAINING-EXAMPLES.jsonl', [dict((k, row[k]) for k in (
        'id', 'support', 'arm', 'source_id', 'source_family', 'construction', 'form',
        'direction', 'target_class') if k in row) for row in training])
    jsonl(OUT / 'TRAINING-INPUTS.jsonl', [row for row in training if 'input' in row])
    jsonl(OUT / 'SELECTION-INDEX.jsonl', selection_index)
    if _runtime_code_hashes() != (frozen['code_sha256'], frozen['upstream_code_sha256']):
        raise ValueError('D06_CODE_CHANGED_AFTER_FREEZE')

    generated_features = _extract_new_features(train_inputs)
    train_feature_by_id = {row_id: generated_features[key] for row_id, key in train_ids.items()}
    eval_feature_by_id = {row_id: generated_features[key] for row_id, key in eval_ids.items()}
    final_x = torch.stack([eval_feature_by_id[row['id']] for row in eval_rows])
    selection_features = torch.stack([row['features'] for row in torch.load(
        D05_OUT / 'PAIR-FEATURES.pt', map_location='cpu', weights_only=True)['train_val']])
    torch.save({'generated': generated_features, 'train_feature_by_id': train_feature_by_id,
        'final_x': final_x, 'selection_x': selection_features, 'selection_y': selection_y},
        OUT / 'FEATURES.pt')
    write(OUT / 'FEATURE-RECEIPT.json', {'sha256': sha(OUT / 'FEATURES.pt'),
        'generated_input_rows': len(train_inputs), 'generated_feature_keys': len(generated_features),
        'final_rows': len(eval_rows), 'final_shape': list(final_x.shape),
        'encoder_revision': frozen['encoder_revision'], 'device': 'cpu',
        'cuda_initialized': torch.cuda.is_initialized(), 'selection_rows': len(selection_y)})

    fits = []
    for support in SUPPORTS:
        for arm in ARMS:
            for seed in SEEDS:
                trained, _ = _fit(support, arm, seed, training, generated_features,
                                  selection_features, selection_y)
                fits.append(trained['receipt'])
    write(OUT / 'FIT-RESULTS.json', {'support': support_receipt, 'fits': fits,
        'matched_arm_conditions': True, 'maximum_updates_per_fit': 64,
        'selection_cache_sha256': frozen['selection_cache_sha256']})
    predictions = _all_predictions(final_x, eval_rows, eval_targets, fits)
    write(OUT / 'PREDICTIONS.json', {'status': 'COMMITTED_BEFORE_FINAL_AUDIT_SCORING',
                                      'items': predictions})
    metrics = _score(predictions, eval_targets)
    write(OUT / 'RESULTS.json', {'identity': PROTOCOL['identity'], 'metrics': metrics,
        'training_support': support_receipt, 'historical_D05': d05_results['arm_summary'],
        'scope_note': 'Development synthetic transfer only; construction/lexical stipulations were not independently adjudicated.'})
    report = _render_report(metrics, fits, support_receipt)
    (OUT / 'REPORT.md').write_text(report, encoding='utf-8', newline='\n')
    env = dict(os.environ); env['CUDA_VISIBLE_DEVICES'] = ''
    proc = subprocess.run([sys.executable, str(Path(__file__).resolve()), '--replay'],
                          env=env, check=False, capture_output=True, text=True)
    if proc.returncode:
        raise RuntimeError('D06_REPLAY_FAILED:' + proc.stderr[-1500:])
    artifact_paths = sorted(path for path in OUT.rglob('*') if path.is_file() and
                            path.name not in {'RECEIPT.json', 'FINAL-RECEIPT.json', 'FINISHED.json'})
    output_hashes = {str(path.relative_to(OUT)).replace('\\', '/'): sha(path)
                     for path in artifact_paths}
    write(OUT / 'RECEIPT.json', {'identity': PROTOCOL['identity'],
        'status': 'COMPLETE_BOUNDED_DEVELOPMENT_DIAGNOSTIC', 'output_hashes': output_hashes,
        'D05_final_receipt_sha256': sha(D05_OUT / 'FINAL-RECEIPT.json'),
        'elapsed_seconds': time.perf_counter() - started})
    receipt_hash = sha(OUT / 'RECEIPT.json')
    write(OUT / 'FINAL-RECEIPT.json', {'identity': PROTOCOL['identity'],
        'status': 'SEALED_DEVELOPMENT_DIAGNOSTIC', 'receipt_sha256': receipt_hash,
        'output_hashes': {'RECEIPT.json': receipt_hash, **output_hashes},
        'replay_sha256': sha(OUT / 'REPLAY.json')})
    write(OUT / 'FINISHED.json', {'status': 'FINISHED',
        'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json'),
        'results_sha256': sha(OUT / 'RESULTS.json'),
        'finished_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    print(json.dumps({'metrics': metrics, 'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json')},
                     sort_keys=True))


def _render_report(metrics: dict, fits: list[dict], support: dict) -> str:
    lines_out = [
        '# SSA-D06 · Supervision Support', '',
        '## Verdict boundary', '',
        'This is a bounded synthetic development experiment. It tests a nested support package, where source-example count and construction-family diversity rise together. It does not isolate quantity from diversity, qualify natural-language transfer, or establish semantic equivalence independently.', '',
        '## Complete-square results', '',
        '| support | arm | seed | construction held-out | lexical-family held-out |',
        '|---:|---|---:|---:|---:|',
    ]
    for fit in fits:
        metric = metrics[fit['fit_id']]
        lines_out.append(f"| {fit['support_examples']} | {fit['arm']} | {fit['seed']} | "
            f"{metric['construction_held_out']['complete_squares_exact']}/8 | "
            f"{metric['lexical_family_held_out']['complete_squares_exact']}/8 |")
    lines_out.extend(['', '## Support and controls', '',
        'Each support-example contributes four presentations per arm. Control receives active forward/reversed examples twice; binding lesson receives active/passive forward/reversed. Both arms are matched in examples, seeds, 641-parameter head, optimizer, 64 full-batch updates, and selection.', '',
        '| support examples | source families | construction families | presentations / arm |',
        '|---:|---:|---:|---:|'])
    for count in (8, 32, 64):
        item = support['levels'][str(count)]
        lines_out.append(f"| {count} | {item['source_family_count']} | {item['construction_family_count']} | {count*4} |")
    lines_out.extend(['', 'Selection used only the existing 18-row, three-family D02 TRAIN_VAL cache, not either final audit stratum. Every per-seed final metric is descriptive; duplicated seed evaluations are not independent observations.', '',
        '## Interpretation', '',
        'A rise with support would show that this particular frozen-feature readout benefits from the nested synthetic teaching package. It would not separate row quantity from construction diversity, prove broad linguistic competence, or grant operational authority. Flat held-out transfer despite improved selection/training fit would be evidence against this curriculum alone, not proof that the backbone lacks binding information.', '',
        'All targets are local stipulations. No D04/D05 evaluation rows, SSA-02 qualification material, or protected evaluation content were used for fitting or selection.', ''])
    return '\n'.join(lines_out)


def main() -> None:
    torch.set_num_threads(1)
    if '--replay' in sys.argv:
        _replay()
    else:
        _run()


if __name__ == '__main__':
    main()

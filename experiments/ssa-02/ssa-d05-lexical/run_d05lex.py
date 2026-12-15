"""Frozen D05 lexical-family probe, prediction replay, and receipt generation."""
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
for path in (HERE, SSA, D05, SSA / 'ssa-d03', SSA / 'ssa-d04'):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import diagnostic_d02 as d02
from common import digest, jsonl, lines, read, sha, write
from dag_readout_v04 import token_record
from panel_d05lex import PROTOCOL, build_panel
from readouts_d05 import make_projections, ordered_pair_features, pair_scores, text_context, new_model

OUT = Path('C:/phoenix-target-overgraph/ssa-d05-lexical-20261018-v01')
D05_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
PROTOCOL_PATH = HERE / 'PROTOCOL-v01.json'
CODE_PATHS = (HERE / 'PROTOCOL-v01.json', HERE / 'panel_d05lex.py', HERE / 'run_d05lex.py')
TEST_PATH = HERE / 'test_d05lex.py'
UPSTREAM_PATHS = (
    SSA / 'common.py', SSA / 'diagnostic_d02.py', SSA / 'dag_readout_v04.py',
    D05 / 'readouts_d05.py',
)


def _verify_d05() -> tuple[dict, dict]:
    final_path = D05_OUT / 'FINAL-RECEIPT.json'
    expected = PROTOCOL['predecessor']['final_receipt_sha256']
    if sha(final_path) != expected:
        raise ValueError('D05LEX_D05_FINAL_RECEIPT_HASH')
    final = read(final_path)
    if final.get('identity') != 'SSA-D05-BINDING-LESSON-v01':
        raise ValueError('D05LEX_D05_IDENTITY')
    for rel, member_sha in final['output_hashes'].items():
        if rel != 'FINAL-RECEIPT.json' and sha(D05_OUT / rel) != member_sha:
            raise ValueError('D05LEX_D05_MEMBER_HASH:' + rel)
    if read(D05_OUT / 'FINISHED.json').get('final_receipt_sha256') != expected:
        raise ValueError('D05LEX_D05_FINISHED_MISMATCH')
    results = read(D05_OUT / 'RESULTS.json')
    if sha(D05_OUT / 'RESULTS.json') != PROTOCOL['predecessor']['results_sha256']:
        raise ValueError('D05LEX_D05_RESULTS_HASH')
    fit = read(D05_OUT / 'FIT-REPORT.json')
    return final, dict(results=results, fits=fit['fits'])


def _source_commitment(rows: list[dict], targets: list[dict], final: dict) -> dict:
    names = {entity['name'].casefold() for row in rows for entity in row['entities']}
    if len(names) != 16:
        raise ValueError('D05LEX_FRESH_NAME_DUPLICATE')
    d05_names = {entity['name'].casefold() for row in lines(D05_OUT / 'INPUTS.jsonl')
                 for entity in row['entities']}
    if names & d05_names:
        raise ValueError('D05LEX_NAME_OVERLAP_D05')
    d02_corpus = Path(d02.CORPUS)
    d02_names = {entity['name'].casefold() for row in lines(d02_corpus / 'INPUTS.jsonl')
                 for entity in row['entities']}
    if names & d02_names:
        raise ValueError('D05LEX_NAME_OVERLAP_D02')
    return {
        'identity': PROTOCOL['identity'],
        'status': 'FROZEN_BEFORE_NEW_ENCODER_INFERENCE',
        'protocol_sha256': sha(PROTOCOL_PATH),
        'code_sha256': {str(path.relative_to(HERE)).replace('\\', '/'): sha(path)
                        for path in CODE_PATHS},
        'test_sha256': sha(TEST_PATH),
        'upstream_code_sha256': {str(path.relative_to(SSA)).replace('\\', '/'): sha(path)
                                 for path in UPSTREAM_PATHS},
        'D05_final_receipt_sha256': sha(D05_OUT / 'FINAL-RECEIPT.json'),
        'D05_predictions_sha256': final['output_hashes']['PREDICTIONS.json'],
        'D05_model_hashes': {
            model_id: sha(D05_OUT / 'checkpoints' / model_id / 'BEST.pt')
            for model_id in ('control-seed-101', 'control-seed-211',
                             'binding_lesson-seed-101', 'binding_lesson-seed-211')
        },
        'inputs_sha256': digest(rows),
        'targets_sha256': digest(targets),
        'rows': len(rows), 'squares': len({target['square_id'] for target in targets}),
        'fresh_name_count': len(names), 'overlap_D05_names': [], 'overlap_D02_names': [],
        'semantic_status': 'LOCAL_SYNTHETIC_STIPULATION_ONLY',
    }


def _extract_features(rows: list[dict]) -> torch.Tensor:
    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(d02.MODEL, local_files_only=True,
                                              trust_remote_code=True)
    records = [token_record(tokenizer, row) for row in rows]
    hidden_rows = d02.extract_features(records)
    projections = make_projections()
    features = [ordered_pair_features(text_context(hidden, record), hidden, record, projections)
                for hidden, record in zip(hidden_rows, records)]
    return torch.stack(features)


def _load_model(model_id: str) -> torch.nn.Linear:
    model = new_model(101 if model_id.endswith('101') else 211)
    checkpoint = torch.load(D05_OUT / 'checkpoints' / model_id / 'BEST.pt',
                            map_location='cpu', weights_only=True)
    model.load_state_dict(checkpoint['state_dict'], strict=True)
    model.eval().requires_grad_(False)
    return model


def _predictions(features: torch.Tensor, rows: list[dict], targets: list[dict]) -> list[dict]:
    target_by_id = {target['id']: target for target in targets}
    output = []
    model_ids = ('control-seed-101', 'control-seed-211',
                 'binding_lesson-seed-101', 'binding_lesson-seed-211')
    for model_id in model_ids:
        model = _load_model(model_id)
        scores = pair_scores(model, features).detach().cpu().double()
        for row, score in zip(rows, scores.tolist()):
            choice = int(score.index(max(score)))
            pred_agent, pred_recipient = (('agent-a', 'agent-b') if choice == 0
                                          else ('agent-b', 'agent-a'))
            target = target_by_id[row['id']]
            output.append({
                'model_id': model_id, 'id': row['id'], 'choice': choice,
                'predicted': {'relation': 'TRUSTS', 'arguments': {
                    'agent': pred_agent, 'recipient': pred_recipient}},
                'expected': {'relation': target['relation'], 'arguments': target['arguments']},
                'scores': [float(value) for value in score],
            })
    # Simple controls infer direction only from mention order in the public string.
    for control in ('first_mention', 'last_mention'):
        for row in rows:
            found = [(row['text'].casefold().find(entity['name'].casefold()), entity['id'])
                     for entity in row['entities']]
            found.sort()
            agent_id = found[0 if control == 'first_mention' else -1][1]
            recipient_id = 'agent-b' if agent_id == 'agent-a' else 'agent-a'
            target = target_by_id[row['id']]
            output.append({
                'model_id': control, 'id': row['id'], 'choice': 0 if agent_id == 'agent-a' else 1,
                'predicted': {'relation': 'TRUSTS', 'arguments': {
                    'agent': agent_id, 'recipient': recipient_id}},
                'expected': {'relation': target['relation'], 'arguments': target['arguments']},
                'scores': None,
            })
    return output


def _score(predictions: list[dict], targets: list[dict]) -> dict:
    target_by_id = {item['id']: item for item in targets}
    rows_by_model: dict[str, list[dict]] = defaultdict(list)
    for item in predictions:
        rows_by_model[item['model_id']].append(item)
    metrics = {}
    for model_id, pred_rows in sorted(rows_by_model.items()):
        pred_by_id = {item['id']: item for item in pred_rows}
        exact = {item_id: pred_by_id[item_id]['predicted']['arguments'] == target_by_id[item_id]['arguments']
                 for item_id in target_by_id}
        squares: dict[str, list[str]] = defaultdict(list)
        equivalence: dict[tuple[str, int], list[str]] = defaultdict(list)
        reversal: dict[tuple[str, str], list[str]] = defaultdict(list)
        for target in targets:
            item_id = target['id']; square = target['square_id']
            squares[square].append(item_id)
            equivalence[(square, target['direction'])].append(item_id)
            reversal[(square, target['voice'])].append(item_id)
        voice_ok, reversal_ok = [], []
        for ids in equivalence.values():
            voice_ok.append(len(ids) == 2 and exact[ids[0]] and exact[ids[1]] and
                             pred_by_id[ids[0]]['predicted']['arguments'] ==
                             pred_by_id[ids[1]]['predicted']['arguments'])
        for ids in reversal.values():
            reversal_ok.append(len(ids) == 2 and all(exact[item_id] for item_id in ids))
        metrics[model_id] = {
            'rows': len(pred_rows), 'row_exact': sum(exact.values()),
            'row_accuracy': sum(exact.values()) / len(exact),
            'both_roles_exact': sum(exact.values()),
            'active_exact': sum(exact[t['id']] for t in targets if t['voice'] == 'active'),
            'passive_exact': sum(exact[t['id']] for t in targets if t['voice'] == 'passive'),
            'voice_equivalence_pairs_exact': sum(voice_ok),
            'voice_equivalence_pair_support': len(voice_ok),
            'reversal_pairs_exact': sum(reversal_ok),
            'reversal_pair_support': len(reversal_ok),
            'complete_squares_exact': sum(len(ids) == 4 and all(exact[i] for i in ids)
                                           for ids in squares.values()),
            'square_support': len(squares),
        }
    return metrics


def _baseline_d05(results: dict) -> dict:
    by_model = results.get('by_model', {})
    entrust = {}
    for model_id, metrics in by_model.items():
        construction = metrics.get('by_construction', {}).get('entrust_task', {})
        entrust[model_id] = {
            'rows': construction.get('rows'),
            'row_exact': construction.get('row_exact'),
            'squares': construction.get('squares'),
            'square_support': 8,
        }
    return {
        'note': 'Historical D05 entrust_task panel only; descriptive comparison, not part of lexical challenge scoring.',
        'panel_sha256': results.get('panel_support', {}).get('panel_sha256'),
        'metrics_by_model': entrust,
    }


def _replay() -> None:
    frozen = read(OUT / 'FROZEN-IMPLEMENTATION.json')
    if (OUT / 'FINAL-RECEIPT.json').exists():
        raise ValueError('D05LEX_REPLAY_AFTER_FINALIZATION')
    if {str(path.relative_to(HERE)).replace('\\', '/'): sha(path) for path in CODE_PATHS} != frozen['code_sha256']:
        raise ValueError('D05LEX_REPLAY_CODE_HASH')
    if sha(TEST_PATH) != frozen['test_sha256'] or {
            str(path.relative_to(SSA)).replace('\\', '/'): sha(path) for path in UPSTREAM_PATHS
    } != frozen['upstream_code_sha256']:
        raise ValueError('D05LEX_REPLAY_UPSTREAM_HASH')
    if sha(OUT / 'PAIR-FEATURES.pt') != read(OUT / 'FEATURE-RECEIPT.json')['sha256']:
        raise ValueError('D05LEX_REPLAY_FEATURE_HASH')
    features = torch.load(OUT / 'PAIR-FEATURES.pt', map_location='cpu', weights_only=True)
    rows = list(lines(OUT / 'INPUTS.jsonl'))
    targets = read(OUT / 'TARGETS.json')['items']
    got = _predictions(features, rows, targets)
    expected = read(OUT / 'PREDICTIONS.json')['items']
    if digest(got) != digest(expected):
        raise ValueError('D05LEX_FRESH_PROCESS_PREDICTION_MISMATCH')
    replay = {'status': 'PASS', 'pid': os.getpid(), 'input_features_sha256': sha(OUT / 'PAIR-FEATURES.pt'),
              'prediction_digest': digest(got), 'predictions_byte_digest': digest(expected),
              'fresh_process': True, 'feature_extraction_replayed': False,
              'checkpoint_manifest_digest': digest(frozen['D05_model_hashes'])}
    write(OUT / 'REPLAY.json', replay)


def _run() -> None:
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if OUT.exists():
        raise FileExistsError('D05LEX_OUTPUT_EXISTS_PRESERVE_AND_VERSION')
    d05_final, d05_bundle = _verify_d05()
    rows, targets = build_panel()
    frozen = _source_commitment(rows, targets, d05_final)
    OUT.mkdir(parents=True, exist_ok=False)
    write(OUT / 'PROTOCOL.json', PROTOCOL)
    jsonl(OUT / 'INPUTS.jsonl', rows)
    write(OUT / 'TARGETS.json', {'status': 'SYNTHETIC_STIPULATED_TARGETS', 'items': targets})
    write(OUT / 'FROZEN-IMPLEMENTATION.json', frozen)
    write(OUT / 'STARTED.json', {'status': 'FROZEN_BEFORE_INFERENCE',
        'frozen_implementation_sha256': sha(OUT / 'FROZEN-IMPLEMENTATION.json'),
        'inference_started_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    if {str(path.relative_to(HERE)).replace('\\', '/'): sha(path) for path in CODE_PATHS} != frozen['code_sha256']:
        raise ValueError('D05LEX_CODE_CHANGED_AFTER_FREEZE')
    features = _extract_features(rows)
    torch.save(features, OUT / 'PAIR-FEATURES.pt')
    write(OUT / 'FEATURE-RECEIPT.json', {'sha256': sha(OUT / 'PAIR-FEATURES.pt'),
        'shape': list(features.shape), 'dtype': str(features.dtype), 'device': 'cpu',
        'encoder_revision': PROTOCOL['predecessor']['frozen_encoder_revision'],
        'cuda_initialized': torch.cuda.is_initialized()})
    predictions = _predictions(features, rows, targets)
    write(OUT / 'PREDICTIONS.json', {'status': 'COMMITTED_BEFORE_SCORING', 'items': predictions})
    metrics = _score(predictions, targets)
    results = {'identity': PROTOCOL['identity'], 'metrics': metrics,
        'd05_historical_context': _baseline_d05(d05_bundle['results']),
        'interpretation': 'Synthetic fixed-form lexical-family diagnostic only.'}
    write(OUT / 'RESULTS.json', results)
    env = dict(os.environ); env['CUDA_VISIBLE_DEVICES'] = ''
    proc = subprocess.run([sys.executable, str(Path(__file__).resolve()), '--replay'],
                          env=env, check=False, capture_output=True, text=True)
    if proc.returncode:
        raise RuntimeError('D05LEX_REPLAY_FAILED:' + proc.stderr[-1000:])
    output_names = ('PROTOCOL.json', 'INPUTS.jsonl', 'TARGETS.json', 'FROZEN-IMPLEMENTATION.json',
        'STARTED.json', 'FEATURE-RECEIPT.json', 'PAIR-FEATURES.pt', 'PREDICTIONS.json',
        'RESULTS.json', 'REPLAY.json')
    output_hashes = {name: sha(OUT / name) for name in output_names}
    final = {'identity': PROTOCOL['identity'], 'status': 'SEALED_DEVELOPMENT_DIAGNOSTIC',
        'output_hashes': output_hashes, 'replay_status': read(OUT / 'REPLAY.json')['status'],
        'replay_pid': read(OUT / 'REPLAY.json')['pid'], 'metrics_sha256': sha(OUT / 'RESULTS.json')}
    write(OUT / 'FINAL-RECEIPT.json', final)
    write(OUT / 'FINISHED.json', {'status': 'FINISHED',
        'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json'),
        'finished_utc': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())})
    print(json.dumps({'metrics': metrics, 'final_receipt_sha256': sha(OUT / 'FINAL-RECEIPT.json')}))


if __name__ == '__main__':
    if '--replay' in sys.argv:
        _replay()
    else:
        _run()

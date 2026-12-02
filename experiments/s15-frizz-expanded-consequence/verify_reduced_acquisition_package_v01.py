"""Independent saved-output/hash seal replay; no torch, model, or bank runtime imports."""
import hashlib
import json
import math
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
REDUCED = OUT / 'reduced-campaign-v01'
CACHE = Path('D:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
PACKAGE = REDUCED / 'acquisition-package-v01'


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def allowed(path):
    path = Path(path).resolve()
    require(not any(part.lower() in ('protected', 'test-truth', 'evaluation', 'eval')
                    for part in path.parts), 'protected path denied')
    public_names = {'RELEASE-SEAL-v03.json', 'SEAL-REPLAY-v03.json', 'FRIZZ-HANDOFF-v03.json',
                    'FRIZZ-HANDOFF.md', 'TARGET-CONTRACT-vNext.json', 'TRAINING-ABI.json'}
    require(any(path.is_relative_to(root.resolve()) for root in (HERE, OUT, CACHE))
            or (path.parent == BANK and path.name in public_names), 'external path denied')
    return path


def matrix_check(matrix, results):
    rows = {row['capability']: row for row in matrix['rows']}
    require(len(rows) == 19, 'capability rows missing')
    for row in rows.values():
        require(row['downstream_impact'] == 'NOT_RUN_DEFERRED', 'decision claim invented')
    require(matrix['composite_score'] is None and not matrix['decision_quality_measured'],
            'composite or final-decision claim invented')
    for arm, key in (('tiny', 'baseline'), ('main', 'main')):
        p = results[arm]['panels']['all/paired_mean']
        for field in ('actual_facts_added', 'actual_facts_removed'):
            require(rows[field][key]['value'] == p['effects'][field]['micro']['F1'], 'effect F1 drift')
        for field in ('goal_added', 'goal_removed', 'goal_progressing'):
            require(rows[field][key]['value'] == p['goal'][field]['balanced_accuracy'], 'goal BA drift')
        for field in ('dead_end', 'policy_unreachable', 'terminal'):
            require(rows[field][key]['value'] == p['reachability'][field]['balanced_accuracy'], 'reach BA drift')
        for field, row in (('distance', 'distance overall'), ('environment_cost', 'environment_cost'),
                           ('policy_cost', 'policy_cost')):
            require(rows[row][key]['value'] == p['numeric'][field]['regression_MAE'], 'numeric MAE drift')
        for group in ('0', '1-3', '4-6', '7+'):
            row = rows['distance ' + group]
            require(row[key]['value'] == p['numeric']['distance']['regression_MAE_by_range'][group], 'range drift')
            require(row['counterfactual'][arm]['status'] == 'NOT_RECORDED_BY_DISTANCE_RANGE', 'invented CF range')
        for group in ('all', 'same_type', 'cross_type', 'WAIT_vs_progress'):
            require(rows['distance ordering ' + group][key]['value'] ==
                    p['ordering']['regression_distance'][group]['pair_accuracy'], 'ordering drift')
        cf = results[arm]['counterfactuals']['all']
        for field in ('actual_facts_added', 'actual_facts_removed', 'goal_added',
                      'goal_removed', 'goal_progressing', 'dead_end', 'policy_unreachable', 'terminal'):
            require(rows[field]['counterfactual'][arm] ==
                    cf['binary_fields'][field]['family_average_changed_direction_accuracy'], 'CF support/value drift')
    return rows


def main():
    start = time.perf_counter()
    dest = PACKAGE / 'SEAL-REPLAY-v01.json'
    require(not dest.exists(), 'preserve completed package replay')
    seal = read(PACKAGE / 'SEALED.json')
    manifest_path = PACKAGE / 'ARTIFACT-MANIFEST.json'
    require(sha(manifest_path) == seal['manifest_sha256'], 'manifest drift')
    manifest = read(manifest_path)
    canonical = json.dumps(manifest['files'], sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode()
    require(hashlib.sha256(canonical).hexdigest() == seal['file_map_sha256'] == manifest['file_map_sha256'], 'file map drift')
    verified = 0
    for path, expected in manifest['files'].items():
        require(sha(allowed(path)) == expected, 'sealed artifact drift ' + path)
        verified += 1
        if verified % 200 == 0:
            print('PACKAGE HASH REPLAY', verified, flush=True)
    require(verified == seal['members'], 'member count drift')
    metrics = read(PACKAGE / 'METRICS.json')
    for arm in ('tiny', 'main'):
        for kind, name in (('results', 'DEV-CONSEQUENCE-RESULT.json'),
                           ('replays', 'FRESH-PROCESS-REPLAY-v01.json')):
            original = read(REDUCED / 'recorder-v01' / arm / name)
            require(metrics[kind][arm] == original, 'raw result copy drift')
            require(not original['protected_evaluation_opened'], 'truth-access violation')
        score, replay = metrics['results'][arm], metrics['replays'][arm]
        require(replay['fresh_process_replay'] and replay['metric_replay_status'] == 'PASS'
                and replay['maximum_replay_absolute_error'] == 0.0, 'forward replay invalid')
        require((score['roots'], score['families'], score['final_epoch']) == (6900, 3450, 16), 'endpoint/population drift')
        require(score['checkpoint_sha256'] == sha(REDUCED / arm / 'epoch-16.pt'), 'checkpoint drift')
        for key in ('panels', 'panel_seed_family_support', 'counterfactuals', 'renderer_consistency', 'prediction_cache_bindings'):
            require(score[key] == replay[key], 'forward metric parity drift')
        p = score['panels']['all/paired_mean']
        require(p['legal_candidates'] == 22790 and p['unscored_candidates'] == 71112, 'applicability drift')
        require(p['numeric']['distance']['regression_MAE']['support'] == 21956, 'finite support drift')
        require(score['counterfactuals']['all']['binary_fields']['actual_facts_added']
                ['family_average_changed_direction_accuracy']['support'] == 24, 'effect intervention underpower lost')
        require(score['counterfactuals']['all']['binary_fields']['effects_add']
                ['changed_direction_accuracy'] == {'mean': None, 'support': 0}, 'zero-support operator claim')
    rows = matrix_check(read(PACKAGE / 'CAPABILITY-MATRIX.json'), metrics['results'])
    provenance = read(PACKAGE / 'PROVENANCE.json')
    require(provenance['release'] == read(OUT / 'PREPARATION-SPECIFICATION.json')['bank'], 'release binding drift')
    require(not provenance['readiness']['selected_action_quality_measured'] and
            provenance['disposition'] == seal['disposition'] == 'PARTIAL_CONSEQUENCE_ACQUISITION_NOT_DECISION_READY',
            'unsupported promotion')
    custody = read(PACKAGE / 'INPUT-CACHE-CUSTODY.json')
    headers = 0
    for directory, bindings in custody['folders'].items():
        require(directory in ('TRAIN', 'TRAIN-targets', 'DEV', 'DEV-targets'), 'unexpected cache split')
        roots = 42000 if directory.startswith('TRAIN') else 6900
        require(len(bindings) == math.ceil(roots / 32), 'cache header support drift')
        for name, binding in bindings.items():
            path = allowed(name)
            require(path.parent == CACHE / directory, 'cache namespace drift')
            require(sha(path.with_suffix('.json')) == binding['sidecar_sha256'] and
                    read(path.with_suffix('.json'))['sha256'] == binding['tensor_sha256'] and
                    path.stat().st_size == binding['bytes'], 'cache header identity drift')
            headers += 1
    require(not (OUT / 'ALL-TRAIN-FITS-COMPLETE.json').exists(), 'obsolete six-arm claim exists')
    report = (PACKAGE / 'REPORT.md').read_text(encoding='utf-8')
    for text in ('21.2%', '43.4%', '41.8%', '24 families', '49.9%', '50.4%', 'NOT RUN / DEFERRED'):
        require(text in report, 'material limitation omitted: ' + text)
    value = {'status': 'PASS_SEALED_ACQUISITION_HASH_AND_SAVED_METRIC_REPLAY',
             'seal_sha256': sha(PACKAGE / 'SEALED.json'), 'manifest_sha256': sha(manifest_path),
             'report_sha256': sha(PACKAGE / 'REPORT.md'), 'artifacts_fully_hashed': verified,
             'input_cache_headers_checked': headers, 'capability_rows_checked': len(rows),
             'new_model_forward_calls': 0, 'prior_forward_replay_roots_per_arm': 6900,
             'prior_forward_maximum_absolute_error': {'tiny': 0.0, 'main': 0.0},
             'all_TRAIN_tensor_bytes_rehashed_here': False,
             'protected_evaluation_opened': False, 'DEV_decision_scored': False,
             'disposition': seal['disposition'], 'verifier_sha256': sha(Path(__file__)),
             'elapsed_seconds': time.perf_counter() - start,
             'observed_utc': datetime.now(timezone.utc).isoformat()}
    with dest.open('x', encoding='utf-8') as handle:
        json.dump(value, handle, sort_keys=True, indent=2, allow_nan=False)
    print('PACKAGE SEAL REPLAY PASS', verified, 'artifacts,', headers, 'input headers', flush=True)


if __name__ == '__main__':
    main()

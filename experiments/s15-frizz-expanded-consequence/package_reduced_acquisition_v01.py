"""Create-only, saved-result acquisition closeout. No torch, trainer, or bank loader."""
import hashlib
import json
import math
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
REDUCED = OUT / 'reduced-campaign-v01'
CACHE = Path('D:/phoenix-target-overgraph/frizz-expanded-consequence-20261003-v01')
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
PACKAGE = REDUCED / 'acquisition-package-v01'
ARMS = ('tiny', 'main')
DISPOSITION = 'PARTIAL_CONSEQUENCE_ACQUISITION_NOT_DECISION_READY'
DEFERRED = ('oracle substitutions', 'reverse ablations',
            'full downstream decision/readiness campaign')


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def sha(path):
    with Path(path).open('rb') as handle:
        return hashlib.file_digest(handle, 'sha256').hexdigest()


def digest(value):
    encoded = json.dumps(value, sort_keys=True, separators=(',', ':'),
                         ensure_ascii=False, allow_nan=False).encode()
    return hashlib.sha256(encoded).hexdigest()


def receipt(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8') as handle:
        json.dump(value, handle, sort_keys=True, indent=2, allow_nan=False)


def safe_member(path):
    path = Path(path).resolve()
    if any(part.lower() in ('protected', 'test-truth', 'evaluation', 'eval')
           for part in path.parts):
        raise ValueError('protected member denied')
    if any(path.is_relative_to(root.resolve()) for root in (HERE, OUT, CACHE)):
        return path
    # Only public contract pointers from the sealed release, not release row trees.
    public = ('RELEASE-SEAL-v03.json', 'SEAL-REPLAY-v03.json',
              'FRIZZ-HANDOFF-v03.json', 'FRIZZ-HANDOFF.md',
              'TARGET-CONTRACT-vNext.json', 'TRAINING-ABI.json')
    if path.parent == BANK.resolve() and path.name in public:
        return path
    raise ValueError('member outside closeout allowlist ' + str(path))


def finite_tree(value):
    if isinstance(value, float) and not math.isfinite(value):
        raise ValueError('nonfinite saved metric')
    if isinstance(value, dict):
        for item in value.values():
            finite_tree(item)
    elif isinstance(value, list):
        for item in value:
            finite_tree(item)


def validate_result(value, arm, checkpoint, spec_hash, contract_hash, replay=False):
    identity = {'arm': arm, 'roots': 6900, 'families': 3450, 'final_epoch': 16,
                'checkpoint_sha256': checkpoint, 'spec_sha256': spec_hash,
                'contract_sha256': contract_hash, 'protected_evaluation_opened': False,
                'fresh_process_replay': replay, 'status': 'PASS_EXECUTION_NOT_SCIENTIFIC_SEAL'}
    if any(value.get(key) != expected for key, expected in identity.items()):
        raise ValueError('fixed result identity drift')
    finite_tree(value)
    if replay and (value.get('metric_replay_status') != 'PASS'
                   or value.get('maximum_replay_absolute_error') != 0.0):
        raise ValueError('full forward replay not bit-exact PASS')
    panel = value['panels']['all/paired_mean']
    if (panel['roots'], panel['eligible_roots'], panel['legal_candidates'],
            panel['unscored_candidates']) != (6900, 6300, 22790, 71112):
        raise ValueError('fixed consequence denominator drift')
    bindings = value['prediction_cache_bindings']
    parent = CACHE / 'reduced-consequence-predictions-v01' / arm / 'DEV'
    if {Path(path).resolve() for path in bindings} != {
            (parent / f'{first:06d}.pt').resolve() for first in range(0, 6900, 32)}:
        raise ValueError('prediction inventory drift')


def metric(value, unit):
    return {'value': value, 'unit': unit}


def make_matrix(results):
    panels = {arm: results[arm]['panels']['all/paired_mean'] for arm in ARMS}
    contrasts = {arm: results[arm]['counterfactuals']['all'] for arm in ARMS}
    rows = []

    def add(name, field, getter, cf_getter, note, unit='fraction'):
        row = {'capability': name, 'field': field,
               'baseline': metric(getter(panels['tiny']), unit),
               'main': metric(getter(panels['main']), unit),
               'counterfactual': {arm: cf_getter(contrasts[arm]) for arm in ARMS},
               'downstream_impact': 'NOT_RUN_DEFERRED', 'qualification': note}
        rows.append(row)

    for field in ('actual_facts_added', 'actual_facts_removed'):
        add(field, field, lambda p, f=field: p['effects'][f]['micro']['F1'],
            lambda c, f=field: c['binary_fields'][f]['family_average_changed_direction_accuracy'],
            'Effect changed-direction support is only 24 families: underpowered; precision and exact sets required.')
    for field in ('goal_added', 'goal_removed', 'goal_progressing'):
        add(field, field, lambda p, f=field: p['goal'][f]['balanced_accuracy'],
            lambda c, f=field: c['binary_fields'][f]['family_average_changed_direction_accuracy'],
            'Native Boolean, not a continuous progress score; goal-removed changes have only 132 families.')
    add('distance overall', 'remaining_distance',
        lambda p: p['numeric']['distance']['regression_MAE'],
        lambda c: c['numeric_fields']['distance']['regression']['family_average_changed_direction_accuracy'],
        'Candidate MAE in steps; direct changed-direction family mean.', 'steps')
    for group in ('0', '1-3', '4-6', '7+'):
        add('distance ' + group, 'remaining_distance',
            lambda p, g=group: p['numeric']['distance']['regression_MAE_by_range'][g],
            lambda c: {'status': 'NOT_RECORDED_BY_DISTANCE_RANGE',
                       'overall_reference': c['numeric_fields']['distance']['regression']['family_average_changed_direction_accuracy']},
            'Range-specific MAE; no fabricated range-specific counterfactual result.', 'steps')
    for field, bank_field in (('environment_cost', 'remaining_environment_cost'),
                              ('policy_cost', 'remaining_policy_cost')):
        add(field, bank_field, lambda p, f=field: p['numeric'][f]['regression_MAE'],
            lambda c, f=field: c['numeric_fields'][f]['regression']['family_average_changed_direction_accuracy'],
            'Candidate MAE in native weighted-cost units; sparse cost classes marked in full metrics.', 'cost units')
    for field in ('dead_end', 'policy_unreachable', 'terminal'):
        add(field, field, lambda p, f=field: p['reachability'][f]['balanced_accuracy'],
            lambda c, f=field: c['binary_fields'][f]['family_average_changed_direction_accuracy'],
            'Canonical legal-successor teacher applicability is not learned legality.')
    for group in ('all', 'same_type', 'cross_type', 'WAIT_vs_progress'):
        add('distance ordering ' + group, 'remaining_distance',
            lambda p, g=group: p['ordering']['regression_distance'][g]['pair_accuracy'],
            lambda c: {'status': 'NOT_A_COUNTERFACTUAL_PAIR_ORDERING_METRIC',
                       'distance_direction_reference': c['numeric_fields']['distance']['regression']['family_average_changed_direction_accuracy']},
            'Strict finite legal pairs; WAIT_vs_progress means WAIT vs non-WAIT, not native goal-progress accuracy.')
    return {'disposition': DISPOSITION, 'uncertainty_unit': 'seed family',
            'composite_score': None, 'rows': rows, 'decision_quality_measured': False,
            'observability_selective_classifier_survival_rule_applies': False}


def compile_metrics():
    contract_hash = sha(REDUCED / 'CONTRACT.json')
    spec_hash = sha(REDUCED / 'RECORDER-SPECIFICATION-v01.json')
    results, replays, fits = {}, {}, {}
    for arm in ARMS:
        fit = read(REDUCED / arm / 'FIT-COMPLETE.json')
        if fit['final_epoch'] != 16 or fit['decision']['reason'] != 'PROSPECTIVE_DOSE_CEILING':
            raise ValueError('fixed endpoint changed')
        if sha(REDUCED / arm / 'epoch-16.pt') != fit['checkpoint_sha256']:
            raise ValueError('checkpoint changed')
        folder = REDUCED / 'recorder-v01' / arm
        results[arm] = read(folder / 'DEV-CONSEQUENCE-RESULT.json')
        replays[arm] = read(folder / 'FRESH-PROCESS-REPLAY-v01.json')
        for replay, saved in ((False, results[arm]), (True, replays[arm])):
            validate_result(saved, arm, fit['checkpoint_sha256'], spec_hash, contract_hash, replay)
        for key in ('panels', 'panel_seed_family_support', 'counterfactuals',
                    'renderer_consistency', 'prediction_cache_bindings'):
            if results[arm][key] != replays[arm][key]:
                raise ValueError('bit-exact metric/custody replay differs ' + key)
        records = [read(path) for path in sorted((REDUCED / arm).glob('epoch-*.record.json'))]
        assessments = [read(REDUCED / arm / f'assessment-{epoch:02d}.json') for epoch in (0, 4, 8, 12, 16)]
        if len(records) != 16:
            raise ValueError('incomplete completed-dose receipts')
        fits[arm] = {'completion': fit, 'epoch_seconds': [r['epoch_seconds'] for r in records],
                     'total_epoch_seconds': sum(r['epoch_seconds'] for r in records),
                     'total_assessment_seconds': sum(a['invocation_seconds'] for a in assessments),
                     'TRAIN_only_assessments': assessments,
                     'decisions': {str(e): read(REDUCED / arm / f'decision-{e:02d}.json') for e in (4, 8, 12, 16)},
                     'score_invocation_seconds': results[arm]['invocation_seconds'],
                     'replay_invocation_seconds': replays[arm]['invocation_seconds'],
                     'cached_paired_root_inference_ms': 1000 * results[arm]['inference_seconds'] / 6900,
                     'not_full_text_latency': True}
    return {'results': results, 'replays': replays, 'fits': fits}


def input_custody():
    split = read(REDUCED / 'TRAIN-SPLIT.json')
    folders = {}
    for directory, roots in (('TRAIN', 42000), ('TRAIN-targets', 42000),
                             ('DEV', 6900), ('DEV-targets', 6900)):
        folder = CACHE / directory
        expected_names = {f'{first:06d}.pt' for first in range(0, roots, 32)}
        if {p.name for p in folder.glob('*.pt')} != expected_names:
            raise ValueError('input cache inventory changed')
        declared = {}
        for name in sorted(expected_names):
            path = folder / name
            header = path.with_suffix('.json')
            declared[str(path)] = {'tensor_sha256': read(header)['sha256'],
                                   'sidecar_sha256': sha(header), 'bytes': path.stat().st_size}
        if directory.startswith('TRAIN'):
            key = 'cache_chunk_bindings' if directory == 'TRAIN' else 'target_chunk_bindings'
            if {Path(k).name: v['tensor_sha256'] for k, v in declared.items()} != split[key]:
                raise ValueError('prospective TRAIN cache binding changed')
        folders[directory] = declared
    return {'folders': folders,
            'scope': 'Header/inventory closeout; no redundant full TRAIN tensor rehash. Fits hash chunks on read; both fresh DEV replays hash every feature/target chunk.',
            'protected_evaluation_opened': False}


def provenance(metrics):
    prep = read(OUT / 'PREPARATION-SPECIFICATION.json')
    audit = read(OUT / 'SEMANTIC-AND-CONTEXT-AUDIT.json')
    return {'status': 'VERIFIED_INTERMEDIATE_REDUCED_ACQUISITION',
            'created_utc': datetime.now(timezone.utc).isoformat(), 'disposition': DISPOSITION,
            'bank_path': str(BANK), 'release': prep['bank'], 'substrate_revision': prep['Qwen_revision'],
            'target_map': read(OUT / 'TARGET-MAP.json'), 'TRAIN_contract': read(REDUCED / 'CONTRACT.json'),
            'TRAIN_split_counts': read(REDUCED / 'TRAIN-SPLIT.json')['counts'],
            'context_audit': {split: {key: v[key] for key in ('counts', 'max_tokens', 'mean_tokens')}
                              for split, v in audit['splits'].items()},
            'model_facing_ABI': {'dtype': 'BF16 frozen Qwen; float16 pooled cache; float32 consequence models',
                                'depth': 24, 'width': 1024, 'old_E_reused': False,
                                'candidate_world_cross_attention': 'main: 2 layers, width128, 4 heads, FFN256',
                                'goal': 'separate gate conditions candidate query, not stored world tokens',
                                'argument_slots': 4, 'fact_argument_slots': 4,
                                'inference_forbidden': ['planner certificates', 'canonical legality',
                                                        'gold consequence', 'selected IDs', 'optimal-set targets'],
                                'public_fact_query_universe_only': True, 'semantic_truncation': False},
            'masks': {'unknown_unavailable_DEV_candidates': 2400, 'illegal_inapplicable_DEV_candidates': 68712,
                      'known_legal_successor_DEV_candidates': 22790, 'DEV_finite_distance_and_environment_cost': 21956,
                      'DEV_finite_policy_cost': 21921, 'null_numeric_is_zero': False,
                      'WAIT_operator_no_op_not_timed_actual_no_op': True},
            'cost': {'completed_extraction_receipt_seconds': read(OUT / 'extraction-complete.json')['elapsed_seconds'],
                     'cost_is_not_total_campaign_walltime': True,
                     'historical_and_failed_attempt_cost_not_comprehensively_instrumented': True,
                     'recorded_reduced_fit_and_assessment_seconds': sum(
                         f['total_epoch_seconds'] + f['total_assessment_seconds'] for f in metrics['fits'].values()),
                     'recorded_reduced_score_and_replay_seconds': sum(
                         f['score_invocation_seconds'] + f['replay_invocation_seconds'] for f in metrics['fits'].values()),
                     'CUDA_peaks_are_process_allocated_not_total_board_VRAM': True},
            'readiness': {'full_comparison_readiness': 'NOT_RUN_DEFERRED',
                          'bounded_evidence': 'Same-type strict distance pair ordering improves, but renderer/large-menu weaknesses, imprecise effects and weak native progress changes prevent decision-ready promotion.',
                          'utility_head_trained': False, 'selected_action_quality_measured': False},
            'deferred': list(DEFERRED), 'legacy_linear24': 'Historical full-TRAIN long-dose artifact, not matched-dose heldout baseline',
            'legacy_unstarted_arms_canceled': True, 'extra_training_launched_during_closeout': False,
            'protected_evaluation_opened': False, 'scientific_claims_are_descriptive': True,
            'single_seed_no_architecture_causal_attribution': True}


def member_map(metrics):
    members = {}

    def add(path):
        path = safe_member(path)
        members[str(path)] = sha(path)

    # Own namespace only: preserve failures, original definitions, receipts and prefixes.
    for path in OUT.rglob('*'):
        if (path.is_file() and not path.is_relative_to(PACKAGE)
                and '__pycache__' not in path.parts):
            add(path)
    for path in HERE.iterdir():
        if path.is_file() and path.suffix in ('.py', '.md', '.ps1'):
            add(path)
    prep = read(OUT / 'PREPARATION-SPECIFICATION.json')
    for path, expected in prep['inputs'].items():
        if Path(path).parent == BANK:
            add(path)
            if members[str(Path(path).resolve())] != expected:
                raise ValueError('public release contract identity changed')
    # Recheck prospectively pinned scientific/engineering source bytes, not just current hashes.
    for spec in (REDUCED / 'CONTRACT.json', REDUCED / 'RECORDER-SPECIFICATION-v01.json',
                 REDUCED / 'RECORDER-RUNNER-SPECIFICATION-v01.json'):
        for name, expected in read(spec).get('sources', {}).items():
            path = Path(name) if Path(name).is_absolute() else HERE / name
            if sha(safe_member(path)) != expected:
                raise ValueError('frozen source drift ' + name)
    for result in metrics['results'].values():
        for name, expected in result['prediction_cache_bindings'].items():
            add(name)
            if members[str(Path(name).resolve())] != expected:
                raise ValueError('completed prediction drift')
            add(Path(name).with_suffix('.json'))
    for path in PACKAGE.iterdir():
        if path.is_file() and path.name not in ('ARTIFACT-MANIFEST.json', 'SEALED.json', 'SEAL-REPLAY-v01.json'):
            add(path)
    return dict(sorted(members.items()))


def main():
    if (PACKAGE / 'SEALED.json').exists():
        raise ValueError('preserve sealed package')
    if not (PACKAGE / 'REPORT.md').exists():
        raise ValueError('reviewed acquisition report required')
    if (OUT / 'ALL-TRAIN-FITS-COMPLETE.json').exists():
        raise ValueError('obsolete all-six completion must not exist')
    independent = read(REDUCED / 'DEV-RECORDER-REPLAY-INDEPENDENT-RECHECK-v01.json')
    if independent['status'] != 'PASS_FIXED_RECORDER_REPLAY_RECEIPTS_AND_ALL_PREDICTION_HASHES':
        raise ValueError('independent fixed-recorder recheck required')
    metrics = compile_metrics()
    receipt(PACKAGE / 'METRICS.json', metrics)
    receipt(PACKAGE / 'CAPABILITY-MATRIX.json', make_matrix(metrics['results']))
    receipt(PACKAGE / 'PROVENANCE.json', provenance(metrics))
    receipt(PACKAGE / 'INPUT-CACHE-CUSTODY.json', input_custody())
    files = member_map(metrics)
    manifest = {'files': files, 'file_map_sha256': digest(files),
                'scope': 'Content-addressed local custody; large input/prediction/checkpoint artifacts remain at hash-bound absolute paths, not a standalone portable model release.',
                'protected_evaluation_opened': False}
    receipt(PACKAGE / 'ARTIFACT-MANIFEST.json', manifest)
    receipt(PACKAGE / 'SEALED.json', {
        'status': 'SEALED_REDUCED_ACQUISITION_PARTIAL_NOT_DECISION_READY',
        'disposition': DISPOSITION, 'manifest_sha256': sha(PACKAGE / 'ARTIFACT-MANIFEST.json'),
        'file_map_sha256': manifest['file_map_sha256'], 'members': len(files),
        'report_sha256': sha(PACKAGE / 'REPORT.md'), 'matrix_sha256': sha(PACKAGE / 'CAPABILITY-MATRIX.json'),
        'metrics_sha256': sha(PACKAGE / 'METRICS.json'),
        'model_forward_replays': {arm: {'sha256': sha(REDUCED / 'recorder-v01' / arm / 'FRESH-PROCESS-REPLAY-v01.json'),
                                       'roots': 6900, 'maximum_absolute_error': 0.0} for arm in ARMS},
        'valid_only_with_PASS_package_replay': True,
        'package_replay_receipt': str(PACKAGE / 'SEAL-REPLAY-v01.json'), 'DEV_decision_scored': False,
        'deferred': list(DEFERRED), 'protected_evaluation_opened': False,
        'created_utc': datetime.now(timezone.utc).isoformat()})
    print('REDUCED ACQUISITION PACKAGE CREATED', len(files), 'members; independent package replay required', flush=True)


if __name__ == '__main__':
    main()

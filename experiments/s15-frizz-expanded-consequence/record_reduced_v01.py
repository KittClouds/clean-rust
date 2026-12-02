"""Fixed two-arm DEV recorder; original all-six guard remains unchanged."""
import argparse
from collections import defaultdict
from common import *
from fit import device_dict
from reduced_fit_v01 import make_model, prepared_views, load_prefix
from reduced_rules_v01 import REDUCED, CONTRACT, SPLIT, guard_reduced, scheduler_decision
from reduced_recorder_metrics_v01 import ReducedPanel, derived_utility, candidate_count_range
from counterfactual_metrics import Counterfactual, Renderer
from record_consequences import metadata, compare_predictions, compare_metrics


SPEC = REDUCED / 'RECORDER-SPECIFICATION-v01.json'
ARMS = ('tiny', 'main')


def require_two_endpoints():
    path = REDUCED / 'BOTH-TRAIN-FITS-COMPLETE.json'
    if not path.exists():
        raise ValueError('both reduced TRAIN endpoints required before DEV contact')
    completion = read(path)
    if (completion['status'] != 'TWO_ADAPTIVE_TRAIN_ENDPOINTS_FIXED_NOT_SCORED_NOT_SEALED'
            or completion['contract_sha256'] != sha(CONTRACT)):
        raise ValueError('both reduced TRAIN endpoint identity mismatch')


def validate_arm(family, split, contract_hash):
    folder = REDUCED / family
    completion = read(folder / 'FIT-COMPLETE.json')
    endpoint = completion['final_epoch']
    if (completion['family'] != family or endpoint not in (4, 8, 12, 16)
            or completion['contract_sha256'] != contract_hash
            or completion['status'] != 'ADAPTIVE_TRAIN_ENDPOINT_FIXED_NOT_SCORED_NOT_SEALED'):
        raise ValueError('adaptive TRAIN endpoint contract mismatch')
    checkpoint = load_prefix(folder, contract_hash)
    if checkpoint['epoch'] != endpoint or completion['checkpoint_sha256'] != sha(folder / f'epoch-{endpoint:02d}.pt'):
        raise ValueError('adaptive checkpoint identity mismatch')
    previous = None
    for epoch in range(0, endpoint + 1, 4):
        assessment = read(folder / f'assessment-{epoch:02d}.json')
        if (assessment['epoch'] != epoch or assessment['contract_sha256'] != contract_hash
                or assessment['checkpoint_sha256'] != sha(folder / f'epoch-{epoch:02d}.pt')
                or assessment['DEV_scored'] or assessment['protected_evaluation_opened']
                or any(assessment['roots'][key] != split['counts'][key]['roots']
                       for key in ('fit_probe', 'TRAIN_val'))):
            raise ValueError('TRAIN-only assessment identity/population mismatch')
        if previous is not None:
            decision = scheduler_decision(epoch, assessment, previous)
            if decision['continue'] != (epoch < endpoint):
                raise ValueError('adaptive endpoint does not follow frozen TRAIN rule')
            if epoch == endpoint and completion['decision'] != decision:
                raise ValueError('adaptive final decision mismatch')
        previous = assessment
    for epoch in range(1, endpoint + 1):
        record = read(folder / f'epoch-{epoch:02d}.record.json')
        if (record['epoch'] != epoch or record['contract_sha256'] != contract_hash
                or record['roots'] != split['counts']['fit']['roots']
                or record['eligible_roots'] != split['counts']['fit']['eligible_roots']):
            raise ValueError('reduced optimization support mismatch')
    return checkpoint, folder / f'epoch-{endpoint:02d}.pt', completion


def frozen_contract(family):
    if family not in ARMS:
        raise ValueError('undeclared reduced recorder arm')
    guard_reduced()
    spec = read(SPEC)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('reduced recorder source drift ' + name)
    for path, expected in spec['inputs'].items():
        if sha(path) != expected:
            raise ValueError('reduced recorder input drift ' + path)
    require_two_endpoints()
    split, contract_hash = read(SPLIT), sha(CONTRACT)
    endpoints = {arm: validate_arm(arm, split, contract_hash) for arm in ARMS}
    checkpoint, path, completion = endpoints[family]
    return spec, checkpoint, path, completion


def cpu_prediction(model, target, cached, vocab):
    expected = effect_universe(target['public_views'][0])
    if any(effect_universe(view) != expected for view in target['public_views']):
        raise ValueError('paired rendering changed observable fact-query identity')
    return [derived_utility({key: value.float().cpu() for key, value in
                            model(device_dict(view, 'cuda')).items()})
            for view in prepared_views(cached, target, vocab)]


def compare_reduced_predictions(expected, actual, tolerances):
    maximum = compare_predictions(expected, actual, tolerances)
    old_mean = {key: (expected[0][key] + expected[1][key]) / 2 for key in expected[0]}
    new_mean = {key: (actual[0][key] + actual[1][key]) / 2 for key in actual[0]}
    for old, new in zip((*expected, old_mean), (*actual, new_mean), strict=True):
        compare_predictions([old], [new], tolerances)
        for column, name in enumerate(('distance', 'environment_cost', 'policy_cost')):
            for direct in (True, False):
                if direct:
                    a, b = old['numeric'][:, column], new['numeric'][:, column]
                else:
                    classes = torch.arange(old[name].shape[-1], dtype=old[name].dtype)
                    a, b = old[name].softmax(-1) @ classes, new[name].softmax(-1) @ classes
                if not torch.equal(torch.sign(a[:, None] - a[None, :]),
                                   torch.sign(b[:, None] - b[None, :])):
                    raise ValueError('fresh-process replay strict ordering mismatch ' + name)
    return maximum


def run_recorder(family, replay=False):
    spec, checkpoint, checkpoint_path, completion = frozen_contract(family)
    checkpoint_hash, spec_hash = sha(checkpoint_path), sha(SPEC)
    folder = REDUCED / 'recorder-v01' / family
    result_path = folder / ('FRESH-PROCESS-REPLAY-v01.json' if replay else 'DEV-CONSEQUENCE-RESULT.json')
    if result_path.exists():
        raise ValueError('preserve completed reduced recorder')
    if replay and not (folder / 'DEV-CONSEQUENCE-RESULT.json').exists():
        raise ValueError('replay requires a complete fixed DEV recorder')
    folder.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    vocab = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    model = make_model(vocab, family).cuda()
    model.load_state_dict(checkpoint['model'])
    model.eval()
    meta = metadata('DEV')
    panels, contrasts, renderers = defaultdict(ReducedPanel), defaultdict(Counterfactual), defaultdict(Renderer)
    panel_families = defaultdict(set)
    pending, seen = {}, set()
    prediction_folder = CACHE / 'reduced-consequence-predictions-v01' / family / 'DEV'
    if not replay:
        prediction_folder.mkdir(parents=True, exist_ok=True)
    count, before_all = 0, time.perf_counter()
    inference_seconds = maximum_replay_error = 0.
    prediction_bindings = {}

    def add_panel(name, prediction, teachers, types, family_id):
        panels[name].add(prediction, teachers, types)
        panel_families[name].add(family_id)

    with torch.inference_mode():
        for source in sorted((CACHE / 'DEV').glob('*.pt')):
            if int(source.stem) != count:
                raise ValueError('noncontiguous reduced recorder population')
            cache, targets = load(source), load(CACHE / 'DEV-targets' / source.name)
            if len(cache) != len(targets):
                raise ValueError('reduced reporting cache join length')
            dest = prediction_folder / source.name
            old = load(dest) if dest.exists() else None
            if replay and old is None:
                raise ValueError('replay requires completed prediction chunks')
            if old is not None and (old['checkpoint_sha256'] != checkpoint_hash
                                    or old['spec_sha256'] != spec_hash
                                    or len(old['predictions']) != len(cache)):
                raise ValueError('reduced prediction prefix identity drift')
            predictions = []
            for index, (saved, target) in enumerate(zip(cache, targets, strict=True)):
                root, family_id = target['root_id'], target['family_id']
                if root in seen or saved['root_id'] != root or saved['candidate_ids'] != target['candidate_ids']:
                    raise ValueError('candidate/root reporting join')
                seen.add(root)
                if old is None or replay:
                    before = time.perf_counter()
                    prediction = cpu_prediction(model, target, saved, vocab)
                    inference_seconds += time.perf_counter() - before
                    if replay:
                        expected = old['predictions'][index]
                        if expected['root_id'] != root:
                            raise ValueError('replay root identity')
                        maximum_replay_error = max(maximum_replay_error, compare_reduced_predictions(
                            expected['views'], prediction, spec['replay_tolerance']))
                else:
                    if old['predictions'][index]['root_id'] != root:
                        raise ValueError('completed prediction prefix join')
                    prediction = old['predictions'][index]['views']
                predictions.append({'root_id': root, 'views': prediction})
                teachers, views, info = target['teachers'], target['public_views'], meta[root]
                types = [action['type'] for action in views[0]['actions']]
                stage = info[0]['stage']
                if any(value['stage'] != stage or value['family_id'] != family_id for value in info):
                    raise ValueError('reporting metadata binding')
                average = {key: (prediction[0][key] + prediction[1][key]) / 2 for key in prediction[0]}
                add_panel('all/paired_mean', average, teachers, types, family_id)
                add_panel('stage/' + stage + '/paired_mean', average, teachers, types, family_id)
                add_panel('candidate_count/' + candidate_count_range(len(types)), average, teachers, types, family_id)
                for view, output in enumerate(prediction):
                    add_panel('all/view-' + str(view), output, teachers, types, family_id)
                for renderer in sorted({value['renderer'] for value in info}):
                    copies = [prediction[i] for i, value in enumerate(info) if value['renderer'] == renderer]
                    output = {key: torch.stack([copy[key] for copy in copies]).mean(0) for key in prediction[0]}
                    add_panel('renderer/' + renderer, output, teachers, types, family_id)
                renderers['all'].add(*prediction, teachers)
                renderers[stage].add(*prediction, teachers)
                entry = {'root_id': root, 'family_id': family_id, 'stage': stage,
                         'candidate_ids': target['candidate_ids'], 'fact_keys': effect_universe(views[0]),
                         'actions': {action['id']: (action['type'], canonical(action['args'])) for action in views[0]['actions']},
                         'teachers': teachers, 'prediction': average}
                parent = pending.pop(family_id, None)
                if parent is None:
                    pending[family_id] = entry
                else:
                    if parent['stage'] != stage:
                        raise ValueError('counterfactual stage mismatch')
                    contrasts['all'].add(parent, entry)
                    contrasts[stage].add(parent, entry)
                count += 1
            if old is None:
                save(dest, {'checkpoint_sha256': checkpoint_hash, 'spec_sha256': spec_hash, 'predictions': predictions})
            prediction_bindings[str(dest)] = sha(dest)
            if count % 320 == 0:
                print('REDUCED RECORDER', family, 'replay' if replay else 'score', count, flush=True)
    if count != 6900 or pending or len(panel_families['all/paired_mean']) != 3450:
        raise ValueError('incomplete reduced root/family reporting population')
    result = {'status': 'PASS_EXECUTION_NOT_SCIENTIFIC_SEAL', 'arm': family,
              'roots': count, 'families': 3450, 'final_epoch': completion['final_epoch'],
              'checkpoint_sha256': checkpoint_hash, 'spec_sha256': spec_hash,
              'contract_sha256': sha(CONTRACT),
              'panels': {key: panel.report() for key, panel in panels.items()},
              'panel_seed_family_support': {key: len(ids) for key, ids in panel_families.items()},
              'counterfactuals': {key: panel.report() for key, panel in contrasts.items()},
              'renderer_consistency': {key: panel.report() for key, panel in renderers.items()},
              'prediction_cache_bindings': prediction_bindings,
              'invocation_seconds': time.perf_counter() - before_all, 'inference_seconds': inference_seconds,
              'peak_cuda_bytes': torch.cuda.max_memory_allocated(),
              'parameters': sum(parameter.numel() for parameter in model.parameters()),
              'trainable_parameters': completion['trainable_parameters'],
              'frozen_Qwen_extraction_cost_excluded_from_recorder': True,
              'fresh_process_replay': replay, 'maximum_replay_absolute_error': maximum_replay_error if replay else None,
              'utility': 'Derived negative distance regression; no learned utility claim',
              'protected_evaluation_opened': False}
    if replay:
        original = read(folder / 'DEV-CONSEQUENCE-RESULT.json')
        for key in ('panels', 'panel_seed_family_support', 'counterfactuals', 'renderer_consistency'):
            compare_metrics(original[key], result[key], spec['replay_tolerance'], key)
        if original['prediction_cache_bindings'] != prediction_bindings:
            raise ValueError('prediction chunk binding drift during replay')
        result['metric_replay_status'] = 'PASS'
    receipt(result_path, result)
    print('REDUCED RECORDER PASS', family, 'replay' if replay else 'score', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('family', choices=ARMS)
    parser.add_argument('--replay', action='store_true')
    args = parser.parse_args()
    run_recorder(args.family, args.replay)

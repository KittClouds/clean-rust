"""Fixed final-checkpoint recorder; fresh replay re-forwards saved predictions."""
from collections import defaultdict
import argparse
from common import *
from data import observable_features
from fit import device_dict
from acquisition import Acquisition
from consequence_metrics import Panel
from counterfactual_metrics import Counterfactual, Renderer

SPEC_NAME = 'CONSEQUENCE-RECORDER-SPECIFICATION-v01.json'
RUNS = ('linear-mixed', 'tiny-mixed', 'unary-mixed', 'cross-mixed', 'main-curriculum', 'main-mixed')


def metadata(split):
    if split != 'DEV':
        raise ValueError('fixed consequence recorder is DEV reporting only')
    manifest = read(BANK / (split + '-MANIFEST.json'))
    result = defaultdict(list)
    for relative, expected in sorted(manifest['bindings']['public'].items()):
        path = BANK / relative
        if sha(path) != expected:
            raise ValueError('public metadata identity drift')
        with gzip.open(path, 'rt', encoding='utf-8') as rows:
            for line in rows:
                row = json.loads(line)
                result[row['root_id']].append({'stage': row['curriculum_stage'],
                                              'renderer': row['renderer_family'],
                                              'family_id': row['family_id']})
    if len(result) != 6900 or any(len(x) != 2 for x in result.values()):
        raise ValueError('paired reporting metadata population')
    return result


def frozen_contract(run):
    if run not in RUNS:
        raise ValueError('undeclared fit')
    if read(OUT / 'ALL-TRAIN-FITS-COMPLETE.json')['status'] != 'FITTED_NOT_SCORED_NOT_SEALED':
        raise ValueError('all declared TRAIN fits must finish before DEV recorder')
    spec = read(OUT / SPEC_NAME)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('recorder source drift ' + name)
    for relative, expected in spec['inputs'].items():
        if sha(OUT / relative) != expected:
            raise ValueError('recorder input contract drift ' + relative)
    fit_spec = read(OUT / 'FIT-SPECIFICATION-v01.json')
    for declared in RUNS:
        declared_family = declared.split('-', 1)[0]
        dose = fit_spec['epochs'][declared_family]
        done = read(OUT / declared / 'TRAIN-FIT-COMPLETE.json')
        path = OUT / declared / f'epoch-{dose:02d}.pt'
        if done['final_epoch'] != dose or done['checkpoint_sha256'] != sha(path):
            raise ValueError('declared fit endpoint incomplete ' + declared)
    family, schedule = run.split('-', 1)
    endpoint = fit_spec['epochs'][family]
    checkpoint_path = OUT / run / f'epoch-{endpoint:02d}.pt'
    completion = read(OUT / run / 'TRAIN-FIT-COMPLETE.json')
    checkpoint = load(checkpoint_path)
    if (completion['final_epoch'] != endpoint or checkpoint['epoch'] != endpoint
            or completion['checkpoint_sha256'] != sha(checkpoint_path)
            or checkpoint['fit_spec_sha256'] != sha(OUT / 'FIT-SPECIFICATION-v01.json')):
        raise ValueError('final checkpoint binding')
    return spec, checkpoint, checkpoint_path, family


def cpu_prediction(model, views, cached, vocab):
    result = []
    for view, saved in zip(views, cached['views'], strict=True):
        if saved['text_sha256'] != hashlib.sha256(view['input_text'].encode()).hexdigest():
            raise ValueError('paired view text binding')
        x = observable_features(view, saved, vocab)
        result.append({k: v.float().cpu() for k, v in model(device_dict(x, 'cuda')).items()})
    return result


def compare_predictions(expected, actual, tolerances):
    maximum = 0.
    if len(expected) != len(actual):
        raise ValueError('replay rendering count')
    for old, new in zip(expected, actual, strict=True):
        if old.keys() != new.keys():
            raise ValueError('replay output ABI')
        for key in old:
            if old[key].shape != new[key].shape:
                raise ValueError('replay output shape ' + key)
            maximum = max(maximum, float((old[key] - new[key]).abs().max()))
            if not torch.allclose(old[key], new[key], atol=tolerances['absolute'], rtol=tolerances['relative']):
                raise ValueError('fresh-process replay numeric mismatch ' + key)
            if key in ('effects', 'goal', 'reach') and not torch.equal(old[key] > 0, new[key] > 0):
                raise ValueError('fresh-process replay fixed-threshold mismatch ' + key)
            if key in ('distance', 'environment_cost', 'policy_cost'):
                if not torch.equal(old[key].argmax(-1), new[key].argmax(-1)):
                    raise ValueError('fresh-process replay classification mismatch ' + key)
    return maximum


def compare_metrics(expected, actual, tolerances, path='metrics'):
    if isinstance(expected, dict):
        if not isinstance(actual, dict) or expected.keys() != actual.keys():
            raise ValueError('metric replay schema ' + path)
        for key in expected:
            compare_metrics(expected[key], actual[key], tolerances, path + '/' + key)
    elif isinstance(expected, list):
        if not isinstance(actual, list) or len(expected) != len(actual):
            raise ValueError('metric replay list shape ' + path)
        for i, (old, new) in enumerate(zip(expected, actual, strict=True)):
            compare_metrics(old, new, tolerances, path + '/' + str(i))
    elif isinstance(expected, float):
        if actual is None or abs(expected - actual) > tolerances['absolute'] + tolerances['relative'] * abs(expected):
            raise ValueError('metric replay numeric value ' + path)
    elif expected != actual:
        raise ValueError('metric replay denominator/category ' + path)


def run_recorder(run, replay=False):
    spec, checkpoint, checkpoint_path, family = frozen_contract(run)
    checkpoint_hash, spec_hash = sha(checkpoint_path), sha(OUT / SPEC_NAME)
    folder = OUT / 'consequence-recorder-v01' / run
    folder.mkdir(parents=True, exist_ok=True)
    result_path = folder / ('FRESH-PROCESS-REPLAY-v01.json' if replay else 'DEV-CONSEQUENCE-RESULT.json')
    if result_path.exists():
        raise ValueError('preserve completed recorder ' + str(result_path))
    vocab = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    torch.manual_seed(0)
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    model = Acquisition(vocab, family).cuda()
    model.load_state_dict(checkpoint['model'])
    model.eval()
    meta = metadata('DEV')
    panels, contrasts, renderers = defaultdict(Panel), defaultdict(Counterfactual), defaultdict(Renderer)
    pending = {}
    prediction_folder = CACHE / 'consequence-predictions-v01' / run / 'DEV'
    if not replay:
        prediction_folder.mkdir(parents=True, exist_ok=True)
    count = 0
    start = time.perf_counter()
    inference_seconds = maximum_replay_error = 0.
    prediction_bindings = {}
    with torch.inference_mode():
        for source in sorted((CACHE / 'DEV').glob('*.pt')):
            if int(source.stem) != count:
                raise ValueError('noncontiguous recorder population')
            cache, targets = load(source), load(CACHE / 'DEV-targets' / source.name)
            if len(cache) != len(targets):
                raise ValueError('reporting cache join length')
            dest = prediction_folder / source.name
            old = load(dest) if dest.exists() else None
            if replay and old is None:
                raise ValueError('replay requires completed prediction prefix')
            if old is not None and (old['checkpoint_sha256'] != checkpoint_hash
                                    or old['spec_sha256'] != spec_hash
                                    or len(old['predictions']) != len(cache)):
                raise ValueError('prediction cache identity drift')
            predictions = []
            for j, (saved, target) in enumerate(zip(cache, targets, strict=True)):
                root = target['root_id']
                if saved['root_id'] != root or saved['candidate_ids'] != target['candidate_ids']:
                    raise ValueError('candidate reporting join')
                if old is None or replay:
                    before = time.perf_counter()
                    prediction = cpu_prediction(model, target['public_views'], saved, vocab)
                    inference_seconds += time.perf_counter() - before
                    if replay:
                        expected = old['predictions'][j]
                        if expected['root_id'] != root:
                            raise ValueError('replay root identity')
                        maximum_replay_error = max(maximum_replay_error,
                            compare_predictions(expected['views'], prediction, spec['replay_tolerance']))
                else:
                    if old['predictions'][j]['root_id'] != root:
                        raise ValueError('completed prediction prefix join')
                    prediction = old['predictions'][j]['views']
                predictions.append({'root_id': root, 'views': prediction})
                teachers = target['teachers']
                views = target['public_views']
                action_types = [x['type'] for x in views[0]['actions']]
                info = meta[root]
                stage = info[0]['stage']
                if any(x['stage'] != stage or x['family_id'] != target['family_id'] for x in info):
                    raise ValueError('diagnostic metadata binding')
                average = {k: (prediction[0][k] + prediction[1][k]) / 2 for k in prediction[0]}
                panels['all/paired_mean'].add(average, teachers, action_types)
                panels['stage/' + stage + '/paired_mean'].add(average, teachers, action_types)
                for v, p in enumerate(prediction):
                    panels['all/view-' + str(v)].add(p, teachers, action_types)
                for renderer in sorted({x['renderer'] for x in info}):
                    copies = [prediction[i] for i, x in enumerate(info) if x['renderer'] == renderer]
                    rendering = {k: torch.stack([x[k] for x in copies]).mean(0) for k in prediction[0]}
                    panels['renderer/' + renderer].add(rendering, teachers, action_types)
                renderers['all'].add(*prediction, teachers)
                renderers[stage].add(*prediction, teachers)
                entry = {'root_id': root, 'family_id': target['family_id'], 'stage': stage,
                         'candidate_ids': target['candidate_ids'], 'fact_keys': effect_universe(views[0]),
                         'actions': {x['id']: (x['type'], canonical(x['args'])) for x in views[0]['actions']},
                         'teachers': teachers, 'prediction': average}
                parent = pending.pop(entry['family_id'], None)
                if parent is None:
                    pending[entry['family_id']] = entry
                else:
                    if parent['stage'] != stage:
                        raise ValueError('counterfactual stage mismatch')
                    contrasts['all'].add(parent, entry)
                    contrasts[stage].add(parent, entry)
                count += 1
            if old is None:
                save(dest, {'checkpoint_sha256': checkpoint_hash, 'spec_sha256': spec_hash,
                            'predictions': predictions})
            prediction_bindings[str(dest)] = sha(dest)
            if count % 320 == 0:
                print('CONSEQUENCE RECORDER', run, 'replay' if replay else 'score', count, flush=True)
    if count != 6900 or pending:
        raise ValueError('incomplete root/family recorder population')
    result = {'status': 'PASS', 'run': run, 'roots': count, 'families': count // 2,
              'checkpoint_sha256': checkpoint_hash, 'spec_sha256': spec_hash,
              'panels': {k: v.report() for k, v in panels.items()},
              'counterfactuals': {k: v.report() for k, v in contrasts.items()},
              'renderer_consistency': {k: v.report() for k, v in renderers.items()},
              'prediction_cache_bindings': prediction_bindings,
              'invocation_seconds': time.perf_counter() - start, 'inference_seconds': inference_seconds,
              'peak_cuda_bytes': torch.cuda.max_memory_allocated(),
              'parameters': sum(p.numel() for p in model.parameters()),
              'fresh_process_replay': replay, 'maximum_replay_absolute_error': maximum_replay_error if replay else None,
              'protected_evaluation_opened': False}
    if replay:
        original = read(folder / 'DEV-CONSEQUENCE-RESULT.json')
        for key in ('panels', 'counterfactuals', 'renderer_consistency'):
            compare_metrics(original[key], result[key], spec['replay_tolerance'], key)
        result['metric_replay_status'] = 'PASS'
    receipt(result_path, result)
    print('RECORDER PASS', run, 'replay' if replay else 'score', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('run', choices=RUNS)
    parser.add_argument('--replay', action='store_true')
    args = parser.parse_args()
    run_recorder(args.run, args.replay)

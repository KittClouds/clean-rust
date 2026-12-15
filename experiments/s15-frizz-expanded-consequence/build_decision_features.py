"""All-six frozen TRAIN feature builder, gated behind consequence record/replay."""
from common import *
from acquisition import Acquisition
from observable_features_v02 import observable_features
from fit import device_dict
from record_consequences import RUNS, frozen_contract
from decision_features import decoded_fields, feature_map, layout

SPEC_NAME = 'DECISION-PREDICTION-SPECIFICATION-v01.json'


def guard_completed():
    completion = read(OUT / 'ALL-CONSEQUENCE-RECORDERS-COMPLETE-v01.json')
    if completion['status'] != 'CONSEQUENCE_RECORDER_AND_REPLAY_COMPLETE_NOT_LANE_SEALED':
        raise ValueError('consequence fits/recorder/replay must finish before downstream preparation')
    bindings = {}
    for run in RUNS:
        folder = OUT / 'consequence-recorder-v01' / run
        result_path = folder / 'DEV-CONSEQUENCE-RESULT.json'
        replay_path = folder / 'FRESH-PROCESS-REPLAY-v01.json'
        result, replay = read(result_path), read(replay_path)
        if (result['status'] != 'PASS' or replay['status'] != 'PASS'
                or replay['metric_replay_status'] != 'PASS'
                or result['roots'] != 6900 or replay['roots'] != 6900
                or result['checkpoint_sha256'] != replay['checkpoint_sha256']
                or result['spec_sha256'] != replay['spec_sha256']):
            raise ValueError('completed consequence recorder identity ' + run)
        bindings[str(result_path)] = sha(result_path)
        bindings[str(replay_path)] = sha(replay_path)
    return bindings


def pack_to_cpu(prediction):
    """One transfer, same float32 values/shapes as per-head recorder transfers."""
    pieces, sizes = [], {}
    offset = 0
    for name, value in prediction.items():
        size = value.numel()
        sizes[name] = (offset, offset + size, value.shape)
        pieces.append(value.float().reshape(-1))
        offset += size
    packed = torch.cat(pieces).cpu()
    if not torch.isfinite(packed).all():
        raise ValueError('nonfinite consequence prediction')
    return {name: packed[start:stop].reshape(shape) for name, (start, stop, shape) in sizes.items()}


def combine_features(predictions, view, fact_keys, vocabulary):
    if len(predictions) != 2:
        raise ValueError('both renderings must remain grouped')
    actions = view['actions']
    edges = [view['policy']['action_costs'][action['type']] for action in actions]
    mean = {name: (predictions[0][name] + predictions[1][name]) / 2 for name in predictions[0]}
    outputs = [feature_map(decoded_fields(p), fact_keys, actions, view['goal'], edges, vocabulary)
               for p in (*predictions, mean)]
    return {'views': outputs[:2], 'paired_mean_raw': outputs[2]}


def run_builder():
    # This guard is deliberately before specification, cache, or model access.
    recorder_bindings = guard_completed()
    spec_path = OUT / SPEC_NAME
    spec = read(spec_path)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('decision prediction source drift ' + name)
    for name, expected in spec['inputs'].items():
        if sha(OUT / name) != expected:
            raise ValueError('decision prediction input drift ' + name)
    done_path = OUT / 'TRAIN-CONSEQUENCE-FEATURES-READY-v01.json'
    if done_path.exists():
        raise ValueError('preserve completed decision features')
    torch.set_num_threads(4)
    torch.manual_seed(0)
    torch.backends.cuda.matmul.allow_tf32 = False
    vocabulary = read(OUT / 'PUBLIC-TRAIN-VOCABULARY.json')
    names, _ = layout(vocabulary)
    models, checkpoint_bindings = {}, {}
    for run in RUNS:
        _, checkpoint, path, family = frozen_contract(run)
        model = Acquisition(vocabulary, family).cuda()
        model.load_state_dict(checkpoint['model'])
        model.eval()
        models[run] = model
        checkpoint_bindings[run] = sha(path)
    folder = CACHE / 'decision-features-v01' / 'TRAIN'
    folder.mkdir(parents=True, exist_ok=True)
    count, reused, start = 0, 0, time.perf_counter()
    tensor_bindings = {}
    with torch.inference_mode():
        for source in sorted((CACHE / 'TRAIN').glob('*.pt')):
            if int(source.stem) != count:
                raise ValueError('noncontiguous TRAIN feature source')
            cached = load(source)
            targets = load(CACHE / 'TRAIN-targets' / source.name)
            if len(cached) != len(targets):
                raise ValueError('TRAIN feature join length')
            destination = folder / source.name
            if destination.exists():
                saved = load(destination)
                if (saved['spec_sha256'] != sha(spec_path)
                        or saved['checkpoint_bindings'] != checkpoint_bindings
                        or saved['feature_names'] != names
                        or [row['root_id'] for row in saved['roots']] != [t['root_id'] for t in targets]
                        or [row['candidate_ids'] for row in saved['roots']] != [t['candidate_ids'] for t in targets]
                        or [row['family_id'] for row in saved['roots']] != [t['family_id'] for t in targets]):
                    raise ValueError('completed TRAIN feature prefix identity')
                reused += len(targets)
            else:
                roots = []
                for row, target in zip(cached, targets, strict=True):
                    if row['root_id'] != target['root_id'] or row['candidate_ids'] != target['candidate_ids']:
                        raise ValueError('TRAIN feature candidate/root join')
                    views = target['public_views']
                    if len(views) != 2 or len(row['views']) != 2:
                        raise ValueError('paired TRAIN feature population')
                    keys = effect_universe(views[0])
                    if keys != effect_universe(views[1]):
                        raise ValueError('rendering changed observable effect universe')
                    if views[0]['goal'] != views[1]['goal'] or views[0]['actions'] != views[1]['actions']:
                        raise ValueError('rendering changed observable goal/candidate semantics')
                    predictions = {run: [] for run in RUNS}
                    for view, extraction in zip(views, row['views'], strict=True):
                        if extraction['text_sha256'] != hashlib.sha256(view['input_text'].encode()).hexdigest():
                            raise ValueError('TRAIN feature rendering binding')
                        if [action['id'] for action in view['actions']] != target['candidate_ids']:
                            raise ValueError('TRAIN feature rendering candidate order')
                        x = device_dict(observable_features(view, extraction, vocabulary), 'cuda')
                        for run, model in models.items():
                            predictions[run].append(pack_to_cpu(model(x)))
                    roots.append({'root_id': target['root_id'], 'family_id': target['family_id'],
                        'candidate_ids': target['candidate_ids'],
                        'by_run': {run: combine_features(p, views[0], keys, vocabulary)
                                   for run, p in predictions.items()}})
                save(destination, {'spec_sha256': sha(spec_path), 'checkpoint_bindings': checkpoint_bindings,
                                   'feature_names': names, 'roots': roots})
            tensor_bindings[str(destination)] = sha(destination)
            count += len(targets)
            if count % 320 == 0:
                print('DOWNSTREAM TRAIN FEATURES', count, 'REUSED', reused, flush=True)
    if count != 42000:
        raise ValueError('TRAIN feature population incomplete')
    receipt(done_path, {'status': 'TRAIN_FEATURES_COMPLETE_NOT_DECODER_FITTED', 'roots': count,
        'runs': list(RUNS), 'checkpoint_bindings': checkpoint_bindings,
        'prediction_spec_sha256': sha(spec_path), 'feature_names': names,
        'tensor_bindings': tensor_bindings, 'consequence_recorder_bindings': recorder_bindings,
        'paired_inputs': 'Both rendering features and paired-mean-raw feature panel retained',
        'teacher_or_selected_id_in_features': False, 'invocation_seconds': time.perf_counter() - start,
        'peak_cuda_bytes': torch.cuda.max_memory_allocated(), 'reused_roots': reused,
        'required_next': ['Freeze decoder ABI/dose using TRAIN feature census', 'TRAIN fit',
                          'fixed DEV ranking/oracle substitutions', 'conditional ablations', 'replay and seal'],
        'DEV_decision_scored': False, 'protected_evaluation_opened': False})


if __name__ == '__main__':
    run_builder()

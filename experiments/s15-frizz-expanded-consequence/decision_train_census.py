"""Streaming TRAIN-only consequence-feature/support census, not a decoder fit."""
from collections import Counter
from common import *
from decision_model import RootNormalizer, certified_cost_order
from decision_metrics import observable_menu
from record_consequences import RUNS

SPEC_NAME = 'DECISION-CENSUS-SPECIFICATION-v01.json'
READY_NAME = 'TRAIN-CONSEQUENCE-FEATURES-READY-v01.json'
DONE_NAME = 'TRAIN-DECISION-CENSUS-v01.json'
PANELS = ('view-0', 'view-1', 'paired-mean-raw')


class Moments:
    def __init__(self, dimensions):
        self.normalizer = RootNormalizer(dimensions)
        self.minimum = torch.full((dimensions,), float('inf'), dtype=torch.float64)
        self.maximum = torch.full((dimensions,), -float('inf'), dtype=torch.float64)
        self.candidates = 0

    def add(self, features):
        if features.dtype != torch.float32:
            raise ValueError('frozen Float32 feature ABI')
        self.normalizer.add(features, 'TRAIN')
        self.minimum = torch.minimum(self.minimum, features.double().amin(0))
        self.maximum = torch.maximum(self.maximum, features.double().amax(0))
        self.candidates += len(features)

    def report(self):
        stats = self.normalizer.finish()
        return {**{k: v.tolist() if isinstance(v, torch.Tensor) else v for k, v in stats.items()},
                'candidates': self.candidates, 'minimum': self.minimum.tolist(),
                'maximum': self.maximum.tolist(),
                'constant_coordinates': (self.minimum == self.maximum).nonzero().flatten().tolist()}


class Census:
    def __init__(self, dimensions, runs=RUNS):
        self.runs = tuple(runs)
        self.moments = {run: {panel: Moments(dimensions) for panel in PANELS} for run in runs}
        self.both_views = {run: Moments(dimensions) for run in runs}
        self.common_both_views = Moments(dimensions)
        self.root_ids, self.families = set(), Counter()
        self.counts, self.statuses, self.types, self.menu_sizes = Counter(), Counter(), Counter(), Counter()

    def add(self, row, target):
        if set(row) != {'root_id', 'family_id', 'candidate_ids', 'by_run'}:
            raise ValueError('unexpected feature metadata/teacher field')
        for name in ('root_id', 'family_id', 'candidate_ids'):
            if row[name] != target[name]:
                raise ValueError('TRAIN census join ' + name)
        if row['root_id'] in self.root_ids:
            raise ValueError('duplicate TRAIN root')
        ids = row['candidate_ids']
        if not ids or len(ids) != len(set(ids)):
            raise ValueError('public candidate identity')
        views = target['public_views']
        if len(views) != 2 or any([a['id'] for a in v['actions']] != ids for v in views):
            raise ValueError('paired public candidate identity')
        if views[0]['actions'] != views[1]['actions'] or views[0]['goal'] != views[1]['goal']:
            raise ValueError('paired public candidate/goal semantics')
        if set(row['by_run']) != set(self.runs):
            raise ValueError('all-six frozen run panel')
        # Every shape is checked before any moments from this root are accepted.
        for run in self.runs:
            values = row['by_run'][run]
            if set(values) != {'views', 'paired_mean_raw'} or len(values['views']) != 2:
                raise ValueError('grouped feature panels')
            for features in (*values['views'], values['paired_mean_raw']):
                if features.shape != (len(ids), len(self.common_both_views.minimum)):
                    raise ValueError('feature/candidate shape')
                if features.dtype != torch.float32 or not torch.isfinite(features).all():
                    raise ValueError('feature Float32/finite contract')
        teacher = target['teachers']
        allowed = observable_menu(teacher['observable_legality'], teacher['permission'])
        plan = certified_cost_order(teacher, allowed, teacher['edge_cost'])
        action_types = [a['type'] for a in views[0]['actions']]
        same_type = sum(action_types[plan.ids[i]] == action_types[plan.ids[j]]
                        for i, j in zip(plan.shorter.tolist(), plan.longer.tolist(), strict=True))
        wait_pairs = sum((action_types[plan.ids[i]] == 'WAIT') != (action_types[plan.ids[j]] == 'WAIT')
                         for i, j in zip(plan.shorter.tolist(), plan.longer.tolist(), strict=True))
        self.counts.update({'roots': 1, 'candidates': len(ids), 'retained_public_candidates': int(allowed.sum()),
            'roots_with_strict_cost_order': int(plan.pairs > 0), 'strict_cost_pairs': plan.pairs,
            'same_type_strict_cost_pairs': same_type, 'cross_type_strict_cost_pairs': plan.pairs - same_type,
            'WAIT_strict_cost_pairs': wait_pairs,
            'available_legal_successors': int(teacher['legal_successor_mask'].sum())})
        legal = teacher['legal_successor_mask'].bool()
        for k, name in enumerate(('distance', 'environment_cost', 'policy_cost')):
            finite = legal & teacher['numeric_mask'][:, k]
            self.counts[name + '_finite_candidates'] += int(finite.sum())
            self.counts[name + '_null_available_candidates'] += int((legal & ~finite).sum())
        self.statuses.update(teacher['observable_legality'])
        self.types.update(action_types)
        self.menu_sizes[len(ids)] += 1
        self.root_ids.add(row['root_id'])
        self.families[row['family_id']] += 1
        for run in self.runs:
            values = row['by_run'][run]
            for panel, features in zip(PANELS, (*values['views'], values['paired_mean_raw']), strict=True):
                self.moments[run][panel].add(features)
            for features in values['views']:
                self.both_views[run].add(features)
                self.common_both_views.add(features)

    def report(self):
        return {'supports': dict(self.counts), 'families': len(self.families),
            'roots_per_family_supports': dict(Counter(self.families.values())),
            'observable_status_candidate_supports': dict(self.statuses),
            'action_type_candidate_supports': dict(self.types), 'candidate_count_root_supports': dict(self.menu_sizes),
            'per_run_panels': {run: {p: m.report() for p, m in panels.items()}
                               for run, panels in self.moments.items()},
            'per_run_both_renderings': {run: m.report() for run, m in self.both_views.items()},
            'common_all_run_both_renderings': self.common_both_views.report(),
            'normalization_policy': 'Each canonical root/view/run contributes equally; paired mean is reporting only',
            'cost_order_teacher': 'Public edge cost + certified remaining policy cost; no selected-ID use',
            'normalization_options': 'Statistical census only; decoder choice/dose still must be frozen'}


def run_census():
    # Stage guard is first: no feature, target, model or DEV contact while queued.
    ready_path = OUT / READY_NAME
    ready = read(ready_path)
    if ready['status'] != 'TRAIN_FEATURES_COMPLETE_NOT_DECODER_FITTED' or ready['roots'] != 42000:
        raise ValueError('complete TRAIN features required before census')
    spec_path = OUT / SPEC_NAME
    spec = read(spec_path)
    for name, expected in spec['sources'].items():
        if sha(HERE / name) != expected:
            raise ValueError('census source drift ' + name)
    for name, expected in spec['inputs'].items():
        if sha(OUT / name) != expected:
            raise ValueError('census input drift ' + name)
    if (OUT / DONE_NAME).exists():
        raise ValueError('preserve completed TRAIN census')
    if ready['prediction_spec_sha256'] != spec['inputs']['DECISION-PREDICTION-SPECIFICATION-v01.json']:
        raise ValueError('TRAIN feature prediction identity')
    torch.set_num_threads(4)
    start = time.perf_counter()
    census = Census(len(ready['feature_names']))
    folder = CACHE / 'decision-features-v01' / 'TRAIN'
    paths = sorted(folder.glob('*.pt'))
    if set(map(str, paths)) != set(ready['tensor_bindings']):
        raise ValueError('complete TRAIN feature file set')
    seen = 0
    for path in paths:
        if int(path.stem) != seen or sha(path) != ready['tensor_bindings'][str(path)]:
            raise ValueError('contiguous hash-bound TRAIN feature prefix')
        saved, targets = load(path), load(CACHE / 'TRAIN-targets' / path.name)
        if (saved['spec_sha256'] != ready['prediction_spec_sha256']
                or saved['checkpoint_bindings'] != ready['checkpoint_bindings']
                or saved['feature_names'] != ready['feature_names']):
            raise ValueError('TRAIN feature ABI/checkpoint identity')
        for row, target in zip(saved['roots'], targets, strict=True):
            census.add(row, target)
            seen += 1
        if seen % 3200 == 0:
            print('TRAIN DECISION CENSUS', seen, flush=True)
    if seen != 42000 or any(n != 2 for n in census.families.values()):
        raise ValueError('TRAIN root/paired-family population')
    receipt(OUT / DONE_NAME, {'status': 'PASS_TRAIN_CENSUS_NOT_DECODER_FITTED', **census.report(),
        'feature_names': ready['feature_names'], 'spec_sha256': sha(spec_path),
        'TRAIN_features_ready_sha256': sha(ready_path), 'checkpoint_bindings': ready['checkpoint_bindings'],
        'elapsed_seconds': time.perf_counter() - start, 'decoder_training_started': False,
        'DEV_decision_scored': False, 'protected_evaluation_opened': False})


if __name__ == '__main__':
    run_census()

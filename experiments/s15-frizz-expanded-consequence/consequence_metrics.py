"""Streaming consequence metrics; every denominator remains explicit."""
import torch

EFFECTS = ('actual_facts_added', 'actual_facts_removed', 'effects_add', 'effects_remove')
GOALS = ('goal_added', 'goal_removed', 'goal_progressing')
REACH = ('dead_end', 'policy_unreachable', 'terminal')
NUMERIC = ('distance', 'environment_cost', 'policy_cost')
SCALES = (8., 24., 24.)


def ratio(a, b):
    return a / b if b else None


class Mean:
    def __init__(self):
        self.total = 0.
        self.support = 0

    def add(self, values):
        x = torch.as_tensor(values, dtype=torch.float64)
        if not torch.isfinite(x).all():
            raise ValueError('nonfinite scored value')
        self.total += float(x.sum())
        self.support += x.numel()

    def report(self):
        return {'mean': ratio(self.total, self.support), 'support': self.support}


class Binary:
    def __init__(self):
        self.confusion = torch.zeros(2, 2, dtype=torch.int64)
        self.root_class_supports = torch.zeros(2, dtype=torch.int64)
        self.root_accuracy = Mean()

    def add(self, truth, prediction):
        y, p = truth.bool().flatten(), prediction.bool().flatten()
        if y.shape != p.shape:
            raise ValueError('binary shape mismatch')
        self.confusion += torch.bincount(y.long() * 2 + p.long(), minlength=4).reshape(2, 2)
        if len(y):
            self.root_class_supports[y.long().unique()] += 1
            self.root_accuracy.add((y == p).double().mean())

    def report(self):
        tn, fp, fn, tp = self.confusion.flatten().tolist()
        recalls = [ratio(tn, tn + fp), ratio(tp, tp + fn)]
        present = [x for x in recalls if x is not None]
        return {'confusion_truth_rows': self.confusion.tolist(), 'support': tn + fp + fn + tp,
                'negative_support': tn + fp, 'positive_support': tp + fn,
                'root_class_supports': self.root_class_supports.tolist(),
                'root_average_accuracy': self.root_accuracy.report(),
                'precision': ratio(tp, tp + fp), 'recall': recalls[1],
                'F1': ratio(2 * tp, 2 * tp + fp + fn),
                'balanced_accuracy': sum(present) / len(present) if present else None,
                'classes_present': len(present)}


class Ordered:
    def __init__(self, classes):
        self.confusion = torch.zeros(classes, classes, dtype=torch.int64)
        self.root_class_supports = torch.zeros(classes, dtype=torch.int64)
        self.root_regression_error = Mean()
        self.regression_error, self.class_error = Mean(), Mean()
        self.ranges = {k: Mean() for k in ('0', '1-3', '4-6', '7+')}

    def add(self, truth, regression, prediction):
        y, p = truth.long(), prediction.long()
        n = len(self.confusion)
        if ((y < 0) | (y >= n) | (p < 0) | (p >= n)).any():
            raise ValueError('numeric class outside frozen TRAIN range')
        self.confusion += torch.bincount(y * n + p, minlength=n * n).reshape(n, n)
        error = (regression.double() - y.double()).abs()
        if len(y):
            self.root_class_supports[y.unique()] += 1
            self.root_regression_error.add(error.mean())
        self.regression_error.add(error)
        self.class_error.add((p - y).abs())
        for name, mask in (('0', y == 0), ('1-3', (y >= 1) & (y <= 3)),
                           ('4-6', (y >= 4) & (y <= 6)), ('7+', y >= 7)):
            self.ranges[name].add(error[mask])

    def report(self):
        supports = self.confusion.sum(1)
        recalls = self.confusion.diag().double()[supports > 0] / supports[supports > 0]
        return {'support': int(supports.sum()), 'class_supports': supports.tolist(),
                'root_class_supports': self.root_class_supports.tolist(),
                'underpowered_classes_by_200_root_floor': (self.root_class_supports < 200).nonzero().flatten().tolist(),
                'confusion_truth_rows': self.confusion.tolist(),
                'accuracy': ratio(int(self.confusion.diag().sum()), int(supports.sum())),
                'macro_recall': float(recalls.mean()) if len(recalls) else None,
                'classes_present': len(recalls), 'regression_MAE': self.regression_error.report(),
                'root_average_regression_MAE': self.root_regression_error.report(),
                'classification_ordinal_MAE': self.class_error.report(),
                'regression_MAE_by_range': {k: v.report() for k, v in self.ranges.items()}}


class Effect:
    def __init__(self):
        self.binary = Binary()
        self.candidate_exact, self.root_exact, self.root_F1 = Mean(), Mean(), Mean()
        self.zero_candidate_exact = Mean()

    def add(self, truth, prediction):
        self.binary.add(truth, prediction)
        exact = (truth.bool() == prediction).all(-1)
        self.candidate_exact.add(exact)
        self.root_exact.add(exact.all())
        self.zero_candidate_exact.add(exact[~truth.bool().any(-1)])
        y, p = truth.bool(), prediction
        tp = int((y & p).sum())
        denominator = int(y.sum() + p.sum())
        if denominator:
            self.root_F1.add(2 * tp / denominator)

    def report(self):
        return {'micro': self.binary.report(), 'exact_candidate_sets': self.candidate_exact.report(),
                'exact_root_sets': self.root_exact.report(), 'root_average_F1': self.root_F1.report(),
                'known_zero_exact_candidate_sets': self.zero_candidate_exact.report()}


class Panel:
    def __init__(self):
        self.roots = self.eligible_roots = self.legal_candidates = self.unscored_candidates = 0
        self.effects = {k: Effect() for k in EFFECTS}
        self.goal = {k: Binary() for k in GOALS}
        self.reach = {k: Binary() for k in REACH}
        self.numeric = {k: Ordered(n) for k, n in zip(NUMERIC, (9, 25, 25))}
        self.overlap = {k: Mean() for k in ('actual', 'operator')}
        self.wait = {k: Mean() for k in ('operator_zero', 'actual_exact', 'actual_zero_exact')}
        self.ordering = {view: {kind: {'pairs': Mean(), 'roots': Mean(), 'predicted_ties': 0}
                                      for kind in ('all', 'same_type', 'cross_type', 'WAIT_vs_progress')}
                         for view in ('utility', 'regression_distance', 'expected_distance')}
        self.true_distance_ties = 0
        self.state_separation = Mean()

    def add(self, out, t, action_types):
        self.roots += 1
        legal = t['legal_successor_mask'].bool()
        self.legal_candidates += int(legal.sum())
        self.unscored_candidates += int((~legal).sum())
        if not legal.any():
            return
        self.eligible_roots += 1
        ep = out['effects'] > 0
        for k, name in enumerate(EFFECTS):
            self.effects[name].add(t['effects'][legal, :, k], ep[legal, :, k])
        for k, name in enumerate(GOALS):
            self.goal[name].add(t['goal'][legal, k], out['goal'][legal, k] > 0)
        for k, name in enumerate(REACH):
            self.reach[name].add(t['reach'][legal, k], out['reach'][legal, k] > 0)
        for k, name in enumerate(NUMERIC):
            finite = legal & t['numeric_mask'][:, k]
            self.numeric[name].add(t['numeric'][finite, k], out['numeric'][finite, k] * SCALES[k],
                                   out[name][finite].argmax(-1))
        for name, a, b in (('actual', 0, 1), ('operator', 2, 3)):
            self.overlap[name].add((ep[legal, :, a] & ep[legal, :, b]).any(-1))
        wait = legal & torch.tensor([x == 'WAIT' for x in action_types])
        if wait.any():
            self.wait['operator_zero'].add(~ep[wait, :, 2:].any(dim=(-1, -2)))
            actual_exact = (ep[wait, :, :2] == t['effects'][wait, :, :2].bool()).all(dim=(-1, -2))
            self.wait['actual_exact'].add(actual_exact)
            actual_zero = ~t['effects'][wait, :, :2].bool().any(dim=(-1, -2))
            self.wait['actual_zero_exact'].add(actual_exact[actual_zero])
        self.add_ordering(out, t, action_types)

    def add_ordering(self, out, t, action_types):
        mask = t['legal_successor_mask'] & t['numeric_mask'][:, 0]
        ids = mask.nonzero().flatten()
        if len(ids) < 2:
            return
        y = t['numeric'][ids, 0]
        pairs = y[:, None] < y[None, :]
        self.true_distance_ties += int(torch.triu(y[:, None] == y[None, :], diagonal=1).sum())
        types = [action_types[i] for i in ids.tolist()]
        same = torch.tensor([[a == b for b in types] for a in types])
        wait = torch.tensor([x == 'WAIT' for x in types])
        masks = {'all': pairs, 'same_type': pairs & same, 'cross_type': pairs & ~same,
                 'WAIT_vs_progress': pairs & (wait[:, None] ^ wait[None, :])}
        expected = out['distance'].softmax(-1) @ torch.arange(9, dtype=out['distance'].dtype)
        scores = {'utility': out['utility'], 'regression_distance': -out['numeric'][:, 0] * 8,
                  'expected_distance': -expected}
        for view, values in scores.items():
            values = values[ids]
            difference = values[:, None] - values[None, :]
            for kind, m in masks.items():
                if m.any():
                    result = self.ordering[view][kind]
                    correct = difference[m] > 0
                    result['pairs'].add(correct)
                    result['roots'].add(correct.double().mean())
                    result['predicted_ties'] += int((difference[m] == 0).sum())
        if masks['same_type'].any():
            z = out['state'][ids]
            self.state_separation.add(torch.linalg.vector_norm(z[:, None] - z[None, :], dim=-1)[masks['same_type']])

    def report(self):
        return {'roots': self.roots, 'eligible_roots': self.eligible_roots,
                'legal_candidates': self.legal_candidates, 'unscored_candidates': self.unscored_candidates,
                'effects': {k: v.report() for k, v in self.effects.items()},
                'goal': {k: v.report() for k, v in self.goal.items()},
                'reachability': {k: v.report() for k, v in self.reach.items()},
                'numeric': {k: v.report() for k, v in self.numeric.items()},
                'effect_overlap_rate': {k: v.report() for k, v in self.overlap.items()},
                'WAIT': {k: v.report() for k, v in self.wait.items()},
                'ordering': {v: {k: {'pair_accuracy': x['pairs'].report(),
                                      'root_average_accuracy': x['roots'].report(),
                                      'predicted_ties': x['predicted_ties']} for k, x in kinds.items()}
                             for v, kinds in self.ordering.items()},
                'true_distance_tie_pairs': self.true_distance_ties,
                'same_type_strict_distance_state_separation': self.state_separation.report()}

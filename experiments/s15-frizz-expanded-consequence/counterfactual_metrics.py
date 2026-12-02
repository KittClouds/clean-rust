"""Matched intervention and paired-renderer diagnostics on CPU predictions."""
import torch
from consequence_metrics import Mean, EFFECTS, GOALS, REACH, NUMERIC, SCALES


class Change:
    def __init__(self):
        self.changed_direction = Mean()
        self.family_average_changed_direction = Mean()
        self.unchanged_stability = Mean()
        self.family_average_unchanged_stability = Mean()
        self.unchanged_absolute_movement = Mean()
        self.exact_change_pattern = Mean()

    def add(self, truth_delta, prediction_delta):
        changed = truth_delta != 0
        correct = torch.sign(truth_delta) == torch.sign(prediction_delta)
        self.changed_direction.add(correct[changed])
        if changed.any():
            self.family_average_changed_direction.add(correct[changed].double().mean())
        self.unchanged_stability.add((prediction_delta == 0)[~changed])
        if (~changed).any():
            self.family_average_unchanged_stability.add((prediction_delta[~changed] == 0).double().mean())
        self.unchanged_absolute_movement.add(prediction_delta[~changed].abs())
        if correct.numel():
            self.exact_change_pattern.add(correct.all())

    def report(self):
        return {'changed_direction_accuracy': self.changed_direction.report(),
                'family_average_changed_direction_accuracy': self.family_average_changed_direction.report(),
                'unchanged_prediction_stability': self.unchanged_stability.report(),
                'family_average_unchanged_prediction_stability': self.family_average_unchanged_stability.report(),
                'unchanged_absolute_prediction_movement': self.unchanged_absolute_movement.report(),
                'exact_family_change_pattern': self.exact_change_pattern.report()}


class Counterfactual:
    def __init__(self):
        self.families = self.missing_ids = self.new_ids = self.changed_bindings = 0
        self.shared_candidates = self.applicability_changes = 0
        self.missing_facts = self.new_facts = 0
        self.fields = {name: Change() for name in EFFECTS + GOALS + REACH}
        self.numeric = {name: {kind: Change() for kind in ('regression', 'classification')}
                        for name in NUMERIC}
        self.numeric_delta_error = {name: Mean() for name in NUMERIC}

    def add(self, left, right):
        if left['family_id'] != right['family_id'] or left['root_id'] == right['root_id']:
            raise ValueError('counterfactual family identity mismatch')
        self.families += 1
        li = {c: i for i, c in enumerate(left['candidate_ids'])}
        ri = {c: i for i, c in enumerate(right['candidate_ids'])}
        self.missing_ids += len(li.keys() - ri.keys())
        self.new_ids += len(ri.keys() - li.keys())
        common = sorted(li.keys() & ri.keys())
        same = [c for c in common if left['actions'][c] == right['actions'][c]]
        self.changed_bindings += len(common) - len(same)
        self.shared_candidates += len(same)
        if not same:
            return
        a, b = torch.tensor([li[c] for c in same]), torch.tensor([ri[c] for c in same])
        lt, rt = left['teachers'], right['teachers']
        lo, ro = left['prediction'], right['prediction']
        lm, rm = lt['legal_successor_mask'][a], rt['legal_successor_mask'][b]
        self.applicability_changes += int((lm != rm).sum())
        both = lm & rm
        a, b = a[both], b[both]
        if not len(a):
            return
        lf = {tuple(k): i for i, k in enumerate(left['fact_keys'])}
        rf = {tuple(k): i for i, k in enumerate(right['fact_keys'])}
        self.missing_facts += len(lf.keys() - rf.keys())
        self.new_facts += len(rf.keys() - lf.keys())
        facts = sorted(lf.keys() & rf.keys())
        f1, f2 = [lf[f] for f in facts], [rf[f] for f in facts]
        for k, name in enumerate(EFFECTS):
            y1, y2 = lt['effects'][a][:, f1, k], rt['effects'][b][:, f2, k]
            p1, p2 = lo['effects'][a][:, f1, k] > 0, ro['effects'][b][:, f2, k] > 0
            self.fields[name].add(y2 - y1, p2.long() - p1.long())
        for names, field in ((GOALS, 'goal'), (REACH, 'reach')):
            for k, name in enumerate(names):
                y1, y2 = lt[field][a, k], rt[field][b, k]
                p1, p2 = lo[field][a, k] > 0, ro[field][b, k] > 0
                self.fields[name].add(y2 - y1, p2.long() - p1.long())
        for k, name in enumerate(NUMERIC):
            finite = lt['numeric_mask'][a, k] & rt['numeric_mask'][b, k]
            aa, bb = a[finite], b[finite]
            ydelta = rt['numeric'][bb, k] - lt['numeric'][aa, k]
            delta = (ro['numeric'][bb, k] - lo['numeric'][aa, k]) * SCALES[k]
            cdelta = ro[name][bb].argmax(-1) - lo[name][aa].argmax(-1)
            self.numeric[name]['regression'].add(ydelta, delta)
            self.numeric[name]['classification'].add(ydelta, cdelta)
            self.numeric_delta_error[name].add((delta - ydelta).abs())

    def report(self):
        return {'families': self.families, 'shared_candidate_identities': self.shared_candidates,
                'missing_candidate_ids': self.missing_ids, 'new_candidate_ids': self.new_ids,
                'shared_ids_with_changed_action_bindings': self.changed_bindings,
                'legal_successor_applicability_changes': self.applicability_changes,
                'missing_fact_queries': self.missing_facts, 'new_fact_queries': self.new_facts,
                'binary_fields': {k: v.report() for k, v in self.fields.items()},
                'numeric_fields': {k: {view: v.report() for view, v in x.items()}
                                   for k, x in self.numeric.items()},
                'numeric_delta_MAE': {k: v.report() for k, v in self.numeric_delta_error.items()}}


class Renderer:
    def __init__(self):
        self.roots = 0
        self.binary = {name: Mean() for name in EFFECTS + GOALS + REACH}
        self.numeric = {name: Mean() for name in NUMERIC}
        self.state_cosine = Mean()

    def add(self, first, second, teachers):
        self.roots += 1
        legal = teachers['legal_successor_mask']
        for k, name in enumerate(EFFECTS):
            self.binary[name].add((first['effects'][legal, :, k] > 0) != (second['effects'][legal, :, k] > 0))
        for names, field in ((GOALS, 'goal'), (REACH, 'reach')):
            for k, name in enumerate(names):
                self.binary[name].add((first[field][legal, k] > 0) != (second[field][legal, k] > 0))
        for k, name in enumerate(NUMERIC):
            finite = legal & teachers['numeric_mask'][:, k]
            self.numeric[name].add((first['numeric'][finite, k] - second['numeric'][finite, k]).abs() * SCALES[k])
        self.state_cosine.add(torch.nn.functional.cosine_similarity(first['state'][legal], second['state'][legal]))

    def report(self):
        return {'roots': self.roots, 'binary_disagreement': {k: v.report() for k, v in self.binary.items()},
                'numeric_absolute_disagreement': {k: v.report() for k, v in self.numeric.items()},
                'candidate_state_cosine': self.state_cosine.report()}

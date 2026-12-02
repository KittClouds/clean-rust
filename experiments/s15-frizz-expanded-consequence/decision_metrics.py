"""Prepared decision diagnostics; teacher endpoints never alter the menu/scores."""
from collections import Counter
import torch
from consequence_metrics import Mean, ratio

STATUSES = {'CERTAIN_LEGAL', 'CERTAIN_ILLEGAL', 'UNRESOLVED'}


def observable_menu(statuses, permissions):
    """Only public prohibition removes a candidate; unknown competitors survive."""
    if any(x not in STATUSES for x in statuses):
        raise ValueError('unknown observable status')
    permission = torch.as_tensor(permissions, dtype=torch.bool)
    if permission.shape != (len(statuses),):
        raise ValueError('public permission shape')
    return permission & torch.tensor([x != 'CERTAIN_ILLEGAL' for x in statuses])


def rank_menu(scores, allowed):
    """Stable descending rank; a tie follows the public menu order, not gold."""
    scores = torch.as_tensor(scores)
    allowed = torch.as_tensor(allowed, dtype=torch.bool)
    if scores.ndim != 1 or scores.shape != allowed.shape:
        raise ValueError('score/menu shape')
    if not torch.isfinite(scores).all():
        raise ValueError('nonfinite candidate score')
    indices = allowed.nonzero().flatten()
    return indices[torch.argsort(scores[indices], descending=True, stable=True)].tolist()


def count_band(count):
    for limit, name in ((8, '1-8'), (16, '9-16'), (32, '17-32'), (64, '33-64')):
        if count <= limit:
            return name
    return '65+'


class Ranking:
    def __init__(self):
        self.roots = 0
        self.menu_empty = 0
        self.selected_exclusions, self.optimal_exclusions = Counter(), Counter()
        self.selected = {k: Mean() for k in ('retention', 'MRR', 'top1', 'top3', 'top5')}
        self.optimal = {k: Mean() for k in ('retention', 'MRR', 'top1', 'top3', 'top5')}
        self.selected_ranks, self.best_optimal_ranks = Counter(), Counter()
        self.menu_sizes, self.retained_sizes = Counter(), Counter()

    @staticmethod
    def add_endpoint(metrics, ranks, rank):
        metrics['retention'].add(rank is not None)
        metrics['MRR'].add(1. / rank if rank is not None else 0.)
        for k in (1, 3, 5):
            metrics['top' + str(k)].add(rank is not None and rank <= k)
        ranks[str(rank) if rank is not None else 'FILTERED_OR_EMPTY'] += 1

    def add(self, scores, allowed, candidate_ids, teacher):
        if len(candidate_ids) != len(set(candidate_ids)):
            raise ValueError('duplicate public candidate identity')
        if len(candidate_ids) != len(scores):
            raise ValueError('candidate score identity length')
        order = rank_menu(scores, allowed)
        positions = {candidate_ids[i]: rank for rank, i in enumerate(order, 1)}
        self.roots += 1
        self.menu_empty += not order
        self.menu_sizes[len(candidate_ids)] += 1
        self.retained_sizes[len(order)] += 1
        selected = teacher['selected_action_id']
        if not teacher['selected_action_mask']:
            self.selected_exclusions['TARGET_MASKED'] += 1
        elif selected not in candidate_ids:
            self.selected_exclusions['TARGET_ABSENT_FROM_PUBLIC_MENU'] += 1
        else:
            self.add_endpoint(self.selected, self.selected_ranks, positions.get(selected))
        optimum = teacher['optimal_action_ids']
        if not teacher['optimal_set_mask']:
            self.optimal_exclusions['TARGET_MASKED'] += 1
        elif not optimum:
            self.optimal_exclusions['EMPTY_OPTIMAL_SET'] += 1
        elif len(optimum) != len(set(optimum)):
            raise ValueError('duplicate optimal-set target')
        elif any(x not in candidate_ids for x in optimum):
            self.optimal_exclusions['TARGET_ABSENT_FROM_PUBLIC_MENU'] += 1
        else:
            retained = [positions[x] for x in optimum if x in positions]
            self.add_endpoint(self.optimal, self.best_optimal_ranks, min(retained) if retained else None)

    def report(self):
        return {'roots': self.roots, 'empty_retained_menus': self.menu_empty,
                'public_candidate_count_root_supports': dict(self.menu_sizes),
                'retained_candidate_count_root_supports': dict(self.retained_sizes),
                'exact_logged_selection': {k: m.report() for k, m in self.selected.items()},
                'optimal_set': {k: m.report() for k, m in self.optimal.items()},
                'selected_rank_root_supports': dict(self.selected_ranks),
                'best_optimal_rank_root_supports': dict(self.best_optimal_ranks),
                'selected_exclusions': dict(self.selected_exclusions),
                'optimal_exclusions': dict(self.optimal_exclusions)}


class DecisionPanel:
    """Unrestricted primary menu plus gold selected-type diagnostic only."""
    def __init__(self):
        self.full = Ranking()
        self.same_type = Ranking()
        self.same_type_exclusions = Counter()
        self.count_slices = {}
        self.type_slices = {}
        self.root_observations = []

    def add(self, scores, allowed, candidate_ids, action_types, teacher, root_id, family_id):
        if len(action_types) != len(candidate_ids):
            raise ValueError('action type identity length')
        self.full.add(scores, allowed, candidate_ids, teacher)
        band = count_band(len(candidate_ids))
        self.count_slices.setdefault(band, Ranking()).add(scores, allowed, candidate_ids, teacher)
        selected = teacher['selected_action_id']
        if not teacher['selected_action_mask']:
            self.same_type_exclusions['TARGET_MASKED'] += 1
        elif selected not in candidate_ids:
            self.same_type_exclusions['TARGET_ABSENT_FROM_PUBLIC_MENU'] += 1
        else:
            selected_type = action_types[candidate_ids.index(selected)]
            same = torch.tensor([x == selected_type for x in action_types])
            # Optimal actions outside the diagnostic type are not silently moved
            # inside it. A missing in-type optimum remains a filtered miss.
            self.same_type.add(scores, allowed & same, candidate_ids, teacher)
            self.type_slices.setdefault(selected_type, Ranking()).add(
                scores, allowed & same, candidate_ids, teacher)
        order = rank_menu(scores, allowed)
        pred = candidate_ids[order[0]] if order else None
        exact_eligible = bool(teacher['selected_action_mask'] and selected in candidate_ids)
        optimum = teacher['optimal_action_ids']
        optimal_eligible = bool(teacher['optimal_set_mask'] and optimum
                                and all(x in candidate_ids for x in optimum))
        self.root_observations.append({'root_id': root_id, 'family_id': family_id,
            'exact_eligible': exact_eligible, 'exact_hit': pred == selected if exact_eligible else None,
            'optimal_eligible': optimal_eligible, 'optimal_hit': pred in optimum if optimal_eligible else None,
            'uniform_exact_reference': ratio(1, int(allowed.sum()))
                if exact_eligible and selected in [candidate_ids[i] for i in order] else
                (0. if exact_eligible else None)})

    def report(self):
        return {'unrestricted': self.full.report(), 'gold_selected_type_diagnostic': self.same_type.report(),
                'gold_type_exclusions': dict(self.same_type_exclusions),
                'candidate_count_slices': {k: v.report() for k, v in self.count_slices.items()},
                'selected_type_slices': {k: v.report() for k, v in self.type_slices.items()},
                'root_observations': self.root_observations,
                'tie_rule': 'Stable public candidate order; no target-dependent tie break',
                'filter': 'Public permission and observable CERTAIN_ILLEGAL only; UNRESOLVED retained'}

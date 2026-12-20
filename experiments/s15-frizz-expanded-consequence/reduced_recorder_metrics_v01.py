"""Reduced-campaign reporting extensions; no decoder or threshold selection."""
import torch
from consequence_metrics import Panel, Mean, NUMERIC, SCALES


KINDS = ('all', 'same_type', 'cross_type', 'WAIT_vs_progress')


def derived_utility(prediction):
    """The unused random legacy utility head must never become a ranking result."""
    result = dict(prediction)
    result['utility'] = -result['numeric'][:, 0] * SCALES[0]
    if any(not torch.isfinite(value).all() for value in result.values()):
        raise ValueError('nonfinite reduced reporting output')
    return result


def candidate_count_range(count):
    if count < 1:
        raise ValueError('empty candidate menu')
    return '1-8' if count <= 8 else ('9-16' if count <= 16 else (
        '17-32' if count <= 32 else ('33-64' if count <= 64 else '65+')))


class ReducedPanel(Panel):
    def __init__(self):
        super().__init__()
        self.cost_order = {
            name: {view: {kind: {'pairs': Mean(), 'roots': Mean(), 'predicted_ties': 0}
                          for kind in KINDS} for view in ('regression', 'expected_classification')}
            for name in NUMERIC[1:]}
        self.cost_ties = {name: 0 for name in NUMERIC[1:]}

    def add_ordering(self, out, teachers, action_types):
        super().add_ordering(out, teachers, action_types)
        for column, name in enumerate(NUMERIC[1:], 1):
            mask = teachers['legal_successor_mask'] & teachers['numeric_mask'][:, column]
            ids = mask.nonzero().flatten()
            if len(ids) < 2:
                continue
            truth = teachers['numeric'][ids, column]
            strict = truth[:, None] < truth[None, :]
            self.cost_ties[name] += int(torch.triu(truth[:, None] == truth[None, :], diagonal=1).sum())
            types = [action_types[i] for i in ids.tolist()]
            same = torch.tensor([[a == b for b in types] for a in types])
            wait = torch.tensor([kind == 'WAIT' for kind in types])
            masks = {'all': strict, 'same_type': strict & same, 'cross_type': strict & ~same,
                     'WAIT_vs_progress': strict & (wait[:, None] ^ wait[None, :])}
            expected = out[name].softmax(-1) @ torch.arange(out[name].shape[-1], dtype=out[name].dtype)
            scores = {'regression': -out['numeric'][:, column] * SCALES[column],
                      'expected_classification': -expected}
            for view, score in scores.items():
                delta = score[ids, None] - score[ids][None, :]
                for kind, selected in masks.items():
                    if selected.any():
                        cell = self.cost_order[name][view][kind]
                        correct = delta[selected] > 0
                        cell['pairs'].add(correct)
                        cell['roots'].add(correct.double().mean())
                        cell['predicted_ties'] += int((delta[selected] == 0).sum())

    def report(self):
        result = super().report()
        # This duplicates regression-distance ordering, not an acquired utility.
        result['ordering'].pop('utility')
        result['cost_ordering'] = {
            name: {view: {kind: {'pair_accuracy': cell['pairs'].report(),
                                'root_average_accuracy': cell['roots'].report(),
                                'predicted_ties': cell['predicted_ties']}
                          for kind, cell in kinds.items()} for view, kinds in views.items()}
            for name, views in self.cost_order.items()}
        result['true_cost_tie_pairs'] = dict(self.cost_ties)
        return result

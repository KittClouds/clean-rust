"""Offline D07 panel and leakage-contract tests; no encoder inference."""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
sys.path[:0] = [str(HERE), str(SSA)]

from panel_d07 import (CELLS, LOW_IDS, PROTOCOL, TRAIN_IDS, anonymized_template,
                       build_evaluation, build_training, select_name_rosters)
from run_d07 import _score

D02_ROOT = Path('C:/phoenix-target-overgraph/ssa-02-20261011-v01/development-v04')
D03_OUT = Path('C:/phoenix-target-overgraph/ssa-d03-binding-test-20261018-v04')
D04_OUT = Path('C:/phoenix-target-overgraph/ssa-d04-role-accessibility-20261018-v02')
D05_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
D05LEX_OUT = Path('C:/phoenix-target-overgraph/ssa-d05-lexical-20261018-v01')
D06_OUT = Path('C:/phoenix-target-overgraph/ssa-d06-supervision-support-20261018-v01')


def _jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding='utf-8').splitlines() if line]


def _prior_names() -> set[str]:
    result: set[str] = set()
    for root in (D02_ROOT, D03_OUT, D04_OUT, D05_OUT, D05LEX_OUT, D06_OUT):
        for name in ('INPUTS.jsonl', 'TRAINING-INPUTS.jsonl'):
            path = root / name
            if path.exists():
                for row in _jsonl(path):
                    result.update(entity['name'].casefold() for entity in row.get('entities', []))
    return result


def _heldout_templates() -> set[str]:
    result = set()
    for frame in PROTOCOL['frames']['heldout']:
        result.add(anonymized_template(frame['active'].format(agent='ENTITY_A', recipient='ENTITY_B'),
                                       ('ENTITY_A', 'ENTITY_B')))
        result.add(anonymized_template(frame['passive'].format(agent='ENTITY_A', recipient='ENTITY_B'),
                                       ('ENTITY_A', 'ENTITY_B')))
    return result


class D07PanelTests(unittest.TestCase):
    def test_protocol_and_template_family_cardinality(self) -> None:
        self.assertEqual(len(TRAIN_IDS), 16)
        self.assertEqual(len(set(TRAIN_IDS)), 16)
        self.assertEqual(set(LOW_IDS), {'canonical', 'it_is_true'})
        self.assertEqual(len(_heldout_templates()), 4)
        self.assertEqual(set(TRAIN_IDS).isdisjoint(
            frame['id'] for frame in PROTOCOL['frames']['heldout']), True)

    def test_matched_64_row_treatments_and_exact_worlds(self) -> None:
        rosters = select_name_rosters(_prior_names())
        inputs, targets, _ = build_training(rosters['training'])
        self.assertEqual(len(inputs), 128)
        rows = {row['id']: row for row in inputs}
        by_arm: dict[str, list[dict]] = {'low_diversity': [], 'high_diversity': []}
        by_world_arm: dict[tuple[str, str], list[dict]] = {}
        for target in targets:
            by_arm[target['arm']].append(target)
            by_world_arm.setdefault((target['arm'], target['world_id']), []).append(target)
            self.assertEqual(target['target_class'], target['direction'])
            self.assertEqual(rows[target['id']]['source_span'], [0, len(rows[target['id']]['text'])])
        self.assertEqual([len(by_arm[arm]) for arm in ('low_diversity', 'high_diversity')], [64, 64])
        low_worlds = {target['world_id'] for target in by_arm['low_diversity']}
        high_worlds = {target['world_id'] for target in by_arm['high_diversity']}
        self.assertEqual(low_worlds, high_worlds)
        signature = lambda arm: [(row['world_id'], row['voice'], row['direction'],
                                  row['target_class']) for row in by_arm[arm]]
        self.assertEqual(signature('low_diversity'), signature('high_diversity'))
        for arm in ('low_diversity', 'high_diversity'):
            self.assertEqual({(row['voice'], row['direction']) for world in low_worlds
                              for row in by_world_arm[arm, world]}, set(CELLS))

    def test_crossed_matrix_support_and_unseen_familiar_pairings(self) -> None:
        rosters = select_name_rosters(_prior_names())
        train_inputs, train_targets, _ = build_training(rosters['training'])
        eval_inputs, eval_targets = build_evaluation(rosters)
        self.assertEqual(len(eval_inputs), 512)
        self.assertEqual(len({row['id'] for row in eval_inputs}), 512)
        cells = {(target['name_status'], target['construction_status']) for target in eval_targets}
        self.assertEqual(len(cells), 4)
        for name_status, construction_status in cells:
            local = [target for target in eval_targets if
                     (target['name_status'], target['construction_status']) ==
                     (name_status, construction_status)]
            self.assertEqual(len(local), 128)
            self.assertEqual(len({target['square_id'] for target in local}), 32)
        train_pairs = set()
        for target in train_targets:
            row = next(row for row in train_inputs if row['id'] == target['id'])
            if target['arm'] == 'low_diversity' and target['direction'] == 0 and target['voice'] == 'active':
                train_pairs.add(tuple(entity['name'].casefold() for entity in row['entities']))
        familiar_pairs = set()
        for target in eval_targets:
            if target['name_status'] != 'familiar_names' or target['direction'] != 0 or target['voice'] != 'active':
                continue
            row = next(row for row in eval_inputs if row['id'] == target['id'])
            familiar_pairs.add(tuple(entity['name'].casefold() for entity in row['entities']))
        self.assertFalse(train_pairs & familiar_pairs)
        self.assertEqual(len(train_pairs), 16)
        self.assertEqual(len(familiar_pairs), 16)

    def test_name_holdout_is_disjoint_from_predecessor_development_inputs(self) -> None:
        rosters = select_name_rosters(_prior_names())
        all_names = {name.casefold() for key in ('training', 'fresh')
                     for roster in rosters[key] for name in roster}
        self.assertEqual(len(all_names), 64)
        self.assertFalse(all_names & _prior_names())
        train_names = {name.casefold() for roster in rosters['training'] for name in roster}
        fresh_names = {name.casefold() for roster in rosters['fresh'] for name in roster}
        self.assertFalse(train_names & fresh_names)

    def test_heldout_frames_exclude_d05_and_d06_final_templates(self) -> None:
        d05 = json.loads((D05_OUT / 'PROTOCOL.json').read_text(encoding='utf-8'))['protocol']
        d06 = json.loads((D06_OUT / 'PROTOCOL.json').read_text(encoding='utf-8'))
        prior: set[str] = set()
        for frame in d05['evaluation_panel']['frames_fixed']:
            for voice in ('active', 'passive'):
                prior.add(anonymized_template(frame[voice].format(
                    agent='ENTITY_A', recipient='ENTITY_B'), ('ENTITY_A', 'ENTITY_B')))
        for name in ('construction_held_out', 'lexical_family_held_out'):
            stratum = d06['final_audit'][name]
            for voice in ('active', 'passive'):
                prior.add(anonymized_template(stratum[voice].format(
                    agent='ENTITY_A', recipient='ENTITY_B'), ('ENTITY_A', 'ENTITY_B')))
        self.assertFalse(_heldout_templates() & prior)
        training_templates = set()
        for frame in PROTOCOL['frames']['training']:
            for voice in ('active', 'passive'):
                training_templates.add(anonymized_template(frame[voice].format(
                    agent='ENTITY_A', recipient='ENTITY_B'), ('ENTITY_A', 'ENTITY_B')))
        self.assertFalse(training_templates & prior)

    def test_inputs_have_no_semantic_targets_or_group_metadata(self) -> None:
        rosters = select_name_rosters(_prior_names())
        fit_rows, _, _ = build_training(rosters['training'])
        audit_rows, _ = build_evaluation(rosters)
        allowed = {'id', 'text', 'source_span', 'reference_time', 'entities', 'completeness'}
        self.assertTrue(all(set(row) == allowed for row in fit_rows + audit_rows))
        self.assertTrue(all(len(row['entities']) == 2 for row in fit_rows + audit_rows))
        self.assertTrue(all(row['entities'][i]['id'] == f'agent-{"a" if i == 0 else "b"}'
                            for row in fit_rows + audit_rows for i in range(2)))

    def test_scorer_counts_rows_squares_and_both_invariance_axes(self) -> None:
        rosters = select_name_rosters(_prior_names())
        _, targets = build_evaluation(rosters)
        model_ids = [f'{arm}-seed-{seed}' for arm in ('low_diversity', 'high_diversity')
                     for seed in (101, 211)] + ['surface-first-mention', 'surface-last-mention']
        predictions = []
        for model_id in model_ids:
            for target in targets:
                direction = target['direction']
                predicted = {'relation': 'TRUSTS', 'arguments': {
                    'agent': 'agent-a' if direction == 0 else 'agent-b',
                    'recipient': 'agent-b' if direction == 0 else 'agent-a'}}
                predictions.append({'model_id': model_id, 'id': target['id'],
                                    'predicted': predicted, 'predicted_class': direction})
        metrics = _score(predictions, targets)
        result = metrics['low_diversity-seed-101']
        cell = result['exactness']['matrix_cells']['new_names|heldout_construction']
        self.assertEqual((cell['row_exact'], cell['complete_squares_exact'],
                          cell['active_passive_consistent_pairs_exact'],
                          cell['role_reversal_exact_pairs']), (128, 32, 64, 64))
        invariance = result['invariance']
        self.assertEqual(invariance['name_renaming']['both_exact_and_agree'], 256)
        self.assertEqual(invariance['construction_change']['both_exact_and_agree'], 256)
        self.assertEqual(invariance['joint_name_and_construction_transfer']['same_typed_output_and_exact'], 128)


if __name__ == '__main__':
    unittest.main()

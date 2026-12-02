"""Offline contract tests; no tokenizer weights or evaluation oracle loaded."""
import unittest
from common import *
from contrast import alternate, choose
from population import generate, audit
from surfaces import packet, pairs, key, mapping, neutral_goal, replace_goal
from verify import label, certificate
from runtime import executor


class Contract(unittest.TestCase):
    def test_pairwise_alternate_preserves_goal_and_fact(self):
        for form in FORMS:
            for direction in ('IN', 'OUT'):
                original = packet(18, 96, form, direction, goal=1)
                changed = alternate(original)
                self.assertIn('container of Entity96?', changed['question'])
                self.assertIn('goal is Entity1.', changed['question'])
                self.assertEqual(changed['fact'], original['fact'])
                self.assertEqual(alternate(changed), {k: original[k] for k in ('fact', 'question', 'text')})

    def test_neutral_goal_is_consistent_and_outside_menu_aliases(self):
        selection = read(UB51 / 'ALIAS-SELECTION.json')
        public, _, _ = generate()
        stop, cont = public[:2]
        for current_alias, neighbor_alias in pairs(selection):
            surface = key(current_alias, neighbor_alias)
            a = neutral_goal(stop, stop['start'], surface, selection)
            b = neutral_goal(cont, cont['start'], surface, selection)
            self.assertEqual(a, b)
            used = {int(value[6:]) for value in mapping(stop, stop['start'], surface, selection).values()}
            self.assertNotIn(a, used)
            base = packet(current_alias, neighbor_alias, 'contains', 'IN', goal=1)
            neutral = replace_goal(base, a)
            alt = alternate(neutral)
            self.assertEqual(alt['fact'], neutral['fact'])
            self.assertIn(f'goal is Entity{a}.', alt['question'])

    def test_relative_stop_rule_ties_and_incidence(self):
        self.assertEqual(choose([None, -1.0, 0.0]), 3)
        self.assertEqual(choose([1.0, 1.0, None]), 0)
        self.assertEqual(choose([-0.01, 2.0, 3.0]), 2)
        packet_ = packet(17, 16, 'original', 'IN', q=2)
        self.assertIsNone(alternate(packet_))

    def test_fresh_graphs_and_counterfactual_labels(self):
        selection = read(UB51 / 'ALIAS-SELECTION.json')
        public, oracle, families = generate()
        self.assertEqual(len(public), len(oracle))
        self.assertEqual(len(families), 60)
        for row, truth in zip(public, oracle):
            self.assertEqual(label(row), truth['label'])
            result = executor().execute(row, lambda current: next(
                (fact['premise_id'] for fact in row['facts'] if fact['child'] == current), 12))
            self.assertTrue(result['valid'] and certificate(row, result))
        for stop, cont in zip(public[::2], public[1::2]):
            self.assertEqual(sum(a != b for a, b in zip(stop['facts'], cont['facts'])), 1)
        self.assertEqual(audit(public, oracle, families, selection)['fresh_families'], 60)

    def test_policy_source_does_not_read_graph_labels(self):
        source = (HERE / 'contrast.py').read_text(encoding='utf-8')
        for forbidden in ("['child']", "['parent']", 'oracle', 'from runtime', 'from verify'):
            self.assertNotIn(forbidden, source)


if __name__ == '__main__':
    unittest.main()

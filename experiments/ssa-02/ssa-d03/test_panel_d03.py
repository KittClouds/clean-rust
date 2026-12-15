import unittest
import sys
from pathlib import Path
import json

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from graph_v04 import signatures, validate
import diagnostic_d03 as d03
from panel_d03 import FRAMES, NAME_PAIRS, build_panel, equivalence_groups, reversal_groups
from probes_d03 import lexical_construction_predictions


class BindingPanelTests(unittest.TestCase):
    def test_exact_panel_cardinality_and_support(self):
        rows, refs = build_panel()
        self.assertEqual((len(rows), len(refs)), (128, 128))
        self.assertEqual(len(FRAMES), 8)
        self.assertEqual(len(NAME_PAIRS), 8)
        self.assertEqual(len(reversal_groups(rows)), 64)
        self.assertEqual(len(equivalence_groups(rows)), 64)
        self.assertTrue(all(len(group['indexes']) == 2 for group in reversal_groups(rows)))

    def test_reversal_and_active_passive_pairs_preserve_exact_typed_meaning(self):
        rows, refs = build_panel()
        for group in reversal_groups(rows):
            left, right = (refs[i]['contents'][0]['arguments'] for i in group['indexes'])
            self.assertEqual(left['agent'], right['recipient'])
            self.assertEqual(left['recipient'], right['agent'])
        for group in equivalence_groups(rows):
            active = refs[group['active_index']]['contents'][0]
            passive = refs[group['passive_index']]['contents'][0]
            self.assertEqual(active['relation'], passive['relation'])
            self.assertEqual(active['arguments'], passive['arguments'])

    def test_all_are_single_direct_positive_assertions_with_valid_graphs(self):
        rows, refs = build_panel()
        for row, graph in zip(rows, refs):
            validate(row, graph)
            self.assertEqual(len(graph['contents']), 1)
            self.assertEqual(signatures(graph)[0]['type'], 'ASSERT')
            self.assertEqual(signatures(graph)[0]['operator_time'], 'PRESENT')
            self.assertEqual(signatures(graph)[0]['proposition_time'], 'PRESENT')
            self.assertEqual(len(graph['operators']), 1)

    def test_pair_members_have_two_distinct_registered_agent_entities(self):
        rows, _ = build_panel()
        for row in rows:
            self.assertEqual(len(row['entities']), 2)
            self.assertEqual(len({entity['name'] for entity in row['entities']}), 2)
            self.assertTrue(all(entity['type'] == 'agent' for entity in row['entities']))
            self.assertIn(row['d03']['relation'], {'TRUSTS', 'ADVISES'})

    def test_fixed_lexical_construction_control_recovers_panel_meaning(self):
        rows, refs = build_panel()
        predictions = lexical_construction_predictions(rows)
        self.assertEqual(len(predictions), 128)
        for prediction, graph in zip(predictions, refs):
            self.assertEqual(prediction['relation'], graph['contents'][0]['relation'])
            self.assertEqual(prediction['arguments'], graph['contents'][0]['arguments'])

    def test_primary_pair_metrics_count_both_reversals_and_paraphrases(self):
        rows, refs = build_panel()
        metadata = [row.pop('d03') for row in rows]
        predictions = lexical_construction_predictions(rows)
        result = d03.metric_for_predictions(predictions, rows, refs, metadata,
            reversal_groups(rows, metadata), equivalence_groups(rows, metadata))
        self.assertEqual((result['typed_proposition_exact'], result['support']), (128, 128))
        self.assertEqual((result['reversal_pair_exact'], result['reversal_pair_support']), (64, 64))
        self.assertEqual(result['active_passive']['same_full_prediction'], 64)

    def test_target_sidecar_merge_has_one_canonical_relation_field(self):
        rows, refs = build_panel()
        metadata = []
        for i, row in enumerate(rows):
            item = row.pop('d03')
            item['row_id'] = f'd03-case-{i:03d}'
            row.pop('family', None)
            row['id'] = item['row_id']
            refs[i]['input_id'] = item['row_id']
            metadata.append(item)
        targets = d03.target_items(rows, refs, metadata)
        self.assertEqual(len(targets), 128)
        self.assertEqual(targets[0]['relation'], refs[0]['contents'][0]['relation'])
        self.assertEqual(targets[0]['arguments'], refs[0]['contents'][0]['arguments'])

    def test_protocol_identity_and_panel_shape_are_frozen(self):
        protocol = json.loads((Path(__file__).resolve().parent / 'PROTOCOL-v04.json').read_text(encoding='utf-8'))
        self.assertEqual(protocol['identity'], 'SSA-D03-BINDING-TEST-v04')
        self.assertEqual(protocol['panel']['construction_families'], len(FRAMES))
        self.assertEqual(protocol['panel']['name_pairs'], len(NAME_PAIRS))
        self.assertEqual([frame['id'] for frame in protocol['panel']['frames_fixed']], [frame[0] for frame in FRAMES])


if __name__ == '__main__':
    unittest.main()

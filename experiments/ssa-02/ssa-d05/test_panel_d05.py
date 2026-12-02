"""Offline structural and finite-disjointness tests for SSA-D05."""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
SSA = HERE.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(SSA))
sys.path.insert(0, str(SSA / 'ssa-d03'))
sys.path.insert(0, str(SSA / 'ssa-d04'))

import diagnostic_d02 as d02
from panel_d03 import FRAMES as D03_FRAMES, NAME_PAIRS as D03_NAMES
from panel_d05 import (PROTOCOL, build_panel, canonical_template, panel_templates,
                       verify_panel_shape)


def jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding='utf-8').splitlines() if line]


class PanelTests(unittest.TestCase):
    def test_commuting_square_contract(self) -> None:
        rows, targets = build_panel()
        verify_panel_shape(rows, targets)
        self.assertEqual(len(rows), 128)
        self.assertEqual(len({item['square_id'] for item in targets}), 32)

    def test_fresh_names_against_all_predecessor_public_panels(self) -> None:
        rows, _ = build_panel()
        names = {entity['name'].casefold() for row in rows for entity in row['entities']}
        d02_rows = jsonl(d02.CORPUS / 'INPUTS.jsonl')
        d02_names = {entity['name'].casefold() for row in d02_rows for entity in row['entities']}
        d03_names = {name.casefold() for pair in D03_NAMES for name in pair}
        d04 = json.loads((SSA / 'ssa-d04' / 'PROTOCOL-v03.json').read_text(encoding='utf-8'))
        d04_names = {name.casefold() for pair in d04['panel']['name_pairs_fixed'] for name in pair}
        self.assertFalse(names & d02_names)
        self.assertFalse(names & d03_names)
        self.assertFalse(names & d04_names)

    def test_exact_templates_disjoint_from_predecessors(self) -> None:
        templates = panel_templates()
        d02_rows = jsonl(d02.CORPUS / 'INPUTS.jsonl')
        d02_refs = jsonl(d02.CORPUS / 'REFERENCES.jsonl')
        d02_templates = set()
        for row, graph in zip(d02_rows, d02_refs):
            for content in graph['contents']:
                d02_templates.add(d02.anonymize_clause(row, content['evidence_intervals'][0]))
        d03_templates = {
            canonical_template(frame[4].format(agent='NAME_A', recipient='NAME_B'),
                               ('NAME_A', 'NAME_B'))
            for frame in D03_FRAMES if frame[1] == 'TRUSTS'
        }
        d04 = json.loads((SSA / 'ssa-d04' / 'PROTOCOL-v03.json').read_text(encoding='utf-8'))
        d04_templates = {
            canonical_template(frame['text'].format(agent='NAME_A', recipient='NAME_B'),
                               ('NAME_A', 'NAME_B'))
            for frame in d04['panel']['frames_fixed']
        }
        self.assertFalse(templates & d02_templates, templates & d02_templates)
        self.assertFalse(templates & d03_templates, templates & d03_templates)
        self.assertFalse(templates & d04_templates, templates & d04_templates)

    def test_input_target_separation_and_panel_spec(self) -> None:
        rows, targets = build_panel()
        self.assertTrue(all(set(row) == {
            'id', 'text', 'source_span', 'reference_time', 'entities', 'completeness'
        } for row in rows))
        self.assertTrue(all('arguments' not in row and 'square_id' not in row for row in rows))
        self.assertTrue(all(len(row['entities']) == 2 for row in rows))
        self.assertEqual(PROTOCOL['evaluation_panel']['sentences'], len(targets))


if __name__ == '__main__':
    unittest.main()

"""Generate and freeze the public transfer panel, inference plan and collision audit."""
from collections import Counter, defaultdict
import time
import unittest

from common import *
from generate import cell_jobs, one_world, rendered
from structure import graph, prior_index, novelty


ARMS = ('UB09', 'UB11', 'UB12')


def arm_input(raw, arm):
    compiler = frozen('compiler', UB07)
    if arm in ('UB11', 'UB12'):
        return frozen('normalize', UB11 if arm == 'UB11' else UB12).normalize(
            raw['observation_text'], raw['question'])
    q = compiler.compile_question(raw['question'])
    return {'observation_text': raw['observation_text'],
            'canonical_question': q['canonical_question'], 'compiled': q,
            'text': 'Observation: ' + raw['observation_text'] + '\nQuestion: ' + q['canonical_question'],
            'operator_id': q['operator_id'],
            'selection_trace': frozen('selector', UB09).select_evidence(raw['observation_text'], q['object_or_state'])}


def validate(raw, inp):
    public = public_clause().public_observation(inp['observation_text'])
    q = inp['compiled']
    positive = public_clause().hols_truth(public, q['subject'], q['object_or_state'])
    expected = 1 - positive if inp['operator_id'] == 'NOT' and positive != 2 else positive
    assert expected == raw['label']
    return positive


class Tests(unittest.TestCase):
    def test_cells(self):
        jobs = cell_jobs()
        self.assertEqual(len(jobs), 480)
        self.assertEqual(Counter(x['stratum'] for x in jobs), {'regular':360, 'self_relation':120})

    def test_public_algebra(self):
        source = next(rows(UB09 / 'CASES-v02.jsonl'))
        for arm in ARMS:
            validate(source, arm_input(source, arm))

    def test_graph_name_and_wrapper_invariance(self):
        data = [r for r in rows(UB09 / 'CASES-v02.jsonl') if r['split'] == 'DEV']
        root = data[0]['root_id']
        subset = {r['variant']: r for r in data if r['root_id'] == root}
        self.assertEqual(graph(subset['base'])[1], graph(subset['renamed'])[1])
        self.assertEqual(graph(subset['base'])[1], graph(subset['paraphrase'])[1])

    def test_self_identity(self):
        source = next(rows(UB09 / 'CASES-v02.jsonl'))
        source['question'] = 'Does Finn hold Finn?'
        inp = arm_input(source, 'UB12')
        self.assertEqual(inp['canonical_question'], 'Does Entity0 hold Entity0?')


def main():
    verify_inputs(full=True)
    bank_pins = bank_sources()
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful()
    assert not OUT.exists(), 'preserve previous identities'
    OUT.mkdir(parents=True)
    started = time.perf_counter()
    index, profiles = prior_index()
    old = list(rows(UB09 / 'CASES-v02.jsonl'))
    prior_texts = {arm: defaultdict(set) for arm in ARMS}
    for row in old:
        for arm in ARMS:
            prior_texts[arm][row['split']].add(arm_input(row, arm)['text'])
    worlds, raw_rows, inputs, unique = [], [], [], []
    lookup, collision_rows, novelty_rows = {}, [], []
    old_ids = {r['root_id'] for r in old} | {r['family_id'] for r in old}
    for wi, job in enumerate(cell_jobs()):
        world = one_world(job)
        assert world['root_id'] not in old_ids and world['family_id'] not in old_ids
        worlds.append(world)
        variants = rendered(world)
        base_novelty = novelty(variants[0], index, profiles)
        novelty_rows.append({'root_id': world['root_id'], **base_novelty})
        raw_rows.extend(variants)
        for raw in variants:
            for arm in ARMS:
                inp = arm_input(raw, arm)
                positive = validate(raw, inp)
                key = inp['text']
                if key not in lookup:
                    lookup[key] = len(unique)
                    unique.append({'unique_index': len(unique), 'text': key,
                        'text_sha256': bytes_sha(key.encode()),
                        'observation_text': inp['observation_text'],
                        'canonical_question': inp['canonical_question'],
                        'selection_trace': inp['selection_trace']})
                else:
                    selected = unique[lookup[key]]['selection_trace']
                    for field in ('candidate_fact_spans', 'closure_spans'):
                        assert selected[field] == inp['selection_trace'][field]
                input_row = {**inp, **{k: raw[k] for k in ('case_id', 'root_id', 'family_id', 'variant',
                    'label', 'regions', 'regime', 'root_stratum', 'root_query_complete')},
                    'arm': arm, 'positive_label': positive, 'unique_index': lookup[key]}
                inputs.append(input_row)
                for split in ('TRAIN', 'DEV'):
                    if key in prior_texts[arm][split]:
                        collision_rows.append({'arm': arm, 'case_id': raw['case_id'],
                            'root_id': raw['root_id'], 'prior_split': split,
                            'text_sha256': bytes_sha(key.encode())})
        if wi % 80 == 0:
            print('GENERATE', wi, '/', 480, flush=True)
    assert len(worlds) == 480 and len(raw_rows) == 2880 and len(inputs) == 8640
    assert len({w['family_id'] for w in worlds}) == 480
    by_key = defaultdict(set)
    for row in inputs:
        by_key[row['text']].add(row['positive_label'])
    assert all(len(v) == 1 for v in by_key.values()), 'conflicting positive labels after canonicalization'
    name_pairs = {}
    for arm in ('UB11', 'UB12'):
        by_root = defaultdict(dict)
        for row in inputs:
            if row['arm'] == arm:
                by_root[row['root_id']][row['variant']] = row
        assert all(v['base']['text'] == v['renamed']['text'] for v in by_root.values())
        name_pairs[arm] = 480
    supports = Counter((r['variant'], r['label']) for r in raw_rows)
    raw_by_root = defaultdict(dict)
    for row in raw_rows:
        raw_by_root[row['root_id']][row['variant']] = row
    changed = sum(v['base']['label'] != v['entity_swap']['label'] for v in raw_by_root.values())
    jsonl(OUT / 'FRESH-WORLDS.jsonl', worlds)
    jsonl(OUT / 'PUBLIC-CASES.jsonl', raw_rows)
    jsonl(OUT / 'CASE-INPUTS.jsonl', inputs)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    jsonl(OUT / 'STRUCTURAL-NOVELTY.jsonl', novelty_rows)
    write(OUT / 'COLLISIONS.json', {'canonical_text_rows': collision_rows,
        'conflicting_positive_label_inputs': 0, 'name_invariance_pairs': name_pairs,
        'semantic_graph_equivalent_to_prior_TRAIN_roots': sum(r['equivalent_public_graph_in_prior_TRAIN'] for r in novelty_rows),
        'semantic_graph_equivalent_to_prior_DEV_roots': sum(r['equivalent_public_graph_in_prior_DEV'] for r in novelty_rows),
        'structural_profile_seen_in_TRAIN_roots': sum(r['profile_seen_in_prior_TRAIN'] for r in novelty_rows),
        'structural_profile_seen_in_DEV_roots': sum(r['profile_seen_in_prior_DEV'] for r in novelty_rows),
        'graph_test': 'WL prefilter followed by exact labeled graph isomorphism; query roles and inventory flags preserved; entity names, sentence order and nuisance prose ignored'})
    write(OUT / 'PANEL-RECEIPT.json', {'families': 480, 'worlds': 480, 'rows': 2880,
        'arms': list(ARMS), 'arm_case_inputs': len(inputs), 'unique_encoded_texts': len(unique),
        'support_by_view_label': {str(k): v for k, v in supports.items()},
        'truth_changing_participant_pairs': changed,
        'root_strata': dict(Counter(w['job']['stratum'] for w in worlds)),
        'regimes': dict(Counter(w['regime'] for w in worlds)),
        'regions': dict(Counter(w['job']['regions'] for w in worlds)),
        'entity_count_range': [min(len(w['observation']['bindings']) for w in worlds), max(len(w['observation']['bindings']) for w in worlds)],
        'generation_attempts_max': max(w['attempt'] for w in worlds),
        'semantic_checks': len(inputs), 'tests_passed': result.testsRun,
        'seconds': time.perf_counter() - started, 'namespace': NAMESPACE,
        'protected_evaluation_opened': False, 'training_or_fitting': False})
    panel_files = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT / 'PANEL-FREEZE.json', {'identity': 'FF-UB-13', 'status': 'PANEL_AND_PLAN_FROZEN_BEFORE_INFERENCE',
        'panel_sha256': panel_files, 'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')},
        'bank_source_sha256': bank_pins, 'model_revision': REVISION,
        'inference': 'All three sealed pipelines, their own unchanged scaler/head; frozen encoder FP32, same pooling; no training, calibration or model selection',
        'evaluation': 'per-view confusion/accuracy/BA/macro-F1/UNKNOWN precision+recall/false abstention; family-paired truth-changing both-correct; root-bootstrap differences; self-relation, completeness, regime, region and graph-novelty slices; report exact canonical overlap',
        'primary': 'fresh 480-family six-view panel; retain all generated cases; no performance-based filtering',
        'selection': 'fixed cells and generator namespace; no model use in construction; public observable-clause labels only',
        'claims': 'controlled-English fresh-world transfer, not arbitrary English or new renderer generalization',
        'replay_tolerances': {'features': 1e-4, 'probabilities': 1e-6},
        'parent_manifest_hashes': {str(p): sha(p / 'RUN-MANIFEST.json') for p in (UB09, UB11, UB12)},
        'protected_evaluation_opened': False})
    print('PANEL_FROZEN', changed, 'truth-changing pairs;', len(unique), 'unique texts', flush=True)


if __name__ == '__main__':
    main()

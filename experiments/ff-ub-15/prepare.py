"""Fresh TRAIN closure contrasts and independently frozen six-view evaluation."""
import copy
import shutil
import unittest
from collections import Counter, defaultdict

import numpy as np
import torch

from common import *


def jobs(partition):
    return [dict(regions=n, positive_status=1, negative=False,
                 cell_index=20000 + 2 * i, stratum='regular', partition=partition)
            for n in (1, 2, 3) for i in range(40)]


def family(job):
    return frozen('prepare', UB14).build_family(job)


def normalized(row):
    inp = frozen('normalize', UB12).normalize(row['observation_text'], row['question'])
    positive = public_clause().hols_truth(public_clause().public_observation(
        inp['observation_text']), inp['compiled']['subject'], inp['compiled']['object_or_state'])
    final = (1 - positive if positive < 2 else 2) if inp['operator_id'] == 'NOT' else positive
    assert final == row['label'], (row['case_id'], positive, final, row['label'])
    return {**row, **inp, 'positive_label': positive,
            'text_sha256': bytes_sha(inp['text'].encode())}


def evaluation_rows(world):
    english = frozen('english', BASE)
    teacher = frozen('generate', UB13).bank_modules_cached()[1]
    result = []
    for kind in ('unlisted_holder', 'positive_fact_control'):
        holder = world['wrong_holder'] if kind == 'unlisted_holder' else world['observed_holder']
        for contract in ('complete', 'partial'):
            obs = world['observations'][contract]
            key = ('HOLDS', holder, world['item'])
            status = teacher.observable_clause(key, False, obs)
            alternatives = sorted((b['id'] for b in obs['bindings'] if b['id'] != holder),
                                  key=lambda x: stable(world['root_id'] + x))
            changed = [x for x in alternatives if teacher.observable_clause(
                ('HOLDS', x, key[2]), False, obs) != status]
            swapped = (changed or alternatives)[0]
            for view in VIEWS:
                query = ('HOLDS', swapped, key[2]) if view == 'entity_swap' else key
                negative = view == 'negated'
                rendering = english.render(obs, query, negative, world['root_id'], view)
                label = ('SATISFIED', 'VIOLATED', 'UNKNOWN').index(
                    teacher.observable_clause(query, negative, obs))
                result.append({**rendering,
                    'case_id': world['root_id'] + ':' + kind + ':' + contract + ':' + view,
                    'pair_id': world['root_id'] + ':' + kind + ':' + view,
                    'family_id': world['family_id'], 'root_id': world['root_id'],
                    'regions': world['job']['regions'], 'kind': kind, 'contract': contract,
                    'variant': view, 'query': list(query), 'negative': negative,
                    'label': label, 'partition': 'EVAL'})
    return result


def audit_original(original):
    counts = Counter()
    for row in original:
        p = public_clause().public_observation(row['observation_text'])
        q = row['compiled']
        holder, item = q['subject'], q['object_or_state']
        evidence = [x for x in p['positive_holds'] if x[1] == item]
        key = (bool(evidence), (holder, item) in p['positive_holds'],
               item in p['complete_items'], row['positive_label'])
        counts[key] += 1
    return [{'item_evidence_present': k[0], 'queried_relation_observed': k[1],
             'inventory_complete': k[2], 'positive_label': LABELS[k[3]], 'cases': v}
            for k, v in sorted(counts.items())]


def schedules(new_rows):
    order = torch.Generator().manual_seed(SEED)
    rng = np.random.default_rng(SAMPLER_SEED)
    groups = defaultdict(list)
    for i, row in enumerate(new_rows):
        groups[row['family_id']].append(448 + i)
    assert len(groups) == 120 and all(len(v) == 4 for v in groups.values())
    family_ids = sorted(groups)
    control, teaching = [], []
    for epoch in range(225):
        c = torch.randperm(448, generator=order).numpy().astype(np.int32)
        t = c.copy()
        ids = [i for f in rng.permutation(120)[:56] for i in groups[family_ids[f]]]
        assert len(ids) == 224
        t[::2] = np.asarray(ids, dtype=np.int32)
        control.append(c); teaching.append(t)
    return np.stack(control), np.stack(teaching)


class Tests(unittest.TestCase):
    def test_label_algebra_and_views(self):
        world, rr = family(jobs('TRAIN')[0])
        grouped = defaultdict(list)
        for r in rr:
            grouped[(r['style'], r['kind'])].append(r['label'])
            normalized(r)
        self.assertEqual(set(map(tuple, grouped.values())), {(1, 2), (0, 0)})
        ee = evaluation_rows(world)
        self.assertEqual(len(ee), 24)
        for r in ee:
            normalized(r)

    def test_independent_job_identity(self):
        self.assertNotEqual(family(jobs('TRAIN')[0])[0]['family_id'],
                            family(jobs('EVAL')[0])[0]['family_id'])

    def test_sampler_budget(self):
        fake = [{'family_id': str(i)} for i in range(120) for _ in range(4)]
        c, t = schedules(fake)
        self.assertEqual(c.shape, (225, 448))
        self.assertTrue(np.all((t < 448).sum(1) == 224))
        self.assertTrue(np.all((t >= 448).sum(1) == 224))
        self.assertTrue(all(len(set(x)) == 448 for x in c))


def main():
    parents = verify_inputs(full=True)
    for root, expected in ((UB14, '2a6b86b21e62e3819fa8e3efbe590ae45ac33ce063d7f06f15735a245fc7cd61'),
                           (LEDGER, '962b9410427d9679a04bb74261ce9046abe841a35c3dbbfb54c14af30ca33b86')):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        for name, digest in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == digest
        parents[root] = read(root / 'RUN-MANIFEST.json')
    result = unittest.TextTestRunner(verbosity=2).run(
        unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    original = [dict(r, partition='ORIGINAL') for r in rows(UB12 / 'CASES.jsonl') if r['split'] == 'TRAIN']
    assert len(original) == 448
    worlds, teaching, evaluation = [], [], []
    for part in ('TRAIN', 'EVAL'):
        for job in jobs(part):
            world, rr = family(job)
            world['partition'] = part
            worlds.append(world)
            if part == 'TRAIN':
                teaching.extend(normalized(dict(r, variant='base', partition='TRAIN'))
                                for r in rr if r['style'] == 'direct')
            else:
                evaluation.extend(normalized(r) for r in evaluation_rows(world))
    assert len(teaching) == 480 and len(evaluation) == 2880
    prior_texts, prior_ids = set(), set()
    for root, filename in ((UB12, 'CASES.jsonl'), (UB13, 'CASE-INPUTS.jsonl'),
                           (UB14, 'CASE-INPUTS.jsonl'), (LEDGER, 'CASE-INPUTS.jsonl')):
        for r in rows(root / filename):
            prior_texts.add(r['text']); prior_ids.add(r['family_id'])
    new_train = {r['text'] for r in teaching}; new_eval = {r['text'] for r in evaluation}
    cross = new_train & new_eval
    historical = (new_train | new_eval) & prior_texts
    assert not cross and not historical
    assert not ({w['family_id'] for w in worlds} & prior_ids)
    labels = defaultdict(set)
    for r in teaching + evaluation:
        labels[r['text']].add(r['positive_label'])
    assert all(len(v) == 1 for v in labels.values()), 'conflicting canonical positive labels'
    # Exact known rendered equivalences are retained within split and grouped by family.
    unique, index = [], {}
    for row in teaching + evaluation:
        if row['text'] not in index:
            index[row['text']] = len(unique)
            unique.append({k: row[k] for k in ('text', 'observation_text', 'canonical_question',
                                             'selection_trace', 'text_sha256')})
        row['unique_index'] = index[row['text']]
    control, treated = schedules(teaching)
    OUT.mkdir(parents=True)
    (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    for name, rr in (('ORIGINAL-TRAIN.jsonl', original), ('TEACHING-TRAIN.jsonl', teaching),
                     ('EVAL.jsonl', evaluation), ('FAMILIES.jsonl', worlds),
                     ('UNIQUE-TEXTS.jsonl', unique)):
        jsonl(OUT / name, rr)
    save_npy(OUT / 'CONTROL-SCHEDULE.npy', control)
    save_npy(OUT / 'TEACHING-SCHEDULE.npy', treated)
    shutil.copy2(UB12 / 'TRAIN-SCALER.npz', OUT / 'TRAIN-SCALER.npz')
    write(OUT / 'TRAIN-AUDIT.json', {'original_cases': len(original),
        'original_semantic_cells': audit_original(original),
        'teaching_cases': len(teaching), 'teaching_families': 120,
        'teaching_labels': dict(Counter(LABELS[r['positive_label']] for r in teaching)),
        'train_eval_canonical_overlaps': len(cross), 'new_prior_canonical_overlaps': len(historical),
        'canonical_label_conflicts': 0, 'eval_families': 120, 'eval_rows': len(evaluation),
        'new_prior_family_overlaps': 0, 'unique_new_texts': len(unique),
        'exact_canonical_equivalences_within_split': len(teaching) + len(evaluation) - len(unique),
        'tests_passed': result.testsRun, 'protected_evaluation_opened': False})
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-15', 'status': 'FROZEN_BEFORE_FEATURES_AND_FITTING',
        'namespace': NAMESPACE, 'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')},
        'input_sha256': inputs, 'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in parents},
        'bank_source_sha256': bank_sources(), 'model_revision': REVISION,
        'comparison': 'One CONTROL versus one TEACHING; both fresh heads from identical historical initial weights',
        'intervention': 'Replace 224 of 448 original-case exposures/epoch with 56 complete four-case TRAIN families: wrong-holder FALSE/UNKNOWN plus positive-holder TRUE/TRUE; direct wording only',
        'control': 'Original 448 cases once/epoch; historical torch order seed',
        'sampling': 'Same batch positions; new-family selection TRAIN-only NumPy seed20261016; 120 TRAIN families',
        'architecture': 'Frozen UB12 compiler, role coordinates, item selector, final q/e pooling; head1536->64 GELU dropout.1->3,98563 parameters',
        'scaler': 'Exact UB12 TRAIN-SCALER bytes reused by both arms; no new fit',
        'training': {'epochs': 225, 'exposures_per_epoch': 448, 'updates_per_arm': 900,
                     'exposures_per_arm': 100800, 'batch_size': 128, 'optimizer': 'AdamW',
                     'learning_rate': .001, 'weight_decay': .01, 'seed': SEED,
                     'loss': 'ordinary unweighted positive-proposition cross-entropy only',
                     'selection': 'fixed final epoch; no DEV checkpoint, threshold or recipe tuning'},
        'primary': 'base-view wrong-holder FALSE->UNKNOWN both-correct and positive TRUE->TRUE controls over120 fresh EVAL families; paired between-arm family bootstrap',
        'secondary': 'all six views: class confusion, known-truth accuracy, UNKNOWN recall/false certainty, truth-changing base/substitution pairs, per-region and self-query support; no aggregate promotion gate',
        'diagnostic_history': 'UB13/14/ledger observations never train or select; UB12 frozen baseline scored on the same new EVAL',
        'interpretation': 'Package-level teaching mixture intervention; not an isolated paired-loss effect or proof of arbitrary English grounding',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': 20261015},
        'replay': {'features_abs_tolerance': 1e-4, 'probabilities_abs_tolerance': 1e-6},
        'protected_evaluation_opened': False})
    print('DESIGN_FROZEN', len(teaching), 'new TRAIN', len(evaluation), 'EVAL', len(unique), 'unique texts', flush=True)


if __name__ == '__main__':
    main()

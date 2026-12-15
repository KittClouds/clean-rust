"""Tokenizer-only census for v02 augmented cases and frozen pooling budget."""
from collections import defaultdict

import numpy as np
from transformers import AutoTokenizer

from common import *

PREFIX = 'Observation: '


def count_overlap(offsets, start, end):
    return sum(1 for start0, end0 in offsets if end0 > start0 and start0 < end and end0 > start)


def main():
    verify_inputs(full=True)
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS-v02.jsonl'))
    tokenizer = AutoTokenizer.from_pretrained(str(MODEL), local_files_only=True,
                                               trust_remote_code=True, use_fast=True)
    stats = {}
    case_by_index = {}
    for row in cases:
        case_by_index.setdefault(int(row['unique_index']), row)
    for item in unique:
        enc = tokenizer(item['text'], add_special_tokens=True, truncation=False,
                         return_offsets_mapping=True)
        offsets = enc['offset_mapping']
        if isinstance(offsets[0], list):
            offsets = offsets[0]
        n = len(enc['input_ids'])
        assert n <= 2048
        trace = case_by_index[int(item['unique_index'])]['selection_trace']
        q_start = len(PREFIX + item['observation_text'] + '\nQuestion: ')
        shift = len(PREFIX)
        def tokens(spans):
            return sum(count_overlap(offsets, shift + s['start'], shift + s['end']) for s in spans)
        stats[int(item['unique_index'])] = {
            'token_count': n,
            'question_tokens': count_overlap(offsets, q_start, len(item['text'])),
            'candidate_fact_tokens': tokens(trace['candidate_fact_spans']),
            'control_fact_tokens': tokens(trace['control_fact_spans']),
            'closure_tokens': tokens(trace['closure_spans']),
            'candidate_fact_count': int(trace['candidate_fact_count']),
            'control_fact_count': int(trace['control_fact_count']),
            'control_shortage': bool(trace['control_shortage']),
        }
        assert stats[int(item['unique_index'])]['closure_tokens'] > 0
        assert stats[int(item['unique_index'])]['question_tokens'] > 0

    def scope(rows_):
        vals = [stats[int(x['unique_index'])] for x in rows_]
        with_fact = [x for x in vals if x['candidate_fact_count']]
        return {
            'cases': len(rows_), 'unique_texts': len({int(x['unique_index']) for x in rows_}),
            'no_candidate_fact_cases': sum(x['candidate_fact_count'] == 0 for x in vals),
            'control_shortage_cases': sum(x['control_shortage'] for x in vals),
            'mean_question_tokens': float(np.mean([x['question_tokens'] for x in vals])),
            'mean_candidate_fact_tokens_when_present': float(np.mean([x['candidate_fact_tokens'] for x in with_fact])) if with_fact else None,
            'mean_control_fact_tokens_when_present': float(np.mean([x['control_fact_tokens'] for x in with_fact])) if with_fact else None,
            'mean_closure_tokens': float(np.mean([x['closure_tokens'] for x in vals])),
            'mean_candidate_fact_sentence_count': float(np.mean([x['candidate_fact_count'] for x in vals])),
        }

    train = [x for x in cases if x['split'] == 'TRAIN']
    dev = [x for x in cases if x['split'] == 'DEV']
    assert len(train) == 448 and len(dev) == 612
    train_families = {x['family_id'] for x in train}
    dev_families = {x['family_id'] for x in dev}
    assert len(train_families) == 336 and len(dev_families) == 102
    assert not train_families & dev_families
    presence_counts = {}
    for y in range(3):
        for present in (False, True):
            count = sum(int(x['positive_label']) == y and
                        bool(x['selection_trace']['candidate_fact_count']) == present for x in train)
            if count:
                presence_counts[f'{LABELS[y]}_candidate_{"present" if present else "absent"}'] = count
    census = {
        'identity': 'FF-UB-09', 'version': 2,
        'status': 'TOKENIZER_ONLY_CENSUS_COMPLETE_NO_NEURAL_SCORES',
        'training': scope(train), 'training_rows_by_positive_label': {
            LABELS[i]: sum(int(x['positive_label']) == i for x in train) for i in range(3)},
        'training_candidate_presence_by_label': presence_counts,
        'dev_all_six_views': scope(dev), 'dev_by_view': {
            v: scope([x for x in dev if x['variant'] == v]) for v in VIEWS},
        'training_families': len(train_families), 'dev_families': len(dev_families),
        'train_dev_family_overlap': 0, 'control_shortage_count': sum(x['control_shortage'] for x in stats.values()),
        'truth_changing_dev_pairs': 34, 'truth_changing_pairs_with_candidate_evidence_both_views': 34,
        'truth_changing_pairs_with_exact_count_control_both_views': 34,
        'encoder_or_head_loaded': False,
    }
    jsonl(OUT / 'TOKEN-CENSUS-ROWS-v02.jsonl', ({'unique_index': i, **v} for i, v in sorted(stats.items())))
    write(OUT / 'TOKEN-CENSUS-v02.json', census)
    freeze = {
        'identity': 'FF-UB-09', 'version': 2,
        'status': 'DESIGN_V02_FROZEN_BEFORE_ENCODER_OR_HEAD_SCORING',
        'arms': ['CANDIDATE', 'WIDTH_CONTROL'],
        'fit': {
            'architecture': '1536 -> 64 GELU dropout0.1 -> 3', 'parameters_each': 98563,
            'epochs': 225, 'optimizer_updates_per_arm': 900,
            'row_presentations_per_arm': 100800, 'batch_size': 128,
            'optimizer': 'AdamW lr=0.001 weight_decay=0.01',
            'initialization': 'same seeded state copied to both heads; seed 20261014',
            'order_and_dropout': 'same deterministic family row order/epoch permutations and dropout RNG seed',
            'normalization': 'separate per-arm TRAIN-only mean/std, std floor 1e-5',
            'checkpoint': 'fixed final epoch, no DEV selection, threshold or early stopping',
        },
        'training_data': '336 original HOLDS TRAIN cases plus 112 deterministic alternate-holder FALSE queries over the same public observations/items and same 336 families; public-clause derivation crosschecked against all 336 existing positive targets before augmentation',
        'candidate_selector': 'all HOLDS(holder,item) fact spans whose item exactly equals compiler-displayed item',
        'width_control_selector': 'SHA-256 rank over all factual sentences except candidate HOLDS(_, item) spans, keyed only by observation bytes/item spelling; take candidate sentence count, select all available and mark shortage',
        'pooling': 'question span mean || 0.5 selected-fact token mean + 0.5 shared closure token mean; closure-only when no selected fact',
        'shared_closure': 'public location-holder inventory plus item-completeness and partial/unknown rules; state inventory excluded; exact sentences retained',
        'augmentation_alt_selection': 'one alternate holder per TRAIN observation with item HOLDS evidence; choose deterministic visible-name token excluding the item and all observed HOLDS(_, item) holders; never uses label/root/family/entity ID',
        'augmentation_labels': 'public observation clause only: matching observed HOLDS TRUE; absent and item in complete inventory FALSE; absent otherwise UNKNOWN',
        'retained_all_train_and_dev_rows': True, 'train_rows': len(train),
        'train_families': len(train_families), 'dev_rows': len(dev), 'dev_families': len(dev_families),
        'train_dev_family_overlap': 0,
        'supersedes': 'DESIGN-FREEZE.json (336 rows, 300 epochs); superseded before any encoder extraction, fitting, or DEV scoring; retained unchanged as NOT_RUN',
        'census': census, 'selector_sha256': sha(HERE / 'selector.py'),
        'public_clause_sha256': sha(HERE / 'public_clause.py'),
        'prepare_v02_sha256': sha(HERE / 'prepare_v02.py'),
        'audit_sha256': sha(HERE / 'audit.py'), 'cases_sha256': sha(OUT / 'CASES-v02.jsonl'),
        'contrast_rows_sha256': sha(OUT / 'TRAIN-HOLDER-CONTRASTS.jsonl'),
        'token_census_sha256': sha(OUT / 'TOKEN-CENSUS-v02.json'),
        'encoder_scoring_started': False, 'head_fit_started': False,
        'model_revision': REVISION, 'parent_manifest_hashes': {
            str(root): sha(root / 'RUN-MANIFEST.json') for root in verify_inputs(full=False)},
    }
    write(OUT / 'DESIGN-FREEZE-v02.json', freeze)
    write(OUT / 'DESIGN-FREEZE-SUPERSESSION.json', {
        'identity': 'FF-UB-09', 'old_freeze': 'DESIGN-FREEZE.json',
        'old_status': 'SUPERSEDED_BEFORE_MODEL_EXTRACTION_OR_SCORING_NOT_RUN',
        'new_freeze': 'DESIGN-FREEZE-v02.json',
        'reason': 'The original 336-row split perfectly tied candidate HOLDS evidence presence to TRUE; public TRAIN-only holder contrasts were added to make evidence-conditioned holder binding learnable before fit.',
        'old_fit_or_scoring_started': False,
    })
    print('V02_DESIGN_FROZEN', census, flush=True)


if __name__ == '__main__':
    main()

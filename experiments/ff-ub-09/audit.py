"""Pre-fit audit of observable TRAIN labels and same-evidence holder contrasts."""
from collections import Counter
import hashlib

from common import *
from public_clause import hols_truth, public_observation
from selector import _holds_object


def main():
    compiler = frozen('compiler', UB07)
    cases = list(rows(OUT / 'CASES.jsonl'))
    train = [x for x in cases if x['split'] == 'TRAIN']
    dev = [x for x in cases if x['split'] == 'DEV']
    targets = Counter()
    augmented = []
    label_mismatches = []
    no_alternate = 0
    for row in train:
        public = public_observation(row['observation_text'])
        parsed = compiler.compile_question(row['question'])
        positive = hols_truth(public, parsed['subject'], parsed['object_or_state'])
        source_positive = int(row['positive_label'])
        targets[(source_positive, bool(row['selection_trace']['candidate_fact_count']))] += 1
        if positive != source_positive:
            label_mismatches.append({'case_id': row['case_id'], 'source_positive': source_positive,
                                     'public_positive': positive})
        trace = row['selection_trace']
        if not trace['candidate_fact_spans']:
            continue
        observed_holders = {pair[0] for span in trace['candidate_fact_spans']
                            if (pair := _holds_object(span['text'])) is not None}
        alts = sorted(public['visible_names'] - observed_holders - {parsed['object_or_state']})
        if not alts:
            no_alternate += 1
            continue
        decorated = sorted((hashlib.sha256((row['observation_text'] + '\x00' +
                                            parsed['object_or_state'] + '\x00ALT\x00' + name).encode('utf-8')).hexdigest(), name)
                           for name in alts)
        alternative = decorated[0][1]
        alternative_truth = hols_truth(public, alternative, parsed['object_or_state'])
        assert alternative_truth != 0, (row['case_id'], alternative)
        augmented.append({
            'source_case_id': row['case_id'], 'root_id': row['root_id'],
            'family_id': row['family_id'], 'observation_text': row['observation_text'],
            'observation_sha256': row['observation_sha256'], 'canonical_question':
                f'Does {alternative} hold {parsed["object_or_state"]}?',
            'operator_id': 'IDENTITY', 'positive_label': alternative_truth,
            'selected_candidate_holders': sorted(observed_holders),
            'selected_alternative_holder': alternative,
            'candidate_fact_count': trace['candidate_fact_count'],
            'control_fact_count': trace['control_fact_count'],
            'public_rule': 'exact observed HOLDS fact TRUE; absent with complete item record FALSE; otherwise UNKNOWN',
        })
    assert len(train) == 336
    assert not label_mismatches, label_mismatches[:3]
    truth_pairs = defaultdict(dict)
    for row in dev:
        if row['variant'] in ('base', 'entity_swap'):
            truth_pairs[row['root_id']][row['variant']] = row
    changed = [p for p in truth_pairs.values() if p['base']['label'] != p['entity_swap']['label']]
    assert len(changed) == 34
    census = {
        'identity': 'FF-UB-09', 'status': 'PRE_FIT_PUBLIC_CLAUSE_AUDIT_PASS',
        'existing_train_cases': len(train), 'existing_label_rule_crosscheck_mismatches': 0,
        'existing_train_positive_target_by_candidate_presence': {
            f'{LABELS[y]}_candidate_{"present" if present else "absent"}': n
            for (y, present), n in sorted(targets.items())},
        'eligible_same_observation_candidate_present_train_rows': sum(x['selection_trace']['candidate_fact_count'] > 0 for x in train),
        'derived_alternate_holder_train_queries': len(augmented),
        'alt_query_target_counts': {LABELS[k]: v for k, v in sorted(Counter(x['positive_label'] for x in augmented).items())},
        'alternate_question_selection': 'deterministic hash among visible names absent from HOLDS(_, item) evidence; selection uses observation and item spelling only',
        'alternate_targets': 'derived from parsed public facts and item completeness inventory only; no hidden truth reader or world generator',
        'augmented_queries_keep_same_observation_and_candidate_fact_spans': True,
        'truth_changing_dev_pairs': len(changed),
        'dev_changed_pair_candidate_fact_identical': sum(
            p['base']['selection_trace']['candidate_fact_spans'] == p['entity_swap']['selection_trace']['candidate_fact_spans']
            for p in changed),
        'no_alternate_visible_holder_cases': no_alternate,
        'all_original_train_rows_retained': True,
        'new_worlds_generated': False, 'encoder_loaded_or_scored': False,
        'training_started': False, 'dev_labels_used_for_augmentation': False,
    }
    jsonl(OUT / 'TRAIN-HOLDER-CONTRASTS.jsonl', augmented)
    write(OUT / 'PRE-FIT-AUDIT.json', census)
    print('PRE_FIT_AUDIT_PASS', census, flush=True)


if __name__ == '__main__':
    from collections import defaultdict
    main()

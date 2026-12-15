"""Post-scoring saved-output inspection only: no fitting, inference or selection."""
import sys
from common import *


def calculate():
    data = list(rows(OUT / 'PREDICTIONS.jsonl'))
    source = {r['case_id']: r for r in rows(UB09 / 'CASES-v02.jsonl')}
    algebra = public_clause()
    self_rows = [r for r in data if r['compiled']['subject'] == r['compiled']['object_or_state']]
    assert len(self_rows) == read(OUT / 'PREPARATION.json')['equal_role_rows_by_split']['DEV']
    self_metrics = {}
    for name, key in [('UB09', 'ub09_prediction'), ('UB11', 'ub11_prediction'), ('UB12', 'prediction')]:
        self_metrics[name] = {'support': len(self_rows),
            'correct': sum(r[key] == r['label'] for r in self_rows),
            'incorrectly_UNKNOWN': sum(r[key] == 2 and r['label'] != 2 for r in self_rows)}
    errors = []
    for r in data:
        if r['prediction'] == r['label']:
            continue
        q, trace = r['compiled'], r['selection_trace']
        obs = algebra.public_observation(r['observation_text'])
        errors.append({
            'case_id': r['case_id'], 'root_id': r['root_id'], 'view': r['variant'],
            'true_label': LABELS[r['label']], 'prediction': LABELS[r['prediction']],
            'confidence': r['confidence'], 'operator_id': r['operator_id'],
            'source_question': source[r['case_id']]['question'],
            'canonical_question': r['canonical_question'],
            'canonical_positive_truth': LABELS[algebra.hols_truth(obs, q['subject'], q['object_or_state'])],
            'self_relation': q['subject'] == q['object_or_state'],
            'item_in_complete_inventory': q['object_or_state'] in obs['complete_items'],
            'selected_evidence': [s['text'] for s in trace['candidate_fact_spans']],
            'completeness_evidence': [s['text'] for s in trace['closure_spans']],
            'category': 'known_claim_assigned_UNKNOWN' if r['prediction'] == 2 else 'TRUE_FALSE_confusion'})
    return {'status': 'POSTHOC_SAVED_OUTPUT_DIAGNOSTIC_NO_SELECTION',
        'source_sha256': sha(HERE / 'inspect_errors.py'),
        'TRAIN_self_relations': read(OUT / 'PREPARATION.json')['equal_role_rows_by_split']['TRAIN'],
        'DEV_self_relation_metrics': self_metrics, 'errors': errors,
        'inference_or_fitting_performed': False, 'protected_evaluation_opened': False}


def main():
    result = calculate()
    if '--verify' in sys.argv:
        assert result == read(OUT / 'ERROR-INSPECTION.json')
        write(OUT / 'ERROR-INSPECTION-REPLAY.json', {'status': 'PASS',
            'fresh_process': True, 'saved_output_only': True})
        print('ERROR_INSPECTION_REPLAY_PASS')
        return
    write(OUT / 'ERROR-INSPECTION.json', result)
    lines = ['# Remaining errors and self-relation support', '',
        'This is a post-scoring saved-output diagnosis. It fits nothing and changes no model, data, threshold or checkpoint.', '',
        f"Self-relation support: TRAIN {result['TRAIN_self_relations']}, DEV {len([r for r in rows(OUT / 'PREDICTIONS.jsonl') if r['compiled']['subject'] == r['compiled']['object_or_state']])}. These nine DEV examples are descriptive; zero TRAIN self-relations prevents a claim of learned self-relation acquisition.", '',
        '| Observer | Self-relations correct | Known self-relations assigned UNKNOWN |',
        '|---|---:|---:|']
    for name, item in result['DEV_self_relation_metrics'].items():
        lines.append(f"| {name} | {item['correct']}/{item['support']} | {item['incorrectly_UNKNOWN']} |")
    lines += ['', '| View | True | Predicted | Confidence | Selected evidence |', '|---|---|---|---:|---|']
    for error in result['errors']:
        lines.append(f"| {error['view']} | {error['true_label']} | {error['prediction']} | {error['confidence']:.3f} | {'; '.join(error['selected_evidence']) or 'No positive HOLDS evidence for this item'} |")
    lines += ['', 'The full public completeness evidence, canonical positive truth, logical operator and source question for every error are retained in ERROR-INSPECTION.json. High-confidence errors remain despite the strong aggregate accuracy. No remaining-error mechanism is inferred from these four cases alone.', '']
    (OUT / 'ERROR-INSPECTION.md').write_text('\n'.join(lines), encoding='utf-8')
    print('ERROR_INSPECTION', result['DEV_self_relation_metrics'], 'errors', len(result['errors']))


if __name__ == '__main__':
    main()

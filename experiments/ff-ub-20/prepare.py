"""Determine and freeze semantic/tokenizer eligibility before any model scoring."""
import ast
import shutil
from collections import Counter, defaultdict

from common import *
from locks import LAYOUT, alternatives, assert_lock, fact, tokenize


def sources():
    return [r for r in rows(UB18 / 'CASES.jsonl') if r['condition'] == 'D']


def render(source, texts):
    result = dict(source)
    obs = ' '.join(texts)
    result['observation_text'] = obs
    result['text'] = 'Observation: ' + obs + '\nQuestion: ' + source['canonical_question']
    result['text_sha256'] = bytes_sha(result['text'].encode())
    result['selection_trace'] = LAYOUT.SELECTOR.select_evidence(obs, source['compiled']['object_or_state'])
    return result


def semantic_check(before, after):
    LAYOUT.install()
    _, bf, _ = LAYOUT.hybrid_layout(before['observation_text'])
    _, af, _ = LAYOUT.hybrid_layout(after['observation_text'])
    assert [fact(x['text']) for x in bf] == [fact(x['text']) for x in af]
    bs = LAYOUT.SELECTOR._sentences(before['observation_text'])
    as_ = LAYOUT.SELECTOR._sentences(after['observation_text'])
    assert [x['text'] for x in bs[:2] + bs[-4:]] == [x['text'] for x in as_[:2] + as_[-4:]]
    for key in ('candidate_fact_spans', 'closure_spans'):
        def spans(r):
            return [r['observation_text'][x['start']:x['end']] for x in r['selection_trace'][key]]
        assert spans(before) == spans(after)
    assert before['mapping'] == after['mapping']
    assert Counter(__import__('re').findall(r'\bEntity\d+\b', before['observation_text'])) == Counter(
        __import__('re').findall(r'\bEntity\d+\b', after['observation_text']))
    # Derive the queried truth from public facts and the unchanged public inventory.
    p = public_clause().public_observation(before['observation_text'])
    holds = {tuple(fact(x['text'])[1:]) for x in af if fact(x['text'])[0] == 'HOLDS'}
    assert holds == p['positive_holds']
    q = before['compiled']; pair = (q['subject'], q['object_or_state'])
    label = 0 if pair in holds else 1 if pair[1] in p['complete_items'] else 2
    assert label == before['label'] == after['label']


def build(tokenizer):
    LAYOUT.install()
    eligible, log = [], []
    for source in sources():
        sentences = LAYOUT.SELECTOR._sentences(source['observation_text'])
        texts = [x['text'] for x in sentences]
        _, facts, _ = LAYOUT.hybrid_layout(source['observation_text'])
        baseline = tokenize(tokenizer, source['text'])
        changed, attempts = [], []
        for row in facts:
            sem = fact(row['text'])
            if sem[0] == 'HOLDS' and sem[2] == source['compiled']['object_or_state']:
                continue
            s = row['sentence_index']
            for alt in alternatives(row['text']):
                if alt == row['text']:
                    continue
                assert fact(alt) == sem
                trial = texts.copy(); trial[s] = alt
                candidate = render(source, trial)
                encoding = tokenize(tokenizer, candidate['text'])
                try:
                    lock = assert_lock(source, candidate, baseline, encoding,
                                       [x['sentence_index'] for x in changed] + [s])
                except AssertionError as error:
                    attempts.append({'before': row['text'], 'after': alt, 'accepted': False,
                                     'reason': str(error) or 'length/mask equality failed'})
                    continue
                attempts.append({'before': row['text'], 'after': alt, 'accepted': True})
                texts = trial
                changed.append({'sentence_index': s, 'predicate': sem[0],
                                'before': row['text'], 'after': alt})
                break
        result = render(source, texts)
        semantic_check(source, result)
        record = {'parent_case_id': source['case_id'], 'family_id': source['family_id'],
                  'kind': source['kind'], 'contract': source['contract'], 'attempts': attempts,
                  'eligible': bool(changed)}
        if changed:
            lock = assert_lock(source, result, baseline, tokenize(tokenizer, result['text']),
                               [x['sentence_index'] for x in changed])
            record['lock'] = lock
            result['changed_nonselected_facts'] = changed
            eligible.append((source, result, lock))
        log.append(record)
    # Complete four-case families only, preserving paired contracts and class balance.
    counts = Counter(x[0]['family_id'] for x in eligible)
    keep = {fid for fid, n in counts.items() if n == 4}
    cases, locks = [], []
    for before, after, lock in eligible:
        if before['family_id'] not in keep:
            continue
        pair = len(locks)
        for condition, r in (('D', before), ('L', after)):
            r = dict(r)
            r.update({'case_id': 'UB20:' + before['case_id'] + ':' + condition,
                      'parent_case_id': before['case_id'], 'parent_unique_index': before['unique_index'],
                      'condition': condition, 'pair_index': pair, 'unique_index': len(cases)})
            cases.append(r)
        locks.append({'pair_index': pair, 'family_id': before['family_id'], **lock})
    for r in log:
        r['family_retained'] = r['family_id'] in keep
    return cases, locks, log


def tests():
    LAYOUT.install()
    for text in ('Entity2 is at Entity3.', 'Entity2 holds Entity3.',
                 'Entity2 is inside Entity3.', 'Entity2 is active.', 'Entity2 is closed.'):
        for other in alternatives(text):
            assert fact(text) == fact(other), (text, other)
    assert fact('Inside Entity3 is Entity2.') == ['CONTAINS', 'Entity3', 'Entity2']
    assert fact('At Entity3 is Entity2.') == ['AT', 'Entity2', 'Entity3']


def main():
    from transformers import AutoTokenizer
    for p in HERE.glob('*.py'):
        ast.parse(p.read_text(encoding='utf-8-sig'), filename=str(p))
    tests(); assert not OUT.exists()
    parents = verify_inputs(full=True)
    for root, expected in ((UB15, UB15_MANIFEST), (UB17, UB17_MANIFEST),
                           (UB18, UB18_MANIFEST), (UB19, UB19_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        parents[root] = verify_parent(root, full=True)
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True)
    cases, locks, log = build(tokenizer)
    assert cases, 'No valid rewrites; preserve eligibility audit instead of scoring an empty set'
    families = len({x['family_id'] for x in cases})
    counts = Counter(x['predicate'] for r in cases if r['condition'] == 'L'
                     for x in r['changed_nonselected_facts'])
    OUT.mkdir(); (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    jsonl(OUT / 'CASES.jsonl', cases); jsonl(OUT / 'TOKEN-LOCKS.jsonl', locks)
    jsonl(OUT / 'ELIGIBILITY.jsonl', log)
    write(OUT / 'INPUT-AUDIT.json', {'eligible_families': families, 'available_families': 120,
        'eligible_cases_per_condition': len(locks), 'total_encoder_inputs': len(cases),
        'changed_predicate_counts_rendered_cases_not_independent': dict(counts),
        'mean_changed_sentences_per_case': sum(len(r['changed_sentence_indices']) for r in locks) / len(locks),
        'mean_changed_token_ids_per_case': sum(r['changed_token_ids'] for r in locks) / len(locks),
        'tokenizer_only_preparation': True, 'model_or_head_scored': False,
        'protected_evaluation_opened': False})
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT / 'DESIGN-FREEZE.json', {'identity': 'FF-UB-20',
        'status': 'FROZEN_BEFORE_ENCODER_OR_HEAD_INFERENCE',
        'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')}, 'input_sha256': inputs,
        'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in parents},
        'model_revision': REVISION, 'scope': 'same inspected UB18 D families; no fresh generalization',
        'conditions': {'D': 'sealed D, re-encoded in matched padded batches',
                       'L': 'meaningful equal-token nonselected factual rewrites'},
        'template_selection': 'fixed priority alternatives in locks.py; first passing full-input token lock; all independently passing sentences composed; no score-driven choice',
        'semantic_extension': 'At Y is X => AT(X,Y); possesses/has => HOLDS; Inside Y is X / X is within Y => CONTAINS(Y,X); shut => closed. Controlled English only; no neural extraction claim.',
        'eligibility': 'at least one changed sentence per case; all four query/contract cases must pass per family; established before scoring',
        'locks': 'identical full length, attention/special/type masks, every sentence token boundary, unchanged token IDs outside edited sentences, question/selected fact/closure token IDs and positions',
        'encoding': 'paired D/L in same batch; two pairs per batch4; same FP32 kernel/pooling; no truncation; same frozen head/scaler',
        'primary': 'paired family L-D accuracy; question-feature movement raw/scaled/cosine',
        'secondary': 'class confusion/recall, F-U pairs, TRUE controls, transitions, confidence, evidence movement, rewrite density',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed_rule': 'stable([20261014,key])'},
        'support_floor_for_directional_interpretation': 60,
        'replay_tolerances': {'features': 1e-4, 'probabilities': 1e-6},
        'limits': 'Natural equal-token rewrites differ from UB18 in wording and strength; smaller effect cannot isolate position as cause. Entity roles inside edited sentences may move; all unchanged and pooled token positions stay fixed. No selection/training/protected data.',
        'protected_evaluation_opened': False})
    print('POSITION_PANEL_FROZEN', families, 'families', len(cases), 'inputs', dict(counts), flush=True)


if __name__ == '__main__':
    main()

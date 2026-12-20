"""One bounded, development-only support and omission diagnosis before fitting."""
from collections import Counter
from common import ANCESTOR, PACKAGE, SOURCE, digest, lines, predecessor_member, read, sha, write

FIELDS = ('relation', 'knowledge', 'scope', 'time', 'speech', 'polarity')
SEMANTIC = (*FIELDS, 'arguments', 'modality', 'value')


def signature(claim):
    return digest({k: claim[k] for k in SEMANTIC})


def run():
    directory = ANCESTOR / 'development-v02'
    paths = [directory / name for name in ('INPUTS.jsonl', 'REFERENCES.jsonl', 'SPLIT.json')]
    verified = [predecessor_member(p) for p in paths]
    rows = list(lines(paths[0])); refs = list(lines(paths[1])); split = read(paths[2])
    assert len(rows) == len(refs) and all(r['id'] == g['input_id'] for r, g in zip(rows, refs))
    support = {}
    for partition in ('TRAIN_FIT', 'TRAIN_VAL'):
        indexes = [i for i, row in enumerate(rows) if split[row['id']] == partition]
        claims = [c for i in indexes for c in refs[i]['claims']]
        support[partition] = dict(
            rows=len(indexes), claims=len(claims),
            coordinates={k: dict(sorted(Counter(c[k] for c in claims).items())) for k in FIELDS},
            combinations=dict(sorted(Counter('|'.join(str(c[k]) for k in FIELDS) for c in claims).items())),
            claim_count_histogram=dict(sorted(Counter(len(refs[i]['claims']) for i in indexes).items())),
            unresolved_reasons=dict(Counter(u['reason'] for i in indexes for u in refs[i]['constituents']
                                           if u['status'] == 'UNRESOLVED')))
    fit_combos = Counter(tuple(c[k] for k in FIELDS) for r, g in zip(rows, refs)
                        if split[r['id']] == 'TRAIN_FIT' for c in g['claims'])
    arms = {}
    for arm in ('A1', 'A2'):
        for seed in (101, 211):
            name = f'{arm}-seed-{seed}'
            directory = ANCESTOR / 'matched-cpu-v01' / name
            paths = [directory / f for f in ('PREDICTIONS.jsonl', 'JOURNAL.jsonl')]
            verified.extend(predecessor_member(p) for p in paths)
            predictions = list(lines(paths[0])); journal = list(lines(paths[1]))
            assert len(predictions) == len(rows)
            errors = Counter(); omission = Counter(); slices = {}
            for row, ref, pred in zip(rows, refs, predictions):
                assert pred['input_id'] == row['id']
                if split[row['id']] != 'TRAIN_VAL':
                    continue
                remaining = Counter(signature(c) for c in pred['claims'])
                for c in ref['claims']:
                    combo = tuple(c[k] for k in FIELDS)
                    key = '|'.join(str(v) for v in combo)
                    item = slices.setdefault(key, dict(expected=0, recovered=0, fit_support=fit_combos[combo]))
                    item['expected'] += 1
                    if remaining[signature(c)]:
                        item['recovered'] += 1; remaining[signature(c)] -= 1
                    else:
                        errors['missing_fit_combination' if not fit_combos[combo] else 'seen_fit_combination'] += 1
                if len(pred['claims']) < len(ref['claims']):
                    omission['fewer_claims_than_reference'] += 1
                omission['predicted_unresolved_constituents'] += sum(
                    u['status'] == 'UNRESOLVED' for u in pred['constituents'])
            arms[name] = dict(validation_missing_by_support=dict(errors), validation_slices=slices,
                              omissions=dict(omission), maximum_predicted_claims=max(len(p['claims']) for p in predictions),
                              loss_fields=sorted({k for j in journal for k in j if 'loss' in k}),
                              final_total_loss=journal[-1]['mean_fit_loss'])
    max_claims = max(len(g['claims']) for g in refs)
    result = dict(status='PASS', population='SSA-01 development-v02 only', support=support, arms=arms,
                  maximum_reference_claims=max_claims, decoder_claim_cap=16,
                  cap_pressure=max_claims >= 16, token_truncation='Explicit overlength rejection; no truncation in SSA-01',
                  historical_component_losses='Not recorded; total mean only. No reconstructed historical loss attribution.',
                  matching='Joint one-to-one multiset; coordinate marginals never substitute for joint correctness',
                  closed_qualification_contact=False, predecessor_mutated=False, fit_started=False,
                  verified_members=verified, source_sha256=sha(SOURCE / 'diagnose.py'))
    write(PACKAGE / 'diagnosis-v01/RECEIPT.json', result)
    print('DIAGNOSIS_PASS', support['TRAIN_FIT']['coordinates'], flush=True)
    print('MAX_CLAIMS', max_claims, 'ERRORS', {a: r['validation_missing_by_support'] for a, r in arms.items()}, flush=True)


if __name__ == '__main__':
    run()

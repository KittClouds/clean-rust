"""Post-commit independent metrics for local actions and rejecting rollouts."""
from collections import defaultdict, Counter
import sys
import numpy as np
from common import *
from contrast import choose
from surfaces import pairs, key
from verify import label, certificate
from runtime import executor

POLICIES = ('R', 'Q', 'N')


def interval(successes, total=60):
    sys.path.insert(0, str(DEPENDENCIES))
    from scipy.stats import beta
    lo = float(beta.ppf(.025, successes, total - successes + 1)) if successes else 0.0
    hi = float(beta.ppf(.975, successes + 1, total - successes)) if successes < total else 1.0
    return [lo, hi]


def distribution(values):
    values = np.asarray(values, dtype=np.float64)
    return dict(minimum=float(values.min()), p05=float(np.quantile(values, .05)),
                median=float(np.median(values)), maximum=float(values.max()))


def row_target(row, current):
    outgoing = [fact['premise_id'] for fact in row['facts'] if fact['child'] == current]
    assert len(outgoing) <= 1
    return outgoing[0] if outgoing else len(row['facts'])


def margin(record, policy, target):
    n = record['premise_count']
    if policy == 'R':
        values = record['scores']
        others = [value for index, value in enumerate(values) if index != target]
        return values[target] - max(others)
    values = record['q_contrasts'] if policy == 'Q' else record['n_contrasts']
    eligible = [(index, value) for index, value in enumerate(values) if value is not None]
    if not eligible:
        return None
    if target == n:
        return 0.0 - max(0.0, *(value for _, value in eligible))
    assert values[target] is not None
    competitors = [0.0] + [value for index, value in eligible if index != target]
    return values[target] - max(competitors)


def verify_committed():
    commit = read(OUT / 'PREDICTION-COMMIT.json')
    assert commit['status'] == 'ALL_R_Q_N_LOGITS_CHOICES_AND_TRACES_COMMITTED_BEFORE_ORACLE_SCORING'
    for name, digest in commit['files'].items():
        assert sha(OUT / name) == digest, name
    assert commit['protected_evaluation_opened'] is False
    for name, digest in read(OUT / 'TEST-RECEIPT.json').items():
        if name == 'status':
            assert digest == 'PASS'
    return commit


def metrics():
    verify_committed()
    populations = {'FRESH': list(rows(OUT / 'PUBLIC.jsonl'))}
    for row in rows(OUT / 'REGRESSION-PUBLIC.jsonl'):
        populations.setdefault(row['domain'], []).append(row)
    by_case = {domain: {row['case_id']: row for row in group} for domain, group in populations.items()}
    oracles = {'FRESH': {r['case_id']: r for r in rows(OUT / 'EVAL-ORACLE.jsonl')}}
    for truth in rows(OUT / 'REGRESSION-ORACLE.jsonl'):
        oracles.setdefault(truth['domain'], {})[truth['case_id']] = truth
    records = list(rows(OUT / 'REQUESTS.jsonl'))
    proofs = list(rows(OUT / 'PROOFS.jsonl'))
    catalog = list(rows(OUT / 'EVAL-CATALOG.jsonl'))
    details, errors = [], []
    request_index = {}
    unrelated = {p: Counter() for p in POLICIES}
    margins = {p: defaultdict(list) for p in POLICIES}
    for record in records:
        row = by_case[record['domain']][record['case_id']]
        n = len(row['facts'])
        assert record['premise_count'] == n and len(record['scores']) == n + 1
        target = row_target(row, record['current'])
        expected = oracles[record['domain']][record['case_id']]
        if record['domain'] == 'FRESH' and record['current'] == row['start']:
            assert target == expected['local_target']
        assert record['choices']['R'] == int(np.argmax(np.asarray(record['scores'], np.float32)))
        assert record['choices']['Q'] == choose(record['q_contrasts'])
        assert record['choices']['N'] == choose(record['n_contrasts'])
        assert len(record['q_contrasts']) == len(record['n_contrasts']) == n
        assert all((x is None) == (y is None) for x, y in zip(record['q_contrasts'], record['n_contrasts']))
        request_index[(record['domain'], record['case_id'], record['surface'],
                       record['condition'], record['current'])] = record
        for policy in POLICIES:
            action = record['choices'][policy]
            correct = action == target
            role = 'STOP' if target == n else 'CONTINUE'
            signed = margin(record, policy, target)
            detail = dict(domain=record['domain'], case_id=record['case_id'], family_id=record['family_id'],
                surface=record['surface'], condition=record['condition'], current=record['current'],
                policy=policy, target=target, choice=action, correct=bool(correct), role=role,
                margin=signed, neutral_goal=record['neutral_goal'])
            details.append(detail)
            if record['domain'] == 'FRESH' and record['current'] == row['start'] and not correct:
                feature_ids = (record['feature_ids'] if policy in ('R', 'Q')
                               else record['n_current_feature_ids'])
                selected = dict(selected_fact=None, selected_packet=None)
                if action < n:
                    packet = catalog[feature_ids[action]]
                    selected = dict(selected_fact=row['facts'][action], selected_packet={
                        name: packet[name] for name in ('feature_id', 'fact', 'question', 'text')})
                errors.append(dict(**detail, **selected))
            if record['domain'] == 'FRESH' and record['current'] == row['start']:
                if signed is not None:
                    margins[policy][role].append(signed)
        if record['domain'] == 'FRESH' and record['current'] == row['start']:
            truth_target = target
            for policy in POLICIES:
                action = record['choices'][policy]
                for index, fact in enumerate(row['facts']):
                    if record['current'] not in (fact['child'], fact['parent']):
                        unrelated[policy]['occurrences'] += 1
                        unrelated[policy]['selected'] += action == index
                if policy in ('Q', 'N'):
                    assert all((value is None) == (not record['incidence_eligible'][i])
                               for i, value in enumerate(record['q_contrasts'] if policy == 'Q' else record['n_contrasts']))
                    if action < n:
                        assert record['incidence_eligible'][action], 'RELATIVE_POLICY_SELECTED_FILTERED_PACKET'

    # Initial family-level outcomes: both sibling actions must be correct for a surface cell.
    family_ids = [row['family_id'] for row in rows(OUT / 'FAMILIES.jsonl')]
    matrix, family_vectors, pair_arrays = {}, [], {}
    for policy in POLICIES:
        for current_alias, neighbor_alias in pairs(read(OUT / 'ALIAS-SELECTION.json')):
            surface = key(current_alias, neighbor_alias)
            for condition in CONDITIONS:
                successes, correct_decisions, all_margins = [], 0, []
                for family in family_ids:
                    bits = []
                    for row in populations['FRESH']:
                        if row['family_id'] != family:
                            continue
                        request = request_index[(
                            'FRESH', row['case_id'], surface, condition, row['start'])]
                        target = row_target(row, row['start'])
                        bits.append(request['choices'][policy] == target)
                        correct_decisions += request['choices'][policy] == target
                        all_margins.append(margin(request, policy, target))
                    assert len(bits) == 2
                    successes.append(all(bits))
                matrix[f'{policy}|{surface}|{condition}'] = dict(
                    both_siblings_correct=sum(successes), families=60,
                    initial_decisions_correct=correct_decisions, initial_decisions=120,
                    exact_95_interval=interval(sum(successes)), margin=distribution([v for v in all_margins if v is not None]))
                if condition == 'mixed':
                    pair_arrays.setdefault(policy, []).append(successes)
    primary, family_success = {}, {}
    for policy in POLICIES:
        array = np.asarray(pair_arrays[policy], dtype=bool).T
        joint = array.all(axis=1)
        primary[policy] = dict(all35_mixed_pairs_joint_families=int(joint.sum()),
            exact_95_interval=interval(int(joint.sum())), surface_pair_successes=int(array.sum()),
            surface_pairs=int(array.size), strict_all35_pass=int(joint.sum()) == 60)
        family_success[policy] = array
    paired = {}
    rng = np.random.default_rng(stable([NAMESPACE, 'family-bootstrap-v1']))
    draws = rng.integers(0, 60, size=(5000, 60))
    for left, right in (('Q', 'R'), ('N', 'R'), ('N', 'Q')):
        difference = family_success[left].mean(axis=1) - family_success[right].mean(axis=1)
        bootstrap = difference[draws].mean(axis=1)
        paired[left + '_minus_' + right] = dict(mean_mixed_surface_pair_rate=float(difference.mean()),
            family_cluster_95_interval=np.quantile(bootstrap, [.025, .975]).tolist(),
            bootstrap_resamples=5000, independent_units=60)
    family_vectors = []
    for index, family in enumerate(family_ids):
        family_vectors.append(dict(family_id=family, mixed_surface_pairs={
            policy: family_success[policy][index].astype(int).tolist() for policy in POLICIES},
            all35_joint={policy: bool(family_success[policy][index].all()) for policy in POLICIES}))

    semantics, proof_by_case = {}, {}
    for proof in proofs:
        row = by_case[proof['domain']][proof['case_id']]
        assert certificate(row, proof)
        graph_label = label(row)
        correct = proof['valid'] and proof['label'] == graph_label
        key_ = proof['domain'] + '|' + proof['policy']
        metrics_ = semantics.setdefault(key_, dict(roots=0, valid=0, oracle_correct=0,
            initial_errors=0, later_errors=0, invalid_accepted_certificates=0))
        metrics_['roots'] += 1
        metrics_['valid'] += bool(proof['valid'])
        metrics_['oracle_correct'] += bool(correct)
        metrics_['invalid_accepted_certificates'] += bool(proof['valid'] and not certificate(row, proof))
        initial = request_index[(proof['domain'], proof['case_id'], proof['surface'], proof['condition'], row['start'])]
        target = row_target(row, row['start'])
        initial_ok = initial['choices'][proof['policy']] == target
        metrics_['initial_errors'] += not initial_ok
        metrics_['later_errors'] += initial_ok and not correct
        proof_by_case[(proof['domain'], proof['case_id'], proof['surface'], proof['condition'], proof['policy'])] = proof

    # Exact old R/Q replays are checked only where parent input and menu keys overlap.
    parent = {}
    for old in rows(UB51 / 'REQUESTS.jsonl'):
        if old['domain'] != 'FRESH':
            parent[(old['domain'], old['case_id'], old['surface'], old['condition'], old['current'], old['policy'])] = old
    parent_checks = Counter()
    for record in records:
        if record['domain'] == 'FRESH':
            continue
        for policy in ('R', 'Q'):
            old = parent.get((record['domain'], record['case_id'], record['surface'],
                              record['condition'], record['current'], policy))
            if old is None:
                continue
            parent_checks[policy + '_matched'] += 1
            if policy == 'R':
                parent_checks['R_score_exact' if record['scores'] == old['scores'] else 'R_score_mismatch'] += 1
            else:
                parent_checks['Q_contrast_exact' if record['q_contrasts'] == old['contrasts'] else 'Q_contrast_mismatch'] += 1
            parent_choice = old['selected_action']
            if record['choices'][policy] == parent_choice:
                parent_checks[policy + '_action_exact'] += 1
            else:
                parent_checks[policy + '_action_mismatch'] += 1

    # Exact graph-rule ceiling after prediction commitment.
    symbolic = []
    for row in populations['FRESH']:
        result = executor().execute(row, lambda current: next(
            (fact['premise_id'] for fact in row['facts'] if fact['child'] == current), len(row['facts'])))
        assert executor().verify_proof(row, result) and certificate(row, result)
        assert result['label'] == label(row)
        symbolic.append(dict(case_id=row['case_id'], **result))

    initial_metrics = {}
    for policy in POLICIES:
        ds = [d for d in details if d['domain'] == 'FRESH' and d['current'] == by_case['FRESH'][d['case_id']]['start'] and d['policy'] == policy]
        stop = [d for d in ds if d['role'] == 'STOP']
        go = [d for d in ds if d['role'] == 'CONTINUE']
        initial_metrics[policy] = dict(correct=sum(d['correct'] for d in ds), decisions=len(ds),
            stop_correct=sum(d['correct'] for d in stop), stop_decisions=len(stop),
            continue_correct=sum(d['correct'] for d in go), continue_decisions=len(go),
            false_continue=sum(d['choice'] < len(by_case['FRESH'][d['case_id']]['facts']) for d in stop),
            false_stop=sum(d['choice'] == len(by_case['FRESH'][d['case_id']]['facts']) for d in go),
            margin_by_role={role: distribution([d['margin'] for d in ds
                if d['role'] == role and d['margin'] is not None])
                for role in ('STOP', 'CONTINUE') if any(d['role'] == role and d['margin'] is not None for d in ds)})
    token_piece_counts = Counter()
    token_correct = {p: Counter() for p in POLICIES}
    for record in records:
        if record['domain'] != 'FRESH' or record['current'] != by_case['FRESH'][record['case_id']]['start']:
            continue
        fid = next((value for value in record['n_current_feature_ids'] if value is not None), None)
        assert fid is not None
        neutral_name = 'Entity' + str(record['neutral_goal'])
        pieces = next(entry for entry in catalog[fid]['tokenization']['identifiers']
                      if entry['identifier'] == neutral_name)['positions']
        bucket = str(len(pieces))
        token_piece_counts[bucket] += 1
        target = row_target(by_case['FRESH'][record['case_id']], record['current'])
        for policy in POLICIES:
            token_correct[policy][bucket] += record['choices'][policy] == target
    tokenization_strata = {bucket: dict(decisions=count,
        correct={policy: token_correct[policy][bucket] for policy in POLICIES})
        for bucket, count in sorted(token_piece_counts.items(), key=lambda item: int(item[0]))}
    complementary = dict(Q_rescues_R=sum(
        request['choices']['R'] != row_target(by_case[request['domain']][request['case_id']], request['current']) and
        request['choices']['Q'] == row_target(by_case[request['domain']][request['case_id']], request['current'])
        for request in records if request['domain'] == 'FRESH' and request['current'] == by_case['FRESH'][request['case_id']]['start']),
        Q_loses_R=sum(
        request['choices']['R'] == row_target(by_case[request['domain']][request['case_id']], request['current']) and
        request['choices']['Q'] != row_target(by_case[request['domain']][request['case_id']], request['current'])
        for request in records if request['domain'] == 'FRESH' and request['current'] == by_case['FRESH'][request['case_id']]['start']),
        N_rescues_Q=sum(
        request['choices']['Q'] != row_target(by_case[request['domain']][request['case_id']], request['current']) and
        request['choices']['N'] == row_target(by_case[request['domain']][request['case_id']], request['current'])
        for request in records if request['domain'] == 'FRESH' and request['current'] == by_case['FRESH'][request['case_id']]['start']),
        N_loses_Q=sum(
        request['choices']['Q'] == row_target(by_case[request['domain']][request['case_id']], request['current']) and
        request['choices']['N'] != row_target(by_case[request['domain']][request['case_id']], request['current'])
        for request in records if request['domain'] == 'FRESH' and request['current'] == by_case['FRESH'][request['case_id']]['start']))
    disposition = ('NEUTRAL_GOAL_MIXED_FAMILY_GATE_PASS'
        if primary['N']['strict_all35_pass'] else
        'NEUTRAL_GOAL_POLICY_IMPROVES_BOTH_ROLE_ENDPOINTS'
        if initial_metrics['N']['continue_correct'] >= initial_metrics['Q']['continue_correct']
        and initial_metrics['N']['stop_correct'] > initial_metrics['Q']['stop_correct']
        and primary['N']['all35_mixed_pairs_joint_families'] >
            primary['Q']['all35_mixed_pairs_joint_families'] else
        'NEUTRAL_GOAL_FULL_MENU_TRADEOFF_REMAINS')
    metrics_ = dict(disposition=disposition, primary=primary, matrix=matrix,
        family_clustered_effects=paired, initial=initial_metrics, complementary_errors=complementary,
        neutral_goal_token_piece_strata=tokenization_strata,
        semantics=semantics, unrelated_incidence_filter={policy: dict(unrelated[policy]) for policy in POLICIES},
        parent_historical_reproduction=dict(parent_checks), symbolic_fresh_rollouts=len(symbolic),
        symbolic_all_correct=True, selected_invalid_role_errors=len(errors),
        fresh_score_requests=sum(r['domain'] == 'FRESH' for r in records),
        fresh_initial_score_requests=16800, fresh_mixed_all35_family_gate='60 families; all 35 surfaces; both siblings',
        protected_evaluation_opened=False, model_contact_happened=True)
    return metrics_, details, errors, family_vectors, symbolic


def main():
    result, details, errors, families, symbolic = metrics()
    jsonl(OUT / 'LOCAL-DECISION-LEDGER.jsonl', details)
    jsonl(OUT / 'EXECUTION-ERRORS.jsonl', errors)
    jsonl(OUT / 'FAMILY-SUCCESS.jsonl', families)
    jsonl(OUT / 'SYMBOLIC-CERTIFICATES.jsonl', symbolic)
    write(OUT / 'METRICS.json', result)
    write(HERE.parent / 'frozen-fabrique-exposure-ledger' / (NAMESPACE + '-SCORING.json'),
          dict(experiment='FF-UB-53', prediction_commit_sha256=sha(OUT / 'PREDICTION-COMMIT.json'),
               metrics_sha256=sha(OUT / 'METRICS.json'), oracle_opened_after_commit=True,
               protected_evaluation='CLOSED'))
    print('FF53_SCORING_COMPLETE', result['primary'], result['initial'], flush=True)


if __name__ == '__main__':
    main()

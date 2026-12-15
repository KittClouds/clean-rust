from common import LABELS

STATUS_LABEL = {'SATISFIED': 0, 'VIOLATED': 1, 'UNKNOWN': 2}


def slot(key):
    if key[0] == 'AT':
        return ('location', key[1])
    if key[0] in ('HOLDS', 'CONTAINS'):
        return ('location', key[2])
    if key[0] == 'STATE':
        return ('state', key[1], key[2])
    return ('edge', *key)


def observable_clause(key, negative, obs):
    positive = {tuple([row['predicate'], *row['args']])
                for row in obs['observed_relations'] if row['polarity']}
    positive.update(tuple(row['key']) for row in obs['scheduled_observations']
                    if row['valid_from'] <= obs['tick']
                    and (row['valid_to'] is None or obs['tick'] < row['valid_to']))
    if tuple(key) in positive:
        value = 'SATISFIED'
    elif slot(key) in set(map(tuple, obs['complete_slots'])):
        value = 'VIOLATED'
    else:
        value = 'UNKNOWN'
    if negative and value != 'UNKNOWN':
        value = 'VIOLATED' if value == 'SATISFIED' else 'SATISFIED'
    return value


def negate(label):
    return {0: 1, 1: 0, 2: 2}[int(label)]


def target_for(p_label, condition):
    if condition in ('D_P', 'E_P_TRUE', 'E_NOTP_FALSE'):
        return int(p_label)
    if condition in ('D_NOTP', 'E_P_FALSE', 'E_NOTP_TRUE'):
        return negate(p_label)
    raise ValueError(condition)


def equivalent_class(condition):
    return 'P' if target_for(0, condition) == 0 else 'NOT_P'


def factors(condition):
    if condition.startswith('D_'):
        return {'wrapper': 'direct', 'inner_negation': None, 'outer_truth': None}
    inner_not = condition.startswith('E_NOTP_')
    outer_true = condition.endswith('_TRUE')
    return {'wrapper': 'embedded', 'inner_negation': inner_not,
            'outer_truth': outer_true}


def parse_status(status):
    return STATUS_LABEL[status]


def label_name(label):
    return LABELS[int(label)]

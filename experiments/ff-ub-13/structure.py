"""Name/order-independent public semantic-graph novelty, including exact isomorphism."""
from collections import Counter, defaultdict
import networkx as nx

from common import *


def graph(row):
    normalizer = frozen('normalize', UB12)
    n = normalizer.normalize(row['observation_text'], row['question'])
    parser = frozen('normalize', UB12)
    selector = frozen('selector', UB09)
    _, facts, _ = selector._layout(n['observation_text'])
    public = public_clause().public_observation(n['observation_text'])
    _, inventories = parser.parsed(n['observation_text'])
    state_complete = defaultdict(list)
    for item in inventories[1][2]:
        entity, field = item.split("'s ")
        state_complete[entity].append(field)
    q = n['compiled']
    g = nx.Graph()
    for name in n['mapping'].values():
        flags = [name == q['subject'], name == q['object_or_state'],
                 name in public['complete_items'], sorted(state_complete[name])]
        g.add_node(('entity', name), label='ENTITY:' + str(flags))
    counts = Counter()
    for index, row_ in enumerate(facts):
        for pi, pattern in enumerate(parser.PATTERNS):
            match = pattern.fullmatch(row_['text'])
            if match:
                args = list(match.groups())
                if pi in (4, 5, 2):
                    args.reverse()
                pred = {0:'AT', 1:'HOLDS', 2:'CONTAINS', 3:'STATE', 4:'AT',
                        5:'HOLDS', 6:'CONTAINS', 7:'STATE', 8:'CONNECTED'}[pi]
                if pred == 'STATE':
                    value = row_['text'][:-1].split()[-1]
                    field = 'activation' if value in ('active', 'inactive') else 'openness'
                    label = f'STATE:{field}:{value}'
                else:
                    label = pred
                fact_node = ('fact', index)
                g.add_node(fact_node, label=label)
                counts[label] += 1
                for ai, entity in enumerate(args):
                    role_node = ('arg', index, ai)
                    g.add_node(role_node, label=f'ARG:{ai}')
                    g.add_edge(fact_node, role_node)
                    g.add_edge(role_node, ('entity', entity))
                break
        else:
            assert row_['text'] in parser.NUISANCE
    wl = nx.weisfeiler_lehman_graph_hash(g, node_attr='label', iterations=3)
    profile = canonical_sha({'facts': dict(counts), 'visible_entities': len(n['mapping']),
        'complete_items': len(public['complete_items']), 'self_query': q['subject'] == q['object_or_state']})
    return g, wl, profile


def prior_index():
    result = {s: defaultdict(list) for s in ('TRAIN', 'DEV')}
    profiles = {s: set() for s in result}
    for row in rows(UB09 / 'CASES-v02.jsonl'):
        g, wl, p = graph(row)
        result[row['split']][wl].append(g)
        profiles[row['split']].add(p)
    return result, profiles


def novelty(row, index, profiles):
    g, wl, profile = graph(row)
    result = {'semantic_graph_wl_hash': wl, 'structural_profile_hash': profile}
    for split in index:
        matches = index[split].get(wl, [])
        equivalent = any(nx.is_isomorphic(g, other,
            node_match=nx.algorithms.isomorphism.categorical_node_match('label', None)) for other in matches)
        result[f'equivalent_public_graph_in_prior_{split}'] = equivalent
        result[f'profile_seen_in_prior_{split}'] = profile in profiles[split]
    return result

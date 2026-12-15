"""Same observable ABI, gathering entity rows instead of many tiny tensor writes."""
import torch
from common import effect_universe
from spans import WORLD_FIELDS


def observable_features(v, cached, vocab):
    keys = effect_universe(v)
    ids = [e['id'] for e in v['bindings']]
    index = {name: i for i, name in enumerate(ids)}
    absent = len(ids)
    predicate = {p: i + 1 for i, p in enumerate(vocab['predicates'])}
    action = {p: i + 1 for i, p in enumerate(vocab['action_types'])}
    role = {p: i + 1 for i, p in enumerate(vocab['argument_roles'])}
    fact_indices = [[absent] * 4 for _ in keys]
    fact_presence = [[False] * 4 for _ in keys]
    for j, key in enumerate(keys):
        if len(key) > 5:
            raise ValueError('unqualified fact arity')
        for k, arg in enumerate(key[1:]):
            if arg in index:
                fact_indices[j][k] = index[arg]
                fact_presence[j][k] = True
    argument_indices = [[absent] * 4 for _ in v['actions']]
    argument_roles = [[0] * 4 for _ in v['actions']]
    argument_presence = [[False] * 4 for _ in v['actions']]
    for j, candidate in enumerate(v['actions']):
        if len(candidate['args']) > 4:
            raise ValueError('unqualified argument count')
        for k, (name, value) in enumerate(sorted(candidate['args'].items())):
            argument_roles[j][k] = role.get(name, 0)
            if value in index:
                argument_indices[j][k] = index[value]
                argument_presence[j][k] = True
    # Original ABI explicitly casts gathered rows into float16 zero-filled
    # slots. One extra all-zero row retains absence without a canonical lookup.
    entities = torch.cat([cached['entity'].to(torch.float16), torch.zeros(1, 1024, dtype=torch.float16)])
    if entities.shape != (absent + 1, 1024):
        raise ValueError('observable entity ABI shape')
    fact_index = torch.tensor(fact_indices, dtype=torch.long).reshape(-1, 4)
    argument_index = torch.tensor(argument_indices, dtype=torch.long).reshape(-1, 4)
    return {
        'candidate': cached['candidate'], 'world': cached['world'],
        'world_kind': torch.tensor([WORLD_FIELDS.index(k) for k in cached['world_types']]),
        'goal': cached['goal'], 'global': cached['global'],
        'argument': entities[argument_index],
        'argument_role': torch.tensor(argument_roles, dtype=torch.long).reshape(-1, 4),
        'argument_presence': torch.tensor(argument_presence, dtype=torch.bool).reshape(-1, 4),
        'action_type': torch.tensor([action.get(a['type'], 0) for a in v['actions']]),
        'fact_entity': entities[fact_index],
        'fact_presence': torch.tensor(fact_presence, dtype=torch.bool).reshape(-1, 4),
        'fact_predicate': torch.tensor([predicate.get(k[0], 0) for k in keys]), 'fact_keys': keys}

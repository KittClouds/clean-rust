"""Fresh public observations composed from pinned V2 truth-generation machinery."""
import random

from common import *


def slot(key):
    if key[0] == 'AT':
        return ('location', key[1])
    if key[0] in ('HOLDS', 'CONTAINS'):
        return ('location', key[2])
    return ('state', key[1], key[2]) if key[0] == 'STATE' else ('edge', *key)


def cell_jobs():
    jobs = []
    for regions in (1, 2, 3):
        for status in (0, 1, 2):
            for negative in (False, True):
                for i in range(20):
                    jobs.append({'regions': regions, 'positive_status': status,
                                 'negative': negative, 'cell_index': i, 'stratum': 'regular'})
        for status in (1, 2):
            for negative in (False, True):
                for i in range(10):
                    jobs.append({'regions': regions, 'positive_status': status,
                                 'negative': negative, 'cell_index': i, 'stratum': 'self_relation'})
    assert len(jobs) == 480
    return jobs


def one_world(job):
    worldgen, teacher = bank_modules_cached()
    cell_seed = stable(canonical_sha([NAMESPACE, job]))
    regions = job['regions']
    for attempt in range(500):
        rng = random.Random(stable([cell_seed, attempt]))
        facts, bindings, agents, objects = set(), [], [], []
        component_records = []
        for component in range(regions):
            nobj = rng.randrange(3, 6)
            spec = {'n_locs': 3, 'n_objs': nobj, 'n_cont': 1, 'n_sw': 1,
                    'n_timed': 0, 'other': True, 'n_blocked': 0, 'gate_p': 0,
                    'extra_edges': rng.randrange(3), 'oneway': rng.randrange(2)}
            seed = rng.getrandbits(64)
            truth = worldgen.build_truth(random.Random(seed), worldgen.Cfg(split='TRAIN'), spec)
            offset = len(bindings)
            rename = {old: f'e{offset + i}' for i, old in enumerate(sorted(truth.ents))}
            for old, entity in sorted(truth.ents.items()):
                eid = rename[old]
                bindings.append({'id': eid, 'type': entity['type'], 'name': f'public{eid}', 'aliases': []})
                if entity['type'] == 'AGENT':
                    agents.append(eid)
                if entity['type'] == 'OBJECT':
                    objects.append(eid)
            for key in truth.facts:
                facts.add(tuple(rename.get(x, x) for x in key))
            component_records.append({'component': component, 'generator_seed': seed,
                                      'spec': spec, 'entity_count': len(rename)})
        holds = sorted(k for k in facts if k[0] == 'HOLDS')
        if len(holds) < regions or len({k[1] for k in holds}) < min(2, regions):
            continue
        held = {k[2] for k in holds}
        unheld = sorted(set(objects) - held)
        status, self_relation = job['positive_status'], job['stratum'] == 'self_relation'
        subtype = job['cell_index'] % 2
        if self_relation:
            item = rng.choice(agents)
            holder = item
            regime = 'self_complete_exclusion' if status == 1 else 'self_incomplete'
            query_complete = status == 1
        elif status == 0:
            _, holder, item = rng.choice(holds)
            query_complete = bool(subtype)
            regime = 'supported_complete' if query_complete else 'supported_partial'
        elif status == 1 and subtype == 0:
            _, actual_holder, item = rng.choice(holds)
            holder = rng.choice([x for x in agents if x != actual_holder])
            regime, query_complete = 'excluded_other_holder', True
        elif status == 1:
            if not unheld:
                continue
            item, holder = rng.choice(unheld), rng.choice(agents)
            regime, query_complete = 'excluded_nonpossession', True
        elif subtype == 0:
            _, actual_holder, item = rng.choice(holds)
            holder = rng.choice([x for x in agents if x != actual_holder])
            regime, query_complete = 'unresolved_visible_other_holder', False
        else:
            item, holder = rng.choice(objects), rng.choice(agents)
            regime, query_complete = 'unresolved_hidden_slot', False
        all_slots = {slot(k) for k in facts}
        hidden = {s for s in sorted(all_slots) if rng.random() < 0.15 and s != ('location', item)}
        visible = {k for k in facts if slot(k) not in hidden}
        complete = all_slots - hidden
        if query_complete:
            complete.add(('location', item))
        else:
            complete.discard(('location', item))
        if regime == 'unresolved_hidden_slot':
            visible = {k for k in visible if slot(k) != ('location', item)}
        obs = {'observed_relations': [{'predicate': k[0], 'args': list(k[1:]),
                                      'polarity': True, 'source': 'direct'} for k in sorted(visible)],
               'complete_slots': [list(s) for s in sorted(complete)],
               'scheduled_observations': [], 'bindings': bindings, 'tick': 0}
        key = ('HOLDS', holder, item)
        label = ('SATISFIED', 'VIOLATED', 'UNKNOWN').index(teacher.observable_clause(key, False, obs))
        assert label == status, ('generation contract', job, regime, label)
        fid = 'UB13F:' + canonical_sha([NAMESPACE, job])[:32]
        return {'family_id': fid, 'root_id': 'UB13W:' + canonical_sha([fid, attempt])[:32],
                'seed': cell_seed, 'attempt': attempt, 'job': job, 'regime': regime,
                'components': component_records, 'observation': obs, 'query': list(key),
                'positive_label': status, 'negative': job['negative'],
                'query_inventory_complete': query_complete,
                'synthetic_only': True, 'prior_rows_imported': 0}
    raise RuntimeError(('bounded generation exhausted', job))


from functools import lru_cache


@lru_cache(maxsize=1)
def bank_modules_cached():
    return bank_modules()


def rendered(world):
    english = frozen('english', BASE)
    teacher = bank_modules_cached()[1]
    obs, key = world['observation'], tuple(world['query'])
    alternatives = sorted((b['id'] for b in obs['bindings'] if b['id'] != key[1]),
                          key=lambda x: stable(world['root_id'] + x))
    base_status = teacher.observable_clause(key, world['negative'], obs)
    changed = [x for x in alternatives if teacher.observable_clause(
        ('HOLDS', x, key[2]), world['negative'], obs) != base_status]
    swapped = (changed or alternatives)[0]
    result = []
    for view in VIEWS:
        query = ('HOLDS', swapped, key[2]) if view == 'entity_swap' else key
        negative = not world['negative'] if view == 'negated' else world['negative']
        text = english.render(obs, query, negative, world['root_id'], view)
        label = ('SATISFIED', 'VIOLATED', 'UNKNOWN').index(teacher.observable_clause(query, negative, obs))
        result.append({**text, 'case_id': world['root_id'] + ':' + view,
            'root_id': world['root_id'], 'family_id': world['family_id'], 'variant': view,
            'label': label, 'query': list(query), 'negative': negative,
            'regions': world['job']['regions'], 'regime': world['regime'],
            'root_stratum': world['job']['stratum'],
            'root_query_complete': world['query_inventory_complete']})
    return result

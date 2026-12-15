"""Pointwise input catalog, exact parent cache reuse, and fixed R batches."""
from common import *
from surfaces import packets, pairs, key, signature, neutral_goal, replace_goal
from contrast import alternate


def plain(packet):
    return {name: packet[name] for name in ('fact', 'question', 'text')}


def reachable_states(row):
    parents = {fact['child']: fact['parent'] for fact in row['facts']}
    current, seen, states = row['start'], set(), []
    while current not in seen and current != row['goal']:
        states.append(current)
        seen.add(current)
        if current not in parents:
            break
        current = parents[current]
    return states


class Builder:
    def __init__(self, tokenizer):
        self.tokenizer = tokenizer
        self.parent_catalog = {r['text']: r for r in rows(UB51 / 'EVAL-CATALOG.jsonl')}
        self.parent_groups = list(rows(UB51 / 'EVAL-SOURCE-BATCHES.jsonl'))
        self.records, self.lookup, self.groups, self.group_keys = [], {}, [], {}

    def add(self, packet):
        text = packet['text']
        if text in self.lookup:
            return self.lookup[text]
        feature_id = len(self.records)
        parent = self.parent_catalog.get(text)
        record = dict(feature_id=feature_id, **plain(packet),
                      historical=parent is not None,
                      origin='FF51' if parent is not None else None,
                      parent_feature_id=parent['feature_id'] if parent is not None else None,
                      tokenization=signature(self.tokenizer, packet))
        self.records.append(record)
        self.lookup[text] = feature_id
        return feature_id

    def source_reference(self, record):
        parent = self.parent_catalog[record['text']]
        old_group = self.parent_groups[parent['source_group']]
        key = old_group['identity']
        if key not in self.group_keys:
            gid = len(self.groups)
            self.group_keys[key] = gid
            self.groups.append(dict(group_id=gid, identity=key, origin='FF51',
                                    parent_group=parent['source_group'], payload=old_group['payload'],
                                    length=old_group['length'], provenance='PARENT_R', targets=[]))
        gid = self.group_keys[key]
        record.update(source_group=gid, source_slot=parent['source_slot'])
        self.groups[gid]['targets'].append(dict(feature_id=record['feature_id'], slot=parent['source_slot']))

    def finish(self):
        novel = []
        for record in self.records:
            if record['historical']:
                self.source_reference(record)
            else:
                novel.append(record)
        novel.sort(key=lambda record: (stable([NAMESPACE, 'new-R', record['text']]), record['text']))
        for start in range(0, len(novel), 4):
            part = novel[start:start + 4]
            payload = [plain(record) for record in part]
            payload += [plain(self.records[0])] * (4 - len(payload))
            length = max(len(self.tokenizer(packet['text'])['input_ids']) for packet in payload)
            gid = len(self.groups)
            identity = canonical_sha([payload, length, 'R4-FP32-TF32OFF'])
            group = dict(group_id=gid, identity=identity, origin=None, parent_group=None,
                         payload=payload, length=length, provenance='NEW_R', targets=[])
            for slot, record in enumerate(part):
                record.update(source_group=gid, source_slot=slot)
                group['targets'].append(dict(feature_id=record['feature_id'], slot=slot))
            self.groups.append(group)
        return self.records, self.groups


def all_populations(fresh, regression):
    yield 'FRESH', fresh, True
    for domain, rows_ in regression.items():
        yield domain, rows_, False


def build(tokenizer, fresh, regression, selection):
    builder = Builder(tokenizer)
    menus = []
    for domain, population, all_surfaces in all_populations(fresh, regression):
        for row in population:
            surfaces = [key(c, n) for c, n in pairs(selection)] if all_surfaces else ['LEGACY']
            # State schedule follows only visible public edges; it supplies no action to the selector.
            states = tuple(reachable_states(row))
            for surface in surfaces:
                neutral_by_surface = None
                for current in states:
                    if current == row['goal']:
                        continue
                    neutral = neutral_goal(row, current, surface, selection)
                    if neutral_by_surface is None:
                        neutral_by_surface = neutral
                    assert neutral == neutral_by_surface
                    for condition in CONDITIONS:
                        candidates = []
                        for packet in packets(row, current, surface, condition, selection):
                            base_id = builder.add(packet)
                            alt = alternate(packet)
                            q_alt_id = None if alt is None else builder.add(alt)
                            neutral_packet = None if alt is None else replace_goal(packet, neutral)
                            n_base_id = None if neutral_packet is None else builder.add(neutral_packet)
                            n_alt = None if neutral_packet is None else alternate(neutral_packet)
                            n_alt_id = None if n_alt is None else builder.add(n_alt)
                            assert (alt is None) == (neutral_packet is None) == (n_alt is None)
                            candidates.append(dict(premise_id=packet['premise_id'], form=packet['form'],
                                                   base_feature_id=base_id, q_alternate_feature_id=q_alt_id,
                                                   n_current_feature_id=n_base_id, n_alternate_feature_id=n_alt_id,
                                                   incidence_eligible=alt is not None))
                        menus.append(dict(domain=domain, case_id=row['case_id'], family_id=row['family_id'],
                                          surface=surface, condition=condition, current=current,
                                          neutral_goal=neutral, candidates=candidates))
    catalog, groups = builder.finish()
    sample = []
    parent_groups = [g for g in groups if g['provenance'] == 'PARENT_R']
    sample.extend(g['group_id'] for g in sorted(parent_groups,
        key=lambda group: stable([NAMESPACE, 'replay-known', group['identity']]))[:32])
    sample.extend(g['group_id'] for g in groups if g['provenance'] == 'NEW_R')
    return catalog, groups, menus, sorted(sample)

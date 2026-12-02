"""Amended Graph 0.2: scoped AND, identity/authority, time and knowledge axes.

This module supersedes the *draft* graph.py only after Chief review. Neither
structural validity nor source authority metadata grants execution or truth.
"""
from common import digest
from graph import require, evidence, extent, significant, AUTHORITY, REASONS
from registry_v02 import RELATIONS, ROLE_TYPES, VERSION as REGISTRY_VERSION

VERSION = 'SSA_SEMANTIC_GRAPH_0_2_AMENDMENT_1'
OPERATORS = ('ASSERT', 'NEGATE', 'REPORT', 'QUOTE', 'HISTORICAL', 'GOAL',
             'HYPOTHETICAL', 'UNCERTAIN', 'EXPLICIT_UNKNOWN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE')
TIMES = ('PRESENT', 'PAST', 'FUTURE', 'UNSPECIFIED', 'NOT_APPLICABLE')
REFERENCE_STATES = ('KNOWN', 'ANONYMOUS', 'UNKNOWN', 'UNRESOLVED', 'NOT_APPLICABLE')
SOURCE_TYPES = ('agent', 'record', 'source')
KNOWLEDGE = ('UNCERTAIN', 'EXPLICIT_UNKNOWN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE')
ENTITY_TYPES = ('agent', 'object', 'key', 'parcel', 'door', 'location', 'record', 'source', 'evidence_scope')


def ref(entity_id=None, status=None):
    return dict(status=status or ('KNOWN' if entity_id is not None else 'NOT_APPLICABLE'), entity_id=entity_id)


def source_annotations(attribution=None, endorsement='UNSPECIFIED', endorser=None,
                       authority='NOT_ESTABLISHED', authority_claimant=None):
    return dict(attribution=attribution or ref(),
                endorsement=dict(status=endorsement, by=endorser or ref()),
                source_authority=dict(status=authority, by=authority_claimant or ref()))


def epistemic(holder=None, record=None, evidence_scope=None):
    return dict(holder=holder or ref(), record=record or ref(), evidence_scope=evidence_scope or ref())


def operator(node_id, kind, target, spans, operator_time='UNSPECIFIED', proposition_time='UNSPECIFIED',
             attribution=None, endorsement='UNSPECIFIED', endorser=None,
             source_authority='NOT_ESTABLISHED', authority_claimant=None,
             holder=None, record=None, evidence_scope=None):
    return dict(id=node_id, type=kind, target=target, evidence_intervals=spans,
                operator_time=operator_time, proposition_time=proposition_time,
                **source_annotations(attribution, endorsement, endorser, source_authority, authority_claimant),
                epistemic=epistemic(holder, record, evidence_scope))


def validate_input(row):
    require(isinstance(row.get('id'), str) and row['id'], 'INPUT_ID')
    require(isinstance(row.get('text'), str) and row['text'], 'EMPTY_TEXT')
    require(row.get('source_status', 'SOURCE_SELECTED') == 'SOURCE_SELECTED', 'SOURCE_SELECTION_CONTRACT')
    require(isinstance(row.get('entities'), list) and 0 < len(row['entities']) <= 64, 'REGISTRY_CAP')
    seen = set()
    for entity in row['entities']:
        require(set(entity) <= {'id', 'name', 'type', 'aliases'}, 'ENTITY_FIELDS')
        require(all(isinstance(entity.get(k), str) and entity[k] for k in ('id', 'name', 'type')), 'ENTITY')
        require(entity['id'] not in seen and entity['type'] in ENTITY_TYPES, 'ENTITY_ID_TYPE')
        require(all(isinstance(v, str) and v for v in entity.get('aliases', [])), 'ALIASES')
        seen.add(entity['id'])
    extent(row)


def validate_reference(reference, entities, types):
    require(set(reference) == {'status', 'entity_id'} and reference['status'] in REFERENCE_STATES, 'REFERENCE_FIELDS')
    if reference['status'] == 'KNOWN':
        require(reference['entity_id'] in entities and entities[reference['entity_id']]['type'] in types, 'REFERENCE_TYPE')
    else:
        require(reference['entity_id'] is None, 'UNKNOWN_REFERENCE_NOT_INVENTED')


def validate(row, graph):
    validate_input(row)
    require(set(graph) == {'version', 'relation_registry', 'input_id', 'entities', 'contents', 'operators', 'groups',
                           'roots', 'constituents', 'acquisition_status', 'authority', 'completeness'}, 'GRAPH_FIELDS')
    require(graph['version'] == VERSION and graph['relation_registry'] == REGISTRY_VERSION and graph['input_id'] == row['id'], 'GRAPH_ID_VERSION')
    require(graph['entities'] == row['entities'] and graph['authority'] == AUTHORITY, 'ENTITIES_OR_AUTHORITY')
    require(graph['completeness'] == row.get('completeness', {}), 'ALTERED_COMPLETENESS')
    require(len(graph['contents']) <= 16 and len(graph['operators']) <= 64 and len(graph['groups']) <= 16, 'NODE_CAP')
    entities = {e['id']: e for e in row['entities']}; nodes = {}; categories = {}; unresolved_identity = False
    for category in ('contents', 'operators', 'groups'):
        for node in graph[category]:
            require(isinstance(node['id'], str) and node['id'] not in nodes and node['id'] not in entities, 'NODE_ID')
            evidence(row, node['evidence_intervals']); nodes[node['id']] = node; categories[node['id']] = category
    for node in graph['contents']:
        require(set(node) == {'id', 'relation', 'arguments', 'value', 'evidence_intervals'}, 'CONTENT_FIELDS')
        require(node['relation'] in RELATIONS, 'UNREGISTERED_RELATION')
        require(set(node['arguments']) == set(RELATIONS[node['relation']]), 'CONTENT_ROLES')
        for role, entity in node['arguments'].items():
            require(entity in entities and entities[entity]['type'] in ROLE_TYPES[role], 'CONTENT_BINDING')
        if node['relation'] in ('OPEN', 'DELIVERED'):
            require(entities[node['arguments']['object']]['type'] == ('door' if node['relation'] == 'OPEN' else 'parcel'), 'OBJECT_TYPE')
        require(node['value'] in ('movement', 'refund') if node['relation'] in ('PERMITTED', 'REQUESTED') else node['value'] is None, 'CONTENT_VALUE')
    for node in graph['groups']:
        require(set(node) == {'id', 'type', 'members', 'evidence_intervals'}, 'GROUP_FIELDS')
        require(node['type'] == 'AND' and 2 <= len(node['members']) <= 8, 'GROUP_ARITY_TYPE')
        require(len(set(node['members'])) == len(node['members']), 'DUPLICATE_GROUP_MEMBER')
    for node in graph['operators']:
        require(set(node) == {'id', 'type', 'target', 'evidence_intervals', 'operator_time', 'proposition_time',
                              'attribution', 'endorsement', 'source_authority', 'epistemic'}, 'OPERATOR_FIELDS')
        require(node['type'] in OPERATORS and node['operator_time'] in TIMES and node['proposition_time'] in TIMES, 'OPERATOR_TYPE_TIME')
        validate_reference(node['attribution'], entities, SOURCE_TYPES)
        require(set(node['endorsement']) == {'status', 'by'} and node['endorsement']['status'] in ('UNSPECIFIED', 'ENDORSED', 'DISAVOWED'), 'ENDORSEMENT')
        require(set(node['source_authority']) == {'status', 'by'} and node['source_authority']['status'] in ('NOT_ESTABLISHED', 'EXPLICITLY_AUTHORIZED', 'EXPLICITLY_UNAUTHORIZED'), 'SOURCE_AUTHORITY')
        for field in ('endorsement', 'source_authority'):
            validate_reference(node[field]['by'], entities, SOURCE_TYPES)
            absent = node[field]['status'] in ('UNSPECIFIED', 'NOT_ESTABLISHED')
            require((node[field]['by']['status'] == 'NOT_APPLICABLE') == absent, 'ANNOTATION_HOLDER_REQUIRED')
        source_operator = node['type'] in ('REPORT', 'QUOTE')
        require((node['attribution']['status'] != 'NOT_APPLICABLE') == source_operator, 'ATTRIBUTION_STATUS')
        require(source_operator or node['endorsement']['status'] == 'UNSPECIFIED' and node['source_authority']['status'] == 'NOT_ESTABLISHED', 'SOURCE_ANNOTATION_SCOPE')
        knowledge = node['epistemic']; require(set(knowledge) == {'holder', 'record', 'evidence_scope'}, 'EPISTEMIC_FIELDS')
        validate_reference(knowledge['holder'], entities, ('agent', 'source', 'record'))
        validate_reference(knowledge['record'], entities, ('record', 'source'))
        validate_reference(knowledge['evidence_scope'], entities, ('evidence_scope', 'record', 'source'))
        required = {'UNCERTAIN': 'holder', 'EXPLICIT_UNKNOWN': 'record', 'NOT_STATED': 'record', 'INSUFFICIENT_EVIDENCE': 'evidence_scope'}.get(node['type'])
        for coordinate, reference in knowledge.items():
            require((reference['status'] != 'NOT_APPLICABLE') == (coordinate == required), 'KNOWLEDGE_SCOPE_REQUIRED')
        references = [node['attribution'], node['endorsement']['by'], node['source_authority']['by'], *knowledge.values()]
        unresolved_identity |= any(r['status'] == 'UNRESOLVED' for r in references)
    require(len(set(graph['roots'])) == len(graph['roots']) and all(r in nodes and categories[r] != 'contents' for r in graph['roots']), 'ROOTS')
    reached = set(); reachable = {}
    def walk(node_id, active, depth):
        require(node_id in nodes, 'DANGLING_TARGET'); require(node_id not in active and depth <= 8, 'CYCLE_OR_DEPTH')
        reached.add(node_id); node = nodes[node_id]; result = {node_id}
        children = node['members'] if categories[node_id] == 'groups' else [node['target']] if categories[node_id] == 'operators' else []
        for child in children: result.update(walk(child, active | {node_id}, depth+1))
        return result
    for root in graph['roots']: reachable[root] = walk(root, set(), 0)
    require(reached == set(nodes), 'ORPHAN_NODE')
    base, end = extent(row); covered = bytearray(end-base); seen = set(); accounted = set(); node_scopes = {n: [] for n in nodes}
    for constituent in graph['constituents']:
        require(set(constituent) == {'id', 'span', 'root_ids', 'status', 'reason'}, 'CONSTITUENT_FIELDS')
        require(constituent['id'] not in seen, 'CONSTITUENT_ID'); seen.add(constituent['id'])
        evidence(row, [constituent['span']]); a, z = constituent['span']
        require(len(set(constituent['root_ids'])) == len(constituent['root_ids']) and set(constituent['root_ids']) <= set(graph['roots']), 'CONSTITUENT_ROOTS')
        if constituent['status'] == 'ACCOUNTED':
            require(constituent['root_ids'] and constituent['reason'] is None, 'ACCOUNTED_WITHOUT_ROOT')
            for root in constituent['root_ids']:
                for node_id in reachable[root]: node_scopes[node_id].append((a, z))
            accounted.update(constituent['root_ids'])
        else:
            require(constituent['status'] == 'UNRESOLVED' and not constituent['root_ids'] and constituent['reason'] in REASONS, 'UNRESOLVED_FIELDS')
        covered[a-base:z-base] = b'\x01'*(z-a)
    require(accounted == set(graph['roots']), 'UNACCOUNTED_ROOT')
    for node_id, node in nodes.items():
        require(all(any(a <= x < y <= z for a, z in node_scopes[node_id]) for x, y in node['evidence_intervals']), 'NODE_EVIDENCE_OUTSIDE_CONSTITUENT_SCOPE')
    require(all(covered[i] or not significant(c) for i, c in enumerate(row['text'])), 'SILENT_OMISSION')
    expected = 'UNRESOLVED' if any(c['status'] == 'UNRESOLVED' for c in graph['constituents']) else 'COMPLETE'
    require(graph['acquisition_status'] == expected, 'ACQUISITION_STATUS')
    require(not unresolved_identity or expected == 'UNRESOLVED', 'UNRESOLVED_IDENTITY_REQUIRES_VISIBLE_UNRESOLVED_CONSTITUENT')
    return graph


def assemble(row, contents, operators, roots, constituents, groups=None):
    graph = dict(version=VERSION, relation_registry=REGISTRY_VERSION, input_id=row['id'], entities=row['entities'],
                 contents=contents, operators=operators, groups=groups or [], roots=roots, constituents=constituents,
                 acquisition_status='UNRESOLVED' if any(c['status'] == 'UNRESOLVED' for c in constituents) else 'COMPLETE',
                 authority=dict(AUTHORITY), completeness=row.get('completeness', {}))
    return validate(row, graph)


def signatures(graph, include_evidence=False, referents=None):
    nodes = {n['id']: n for category in ('contents', 'operators', 'groups') for n in graph[category]}
    mapping = referents or {}
    def normalize_ref(value): return dict(status=value['status'], entity_id=mapping.get(value['entity_id'], value['entity_id']))
    def visit(node_id):
        node = nodes[node_id]
        if 'relation' in node:
            result = dict(relation=node['relation'], arguments={k: mapping.get(v, v) for k, v in node['arguments'].items()}, value=node['value'])
        elif node['type'] == 'AND':
            result = dict(type='AND', members=sorted((visit(v) for v in node['members']), key=digest))
        else:
            result = dict(type=node['type'], target=visit(node['target']), operator_time=node['operator_time'], proposition_time=node['proposition_time'],
                attribution=normalize_ref(node['attribution']),
                endorsement=dict(status=node['endorsement']['status'], by=normalize_ref(node['endorsement']['by'])),
                source_authority=dict(status=node['source_authority']['status'], by=normalize_ref(node['source_authority']['by'])),
                epistemic={k: normalize_ref(v) for k, v in node['epistemic'].items()})
        if include_evidence: result['evidence_intervals'] = node['evidence_intervals']
        return result
    return [visit(root) for root in graph['roots']]


def current_proposals(graph):
    proposals = []
    def inner(node, negative=False):
        if 'relation' in node:
            proposals.append(dict(**node, polarity='NEGATIVE' if negative else 'POSITIVE'))
        elif node['type'] == 'AND' and not negative:
            for member in node['members']: inner(member)
        elif node['type'] == 'NEGATE' and not negative:
            inner(node['target'], True)
        # NOT(AND(P,Q)) never becomes NOT(P),NOT(Q).
    def outer(node):
        if node.get('type') == 'AND':
            for member in node['members']: outer(member)
        elif node.get('type') == 'ASSERT' and node['proposition_time'] == 'PRESENT':
            inner(node['target'])
    for expression in signatures(graph): outer(expression)
    return proposals

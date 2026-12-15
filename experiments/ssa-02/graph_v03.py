"""Amendment 2: canonical time, identity evidence linkage, narrow proposals."""
from datetime import datetime
import graph_v02 as previous
from graph_v02 import (TIMES, REFERENCE_STATES, SOURCE_TYPES, KNOWLEDGE,
                       ENTITY_TYPES, ref, operator, signatures)
from graph import require

VERSION = 'SSA_SEMANTIC_GRAPH_0_2_AMENDMENT_2'
OPERATORS = tuple(kind for kind in previous.OPERATORS if kind != 'HISTORICAL')
REFERENCE_FIELDS = ('attribution', 'endorsement.by', 'source_authority.by',
                    'epistemic.holder', 'epistemic.record', 'epistemic.evidence_scope')


def validate_input(row):
    previous.validate_input(row)
    clock = row.get('reference_time')
    require(isinstance(clock, dict) and set(clock) == {'value', 'provenance'}, 'EXPLICIT_REFERENCE_TIME_REQUIRED')
    require(clock['provenance'] == 'PUBLIC_INPUT_METADATA' and isinstance(clock['value'], str), 'REFERENCE_TIME_PROVENANCE')
    try: parsed = datetime.fromisoformat(clock['value'].replace('Z', '+00:00'))
    except ValueError as error: raise ValueError('REFERENCE_TIME_ISO') from error
    require(parsed.tzinfo is not None, 'REFERENCE_TIME_TIMEZONE')


def field(node, name):
    value = node
    for component in name.split('.'): value = value[component]
    return value


def validate(row, graph):
    validate_input(row)
    require(graph.get('version') == VERSION, 'GRAPH_VERSION')
    require(graph.get('reference_time') == row['reference_time'], 'ALTERED_REFERENCE_TIME')
    require('unresolved_identity_links' in graph, 'IDENTITY_LINKS_REQUIRED')
    compatible = {k: v for k, v in graph.items() if k not in ('reference_time', 'unresolved_identity_links')}
    compatible['version'] = previous.VERSION
    previous.validate(row, compatible)
    nodes = {n['id']: n for key in ('contents', 'operators', 'groups') for n in graph[key]}
    for node in graph['operators']:
        require(node['type'] in OPERATORS, 'HISTORICAL_NOT_CANONICAL_OPERATOR')
    def bare(node_id):
        node = nodes[node_id]
        return 'relation' in node or node.get('type') == 'AND' and all(bare(m) for m in node['members'])
    def walk(node_id, assigned=False):
        node = nodes[node_id]
        if 'relation' in node:
            require(assigned, 'MISSING_PROPOSITION_TIME_ASSIGNMENT'); return
        if node['type'] == 'AND':
            for member in node['members']: walk(member, assigned)
            return
        time = node['proposition_time']
        if bare(node['target']):
            require(time != 'NOT_APPLICABLE', 'CONTENT_FACING_TIME_REQUIRED')
            require(not assigned, 'DUPLICATE_PROPOSITION_TIME_ASSIGNMENT')
            assigned = True
        else:
            require(time == 'NOT_APPLICABLE', 'OUTER_WRAPPER_TIME_MUST_BE_NOT_APPLICABLE')
        walk(node['target'], assigned)
    for root in graph['roots']: walk(root)
    expected = {(node['id'], coordinate) for node in graph['operators'] for coordinate in REFERENCE_FIELDS
                if field(node, coordinate)['status'] == 'UNRESOLVED'}
    linked = set(); constituents = {c['id']: c for c in graph['constituents']}
    for link in graph['unresolved_identity_links']:
        require(set(link) == {'operator_id', 'reference_field', 'span', 'constituent_id'}, 'IDENTITY_LINK_FIELDS')
        key = (link['operator_id'], link['reference_field'])
        require(key in expected and key not in linked, 'IDENTITY_LINK_REFERENCE')
        require(link['constituent_id'] in constituents, 'IDENTITY_LINK_CONSTITUENT')
        constituent = constituents[link['constituent_id']]; node = nodes[link['operator_id']]
        require(constituent['status'] == 'UNRESOLVED' and constituent['reason'] == 'UNRESOLVED_REFERENCE', 'IDENTITY_LINK_REASON')
        previous.evidence(row, [link['span']]); a, z = link['span']; x, y = constituent['span']
        require(x <= a < z <= y and any(p <= a < z <= q for p, q in node['evidence_intervals']), 'IDENTITY_LINK_EVIDENCE_SCOPE')
        linked.add(key)
    require(linked == expected, 'UNLINKED_UNRESOLVED_IDENTITY')
    return graph


def assemble(row, contents, operators, roots, constituents, groups=None, unresolved_identity_links=None):
    validate_input(row)
    graph = previous.assemble(row, contents, operators, roots, constituents, groups)
    graph.update(version=VERSION, reference_time=row['reference_time'], unresolved_identity_links=unresolved_identity_links or [])
    return validate(row, graph)


def current_proposals(graph):
    proposals = []
    def inner(node, negative=False, time='NOT_APPLICABLE'):
        if 'relation' in node:
            if time == 'PRESENT': proposals.append(dict(**node, polarity='NEGATIVE' if negative else 'POSITIVE'))
        elif node['type'] == 'AND' and not negative:
            for member in node['members']: inner(member, time=time)
        elif (node['type'] == 'NEGATE' and not negative
              and node['operator_time'] == 'NOT_APPLICABLE'):
            inner(node['target'], True, node['proposition_time'])
    def outer(node):
        if node.get('type') == 'AND':
            for member in node['members']: outer(member)
        elif node.get('type') == 'ASSERT' and node['operator_time'] == 'PRESENT':
            inner(node['target'], time=node['proposition_time'])
    for expression in signatures(graph): outer(expression)
    return proposals

"""Bounded semantic content/operator DAG. Structural validity is not truth."""
import unicodedata
from common import digest

VERSION = 'SSA_SEMANTIC_GRAPH_0_2'
RELATIONS = {
    'CONSENT': ('agent',), 'IDENTITY_VERIFIED': ('agent',), 'AUTHENTICATED': ('agent',),
    'ELIGIBLE': ('agent',), 'REFUND_COMPLETED': ('agent',), 'HOLDS': ('agent', 'object'),
    'OWNS': ('agent', 'object'), 'AT': ('agent', 'location'), 'OPEN': ('object',),
    'DELIVERED': ('object',), 'PERMITTED': ('agent',), 'REQUESTED': ('agent',),
    'TRANSFERRED': ('agent', 'object', 'recipient'), 'TRUSTS': ('agent', 'recipient'),
}
ROLES = ('agent', 'object', 'location', 'recipient')
OPERATORS = ('ASSERT', 'NEGATE', 'REPORT', 'QUOTE', 'HISTORICAL', 'GOAL',
             'HYPOTHETICAL', 'UNCERTAIN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE')
TIMES = ('PRESENT', 'PAST', 'FUTURE', 'UNSPECIFIED')
ENDORSEMENTS = ('UNSPECIFIED', 'ENDORSED', 'DISAVOWED')
REASONS = ('NOT_ACQUIRED', 'UNRESOLVED_REFERENCE', 'UNRESOLVED_RELATION',
           'AMBIGUOUS_MEANING', 'INCOMPLETE_ASSERTION', 'OVER_CAPACITY')
AUTHORITY = dict(world_truth_certified=False, execution_authorized=False)


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def significant(character):
    return not character.isspace() and unicodedata.category(character)[0] not in ('P', 'Z')


def extent(row):
    span = row.get('source_span', [0, len(row['text'])])
    require(isinstance(span, list) and len(span) == 2, 'SOURCE_SPAN')
    a, z = span
    require(type(a) is int and type(z) is int and a >= 0 and z-a == len(row['text']), 'SOURCE_EXTENT')
    return a, z


def validate_input(row):
    require(isinstance(row.get('id'), str) and row['id'], 'INPUT_ID')
    require(isinstance(row.get('text'), str) and row['text'], 'EMPTY_TEXT')
    require(row.get('source_status', 'SOURCE_SELECTED') == 'SOURCE_SELECTED', 'SOURCE_SELECTION_CONTRACT')
    require(isinstance(row.get('entities'), list) and 0 < len(row['entities']) <= 64, 'REGISTRY_CAP')
    seen = set()
    for entity in row['entities']:
        require(set(entity) <= {'id', 'name', 'type', 'aliases'}, 'ENTITY_FIELDS')
        require(all(isinstance(entity.get(k), str) and entity[k] for k in ('id', 'name', 'type')), 'ENTITY')
        require(entity['id'] not in seen, 'DUPLICATE_ENTITY'); seen.add(entity['id'])
        require(entity['type'] in ('agent', 'object', 'key', 'parcel', 'door', 'location'), 'ENTITY_TYPE')
        require(all(isinstance(s, str) and s for s in entity.get('aliases', [])), 'ALIASES')
    extent(row)


def evidence(row, spans):
    base, end = extent(row)
    require(isinstance(spans, list) and 0 < len(spans) <= 8, 'EVIDENCE_COUNT')
    for span in spans:
        require(isinstance(span, list) and len(span) == 2, 'EVIDENCE_SPAN')
        a, z = span
        require(type(a) is int and type(z) is int and base <= a < z <= end, 'EVIDENCE_EXTENT')


def valid_role(role, kind):
    return kind == 'agent' if role in ('agent', 'recipient') else kind == 'location' if role == 'location' else kind in ('object', 'key', 'parcel', 'door')


def validate(row, graph):
    validate_input(row)
    require(set(graph) == {'version', 'input_id', 'entities', 'contents', 'operators', 'roots',
                           'constituents', 'acquisition_status', 'authority', 'completeness'}, 'GRAPH_FIELDS')
    require(graph['version'] == VERSION and graph['input_id'] == row['id'], 'GRAPH_ID_VERSION')
    require(graph['entities'] == row['entities'], 'INVENTED_ENTITY')
    require(graph['authority'] == AUTHORITY, 'AUTHORITY')
    require(graph['completeness'] == row.get('completeness', {}), 'ALTERED_COMPLETENESS')
    require(len(graph['contents']) <= 16 and len(graph['operators']) <= 64, 'NODE_CAP')
    entities = {e['id']: e for e in row['entities']}; nodes = {}; operator_ids = set()
    for content in graph['contents']:
        require(set(content) == {'id', 'relation', 'arguments', 'value', 'evidence_intervals'}, 'CONTENT_FIELDS')
        require(content['relation'] in RELATIONS, 'RELATION')
        require(set(content['arguments']) == set(RELATIONS[content['relation']]), 'ROLES')
        for role, entity in content['arguments'].items():
            require(entity in entities and valid_role(role, entities[entity]['type']), 'BINDING')
        if content['relation'] in ('OPEN', 'DELIVERED'):
            expected = 'door' if content['relation'] == 'OPEN' else 'parcel'
            require(entities[content['arguments']['object']]['type'] == expected, 'OBJECT_TYPE')
        require(content['value'] in ('movement', 'refund') if content['relation'] in ('PERMITTED', 'REQUESTED') else content['value'] is None, 'VALUE')
        require(isinstance(content['id'], str) and content['id'] not in nodes and content['id'] not in entities, 'NODE_ID')
        evidence(row, content['evidence_intervals']); nodes[content['id']] = content
    for operator in graph['operators']:
        require(set(operator) == {'id', 'type', 'target', 'source', 'time', 'endorsement', 'evidence_intervals'}, 'OPERATOR_FIELDS')
        require(isinstance(operator['id'], str) and operator['id'] not in nodes and operator['id'] not in entities, 'NODE_ID')
        require(operator['type'] in OPERATORS and operator['time'] in TIMES and operator['endorsement'] in ENDORSEMENTS, 'OPERATOR_COORDINATE')
        source = operator['source']
        require(source is None or source in entities and entities[source]['type'] == 'agent', 'SOURCE_BINDING')
        require(operator['type'] in ('REPORT', 'QUOTE') or source is None, 'UNEXPECTED_SOURCE')
        require(operator['type'] in ('REPORT', 'QUOTE') or operator['endorsement'] == 'UNSPECIFIED', 'UNEXPECTED_ENDORSEMENT')
        evidence(row, operator['evidence_intervals'])
        nodes[operator['id']] = operator; operator_ids.add(operator['id'])
    require(len(set(graph['roots'])) == len(graph['roots']) and set(graph['roots']) <= operator_ids, 'ROOTS')
    visited = set()
    def walk(node_id, active, depth):
        require(node_id in nodes, 'DANGLING_TARGET')
        require(node_id not in active and depth <= 8, 'CYCLE_OR_DEPTH')
        visited.add(node_id)
        if node_id in operator_ids:
            walk(nodes[node_id]['target'], active | {node_id}, depth+1)
    for root in graph['roots']:
        walk(root, set(), 0)
    require(visited == set(nodes), 'ORPHAN_NODE')
    base, end = extent(row); covered = bytearray(end-base); seen = set(); accounted = set()
    for constituent in graph['constituents']:
        require(set(constituent) == {'id', 'span', 'root_ids', 'status', 'reason'}, 'CONSTITUENT_FIELDS')
        require(constituent['id'] not in seen, 'CONSTITUENT_ID'); seen.add(constituent['id'])
        evidence(row, [constituent['span']]); a, z = constituent['span']
        require(len(set(constituent['root_ids'])) == len(constituent['root_ids']) and set(constituent['root_ids']) <= set(graph['roots']), 'CONSTITUENT_ROOT')
        if constituent['status'] == 'ACCOUNTED':
            require(constituent['root_ids'] and constituent['reason'] is None, 'ACCOUNTED_WITHOUT_ROOT')
            for root in constituent['root_ids']:
                require(any(a <= x < y <= z for x, y in nodes[root]['evidence_intervals']), 'ROOT_EVIDENCE')
            accounted.update(constituent['root_ids'])
        else:
            require(constituent['status'] == 'UNRESOLVED' and not constituent['root_ids'] and constituent['reason'] in REASONS, 'UNRESOLVED_FIELDS')
        covered[a-base:z-base] = b'\x01' * (z-a)
    require(accounted == set(graph['roots']), 'UNACCOUNTED_ROOT')
    require(all(covered[i] or not significant(c) for i, c in enumerate(row['text'])), 'SILENT_OMISSION')
    expected = 'UNRESOLVED' if any(c['status'] == 'UNRESOLVED' for c in graph['constituents']) else 'COMPLETE'
    require(graph['acquisition_status'] == expected, 'ACQUISITION_STATUS')
    return graph


def assemble(row, contents, operators, roots, constituents):
    result = dict(version=VERSION, input_id=row['id'], entities=row['entities'],
                  contents=contents, operators=operators, roots=roots, constituents=constituents,
                  acquisition_status='UNRESOLVED' if any(c['status'] == 'UNRESOLVED' for c in constituents) else 'COMPLETE',
                  authority=dict(AUTHORITY), completeness=row.get('completeness', {}))
    return validate(row, result)


def signatures(graph, include_evidence=False, referents=None):
    """Root expressions, including attachment order; IDs are presentation only."""
    nodes = {n['id']: n for n in [*graph['contents'], *graph['operators']]}
    mapping = referents or {}
    def visit(node_id):
        node = nodes[node_id]
        if 'relation' in node:
            result = dict(relation=node['relation'], arguments={k: mapping.get(v, v) for k, v in node['arguments'].items()}, value=node['value'])
        else:
            result = dict(type=node['type'], source=mapping.get(node['source'], node['source']),
                          time=node['time'], endorsement=node['endorsement'], target=visit(node['target']))
        if include_evidence:
            result['evidence_intervals'] = node['evidence_intervals']
        return result
    return [visit(root) for root in graph['roots']]


def current_proposals(graph):
    """Only direct present assertions (possibly inner negation) establish proposals.

    Endorsing reports does not supply a truth certificate. NEGATE(REPORT(P))
    never establishes NOT(P). Missing evidence is neither false nor UNKNOWN.
    """
    proposals = []
    for expression in signatures(graph):
        if expression.get('type') != 'ASSERT' or expression['time'] != 'PRESENT':
            continue
        inner = expression['target']; negative = False
        if inner.get('type') == 'NEGATE' and inner['time'] in ('PRESENT', 'UNSPECIFIED'):
            negative = True; inner = inner['target']
        if 'relation' in inner:
            proposals.append(dict(**inner, polarity='NEGATIVE' if negative else 'POSITIVE'))
    return proposals

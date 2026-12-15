"""Chief-approved Amendment 2 plus explicit negation-event constraint.

Keep the reviewed graph_v03 bytes intact; this is the fit-bound validator.
"""
import graph_v03 as reviewed
from graph_v03 import (VERSION, OPERATORS, TIMES, REFERENCE_STATES, SOURCE_TYPES,
                      KNOWLEDGE, ENTITY_TYPES, REFERENCE_FIELDS, ref, operator,
                      signatures, validate_input, current_proposals)
from graph import require


def validate(row, graph):
    reviewed.validate(row, graph)
    for node in graph['operators']:
        if node['type'] == 'NEGATE':
            require(node['operator_time'] == 'NOT_APPLICABLE', 'NEGATE_EVENT_TIME_NOT_APPLICABLE')
    return graph


def assemble(row, contents, operators, roots, constituents, groups=None, unresolved_identity_links=None):
    return validate(row, reviewed.assemble(row, contents, operators, roots, constituents,
                                         groups, unresolved_identity_links))

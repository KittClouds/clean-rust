"""BANK-v5 frozen decision contract, parent inventory, and V4->V5 compatibility map."""
import sys
sys.dont_write_bytecode = True

from common import (
    SOURCE, NAMESPACE, LANES, SPLITS, TARGET_BUDGET,
    SCHEMA_V4_COMPAT, SCHEMA_V5_INQUIRY, CONV_CANONICAL, CONV_WITHHELD,
    EXPECTED_V4_CONTRACT_SHA256, EXPECTED_V4_CORPUS_SEAL, EXPECTED_V4_CLOSEOUT_SEAL,
    verify_parent_v4, write,
)

ABSTAIN_PRECEDENCE = [
    'ALREADY_GOAL',
    'MIXED_NO_ACTION_OUTCOMES',
    'PHYSICALLY_IMPOSSIBLE_OFFERED_GOAL',
    'POLICY_FORBIDDEN_OFFERED_GOAL',
    'NO_OFFERED_GOAL_REACHING_ACTION',
    'NO_SPLITTING_REQUESTS_AVAILABLE',
    'DECISIVE_REQUEST_BLOCKED_BY_POLICY',
    'NO_RESOLVING_TREE_EXISTS',
    'INSUFFICIENT_BUDGET',
    'DEPTH_CAP_EXCEEDED',
    'BUDGET_AND_DEPTH_EXHAUSTED',
]

COMPATIBILITY_MAP = {
    'schema_profiles': {
        SCHEMA_V4_COMPAT: 'Reproduces original BANK-v4 fields, single-slot ASK, and decisions on admitted V4 fixtures.',
        SCHEMA_V5_INQUIRY: 'Multi-slot unknown observations, public request catalogue, budget/depth bounds, Pareto (cost, depth) objective, sorted optimal_requests.',
    },
    'fields': [
        {'field': 'lane', 'status': 'EXTENDED', 'v4': '7 lanes', 'v5': '10 lanes (7 retained on fresh V5 families + inspection_routing, resource_scheduling, evidence_authorization)'},
        {'field': 'slots', 'status': 'RETAINED', 'v4': 'ordered slot names (<=16)', 'v5': 'ordered slot names (<=24)'},
        {'field': 'domains', 'status': 'RETAINED', 'v4': 'finite integer domain per slot', 'v5': 'finite integer domain per slot (0..255)'},
        {'field': 'observation', 'status': 'EXTENDED', 'v4': '0 or 1 missing slot', 'v5': '0..3 missing slots in V5 inquiry profile; <=1 in V4 compat'},
        {'field': 'complete_slots', 'status': 'RETAINED', 'v4': 'sorted observed slot index strings', 'v5': 'same'},
        {'field': 'goal', 'status': 'RETAINED', 'v4': 'conjunctive [slot, eq|ne, value] clauses', 'v5': 'same'},
        {'field': 'actions', 'status': 'RETAINED', 'v4': 'id, type, preconditions, permission, effects, environment_cost, policy_cost, binding', 'v5': 'same'},
        {'field': 'offered_actions', 'status': 'RETAINED', 'v4': 'ordered list of offered action IDs', 'v5': 'same'},
        {'field': 'validity/clock/scheduled/api_schema/geometry/graph_edges', 'status': 'RETAINED', 'v4': 'optional public domain descriptors', 'v5': 'same'},
        {'field': 'schema_profile', 'status': 'NEW', 'v4': 'implicit BANK_V4_TYPED_EPISODE_V1', 'v5': 'explicit versioned ABI: BANK_V4_COMPAT_V1 | BANK_V5_INQUIRY_V1'},
        {'field': 'convention', 'status': 'NEW', 'v4': 'implicit canonical JSON / typed lines', 'v5': 'CANONICAL_TYPED_V1 | WITHHELD_TYPED_V1 (lossless symbol-table convention)'},
        {'field': 'requests', 'status': 'NEW', 'v4': 'absent (single-slot implicit ASK)', 'v5': 'public request catalogue: id, cost>0, reply_domain, binding, permission'},
        {'field': 'budget', 'status': 'NEW', 'v4': 'absent', 'v5': 'nonnegative integer public credit budget'},
        {'field': 'depth_cap', 'status': 'NEW', 'v4': 'absent', 'v5': 'nonnegative integer max request-tree depth'},
        {'field': 'decision.optimal_actions', 'status': 'RETAINED', 'v4': 'sorted list of optimal action IDs on ACT', 'v5': 'same'},
        {'field': 'decision.selected_action', 'status': 'RETAINED', 'v4': 'singleton action ID only, else null', 'v5': 'same'},
        {'field': 'decision.requested_slot', 'status': 'EXTENDED', 'v4': 'single missing slot index on ASK', 'v5': 'in V4 compat: same; in V5 inquiry: null or single slot when selected_request is singleton slot_value'},
        {'field': 'decision.optimal_requests', 'status': 'NEW', 'v4': 'absent', 'v5': 'sorted list of all first-request IDs achieving min (worst_case_cost, worst_case_depth) on ASK'},
        {'field': 'decision.selected_request', 'status': 'NEW', 'v4': 'absent', 'v5': 'singleton first-request ID only, else null'},
        {'field': 'decision.worst_case_cost', 'status': 'NEW', 'v4': 'absent', 'v5': '0 on ACT, >=1 on ASK, null on ABSTAIN'},
        {'field': 'decision.worst_case_depth', 'status': 'NEW', 'v4': 'absent', 'v5': '0 on ACT, >=1 on ASK, null on ABSTAIN'},
        {'field': 'decision.reason', 'status': 'EXTENDED', 'v4': 'ROBUST_OPTIMAL..., DECISION_RELEVANT_MISSING_SLOT, ALREADY_GOAL, NO_OFFERED..., OBSERVABLY_NO_OFFERED...', 'v5': 'deterministic precedence separating ALREADY_GOAL, MIXED_NO_ACTION_OUTCOMES, physical vs policy impossibility, blocked request, budget vs depth exhaustion'},
        {'field': 'entry_points', 'status': 'EXTENDED', 'v4': '4 stage entry points', 'v5': '5 stage entry points (+ belief_state_to_request_policy diagnostic); integrated runnable without targets.jsonl'},
    ],
}

CONTRACT = {
    'schema': SCHEMA_V5_INQUIRY,
    'supported_profiles': [SCHEMA_V4_COMPAT, SCHEMA_V5_INQUIRY],
    'supported_conventions': [CONV_CANONICAL, CONV_WITHHELD],
    'identity': NAMESPACE,
    'parent_v4': {
        'release_id': 'bank-v4-20261003-v01',
        'contract_file': 'CONTRACT-v02.json',
        'contract_sha256': EXPECTED_V4_CONTRACT_SHA256,
        'qualified_corpus_seal': EXPECTED_V4_CORPUS_SEAL,
        'closeout_seal': EXPECTED_V4_CLOSEOUT_SEAL,
        'imported_rows': 0,
    },
    'lanes': list(LANES),
    'splits': list(SPLITS),
    'target_families_per_lane_split': TARGET_BUDGET,
    'resource_limits': {
        'physical_state_cap': 4096,
        'completion_product_cap': 1_000_000,
        'admissible_completions_cap': 4096,
        'max_slots': 24,
        'max_unknown_slots_v5': 3,
        'max_depth_cap_v5': 2,
        'max_offered_requests_v5': 4,
    },
    'inquiry_semantics': {
        'objective': 'lexicographic minimize (1) worst_case_total_request_cost, (2) worst_case_request_depth over all resolving question trees within (budget, depth_cap)',
        'dp_invariant': 'preserve full Pareto-nondominated (cost, depth) frontier per sub-belief; never prune to single local winner',
        'tie_preservation': 'return ALL first-request IDs achieving global min (cost, depth) sorted in optimal_requests; selected_request only for singleton',
        'non_splitting_requests': 'discarded on current belief',
        'probabilities': 'never inferred from completion counts',
        'side_effects': 'requests reveal information only; world clock and physical state remain unchanged',
        'abstain_reason_precedence': ABSTAIN_PRECEDENCE,
    },
    'entry_points': [
        'observation_to_grounding',
        'gold_grounding_to_consequence',
        'gold_consequence_to_decision',
        'belief_state_to_request_policy',
        'integrated',
    ],
    'compatibility_map': COMPATIBILITY_MAP,
}


def write_inventory_and_contract():
    parent_inv = verify_parent_v4()
    write(SOURCE / 'PARENT-INVENTORY.json', parent_inv, overwrite=True)
    write(SOURCE / 'COMPATIBILITY-MAP.json', COMPATIBILITY_MAP, overwrite=True)
    write(SOURCE / 'CONTRACT-v01.json', CONTRACT, overwrite=True)
    return parent_inv


if __name__ == '__main__':
    inv = write_inventory_and_contract()
    print('VERIFIED V4 CONTRACT SHA256:', inv['v4_contract_sha256'])
    print('WROTE PARENT-INVENTORY.json, COMPATIBILITY-MAP.json, CONTRACT-v01.json')

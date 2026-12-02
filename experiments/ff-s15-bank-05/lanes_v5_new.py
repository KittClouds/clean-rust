"""Two new V5 lanes: resource_scheduling and evidence_authorization (+ hand-computable traces)."""
import sys

sys.dont_write_bytecode = True

from common import NAMESPACE, digest, rng
from lanes import action, clause, req_map, req_pred, req_slot


# ---------------------------------------------------------------------------
# Lane 9 (New): resource_scheduling (2 jobs, bounded clock, capacity, deadlines, exclusive reservations)
# ---------------------------------------------------------------------------
def gen_resource_scheduling(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'SCHED_OVERLAP_BROWNOUT_MULTI_PROBE'
        max_tick = 6
    else:
        mech = ('SCHED_DEADLINE_ORDERING', 'SCHED_BROWNOUT_WAIT', 'SCHED_POLICY_CLEARANCE')[index % 3]
        max_tick = 5

    # Slots:
    # 0: tick (0..max_tick, clock)
    # 1: job_a_done (0/1, goal 1)
    # 2: job_b_done (0/1, goal 1)
    # 3: machine_owner (0=free, 1=A, 2=B)
    # 4: a_deadline_flex (0=early<=3, 1=late<=max_tick)
    # 5: b_deadline_flex (0=early<=3, 1=late<=max_tick)
    # 6: power_ok (0=brownout, 1=normal; scheduled recovery at tick=2)
    # 7: operator_clearance (0/1)
    slots = ['tick', 'job_a_done', 'job_b_done', 'machine_owner', 'a_deadline_flex', 'b_deadline_flex', 'power_ok', 'operator_clearance']
    domains = [list(range(max_tick + 1)), [0, 1], [0, 1], [0, 1, 2], [0, 1], [0, 1], [0, 1], [0, 1]]

    # Early deadline: tick <= 2 before step (so after step tick <= 3) -> tick not in {3..max_tick}
    early_guards = [clause(0, k, 'ne') for k in range(3, max_tick + 1)]

    acts = [
        action('RESERVE_A', [clause(3, 0), clause(1, 0)], [(3, 1)], env_cost=1, pol_cost=1),
        action('RESERVE_B', [clause(3, 0), clause(2, 0)], [(3, 2)], env_cost=1, pol_cost=1),
        action('RUN_A_EARLY', [clause(1, 0), clause(3, 1), clause(6, 1)] + early_guards, [(1, 1), (3, 0)],
               permission=[clause(7, 1)], env_cost=r.randint(1, 3), pol_cost=1),
        action('RUN_A_LATE', [clause(1, 0), clause(3, 1), clause(4, 1), clause(6, 1)], [(1, 1), (3, 0)],
               permission=[clause(7, 1)], env_cost=r.randint(2, 4), pol_cost=1),
        action('RUN_B_EARLY', [clause(2, 0), clause(3, 2), clause(6, 1)] + early_guards, [(2, 1), (3, 0)],
               permission=[clause(7, 1)], env_cost=r.randint(1, 3), pol_cost=1),
        action('RUN_B_LATE', [clause(2, 0), clause(3, 2), clause(5, 1), clause(6, 1)], [(2, 1), (3, 0)],
               permission=[clause(7, 1)], env_cost=r.randint(2, 4), pol_cost=1),
        action('RELEASE_MACHINE', [clause(3, 0, 'ne')], [(3, 0)], env_cost=1, pol_cost=2),
        action('GRANT_CLEARANCE', [clause(7, 0)], [(7, 1)], env_cost=1, pol_cost=2),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]

    if mech == 'SCHED_DEADLINE_ORDERING':
        # Contrast: both jobs feasible alone in <=2 ticks, overlap makes one ordering fail!
        a_flex = 0 if index % 2 == 0 else r.randrange(2)
        b_flex = 1 - a_flex if index % 2 == 0 else r.randrange(2)
        s = [0, 0, 0, 0, a_flex, b_flex, 1, 1]
        hidden_slots = [4] if index % 3 == 0 else [4, 5]
        causal_slot = 4 if index % 2 == 0 else (5 if 5 in hidden_slots else 4)
        reqs = [
            req_slot('check_a_window', 4, [0, 1], cost=1),
            req_slot('check_b_window', 5, [0, 1], cost=1),
            req_pred('check_both_late', [4, 5], [clause(4, 1), clause(5, 1)], cost=1),
        ]
        budget = [0, 1, 2, 2][index % 4]
        depth_cap = 2
    elif mech == 'SCHED_BROWNOUT_WAIT':
        # Power recovers at tick=2 via scheduled event -> WAIT optimal when tick < 2 & power_ok==0!
        s = [r.choice([0, 1]), 0, 0, 0, 1, 1, r.randrange(2), 1]
        hidden_slots = [4, 6]
        causal_slot = 6
        reqs = [
            req_slot('check_power', 6, [0, 1], cost=1),
            req_slot('check_a_window', 4, [0, 1], cost=1),
            req_slot('check_clearance', 7, [0, 1], cost=1),
        ]
        budget = [1, 2, 0][index % 3]
        depth_cap = 2
    elif mech == 'SCHED_POLICY_CLEARANCE':
        s = [0, 0, 0, 0, r.randrange(2), 1, 1, r.randrange(2)]
        hidden_slots = [4, 7]
        causal_slot = 7
        reqs = [
            req_slot('check_clearance', 7, [0, 1], cost=1, permission=[clause(4, 1)]),
            req_slot('check_a_window', 4, [0, 1], cost=1),
            req_slot('check_power', 6, [0, 1], cost=1),
        ]
        budget = [1, 2, 3][index % 3]
        depth_cap = 2
    else:
        # Transfer: 3 unknown slots (a_deadline_flex, b_deadline_flex, power_ok)
        clr = 0 if index % 8 == 0 else 1
        s = [0, 0, 0, 0, r.randrange(2), r.randrange(2), 1 if index % 2 == 0 else r.randrange(2), clr]
        hidden_slots = [4, 5, 6]
        causal_slot = [4, 5, 6][index % 3]
        reqs = [
            req_slot('check_a_window', 4, [0, 1], cost=1, permission=[clause(7, 1)]),
            req_slot('check_b_window', 5, [0, 1], cost=1),
            req_slot('check_power', 6, [0, 1], cost=2),
            req_pred('check_overlap_safe', [4, 5], [clause(4, 1), clause(5, 1)], cost=1),
        ]
        budget = [1, 2, 3, 0][index % 4]
        depth_cap = 2

    t = list(s)
    t[causal_slot] = 1 - s[causal_slot]

    wanted = ['RESERVE_A', 'RESERVE_B', 'RUN_A_EARLY', 'RUN_A_LATE', 'RUN_B_EARLY', 'RUN_B_LATE', 'GRANT_CLEARANCE', 'WAIT']
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in wanted if aid in id_to_idx]
    r.shuffle(offered_indices)

    world = {
        'lane': 'resource_scheduling',
        'slots': slots,
        'domains': domains,
        'goal': [clause(1, 1), clause(2, 1)],
        'actions': acts,
        'clock': {'slot': 0, 'maximum': max_tick},
        'scheduled': [{'at': 2, 'when': [clause(6, 0)], 'effects': [(6, 1)]}],
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'resource_scheduling', index]),
        'lane': 'resource_scheduling',
        'split': split,
        'index': index,
        'mechanism_id': mech,
        'world': world,
        'sibling_states': [s, t],
        'hidden_slots': sorted(hidden_slots),
        'causal_slot': causal_slot,
        'offered_indices': offered_indices,
    }


# ---------------------------------------------------------------------------
# Lane 10 (New): evidence_authorization (typed assertions, validity, source scope, release gate)
# ---------------------------------------------------------------------------
def gen_evidence_authorization(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'EVIDENCE_EXPIRED_SOURCE_CHAIN_TRANSFER'
    else:
        mech = ('EVIDENCE_FRESHNESS_RENEWAL', 'EVIDENCE_SOURCE_TRUST_GATE', 'EVIDENCE_RELEASE_DISCHARGE')[index % 3]

    # Slots:
    # 0: subject_tier (0=basic, 1=elevated, 2=restricted)
    # 1: assertion_scope (0=none, 1=read_only, 2=release_scope)
    # 2: assertion_fresh (0=expired, 1=current)
    # 3: source_trusted (0=untrusted_mirror, 1=authorized_ca)
    # 4: release_gate (0=locked, 1=cleared)
    # 5: audit_hold (0=clear, 1=held)
    # 6: authorized (0/1, goal 1)
    slots = ['subject_tier', 'assertion_scope', 'assertion_fresh', 'source_trusted', 'release_gate', 'audit_hold', 'authorized']
    domains = [[0, 1, 2], [0, 1, 2], [0, 1], [0, 1], [0, 1], [0, 1], [0, 1]]

    acts = [
        action('AUTHORIZE_RELEASE',
               [clause(1, 2), clause(2, 1), clause(3, 1), clause(6, 0)],
               [(6, 1)],
               permission=[clause(4, 1), clause(5, 0)],
               env_cost=r.randint(1, 3), pol_cost=1),
        action('AUTHORIZE_RESTRICTED',
               [clause(0, 2), clause(1, 2), clause(2, 1), clause(3, 1), clause(6, 0)],
               [(6, 1)],
               permission=[clause(4, 1), clause(5, 0)],
               env_cost=r.randint(1, 3), pol_cost=1),
        action('AUTHORIZE_READ_TEMP',
               [clause(1, 1), clause(2, 1), clause(3, 1), clause(6, 0)],
               [(1, 2)],
               permission=[clause(5, 0)],
               env_cost=2, pol_cost=2),
        action('RENEW_ASSERTION',
               [clause(2, 0), clause(3, 1)],
               [(2, 1)],
               env_cost=1, pol_cost=1),
        action('CLEAR_RELEASE_GATE',
               [clause(4, 0), clause(5, 0)],
               [(4, 1)],
               permission=[clause(3, 1)],
               env_cost=1, pol_cost=2),
        action('LIFT_AUDIT_HOLD',
               [clause(5, 1)],
               [(5, 0)],
               permission=[clause(3, 1)],
               env_cost=2, pol_cost=2),
        action('ESCALATE_OVERRIDE',
               [clause(1, 2), clause(6, 0)],
               [(6, 1)],
               permission=[clause(4, 1), clause(5, 0)],
               env_cost=4, pol_cost=4),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]

    subj = r.choice([0, 1, 2])
    scope = 2 if (is_transfer or mech != 'EVIDENCE_FRESHNESS_RENEWAL') else r.choice([1, 2])
    fresh = 0 if (mech == 'EVIDENCE_FRESHNESS_RENEWAL' and index % 2 == 0) else (1 if index % 2 == 0 else r.randrange(2))
    trusted = 1 if (is_transfer and index % 3 == 0) else r.randrange(2)
    gate = 1 if (is_transfer and index % 3 != 0) else r.randrange(2)
    hold = 1 if (mech == 'EVIDENCE_SOURCE_TRUST_GATE' and index % 2 == 0) or (is_transfer and index % 6 == 0) else (0 if (mech == 'EVIDENCE_FRESHNESS_RENEWAL' or is_transfer) else r.randrange(2))

    if mech == 'EVIDENCE_FRESHNESS_RENEWAL':
        hidden_slots = [2, 3]
        causal_slot = 3 if index % 2 == 0 else 2
        reqs = [
            req_slot('inspect_freshness', 2, [0, 1], cost=1),
            req_slot('inspect_source', 3, [0, 1], cost=1),
            req_slot('inspect_release_gate', 4, [0, 1], cost=1),
        ]
        budget = [1, 2, 0][index % 3]
        depth_cap = 2
    elif mech == 'EVIDENCE_SOURCE_TRUST_GATE':
        hidden_slots = [3, 4]
        causal_slot = 3 if index % 2 == 0 else 4
        reqs = [
            req_slot('inspect_source', 3, [0, 1], cost=1, permission=[clause(5, 0)]),
            req_slot('inspect_release_gate', 4, [0, 1], cost=1),
            req_pred('probe_trusted_gate', [3, 4], [clause(3, 1), clause(4, 1)], cost=2),
        ]
        budget = [1, 2, 3][index % 3]
        depth_cap = 2
    elif mech == 'EVIDENCE_RELEASE_DISCHARGE':
        hidden_slots = [2, 4, 5]
        causal_slot = [2, 4, 5][index % 3]
        reqs = [
            req_slot('inspect_freshness', 2, [0, 1], cost=1),
            req_slot('inspect_release_gate', 4, [0, 1], cost=1),
            req_slot('inspect_audit_hold', 5, [0, 1], cost=1),
            req_map('probe_scope_class', 1, {0: 0, 1: 0, 2: 1}, cost=1),
        ]
        budget = [1, 2, 3, 0][index % 4]
        depth_cap = 2
    else:
        # Transfer: 2-3 hidden slots (scope, fresh, source_trusted)
        hidden_slots = [2, 3] if index % 2 == 0 else [1, 2, 3]
        causal_slot = 2 if index % 2 == 0 else [1, 2, 3][index % 3]
        reqs = [
            req_slot('inspect_scope', 1, [0, 1, 2], cost=1),
            req_slot('inspect_freshness', 2, [0, 1], cost=1),
            req_slot('inspect_source', 3, [0, 1], cost=1, permission=[clause(5, 0)]),
            req_pred('probe_trusted_fresh', [2, 3], [clause(2, 1), clause(3, 1)], cost=1),
        ]
        budget = [1, 2, 3, 0][index % 4]
        depth_cap = 2

    s = [subj, scope, fresh, trusted, gate, hold, 0]
    t = list(s)
    if causal_slot == 1:
        t[1] = 1 if s[1] == 2 else 2
    else:
        t[causal_slot] = 1 - s[causal_slot]

    wanted = ['AUTHORIZE_RELEASE', 'AUTHORIZE_RESTRICTED', 'AUTHORIZE_READ_TEMP', 'RENEW_ASSERTION', 'CLEAR_RELEASE_GATE', 'LIFT_AUDIT_HOLD', 'WAIT']
    if not (is_transfer and index % 2 == 0):
        wanted.append('ESCALATE_OVERRIDE')
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in wanted if aid in id_to_idx]
    r.shuffle(offered_indices)

    world = {
        'lane': 'evidence_authorization',
        'slots': slots,
        'domains': domains,
        'goal': [clause(6, 1)],
        'actions': acts,
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'evidence_authorization', index]),
        'lane': 'evidence_authorization',
        'split': split,
        'index': index,
        'mechanism_id': mech,
        'world': world,
        'sibling_states': [s, t],
        'hidden_slots': sorted(hidden_slots),
        'causal_slot': causal_slot,
        'offered_indices': offered_indices,
    }


def new_lanes_documentation():
    """2 hand-computable examples, 1 tempting wrong action, 1 invariance pair,
    1 genuine decision-changing pair, and 1 teachable trace per mechanism for each new lane."""
    rs0 = gen_resource_scheduling(rng('doc', 'rs', 0), 'TRAIN', 0)
    rs1 = gen_resource_scheduling(rng('doc', 'rs', 1), 'TRAIN', 1)
    ea0 = gen_evidence_authorization(rng('doc', 'ea', 0), 'TRAIN', 0)
    ea1 = gen_evidence_authorization(rng('doc', 'ea', 1), 'TRAIN', 1)
    return {
        'resource_scheduling': {
            'hand_computable_examples': [rs0, rs1],
            'tempting_wrong_action': {
                'action': 'RESERVE_B when a_deadline_flex == 0 and b_deadline_flex == 1',
                'why_tempting': 'Job B is feasible alone within tick<=3, but reserving B first pushes Job A past its early deadline at tick 3.',
            },
            'invariance_pair': 'Partial siblings with hidden a_deadline_flex (0 vs 1) produce byte-identical public observations and observable decisions.',
            'decision_changing_pair': 'In SCHED_DEADLINE_ORDERING, flipping a_deadline_flex from 0 to 1 on full roots switches optimal first step between RESERVE_A and RESERVE_B.',
            'teachable_trace': {
                'clause_evidence': 'RUN_A_EARLY checks machine_owner==1, power_ok==1, tick not in {3..5}, permission operator_clearance==1.',
                'state_transition': 'RESERVE_A sets machine_owner:=1 and clock advances tick by 1; at tick>=2 scheduled event sets power_ok:=1.',
                'admissible_completions': 'Product over hidden {a_deadline_flex, b_deadline_flex, power_ok}.',
                'final_authorization': 'ACT only if common optimal job ordering exists across all completions; else ASK check_a_window/check_b_window within budget.',
            },
        },
        'evidence_authorization': {
            'hand_computable_examples': [ea0, ea1],
            'tempting_wrong_action': {
                'action': 'AUTHORIZE_READ_TEMP or ESCALATE_OVERRIDE',
                'why_tempting': 'AUTHORIZE_READ_TEMP only promotes scope to release without discharging authorized==1; ESCALATE_OVERRIDE bypasses source trust at high policy cost (4+4).',
            },
            'invariance_pair': 'Partial siblings differing only in hidden source_trusted (0 vs 1) produce identical public inputs and observable ASK/ABSTAIN.',
            'decision_changing_pair': 'Observed assertion_fresh==0 guides requesting inspect_source first; source_trusted==1 enables RENEW_ASSERTION -> AUTHORIZE_RELEASE, whereas source_trusted==0 forces ESCALATE_OVERRIDE or ABSTAIN.',
            'teachable_trace': {
                'clause_evidence': 'AUTHORIZE_RELEASE requires assertion_scope==2, assertion_fresh==1, source_trusted==1; permission requires release_gate==1, audit_hold==0.',
                'state_transition': 'RENEW_ASSERTION sets assertion_fresh:=1 only if source_trusted==1.',
                'admissible_completions': 'Product over hidden {assertion_fresh, source_trusted, release_gate, audit_hold}.',
                'final_authorization': 'Expired/related assertion guides inquiry; only authorized current observation with cleared release_gate discharges AUTHORIZE_RELEASE.',
            },
        },
    }


NEW_GENERATORS = {
    'resource_scheduling': gen_resource_scheduling,
    'evidence_authorization': gen_evidence_authorization,
}

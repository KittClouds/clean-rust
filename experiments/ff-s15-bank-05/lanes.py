"""V5 lane generators, mechanism definitions, and canonical semantic/mechanism keys."""
import sys

sys.dont_write_bytecode = True

from common import NAMESPACE, digest, rng


def action(aid, clauses=(), effects=(), permission=(), env_cost=1, pol_cost=1, binding=None):
    return {
        'id': aid,
        'type': aid.split(':')[0],
        'preconditions': [list(c) for c in clauses],
        'permission': [list(c) for c in permission],
        'effects': [list(e) for e in effects],
        'environment_cost': env_cost,
        'policy_cost': pol_cost,
        'binding': binding,
    }


def clause(slot, value, op='eq'):
    return [slot, op, value]


def req_slot(rid, slot, domain, cost=1, permission=()):
    return {
        'id': rid,
        'cost': cost,
        'reply_domain': sorted(set(domain)),
        'binding': {'kind': 'slot_value', 'slot': slot},
        'permission': [list(c) for c in permission],
    }


def req_map(rid, slot, mapping, cost=1, permission=()):
    return {
        'id': rid,
        'cost': cost,
        'reply_domain': sorted(set(mapping.values())),
        'binding': {'kind': 'slot_map', 'slot': slot, 'mapping': {str(k): v for k, v in mapping.items()}},
        'permission': [list(c) for c in permission],
    }


def req_pred(rid, slots, clauses, cost=1, permission=()):
    return {
        'id': rid,
        'cost': cost,
        'reply_domain': [0, 1],
        'binding': {'kind': 'predicate', 'slots': list(slots), 'clauses': [list(c) for c in clauses]},
        'permission': [list(c) for c in permission],
    }


def semantic_fingerprint(world, sibling_states, hidden_slots, offered_indices):
    """Exact canonical bytes + SHA-256 index quotienting order/ID renaming while preserving
    meaningful costs, permissions, reply partitions, schedules, goals, and states."""
    offered_set = set(offered_indices)
    from common import encode
    offered_sigs = sorted(
        [
            [
                a['type'],
                sorted(a['preconditions']),
                sorted(a['permission']),
                sorted(a['effects']),
                a['environment_cost'],
                a['policy_cost'],
                a['binding'],
            ]
            for i, a in enumerate(world['actions'])
            if i in offered_set
        ],
        key=encode,
    )
    all_sigs = sorted(
        [
            [
                a['type'],
                sorted(a['preconditions']),
                sorted(a['permission']),
                sorted(a['effects']),
                a['environment_cost'],
                a['policy_cost'],
                a['binding'],
            ]
            for a in world['actions']
        ],
        key=encode,
    )
    req_sigs = sorted(
        [
            [
                req['cost'],
                sorted(req['reply_domain']),
                req['binding'],
                sorted(req.get('permission', [])),
            ]
            for req in world['requests']
        ],
        key=encode,
    )
    canon_obj = {
        'lane': world['lane'],
        'domains': world['domains'],
        'goal': sorted(world['goal']),
        'validity': world.get('validity'),
        'clock': world.get('clock'),
        'scheduled': world.get('scheduled', []),
        'api_schema': world.get('api_schema'),
        'offered': offered_sigs,
        'actions': all_sigs,
        'requests': req_sigs,
        'budget': world['budget'],
        'depth_cap': world['depth_cap'],
        'hidden_slots': sorted(hidden_slots),
        'sibling_states': sorted([list(s) for s in sibling_states]),
    }
    return digest(canon_obj), canon_obj


def mechanism_fingerprint(lane, mechanism_id, world, hidden_slots, offered_indices):
    """Coarser mechanism key removing nuisance costs, entity IDs, and concrete coordinates."""
    offered_set = set(offered_indices)
    op_templates = sorted(
        {
            (
                a['type'],
                tuple(sorted((c[0], c[1]) for c in a['preconditions'])),
                tuple(sorted((c[0], c[1]) for c in a['permission'])),
                tuple(sorted(e[0] for e in a['effects'])),
            )
            for i, a in enumerate(world['actions'])
            if i in offered_set
        }
    )
    req_templates = sorted(
        {
            (
                req['binding']['kind'],
                bool(req.get('permission')),
                'free' if req['cost'] == 1 else 'costly',
            )
            for req in world['requests']
        }
    )
    mech_obj = {
        'lane': lane,
        'mechanism_id': mechanism_id,
        'num_hidden': len(hidden_slots),
        'budget_regime': 'zero' if world['budget'] == 0 else 'tight' if world['budget'] == 1 else 'multi',
        'depth_cap': world['depth_cap'],
        'op_templates': [list(x) for x in op_templates],
        'req_templates': [list(x) for x in req_templates],
    }
    return digest(mech_obj), mech_obj


# ---------------------------------------------------------------------------
# Lane 1: planning (V5 fresh families: alt prerequisite chains, resource counter, tied first steps)
# ---------------------------------------------------------------------------
def gen_planning(r, split, index):
    # Mechanisms:
    # TRAIN/DEV/IID_AUDIT: ALT_PREREQ_PERMIT, RESOURCE_CHAIN_TIED, SINGLE_PATH_BUDGET
    # MECHANISM_TRANSFER/JOINT_TRANSFER (withheld): MULTI_GATE_ALT_WITNESS (2-step inquiry + 2 alt chains + resource cap)
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'PLANNING_MULTI_GATE_ALT_WITNESS'
    else:
        mech = ('PLANNING_ALT_PREREQ_PERMIT', 'PLANNING_RESOURCE_CHAIN_TIED', 'PLANNING_SINGLE_PATH_BUDGET')[index % 3]

    # Slots:
    # 0: loc (0..3), 1: key_a (0/1), 2: key_b (0/1), 3: permit (0/1),
    # 4: shortcut_open (0/1), 5: parcel_held (0/1), 6: delivered (0/1), 7: budget_tok (0..2)
    n_locs = 4 if is_transfer else 3
    slots = ['loc', 'key_a', 'key_b', 'permit', 'shortcut_open', 'parcel_held', 'delivered', 'resource_tok']
    domains = [list(range(n_locs)), [0, 1], [0, 1], [0, 1], [0, 1], [0, 1], [0, 1], [0, 1, 2]]

    c_move = r.randint(1, 3)
    c_alt = r.randint(1, 3)
    c_deliv = r.randint(1, 3)

    acts = [
        action('TAKE_KEY_A', [clause(0, 0), clause(1, 0)], [(1, 1)], env_cost=1, pol_cost=1),
        action('TAKE_KEY_B', [clause(0, 0), clause(2, 0)], [(2, 1)], env_cost=1, pol_cost=1),
        action('TAKE_PARCEL', [clause(0, 0), clause(5, 0)], [(5, 1)], env_cost=1, pol_cost=1),
        action('REQUEST_PERMIT', [clause(3, 0)], [(3, 1)], env_cost=1, pol_cost=2),
        action('MOVE_VIA_A:0:1', [clause(0, 0), clause(1, 1), clause(7, 0, 'ne')], [(0, 1), (7, 0)], permission=[clause(3, 1)], env_cost=c_move, pol_cost=1),
        action('MOVE_VIA_B:0:1', [clause(0, 0), clause(2, 1), clause(7, 0, 'ne')], [(0, 1), (7, 0)], permission=[clause(3, 1)], env_cost=c_alt, pol_cost=1),
        action('SHORTCUT:0:end', [clause(0, 0), clause(4, 1), clause(5, 1)], [(0, n_locs - 1)], permission=[clause(3, 1)], env_cost=1, pol_cost=1),
        action('DELIVER', [clause(0, n_locs - 1), clause(5, 1)], [(6, 1), (5, 0)], env_cost=c_deliv, pol_cost=1),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]
    for a in range(1, n_locs - 1):
        acts.append(action(f'MOVE:{a}:{a+1}', [clause(0, a)], [(0, a + 1)], permission=[clause(3, 1)], env_cost=r.randint(1, 3), pol_cost=1))

    # Vary initial state by mechanism + index so every mode (ACT/ASK/ABSTAIN) is populated
    loc0 = 0
    key_a = r.randrange(2)
    key_b = r.randrange(2)
    permit = 1 if (is_transfer or index % 2 == 0) else r.randrange(2)
    shortcut = r.randrange(2)
    parcel = 1 if (is_transfer or index % 2 == 0) else r.randrange(2)
    tok = 0 if (mech == 'PLANNING_SINGLE_PATH_BUDGET' and index % 7 == 0) else r.choice([1, 2])

    if mech == 'PLANNING_MULTI_GATE_ALT_WITNESS':
        # 2-3 hidden slots: (key_a, permit, shortcut_open)
        hidden_slots = [1, 4] if index % 2 == 0 else [1, 3, 4]
        causal_slot = 4 if index % 2 == 0 else [1, 3, 4][index % 3]
        if index % 8 == 0:
            tok = 0
        reqs = [
            req_slot('check_permit', 3, [0, 1], cost=1, permission=[clause(7, 0, 'ne')]),
            req_slot('check_shortcut', 4, [0, 1], cost=1),
            req_slot('check_key_a', 1, [0, 1], cost=1),
            req_pred('check_ready', [3, 4], [clause(3, 1), clause(4, 1)], cost=2),
        ]
        budget = [1, 2, 3, 0][index % 4]
        depth_cap = 2
    elif mech == 'PLANNING_ALT_PREREQ_PERMIT':
        hidden_slots = [3, 4] if index % 2 == 0 else [3]
        causal_slot = 3
        reqs = [
            req_slot('check_permit', 3, [0, 1], cost=1),
            req_slot('check_shortcut', 4, [0, 1], cost=1),
            req_slot('check_tok', 7, [0, 1, 2], cost=1),
        ]
        budget = [0, 1, 2][index % 3]
        depth_cap = 2
    elif mech == 'PLANNING_RESOURCE_CHAIN_TIED':
        # Tied witness paths via key_a vs key_b when both cost equal or one removed
        hidden_slots = [1, 2]
        causal_slot = 1 if index % 2 == 0 else 2
        reqs = [
            req_slot('check_key_a', 1, [0, 1], cost=1),
            req_slot('check_key_b', 2, [0, 1], cost=1),
            req_slot('check_permit', 3, [0, 1], cost=1),
        ]
        budget = [0, 1, 2][index % 3]
        depth_cap = 2
    else:
        hidden_slots = [4, 7]
        causal_slot = 7
        reqs = [
            req_slot('check_tok', 7, [0, 1, 2], cost=1),
            req_slot('check_shortcut', 4, [0, 1], cost=1),
            req_slot('check_permit', 3, [0, 1], cost=1),
        ]
        budget = [0, 1, 2][index % 3]
        depth_cap = 2

    s = [loc0, key_a, key_b, permit, shortcut, parcel, 0, tok]
    t = list(s)
    t[causal_slot] = 1 - s[causal_slot] if causal_slot != 7 else (1 if s[7] == 0 else 0)

    # Offered actions: include key/permit/move/shortcut/deliver/WAIT (up to 8)
    by_id = {a['id']: i for i, a in enumerate(acts)}
    wanted = ['MOVE_VIA_A:0:1', 'MOVE_VIA_B:0:1', 'SHORTCUT:0:end', 'TAKE_KEY_A', 'TAKE_KEY_B', 'TAKE_PARCEL', 'REQUEST_PERMIT', 'WAIT']
    offered = [by_id[aid] for aid in wanted if aid in by_id]
    r.shuffle(offered)
    r.shuffle(acts)
    # Remap offered indices after shuffle
    id_to_new = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_new[aid] for aid in [wanted[k] for k in range(len(wanted))]]
    r.shuffle(offered_indices)

    world = {
        'lane': 'planning',
        'slots': slots,
        'domains': domains,
        'goal': [clause(6, 1)],
        'actions': acts,
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'planning', index]),
        'lane': 'planning',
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
# Lane 8 (New): inspection_routing (cheap proxy vs direct inspection at different prices)
# ---------------------------------------------------------------------------
def gen_inspection_routing(r, split, index):
    # Mechanisms:
    # TRAIN/DEV/IID_AUDIT: INSPECT_PROXY_SUFFICES, INSPECT_DIRECT_REQUIRED, INSPECT_POLICY_GATE
    # MECHANISM_TRANSFER/JOINT_TRANSFER (withheld): INSPECT_MULTI_STAGE_PROXY_DIRECT
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'INSPECT_MULTI_STAGE_PROXY_DIRECT'
    else:
        mech = ('INSPECT_PROXY_SUFFICES', 'INSPECT_DIRECT_REQUIRED', 'INSPECT_POLICY_GATE')[index % 3]

    # Slots:
    # 0: service_tier (0=local, 1=regional, 2=hazmat)
    # 1: route_status (0=clear, 1=congested)
    # 2: hazmat_permit (0=absent, 1=active)
    # 3: audit_flag (0=normal, 1=flagged)
    # 4: lane_assigned (0..3)
    # 5: dispatched (0/1) -> goal: dispatched == 1
    slots = ['service_tier', 'route_status', 'hazmat_permit', 'audit_flag', 'lane_assigned', 'dispatched']
    domains = [[0, 1, 2], [0, 1], [0, 1], [0, 1], [0, 1, 2, 3], [0, 1]]

    c_a = r.randint(1, 3)
    c_b = r.randint(1, 3)
    c_c = r.randint(1, 3)
    c_heavy = c_b + r.randint(1, 2)

    acts = [
        action('ROUTE:lane_A', [clause(0, 0), clause(1, 0), clause(5, 0)], [(4, 1), (5, 1)], env_cost=c_a, pol_cost=1),
        action('ROUTE:lane_B', [clause(0, 1), clause(5, 0)], [(4, 2), (5, 1)], env_cost=c_b, pol_cost=1),
        action('ROUTE:lane_C', [clause(0, 2), clause(5, 0)], [(4, 3), (5, 1)], permission=[clause(2, 1)], env_cost=c_c, pol_cost=1),
        action('ROUTE:heavy_any', [clause(0, 0, 'ne'), clause(5, 0)], [(4, 2), (5, 1)], permission=[clause(2, 1)], env_cost=c_heavy, pol_cost=2),
        action('ROUTE:detour_A', [clause(0, 0), clause(1, 1), clause(5, 0)], [(4, 1), (5, 1)], env_cost=c_a + 2, pol_cost=1),
        action('GRANT_HAZMAT_PERMIT', [clause(2, 0)], [(2, 1)], env_cost=1, pol_cost=2),
        action('CLEAR_CONGESTION', [clause(1, 1)], [(1, 0)], env_cost=2, pol_cost=1),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]

    tier0 = r.choice([0, 1, 2])
    tier1 = (tier0 + r.choice([1, 2])) % 3
    route_st = 0 if index % 2 == 0 else r.randrange(2)
    permit = 1 if (mech == 'INSPECT_PROXY_SUFFICES' or index % 2 == 0) else r.randrange(2)
    audit_flag = 1 if (mech == 'INSPECT_POLICY_GATE' and index % 2 == 0) or (is_transfer and index % 6 == 0) else 0

    proxy_req = req_map('proxy_weight_class', 0, {0: 0, 1: 1, 2: 1}, cost=1)
    direct_perm = [clause(3, 0)] if (mech == 'INSPECT_POLICY_GATE' or is_transfer) else []
    direct_req = req_slot('direct_tier_scan', 0, [0, 1, 2], cost=2, permission=direct_perm)
    cong_req = req_slot('check_congestion', 1, [0, 1], cost=1)
    perm_req = req_slot('check_permit', 2, [0, 1], cost=1)

    if mech == 'INSPECT_PROXY_SUFFICES':
        # Proxy distinguishes tier 0 (lane_A) vs {1, 2} (heavy_any when permit=1); cheap proxy suffices!
        offered_ids = ['ROUTE:lane_A', 'ROUTE:detour_A', 'ROUTE:heavy_any', 'CLEAR_CONGESTION', 'WAIT']
        hidden_slots = [0] if index % 2 == 0 else [0, 1]
        causal_slot = 0
        tier0, tier1 = 0, r.choice([1, 2])
        reqs = [proxy_req, direct_req, cong_req]
        budget = [1, 2, 1, 0][index % 4]
        depth_cap = 2
    elif mech == 'INSPECT_DIRECT_REQUIRED':
        # Matched contrast: lane_B only works for tier 1, lane_C only for tier 2; proxy leaves {1,2} unresolved!
        offered_ids = ['ROUTE:lane_A', 'ROUTE:detour_A', 'ROUTE:lane_B', 'ROUTE:lane_C', 'GRANT_HAZMAT_PERMIT', 'WAIT']
        hidden_slots = [0] if index % 2 == 0 else [0, 1]
        causal_slot = 0
        tier0, tier1 = 1, 2
        reqs = [proxy_req, direct_req, cong_req, perm_req]
        budget = [1, 2, 2, 3, 0][index % 5]
        depth_cap = 2
    elif mech == 'INSPECT_POLICY_GATE':
        # Direct scan blocked by policy when audit_flag == 1
        offered_ids = ['ROUTE:lane_A', 'ROUTE:lane_B', 'ROUTE:lane_C', 'GRANT_HAZMAT_PERMIT', 'WAIT']
        hidden_slots = [0, 2]
        causal_slot = 0
        reqs = [proxy_req, direct_req, perm_req]
        budget = [2, 3, 2, 1][index % 4]
        depth_cap = 2
    else:
        # Transfer: 3 unknown slots (service_tier, route_status, hazmat_permit) + multi-step inquiry
        offered_ids = ['ROUTE:lane_A', 'ROUTE:detour_A', 'ROUTE:lane_B', 'ROUTE:lane_C', 'GRANT_HAZMAT_PERMIT', 'CLEAR_CONGESTION', 'WAIT']
        hidden_slots = [0, 1, 2]
        causal_slot = [0, 1, 2][index % 3]
        reqs = [proxy_req, direct_req, cong_req, perm_req]
        budget = [1, 2, 3, 4][index % 4]
        depth_cap = 2

    s = [tier0, route_st, permit, audit_flag, 0, 0]
    t = list(s)
    if causal_slot == 0:
        t[0] = tier1
    else:
        t[causal_slot] = 1 - s[causal_slot]

    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'inspection_routing',
        'slots': slots,
        'domains': domains,
        'goal': [clause(5, 1)],
        'actions': acts,
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'inspection_routing', index]),
        'lane': 'inspection_routing',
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
# Hand-computable examples, contrasts, and teachable traces for inspection_routing
# ---------------------------------------------------------------------------
def inspection_routing_examples():
    """2 hand-computable examples, 1 tempting wrong action, 1 invariance pair,
    1 genuine decision-changing pair, and 1 teachable trace per mechanism."""
    ex_proxy_suffices = gen_inspection_routing(rng('ex', 'ir', 0), 'TRAIN', 0)
    ex_direct_needed = gen_inspection_routing(rng('ex', 'ir', 1), 'TRAIN', 1)
    return {
        'hand_computable_examples': [ex_proxy_suffices, ex_direct_needed],
        'tempting_wrong_action': {
            'action': 'ROUTE:heavy_any',
            'why_tempting': 'Legally handles tiers 1 and 2, but requires hazmat_permit == 1 and has higher cost than ROUTE:lane_B.',
        },
        'invariance_pair': 'Partial roots of ex_proxy_suffices with hidden tier 0 vs 1 have identical public frames and identical ACT/ASK decisions.',
        'decision_changing_pair': 'Matched contrast: ex_proxy_suffices resolves with budget=1 via proxy_weight_class, while ex_direct_needed at budget=1 ABSTAINs (INSUFFICIENT_BUDGET) and needs direct_tier_scan (cost=2).',
        'teachable_trace': {
            'clause_evidence': 'ROUTE:lane_A requires service_tier==0 (UNKNOWN), route_status==0 (UNKNOWN); GRANT_HAZMAT_PERMIT requires hazmat_permit==0.',
            'state_transition': 'Executing ROUTE:lane_B from tier=1 transitions lane_assigned:=2, dispatched:=1.',
            'admissible_completions': 'Product of hidden domains {service_tier, route_status, ...}; non-empty.',
            'final_authorization': 'ASK only when Pareto frontier has a resolving tree within (budget, depth_cap); ACT only when optimal action set intersection across all completions is nonempty.',
        },
    }


def apply_cost_variation(r, world, lane):
    """Prospective operational cost variation (preserving intended relative dominance where required)."""
    type_cost = {}
    for a in world['actions']:
        if lane == 'inspection_routing' and a['id'] == 'ROUTE:heavy_any':
            a['environment_cost'] = r.randint(3, 5)
            a['policy_cost'] = r.randint(2, 4)
            continue
        if lane == 'evidence_authorization' and a['id'] == 'ESCALATE_OVERRIDE':
            a['environment_cost'] = r.randint(4, 6)
            a['policy_cost'] = r.randint(4, 6)
            continue
        if a['type'] not in type_cost:
            type_cost[a['type']] = (r.randint(1, 5), r.randint(1, 5))
        if r.randrange(3) == 0:
            a['environment_cost'], a['policy_cost'] = type_cost[a['type']]
        else:
            a['environment_cost'], a['policy_cost'] = r.randint(1, 5), r.randint(1, 5)


def _build_generators():
    from lanes_v4_ext import EXT_GENERATORS
    from lanes_v5_new import NEW_GENERATORS
    out = {'planning': gen_planning, 'inspection_routing': gen_inspection_routing}
    out.update(EXT_GENERATORS)
    out.update(NEW_GENERATORS)
    return out


def generate_family(lane, split, index, namespace=NAMESPACE):
    gens = _build_generators()
    r = rng('family', lane, split, index, namespace=namespace)
    fam = gens[lane](r, split, index)
    apply_cost_variation(r, fam['world'], lane)
    fam['family_id'] = digest([namespace, split, lane, index])
    sem_hash, sem_obj = semantic_fingerprint(
        fam['world'], fam['sibling_states'], fam['hidden_slots'], fam['offered_indices']
    )
    mech_hash, mech_obj = mechanism_fingerprint(
        lane, fam['mechanism_id'], fam['world'], fam['hidden_slots'], fam['offered_indices']
    )
    fam['semantic_key'] = sem_hash
    fam['semantic_canon'] = sem_obj
    fam['mechanism_key'] = mech_hash
    fam['mechanism_canon'] = mech_obj
    return fam

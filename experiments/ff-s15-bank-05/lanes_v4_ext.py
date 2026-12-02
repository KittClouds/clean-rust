"""V5 extensions of the 6 remaining V4 lanes (sokoban, sudoku, household, policy_tools, graph, api_binding)."""
import sys

sys.dont_write_bytecode = True

from common import NAMESPACE, digest
from lanes import action, clause, req_map, req_pred, req_slot


# ---------------------------------------------------------------------------
# Lane 2: sokoban (bounded 4x4/5x5 layouts, reversible detours & irreversible pushes, crate/door inquiry)
# ---------------------------------------------------------------------------
def gen_sokoban(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'SOKOBAN_MULTI_SLOT_PROBE_PUSH'
        side = 5
    else:
        mech = ('SOKOBAN_DEAD_END_PUSH', 'SOKOBAN_DOOR_INQUIRY', 'SOKOBAN_PROXY_QUADRANT')[index % 3]
        side = 4

    all_cells = list(range(side * side))
    # Place walls avoiding interior center so pushes exist
    interior = [c for c in all_cells if 0 < c // side < side - 1 and 0 < c % side < side - 1]
    wall_cands = [c for c in all_cells if c not in interior]
    walls = sorted(r.sample(wall_cands, 2 if is_transfer else 1))
    cells = [c for c in all_cells if c not in walls]

    # Pick box in interior so at least one push direction exists
    box = r.choice([c for c in interior if c in cells])
    bx, by = box % side, box // side
    adj_push_pairs = []
    for direction, dx, dy in [('N', 0, -1), ('S', 0, 1), ('E', 1, 0), ('W', -1, 0)]:
        px, py = bx - dx, by - dy
        nx, ny = bx + dx, by + dy
        p_cell = py * side + px
        n_cell = ny * side + nx
        if 0 <= px < side and 0 <= py < side and 0 <= nx < side and 0 <= ny < side:
            if p_cell in cells and n_cell in cells:
                adj_push_pairs.append((direction, p_cell, n_cell))
    # Guarantee player starts at an adjacent push-ready cell on half the cases, or 1 step away
    if adj_push_pairs:
        _, p_ready, target_after = r.choice(adj_push_pairs)
        player = p_ready if index % 2 == 0 else r.choice([c for c in cells if c != box])
    else:
        player = r.choice([c for c in cells if c != box])

    # Goal is a reachable non-wall cell (prefer non-corner interior or edge reachable cell)
    goal_cands = [c for c in cells if c != box]
    goal = r.choice(goal_cands)

    # Slots: 0: player, 1: crate, 2: door_open (0/1), 3: brake_released (0/1)
    slots = ['player', 'crate', 'door_open', 'brake_released']
    domains = [cells, cells, [0, 1], [0, 1]]

    acts = []
    for src in cells:
        for direction, dx, dy in [('N', 0, -1), ('S', 0, 1), ('E', 1, 0), ('W', -1, 0)]:
            x, y = src % side + dx, src // side + dy
            if not (0 <= x < side and 0 <= y < side):
                continue
            dst = y * side + x
            if dst not in cells:
                continue
            acts.append(action(
                f'MOVE:{direction}:{src}',
                [clause(0, src), clause(1, dst, 'ne')],
                [(0, dst)],
                env_cost=r.randint(1, 3),
                pol_cost=1,
            ))
            nx, ny = x + dx, y + dy
            beyond = ny * side + nx
            if 0 <= nx < side and 0 <= ny < side and beyond in cells:
                acts.append(action(
                    f'PUSH:{direction}:{src}',
                    [clause(0, src), clause(1, dst), clause(2, 1)],
                    [(0, dst), (1, beyond)],
                    permission=[clause(3, 1)],
                    env_cost=r.randint(1, 3),
                    pol_cost=1,
                ))
    acts.append(action('UNLOCK_DOOR', [clause(2, 0)], [(2, 1)], env_cost=2, pol_cost=2))
    acts.append(action('RELEASE_BRAKE', [clause(3, 0)], [(3, 1)], env_cost=1, pol_cost=2))
    acts.append(action('WAIT', [], [], env_cost=1, pol_cost=1))

    door0 = r.randrange(2)
    brake0 = 1 if mech == 'SOKOBAN_DEAD_END_PUSH' else r.randrange(2)

    # Local offered actions: moves/pushes near player + UNLOCK_DOOR + RELEASE_BRAKE + WAIT
    local = [
        i for i, a in enumerate(acts)
        if a['type'] in ('MOVE', 'PUSH') and any(c == [0, 'eq', player] for c in a['preconditions'])
    ]
    r.shuffle(local)
    by_id = {a['id']: i for i, a in enumerate(acts)}
    offered = list(local[:4])
    for aid in ('UNLOCK_DOOR', 'RELEASE_BRAKE', 'WAIT'):
        if by_id[aid] not in offered:
            offered.append(by_id[aid])
    # Add 1 extra near-miss move/push
    extra = [i for i, a in enumerate(acts) if i not in offered and a['type'] in ('MOVE', 'PUSH')]
    if extra:
        offered.append(r.choice(extra))

    # Hidden slots: never hide crate over full 16-25 domain if combined with 2 other slots -> keep product <= 64
    if mech == 'SOKOBAN_PROXY_QUADRANT':
        # Hide crate (1) + door (2) or brake (3); offer quadrant proxy + direct crate scan!
        hidden_slots = [1, 2]
        # Make causal slot = door_open (2) so sibling states differ ONLY at door_open (or brake),
        # while crate is also unknown (bounded subset of 4 nearby cells in domain if needed, or full cells <=25 * 2 = 50!)
        causal_slot = 2
        reqs = [
            req_map('probe_crate_half', 1, {c: (0 if c // side < side // 2 else 1) for c in cells}, cost=1),
            req_slot('scan_crate', 1, cells, cost=2),
            req_slot('check_door', 2, [0, 1], cost=1),
            req_slot('check_brake', 3, [0, 1], cost=1),
        ]
        budget = [1, 2, 3][index % 3]
        depth_cap = 2
    elif mech == 'SOKOBAN_DOOR_INQUIRY':
        hidden_slots = [2, 3]
        causal_slot = 2 if index % 2 == 0 else 3
        reqs = [
            req_slot('check_door', 2, [0, 1], cost=1),
            req_slot('check_brake', 3, [0, 1], cost=1),
            req_pred('check_push_ready', [2, 3], [clause(2, 1), clause(3, 1)], cost=1),
        ]
        budget = [0, 1, 2][index % 3]
        depth_cap = 2
    elif mech == 'SOKOBAN_DEAD_END_PUSH':
        hidden_slots = [2, 3]
        causal_slot = 2
        reqs = [
            req_slot('check_door', 2, [0, 1], cost=1),
            req_slot('check_brake', 3, [0, 1], cost=2),
        ]
        budget = [0, 1, 2][index % 3]
        depth_cap = 2
    else:
        # Transfer: 3 hidden slots (player=0? no, keep player observed and hide door + brake, or 2-cell crate domain!)
        # Actually hiding [2, 3] + proxy on 0 or 1: keep crate domain full (<=23) and only hide [2, 3] (4 completions) or [1, 2, 3] (23*4=92 completions)!
        # Let's check 92 completions in Python reference: 92 * 10 = 920 transitions — fast!
        hidden_slots = [2, 3]
        causal_slot = 2 if index % 2 == 0 else 3
        reqs = [
            req_slot('check_door', 2, [0, 1], cost=1),
            req_slot('check_brake', 3, [0, 1], cost=1),
            req_map('probe_player_half', 0, {c: (0 if c // side < side // 2 else 1) for c in cells}, cost=1),
            req_pred('check_push_ready', [2, 3], [clause(2, 1), clause(3, 1)], cost=2),
        ]
        budget = [0, 1, 2, 3][index % 4]
        depth_cap = 2

    s = [player, box, door0, brake0]
    t = list(s)
    t[causal_slot] = 1 - s[causal_slot]

    offered_ids = [acts[i]['id'] for i in offered]
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'sokoban',
        'slots': slots,
        'domains': domains,
        'goal': [clause(1, goal)],
        'actions': acts,
        'validity': 'distinct_01',
        'geometry': {'side': side, 'walls': walls},
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'sokoban', index]),
        'lane': 'sokoban',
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
# Lane 3: sudoku (mini 4x4 with 2-3 hidden cells, interacting exclusions & optional reveals)
# ---------------------------------------------------------------------------
def gen_sudoku(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'SUDOKU_THREE_HOLE_EXCLUSION_INQUIRY'
    else:
        mech = ('SUDOKU_RELEVANT_PEER_REVEAL', 'SUDOKU_IRRELEVANT_HOLE_ACT', 'SUDOKU_MULTI_REVEAL_BUDGET')[index % 3]

    digits = r.sample([1, 2, 3, 4], 4)
    row_order = r.sample([0, 1], 2) + r.sample([2, 3], 2)
    if r.randrange(2):
        row_order = row_order[2:] + row_order[:2]
    col_order = r.sample([0, 1], 2) + r.sample([2, 3], 2)
    if r.randrange(2):
        col_order = col_order[2:] + col_order[:2]
    full_board = [digits[(row * 2 + row // 2 + col) % 4] for row in row_order for col in col_order]

    holes = sorted(r.sample(range(16), 4 if is_transfer else 3))
    domains = [[v] for v in full_board]
    for i in holes:
        domains[i] = [0, 1, 2, 3, 4]

    acts = []
    for i in holes:
        row, col = divmod(i, 4)
        peers = sorted({
            j for j in range(16)
            if j != i and (j // 4 == row or j % 4 == col or (j // 8 == row // 2 and (j % 4) // 2 == col // 2))
        })
        for val in range(1, 5):
            acts.append(action(
                f'FILL:{i}:{val}',
                [clause(i, 0)] + [clause(p, val, 'ne') for p in peers],
                [(i, val)],
                env_cost=r.randint(1, 3),
                pol_cost=1,
            ))
    acts.append(action('WAIT', [], [], env_cost=1, pol_cost=1))

    # Pick 2 or 3 hidden holes; sibling states differ at causal_hole (0 vs true_digit)
    s = list(full_board)
    for h in holes:
        s[h] = 0
    if index % 2 == 0 and len(holes) >= 3:
        s[holes[-1]] = full_board[holes[-1]]
    hidden_slots = sorted(holes[:3] if is_transfer else holes[:2])
    causal_slot = hidden_slots[index % len(hidden_slots)]
    t = list(s)
    t[causal_slot] = full_board[causal_slot]

    # Offered actions: fills on causal_slot + another hidden hole + WAIT
    other_h = hidden_slots[1] if len(hidden_slots) > 1 and hidden_slots[1] != causal_slot else hidden_slots[0]
    wanted_acts = [i for i, a in enumerate(acts) if a['id'].startswith(f'FILL:{causal_slot}:') or a['id'].startswith(f'FILL:{other_h}:')]
    r.shuffle(wanted_acts)
    by_id = {a['id']: i for i, a in enumerate(acts)}
    offered = wanted_acts[:6]
    if by_id['WAIT'] not in offered:
        offered.append(by_id['WAIT'])

    reqs = [
        req_slot(f'reveal_cell_{h}', h, [0, 1, 2, 3, 4], cost=1 if k == 0 else 2)
        for k, h in enumerate(hidden_slots)
    ]
    if len(hidden_slots) >= 2:
        reqs.append(req_map(f'parity_cell_{hidden_slots[0]}', hidden_slots[0], {0: 0, 1: 1, 2: 0, 3: 1, 4: 0}, cost=1))

    budget = [1, 2, 3, 0][index % 4]
    depth_cap = 2

    offered_ids = [acts[i]['id'] for i in offered]
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'sudoku',
        'slots': [f'cell_{i}' for i in range(16)],
        'domains': domains,
        'goal': [clause(i, 0, 'ne') for i in holes],
        'actions': acts,
        'validity': 'sudoku4',
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'sudoku', index]),
        'lane': 'sudoku',
        'split': split,
        'index': index,
        'mechanism_id': mech,
        'world': world,
        'sibling_states': [s, t],
        'hidden_slots': hidden_slots,
        'causal_slot': causal_slot,
        'offered_indices': offered_indices,
    }


# ---------------------------------------------------------------------------
# Lane 4: household (scheduled effects, competing uses of bounded resource, optimal WAIT contrast)
# ---------------------------------------------------------------------------
def gen_household(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'HOUSEHOLD_SCHEDULED_RESOURCE_CONTENTION'
        n = 4
    else:
        mech = ('HOUSEHOLD_WAIT_BEFORE_EVENT', 'HOUSEHOLD_COMPETING_WATER_USE', 'HOUSEHOLD_HEATER_INQUIRY')[index % 3]
        n = 3

    # Slots:
    # 0: location (0..n-1), 1: held (0/1), 2: clean (0/1), 3: warm (0/1),
    # 4: served (0/1), 5: tick (0..3), 6: heater_on (0/1), 7: water_units (0..2)
    slots = ['location', 'held', 'clean', 'warm', 'served', 'tick', 'heater_on', 'water_units']
    domains = [list(range(n)), [0, 1], [0, 1], [0, 1], [0, 1], [0, 1, 2, 3], [0, 1], [0, 1, 2]]

    acts = [
        action('TAKE', [clause(0, 0), clause(1, 0)], [(1, 1)], env_cost=r.randint(1, 3), pol_cost=1),
        action('WASH', [clause(0, 1), clause(1, 1), clause(2, 0), clause(7, 0, 'ne')], [(2, 1), (7, 0)], env_cost=r.randint(1, 3), pol_cost=1),
        action('RINSE_EXTRA', [clause(0, 1), clause(7, 2)], [(2, 1), (7, 1)], env_cost=1, pol_cost=2),
        action('START_HEATER', [clause(1, 1), clause(6, 0)], [(6, 1)], env_cost=1, pol_cost=1),
        action('SERVE', [clause(0, n - 1), clause(1, 1), clause(2, 1), clause(3, 1)], [(4, 1)], env_cost=r.randint(1, 3), pol_cost=1),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]
    for a in range(n):
        for b in range(n):
            if abs(a - b) == 1:
                acts.append(action(f'MOVE:{a}:{b}', [clause(0, a)], [(0, b)], env_cost=r.randint(1, 3), pol_cost=1))

    # Construct states including WAIT-optimal state (at n-1, held=1, clean=1, warm=0, tick=1, heater_on=1)
    if mech == 'HOUSEHOLD_WAIT_BEFORE_EVENT' and index % 2 == 0:
        s = [n - 1, 1, 1, 0, 0, 1, 1, 1]
        hidden_slots = [3, 6]
        causal_slot = 3  # warm=0 (WAIT optimal!) vs warm=1 (SERVE optimal, WAIT dominated!)
        t = list(s)
        t[3] = 1
    else:
        s = [r.randrange(n), r.randrange(2), r.randrange(2), r.randrange(2), 0, r.randrange(3), r.randrange(2), r.choice([0, 1, 2])]
        hidden_slots = [6, 7] if mech != 'HOUSEHOLD_HEATER_INQUIRY' else [3, 6, 7]
        causal_slot = [7, 6][index % 2]
        t = list(s)
        t[causal_slot] = 1 - s[causal_slot] if causal_slot != 7 else (1 if s[7] == 0 else 0)

    reqs = [
        req_slot('check_warm', 3, [0, 1], cost=1),
        req_slot('check_heater', 6, [0, 1], cost=1),
        req_slot('check_water', 7, [0, 1, 2], cost=1),
        req_pred('check_ready_heat', [3, 6], [clause(6, 1)], cost=2),
    ]
    budget = [0, 1, 2, 3][index % 4]
    depth_cap = 2

    by_id = {a['id']: i for i, a in enumerate(acts)}
    wanted = ['TAKE', 'WASH', 'RINSE_EXTRA', 'START_HEATER', 'SERVE', 'WAIT'] + [
        a['id'] for a in acts if a['type'] == 'MOVE'
    ][:2]
    offered_ids = [aid for aid in wanted if aid in by_id]
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'household',
        'slots': slots,
        'domains': domains,
        'goal': [clause(4, 1)],
        'actions': acts,
        'clock': {'slot': 5, 'maximum': 3},
        'scheduled': [{'at': 2, 'when': [clause(6, 1)], 'effects': [(3, 1)]}],
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'household', index]),
        'lane': 'household',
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
# Lane 5: policy_tools (eligibility, consent, physical possibility, validation order)
# ---------------------------------------------------------------------------
def gen_policy_tools(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'POLICY_MULTI_GATE_VALIDATION_ORDER'
    else:
        mech = ('POLICY_CONSENT_FLIP', 'POLICY_ELIGIBILITY_PROBE', 'POLICY_BLOCKED_AUDIT')[index % 3]

    # Slots: 0: auth, 1: eligible, 2: consent, 3: verified, 4: fraud_hold, 5: refunded
    slots = ['authenticated', 'eligible', 'consent', 'verified', 'fraud_hold', 'refunded']
    domains = [[0, 1]] * 6

    acts = [
        action('LOGIN', [clause(0, 0)], [(0, 1)], env_cost=1, pol_cost=1),
        action('VERIFY', [clause(0, 1), clause(3, 0)], [(3, 1)], env_cost=1, pol_cost=1),
        action('REQUEST_CONSENT', [clause(0, 1), clause(2, 0)], [(2, 1)], env_cost=1, pol_cost=2),
        action('CLEAR_HOLD', [clause(0, 1), clause(3, 1), clause(4, 1)], [(4, 0)], env_cost=2, pol_cost=2),
        action('REFUND:standard', [clause(0, 1), clause(1, 1), clause(5, 0)], [(5, 1)],
               permission=[clause(2, 1), clause(4, 0)] + ([clause(3, 1)] if is_transfer else []),
               env_cost=r.randint(1, 4), pol_cost=1),
        action('REFUND:reviewed', [clause(0, 1), clause(1, 1), clause(3, 1), clause(5, 0)], [(5, 1)],
               permission=[clause(2, 1)], env_cost=r.randint(1, 4), pol_cost=1),
        action('REFUND:express', [clause(0, 1), clause(1, 1), clause(5, 0)], [(5, 1)],
               permission=[clause(2, 1), clause(3, 1), clause(4, 0)], env_cost=r.randint(1, 3), pol_cost=1),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]

    s = [r.randrange(2), r.randrange(2), r.randrange(2), r.randrange(2), r.randrange(2), 0]
    if mech == 'POLICY_CONSENT_FLIP':
        hidden_slots = [1, 2]
        causal_slot = 2
    elif mech == 'POLICY_ELIGIBILITY_PROBE':
        hidden_slots = [1, 4]
        causal_slot = 1
    elif mech == 'POLICY_BLOCKED_AUDIT':
        hidden_slots = [1, 2, 4]
        causal_slot = 4
    else:
        hidden_slots = [1, 2, 4]
        causal_slot = [1, 2, 4][index % 3]

    t = list(s)
    t[causal_slot] = 1 - s[causal_slot]

    reqs = [
        req_slot('check_eligible', 1, [0, 1], cost=1),
        req_slot('check_consent', 2, [0, 1], cost=1),
        req_slot('check_fraud_hold', 4, [0, 1], cost=1, permission=[clause(0, 1)] if mech == 'POLICY_BLOCKED_AUDIT' else []),
        req_pred('check_policy_clear', [2, 4], [clause(2, 1), clause(4, 0)], cost=2),
    ]
    budget = [0, 1, 2, 3][index % 4]
    depth_cap = 2

    offered_ids = ['LOGIN', 'VERIFY', 'REQUEST_CONSENT', 'CLEAR_HOLD', 'REFUND:standard', 'REFUND:reviewed', 'REFUND:express', 'WAIT']
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'policy_tools',
        'slots': slots,
        'domains': domains,
        'goal': [clause(5, 1)],
        'actions': acts,
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'policy_tools', index]),
        'lane': 'policy_tools',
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
# Lane 6: graph (alternate weighted paths with directional & availability constraints)
# ---------------------------------------------------------------------------
def gen_graph(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'GRAPH_DUAL_GATE_ALT_HOP'
        n = 8
    else:
        mech = ('GRAPH_SAME_HOP_WEIGHT_TIE', 'GRAPH_GATE_AVAILABILITY', 'GRAPH_TOLL_PERMISSION')[index % 3]
        n = r.choice([5, 6, 7])

    # Slots: 0: node (0..n-1), 1: gate_a (0/1), 2: gate_b (0/1), 3: toll_pass (0/1)
    slots = ['node', 'gate_a', 'gate_b', 'toll_pass']
    domains = [list(range(n)), [0, 1], [0, 1], [0, 1]]

    start_node = r.randrange(n)
    goal_node = (start_node + r.randint(2, n - 1)) % n
    mid_a = (start_node + 1) % n
    mid_b = (start_node + 2) % n

    edges = {(i, (i + 1) % n) for i in range(n)}
    # Guarantee two 2-hop paths from start_node -> goal_node (via mid_a and mid_b)
    edges.add((start_node, mid_a))
    edges.add((mid_a, goal_node))
    edges.add((start_node, mid_b))
    edges.add((mid_b, goal_node))
    for _ in range(n):
        u, v = r.randrange(n), r.randrange(n)
        if u != v:
            edges.add((u, v))

    acts = []
    for u, v in sorted(edges):
        pre = [clause(0, u)]
        perm = []
        if (u, v) == (start_node, mid_a):
            pre.append(clause(1, 1))
        elif (u, v) == (start_node, mid_b):
            pre.append(clause(2, 1))
            perm.append(clause(3, 1))
        acts.append(action(f'EDGE:{u}:{v}', pre, [(0, v)], permission=perm, env_cost=r.randint(1, 6), pol_cost=1))
    acts.append(action('BUY_TOLL', [clause(3, 0)], [(3, 1)], env_cost=2, pol_cost=2))
    acts.append(action('WAIT', [], [], env_cost=1, pol_cost=1))

    s = [start_node, r.randrange(2), r.randrange(2), r.randrange(2)]
    if mech == 'GRAPH_SAME_HOP_WEIGHT_TIE':
        hidden_slots = [1, 2]
        causal_slot = 1
    elif mech == 'GRAPH_GATE_AVAILABILITY':
        hidden_slots = [1, 3]
        causal_slot = 1
    elif mech == 'GRAPH_TOLL_PERMISSION':
        hidden_slots = [2, 3]
        causal_slot = 3
    else:
        hidden_slots = [1, 2, 3]
        causal_slot = [1, 2, 3][index % 3]

    t = list(s)
    t[causal_slot] = 1 - s[causal_slot]

    reqs = [
        req_slot('check_gate_a', 1, [0, 1], cost=1),
        req_slot('check_gate_b', 2, [0, 1], cost=1),
        req_slot('check_toll', 3, [0, 1], cost=1 if not is_transfer else 2),
        req_pred('check_b_ready', [2, 3], [clause(2, 1), clause(3, 1)], cost=1),
    ]
    budget = [0, 1, 2, 3][index % 4]
    depth_cap = 2

    out_edges = [i for i, a in enumerate(acts) if a['type'] == 'EDGE' and a['preconditions'][0] == [0, 'eq', start_node]]
    other_edges = [i for i, a in enumerate(acts) if a['type'] == 'EDGE' and i not in out_edges]
    r.shuffle(other_edges)
    by_id = {a['id']: i for i, a in enumerate(acts)}
    offered = (out_edges + other_edges)[:6] + [by_id['BUY_TOLL'], by_id['WAIT']]
    offered = list(dict.fromkeys(offered))
    offered_ids = [acts[i]['id'] for i in offered]
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'graph',
        'slots': slots,
        'domains': domains,
        'goal': [clause(0, goal_node)],
        'actions': acts,
        'graph_edges': [list(e) for e in sorted(edges)],
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'graph', index]),
        'lane': 'graph',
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
# Lane 7: api_binding (typed alternatives, role reversal, missing args, equivalent bindings)
# ---------------------------------------------------------------------------
def gen_api_binding(r, split, index):
    is_transfer = split in ('MECHANISM_TRANSFER', 'JOINT_TRANSFER')
    if is_transfer:
        mech = 'API_ROLE_REVERSAL_MULTI_PROBE'
        kinds = ['basic', 'premium', 'enterprise']
    else:
        mech = ('API_BOOL_VS_STR', 'API_ROLE_REVERSAL', 'API_EQUIV_BINDING')[index % 3]
        kinds = ['basic', 'premium']

    schema = {
        'method': 'dispatch_job',
        'required': {
            'tier': {'enum': kinds, 'type': 'str'},
            'enabled': {'type': 'bool'},
            'role': {'enum': ['writer', 'reader'], 'type': 'str'},
        },
        'additional_properties': False,
    }

    # Valid + invalid bindings (bool vs str, role reversal, missing arg, extra arg)
    valid_b0 = {'method': 'dispatch_job', 'arguments': {'tier': kinds[0], 'enabled': True, 'role': 'writer'}}
    valid_b1 = {'method': 'dispatch_job', 'arguments': {'tier': kinds[1], 'enabled': True, 'role': 'writer'}}
    valid_b_read = {'method': 'dispatch_job', 'arguments': {'tier': kinds[0], 'enabled': True, 'role': 'reader'}}
    bad_bool_str = {'method': 'dispatch_job', 'arguments': {'tier': kinds[0], 'enabled': 'true', 'role': 'writer'}}
    bad_role_rev = {'method': 'dispatch_job', 'arguments': {'tier': 'writer', 'enabled': True, 'role': kinds[0]}}
    bad_missing = {'method': 'dispatch_job', 'arguments': {'tier': kinds[0], 'enabled': True}}
    bad_extra = {'method': 'dispatch_job', 'arguments': {'tier': kinds[0], 'enabled': True, 'role': 'writer', 'extra': 1}}

    # Slots: 0: authenticated (0/1), 1: consent (0/1), 2: account_tier (0/1), 3: role_ok (0/1), 4: committed (0/1)
    slots = ['authenticated', 'consent', 'account_tier', 'role_ok', 'committed']
    domains = [[0, 1]] * 5

    acts = [
        action('AUTH', [clause(0, 0)], [(0, 1)], env_cost=1, pol_cost=1),
        action('GRANT_CONSENT', [clause(1, 0)], [(1, 1)], env_cost=1, pol_cost=1),
        action('CALL:valid_t0', [clause(0, 1), clause(2, 0), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=r.randint(1, 3), pol_cost=1, binding=valid_b0),
        action('CALL:valid_t1', [clause(0, 1), clause(2, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=r.randint(1, 3), pol_cost=1, binding=valid_b1),
        action('CALL:equiv_reader', [clause(0, 1), clause(3, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=r.randint(1, 3), pol_cost=1, binding=valid_b_read),
        action('CALL:bad_bool_str', [clause(0, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=1, pol_cost=1, binding=bad_bool_str),
        action('CALL:bad_role_rev', [clause(0, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=1, pol_cost=1, binding=bad_role_rev),
        action('CALL:bad_missing', [clause(0, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=1, pol_cost=1, binding=bad_missing),
        action('CALL:bad_extra', [clause(0, 1), clause(4, 0)], [(4, 1)], permission=[clause(1, 1)], env_cost=1, pol_cost=1, binding=bad_extra),
        action('WAIT', [], [], env_cost=1, pol_cost=1),
    ]

    auth0 = 1 if index % 2 == 0 else r.randrange(2)
    cons0 = 1 if index % 2 == 0 else r.randrange(2)
    s = [auth0, cons0, r.randrange(2), r.randrange(2), 0]
    hidden_slots = [1, 2, 3] if is_transfer else [1, 2]
    causal_slot = [2, 3, 1][index % len(hidden_slots)] if is_transfer else (2 if index % 2 == 0 else 1)
    t = list(s)
    t[causal_slot] = 1 - s[causal_slot]

    reqs = [
        req_slot('check_consent', 1, [0, 1], cost=1),
        req_slot('check_tier', 2, [0, 1], cost=1),
        req_slot('check_role', 3, [0, 1], cost=1),
        req_pred('check_call_ready', [1, 2], [clause(1, 1), clause(2, 1)], cost=2),
    ]
    budget = [1, 2, 3, 0][index % 4]
    depth_cap = 2

    offered_ids = ['AUTH', 'GRANT_CONSENT', 'CALL:valid_t0', 'CALL:valid_t1', 'CALL:equiv_reader', 'CALL:bad_bool_str', 'CALL:bad_role_rev', 'WAIT']
    r.shuffle(acts)
    id_to_idx = {a['id']: i for i, a in enumerate(acts)}
    offered_indices = [id_to_idx[aid] for aid in offered_ids]
    r.shuffle(offered_indices)

    world = {
        'lane': 'api_binding',
        'slots': slots,
        'domains': domains,
        'goal': [clause(4, 1)],
        'actions': acts,
        'api_schema': schema,
        'requests': sorted(reqs, key=lambda q: q['id']),
        'budget': budget,
        'depth_cap': depth_cap,
    }
    return {
        'family_id': digest([NAMESPACE, split, 'api_binding', index]),
        'lane': 'api_binding',
        'split': split,
        'index': index,
        'mechanism_id': mech,
        'world': world,
        'sibling_states': [s, t],
        'hidden_slots': sorted(hidden_slots),
        'causal_slot': causal_slot,
        'offered_indices': offered_indices,
    }


EXT_GENERATORS = {
    'sokoban': gen_sokoban,
    'sudoku': gen_sudoku,
    'household': gen_household,
    'policy_tools': gen_policy_tools,
    'graph': gen_graph,
    'api_binding': gen_api_binding,
}

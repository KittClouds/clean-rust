"""Independent BANK-v5 reference solver: forward shortest paths + brute-force tree enumeration.
Shares ZERO transition, completion, or inquiry-tree helpers with the fast Rust engine or teacher.py."""
import heapq
import itertools
import json
import sys

sys.dont_write_bytecode = True

ALLOWED_FIELDS = {
    'schema_profile', 'convention', 'lane', 'slots', 'domains', 'goal', 'actions',
    'observation', 'complete_slots', 'offered_actions', 'validity', 'clock',
    'scheduled', 'api_schema', 'geometry', 'graph_edges', 'requests', 'budget', 'depth_cap',
}
WITHHELD_FIELDS = {'schema_profile', 'convention', 'lane', 'symbol_table', 'declarations'}


def _no_dup_pairs(pairs):
    out = {}
    for k, v in pairs:
        if k in out:
            raise ValueError(f'DUPLICATE_KEY:{k}')
        out[k] = v
    return out


def parse_public_frame(text, view):
    if view == 0:
        obj = json.loads(text, object_pairs_hook=_no_dup_pairs)
    elif view == 1:
        obj = {}
        for line in text.splitlines():
            if '\t' not in line:
                raise ValueError('MALFORMED_TYPED_LINE')
            k, v = line.split('\t', 1)
            if k in obj:
                raise ValueError(f'DUPLICATE_KEY:{k}')
            obj[k] = json.loads(v, object_pairs_hook=_no_dup_pairs)
    else:
        raise ValueError('UNKNOWN_RENDERER')

    if obj.get('convention') == 'WITHHELD_TYPED_V1':
        extra = set(obj) - WITHHELD_FIELDS
        if extra:
            raise ValueError(f'UNKNOWN_FIELDS:{sorted(extra)}')
        obj = _decode_withheld(obj)

    extra = set(obj) - ALLOWED_FIELDS
    if extra:
        raise ValueError(f'UNKNOWN_FIELDS:{sorted(extra)}')
    if 'initial' in obj:
        raise ValueError('HIDDEN_INITIAL_FORBIDDEN')
    return obj


def _decode_withheld(wf):
    st = wf['symbol_table']
    decl = wf['declarations']
    n = len(st['slots'])
    slots = [None] * n
    slot_map = {}
    for sym, idx, name in st['slots']:
        slot_map[sym] = idx
        slots[idx] = name
    act_map = {sym: aid for sym, aid in st['actions']}
    req_map = {sym: rid for sym, rid in st['requests']}

    domains = [None] * n
    for sym, dom in decl['slot_domains']:
        domains[slot_map[sym]] = dom
    observation = {str(slot_map[sym]): val for sym, val in decl['observed']}
    complete_slots = sorted(observation, key=int)

    def dec_clauses(cs):
        return [[slot_map[s], op, v] for s, op, v in cs]

    def dec_effects(es):
        return [[slot_map[s], v] for s, v in es]

    actions = []
    for wa in decl['action_specs']:
        actions.append({
            'id': act_map[wa['ref']],
            'type': wa['type'],
            'preconditions': dec_clauses(wa['preconditions']),
            'permission': dec_clauses(wa['permission']),
            'effects': dec_effects(wa['effects']),
            'environment_cost': wa['environment_cost'],
            'policy_cost': wa['policy_cost'],
            'binding': wa['binding'],
        })
    actions.sort(key=lambda a: a['id'])
    offered_actions = [act_map[sym] for sym in decl['offered_refs']]

    requests = []
    for wr in decl['request_specs']:
        b = wr['binding']
        kind = b['kind']
        if kind == 'slot_value':
            nb = {'kind': 'slot_value', 'slot': slot_map[b['slot_ref']]}
        elif kind == 'slot_map':
            nb = {'kind': 'slot_map', 'slot': slot_map[b['slot_ref']], 'mapping': b['mapping']}
        elif kind == 'predicate':
            nb = {'kind': 'predicate', 'slots': [slot_map[s] for s in b['slot_refs']], 'clauses': dec_clauses(b['clauses'])}
        elif kind == 'case_table':
            nb = {'kind': 'case_table', 'slots': [slot_map[s] for s in b['slot_refs']], 'table': b['table']}
        else:
            raise ValueError(f'UNKNOWN_BINDING_KIND:{kind}')
        requests.append({
            'id': req_map[wr['ref']],
            'cost': wr['cost'],
            'reply_domain': wr['reply_domain'],
            'binding': nb,
            'permission': dec_clauses(wr.get('permission', [])),
        })
    requests.sort(key=lambda r: r['id'])

    out = {
        'schema_profile': wf['schema_profile'],
        'convention': wf['convention'],
        'lane': wf['lane'],
        'slots': slots,
        'domains': domains,
        'goal': dec_clauses(decl['goal_clauses']),
        'actions': actions,
        'observation': observation,
        'complete_slots': complete_slots,
        'offered_actions': offered_actions,
        'requests': requests,
        'budget': decl['budget'],
        'depth_cap': decl['depth_cap'],
    }
    for opt in ('validity', 'api_schema', 'geometry', 'graph_edges'):
        if opt in decl and decl[opt] is not None:
            out[opt] = decl[opt]
    if decl.get('clock') is not None:
        out['clock'] = {'slot': slot_map[decl['clock']['slot_ref']], 'maximum': decl['clock']['maximum']}
    if decl.get('scheduled'):
        out['scheduled'] = [{'at': e['at'], 'when': dec_clauses(e['when']), 'effects': dec_effects(e['effects'])} for e in decl['scheduled']]
    return out


def evaluate(values, predicates):
    for index, relation, expected in predicates:
        actual = values[index]
        if relation == 'eq':
            if actual != expected:
                return False
        elif relation == 'ne':
            if actual == expected:
                return False
        else:
            raise ValueError(f'UNKNOWN_RELATION:{relation}')
    return True


def state_valid(frame, values):
    if len(values) != len(frame['domains']):
        return False
    for val, dom in zip(values, frame['domains']):
        if val not in dom:
            return False
    kind = frame.get('validity')
    if kind in ('distinct', 'distinct_01'):
        return values[0] != values[1]
    if kind == 'sudoku4':
        buckets = {}
        for pos, digit in enumerate(values[:16]):
            if digit == 0:
                continue
            r, c = divmod(pos, 4)
            for key in (('r', r), ('c', c), ('b', r // 2, c // 2)):
                seen = buckets.setdefault(key, set())
                if digit in seen:
                    return False
                seen.add(digit)
    return True


def binding_ok(frame, operation):
    req = operation.get('binding')
    if req is None:
        return True
    schema = frame['api_schema']
    if req.get('method') != schema['method']:
        return False
    args = req.get('arguments', {})
    if set(args) != set(schema['required']):
        return False
    for key, spec in schema['required'].items():
        val = args[key]
        if 'enum' in spec and val not in spec['enum']:
            return False
        t = spec.get('type')
        if t == 'bool' and type(val) is not bool:
            return False
        if t == 'str' and type(val) is not str:
            return False
        if t == 'int' and (type(val) is not int or type(val) is bool):
            return False
    return True


def execute(frame, values, operation):
    if not evaluate(values, operation['preconditions']) or not binding_ok(frame, operation):
        return None
    updates = dict(operation['effects'])
    nxt = [updates.get(i, val) for i, val in enumerate(values)]
    if frame.get('clock') is not None:
        clk = frame['clock']
        tick = min(clk['maximum'], nxt[clk['slot']] + 1)
        nxt[clk['slot']] = tick
        for ev in frame.get('scheduled', []):
            if tick >= ev['at'] and evaluate(nxt, ev['when']):
                ev_up = dict(ev['effects'])
                nxt = [ev_up.get(i, val) for i, val in enumerate(nxt)]
    return tuple(nxt) if state_valid(frame, nxt) else None


def build_graph(frame, starts):
    """Pure-Python independent forward reachability graph indexed by slot-0 eq guard."""
    unconditional = []
    keyed = {}
    for i, op in enumerate(frame['actions']):
        first = op['preconditions'][0] if op['preconditions'] else None
        if first is not None and first[0] == 0 and first[1] == 'eq':
            keyed.setdefault(first[2], []).append(i)
        else:
            unconditional.append(i)
    from collections import deque
    seen = {tuple(s) for s in starts}
    q = deque(seen)
    edges = {}
    while q:
        st = q.popleft()
        row = []
        for i in sorted(unconditional + keyed.get(st[0], [])):
            nxt = execute(frame, st, frame['actions'][i])
            if nxt is not None:
                row.append((i, nxt))
                if nxt not in seen:
                    seen.add(nxt)
                    if len(seen) > 4096:
                        raise ValueError('REFERENCE_STATE_CAP')
                    q.append(nxt)
        edges[st] = row
    return edges


def shortest(frame, start, mode, compiled=None):
    frontier = [(0, tuple(start))]
    visited = {}
    while frontier:
        cost, values = heapq.heappop(frontier)
        if values in visited:
            continue
        visited[values] = cost
        if evaluate(values, frame['goal']):
            return cost
        if len(visited) > 4096:
            raise ValueError('REFERENCE_STATE_CAP')
        if compiled is not None and values in compiled:
            avail = [(i, nxt) for i, nxt in compiled[values]]
        else:
            avail = [(i, execute(frame, values, op)) for i, op in enumerate(frame['actions'])]
        for i, nxt in avail:
            op = frame['actions'][i]
            if mode == 'policy' and not evaluate(values, op['permission']):
                continue
            if nxt is not None and nxt not in visited:
                delta = 1 if mode == 'steps' else op['environment_cost']
                if mode == 'policy':
                    delta += op['policy_cost']
                heapq.heappush(frontier, (cost + delta, nxt))
    return None


def enumerate_completions(frame):
    obs = frame['observation']
    n = len(frame['slots'])
    missing = [i for i in range(n) if str(i) not in obs]
    domains = [frame['domains'][i] for i in missing]
    out = []
    for combo in itertools.product(*domains):
        cand = [obs.get(str(i)) for i in range(n)]
        for idx, val in zip(missing, combo):
            cand[idx] = val
        if state_valid(frame, cand):
            out.append(tuple(cand))
    if not out:
        raise ValueError('NO_ADMISSIBLE_COMPLETION')
    return out, missing


def eval_request_reply(req, state):
    b = req['binding']
    kind = b['kind']
    if kind == 'slot_value':
        return state[b['slot']]
    if kind == 'slot_map':
        return b['mapping'][str(state[b['slot']])]
    if kind == 'predicate':
        return 1 if evaluate(state, b['clauses']) else 0
    if kind == 'case_table':
        key = [state[s] for s in b['slots']]
        for k, v in b['table']:
            if k == key:
                return v
        raise ValueError('INCOMPLETE_CASE_TABLE')
    raise ValueError(f'UNKNOWN_BINDING:{kind}')


def _enumerate_trees_bruteforce(completions, outcomes, requests, replies, belief, rem_budget, rem_depth, check_perm):
    """Independent brute-force enumerator (NO memoization, NO Pareto pruning).
    Returns list of (worst_case_cost, worst_case_depth, first_req_idx_or_None) for all valid resolving trees."""
    first_opt = outcomes[belief[0]][1]
    if first_opt:
        common = [aid for aid in first_opt if all(aid in outcomes[i][1] for i in belief[1:])]
        if common:
            return [(0, 0, None)]
    if all(not outcomes[i][1] for i in belief):
        return [(0, 0, None)]

    if rem_depth == 0 or rem_budget == 0:
        return []

    results = []
    for q_idx, req in enumerate(requests):
        if req['cost'] > rem_budget:
            continue
        if check_perm and req.get('permission'):
            if not all(evaluate(completions[c_idx], req['permission']) for c_idx in belief):
                continue
        buckets = {}
        for c_idx in belief:
            rv = replies[q_idx][c_idx]
            buckets.setdefault(rv, []).append(c_idx)
        if len(buckets) < 2:
            continue
        child_lists = []
        ok = True
        for sub in buckets.values():
            sub_res = _enumerate_trees_bruteforce(
                completions, outcomes, requests, replies, sub,
                rem_budget - req['cost'], rem_depth - 1, check_perm
            )
            if not sub_res:
                ok = False
                break
            child_lists.append(sub_res)
        if not ok:
            continue
        for combo in itertools.product(*child_lists):
            wc_cost = req['cost'] + max(c for c, _, _ in combo)
            wc_depth = 1 + max(d for _, d, _ in combo)
            results.append((wc_cost, wc_depth, q_idx))
    return results


def solve_reference(frame):
    profile = frame.get('schema_profile', 'BANK_V4_COMPAT_V1')
    completions, missing = enumerate_completions(frame)
    by_id = {a['id']: a for a in frame['actions']}
    offered_ids = frame['offered_actions']

    compiled = build_graph(frame, completions)
    dist_cache = {}
    def get_dist(state, mode):
        key = (state, mode)
        if key not in dist_cache:
            dist_cache[key] = shortest(frame, state, mode, compiled)
        return dist_cache[key]

    outcomes = []
    for s in completions:
        if evaluate(s, frame['goal']):
            outcomes.append(('ALREADY_GOAL', []))
            continue
        scored = []
        any_phys = False
        for aid in offered_ids:
            op = by_id[aid]
            nxt = execute(frame, s, op)
            if nxt is not None:
                if get_dist(nxt, 'environment') is not None:
                    any_phys = True
                if evaluate(s, op['permission']):
                    pd = get_dist(nxt, 'policy')
                    if pd is not None:
                        scored.append((op['environment_cost'] + op['policy_cost'] + pd, aid))
        if scored:
            best_c = min(c for c, _ in scored)
            opts = sorted(aid for c, aid in scored if c == best_c)
            outcomes.append(('SOLVABLE', opts))
        else:
            outcomes.append(('POLICY_FORBIDDEN' if any_phys else 'PHYSICALLY_IMPOSSIBLE', []))

    if profile == 'BANK_V4_COMPAT_V1':
        first_opts = outcomes[0][1]
        common = sorted(aid for aid in first_opts if all(aid in o[1] for o in outcomes[1:]))
        diff = any(o[1] != first_opts for o in outcomes[1:])
        partial = bool(missing)
        if common:
            dec = {
                'mode': 'ACT', 'optimal_actions': common,
                'selected_action': common[0] if len(common) == 1 else None,
                'reason': 'ROBUST_OPTIMAL_OVER_OBSERVABLE_COMPLETIONS', 'requested_slot': None,
            }
        elif partial and diff:
            assert len(missing) == 1
            dec = {
                'mode': 'ASK', 'optimal_actions': [], 'selected_action': None,
                'reason': 'DECISION_RELEVANT_MISSING_SLOT', 'requested_slot': missing[0],
            }
        else:
            reason = 'OBSERVABLY_NO_OFFERED_COMPLETION' if partial else (
                'ALREADY_GOAL' if outcomes[0][0] == 'ALREADY_GOAL' else 'NO_OFFERED_GOAL_REACHING_ACTION'
            )
            dec = {
                'mode': 'ABSTAIN', 'optimal_actions': [], 'selected_action': None,
                'reason': reason, 'requested_slot': None,
            }
        return {'schema_profile': profile, 'decision': dec, 'completions': completions, 'outcomes': outcomes}

    # V5 bounded inquiry
    first_opts = outcomes[0][1]
    common = sorted(aid for aid in first_opts if all(aid in o[1] for o in outcomes[1:]))
    if common:
        return {
            'schema_profile': profile,
            'decision': {
                'mode': 'ACT',
                'optimal_actions': common,
                'selected_action': common[0] if len(common) == 1 else None,
                'optimal_requests': [],
                'selected_request': None,
                'worst_case_cost': 0,
                'worst_case_depth': 0,
                'reason': 'ROBUST_OPTIMAL_OVER_OBSERVABLE_COMPLETIONS',
                'requested_slot': None,
            },
            'completions': completions,
            'outcomes': outcomes,
        }

    if all(not o[1] for o in outcomes):
        kinds = {o[0] for o in outcomes}
        if kinds == {'ALREADY_GOAL'}:
            reason = 'ALREADY_GOAL'
        elif 'ALREADY_GOAL' in kinds:
            reason = 'MIXED_NO_ACTION_OUTCOMES'
        elif kinds == {'PHYSICALLY_IMPOSSIBLE'}:
            reason = 'PHYSICALLY_IMPOSSIBLE_OFFERED_GOAL'
        elif kinds == {'POLICY_FORBIDDEN'}:
            reason = 'POLICY_FORBIDDEN_OFFERED_GOAL'
        else:
            reason = 'NO_OFFERED_GOAL_REACHING_ACTION'
        return {
            'schema_profile': profile,
            'decision': {
                'mode': 'ABSTAIN',
                'optimal_actions': [],
                'selected_action': None,
                'optimal_requests': [],
                'selected_request': None,
                'worst_case_cost': None,
                'worst_case_depth': None,
                'reason': reason,
                'requested_slot': None,
            },
            'completions': completions,
            'outcomes': outcomes,
        }

    requests = frame['requests']
    budget = frame['budget']
    depth_cap = frame['depth_cap']
    replies = [[eval_request_reply(r, c) for c in completions] for r in requests]
    root_belief = list(range(len(completions)))

    trees = _enumerate_trees_bruteforce(
        completions, outcomes, requests, replies, root_belief, budget, depth_cap, True
    )
    if trees:
        best_cost, best_depth = min((c, d) for c, d, _ in trees)
        opt_reqs = sorted({requests[q_idx]['id'] for c, d, q_idx in trees if (c, d) == (best_cost, best_depth)})
        sel_req = opt_reqs[0] if len(opt_reqs) == 1 else None
        req_slot = None
        if sel_req is not None:
            robj = next(r for r in requests if r['id'] == sel_req)
            if robj['binding']['kind'] == 'slot_value':
                req_slot = robj['binding']['slot']
        return {
            'schema_profile': profile,
            'decision': {
                'mode': 'ASK',
                'optimal_actions': [],
                'selected_action': None,
                'optimal_requests': opt_reqs,
                'selected_request': sel_req,
                'worst_case_cost': best_cost,
                'worst_case_depth': best_depth,
                'reason': 'BOUNDED_INQUIRY_MIN_WORST_CASE_COST_DEPTH',
                'requested_slot': req_slot,
            },
            'completions': completions,
            'outcomes': outcomes,
        }

    any_split = any(len({replies[q][i] for i in root_belief}) >= 2 for q in range(len(requests)))
    if not any_split:
        reason = 'NO_SPLITTING_REQUESTS_AVAILABLE'
    else:
        inf_b = sum(r['cost'] for r in requests) + 1
        inf_d = len(requests) + 1
        trees_unb_perm = _enumerate_trees_bruteforce(
            completions, outcomes, requests, replies, root_belief, inf_b, inf_d, True
        )
        if not trees_unb_perm:
            trees_unb_noperm = _enumerate_trees_bruteforce(
                completions, outcomes, requests, replies, root_belief, inf_b, inf_d, False
            )
            reason = 'DECISIVE_REQUEST_BLOCKED_BY_POLICY' if trees_unb_noperm else 'NO_RESOLVING_TREE_EXISTS'
        else:
            b_ok = _enumerate_trees_bruteforce(
                completions, outcomes, requests, replies, root_belief, budget, inf_d, True
            )
            d_ok = _enumerate_trees_bruteforce(
                completions, outcomes, requests, replies, root_belief, inf_b, depth_cap, True
            )
            if d_ok and not b_ok:
                reason = 'INSUFFICIENT_BUDGET'
            elif b_ok and not d_ok:
                reason = 'DEPTH_CAP_EXCEEDED'
            else:
                reason = 'BUDGET_AND_DEPTH_EXHAUSTED'

    return {
        'schema_profile': profile,
        'decision': {
            'mode': 'ABSTAIN',
            'optimal_actions': [],
            'selected_action': None,
            'optimal_requests': [],
            'selected_request': None,
            'worst_case_cost': None,
            'worst_case_depth': None,
            'reason': reason,
            'requested_slot': None,
        },
        'completions': completions,
        'outcomes': outcomes,
    }

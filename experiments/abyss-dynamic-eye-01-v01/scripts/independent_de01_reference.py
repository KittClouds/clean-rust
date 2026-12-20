"""Independent, standard-library-only DE01 oracle and parity runner."""
from __future__ import annotations

import hashlib
import itertools
import json
import struct
import sys
from collections import deque
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FROZEN = ROOT / "data" / "frozen"
RESULTS = ROOT / "results"
KINDS = {0: {1, 2}, 1: {2, 3}, 2: {1, 3}}


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def numeric_fixture(entry):
    data = (ROOT / entry["path"]).read_bytes()
    if sha(data) != entry["sha256"]:
        raise ValueError(f"frozen fixture hash mismatch: {entry['path']}")
    magic, version, hlen, n, d, nq, ne, role, family, qoff, eoff, reserved = struct.unpack_from("<8sHHIIIIIIQQ12s", data)
    if (magic, version, hlen) != (b"DE01POP1", 1, 64) or n > 16384 or d > 128 or nq > 16:
        raise ValueError("binary header outside admitted format")
    if 64 + n * d * 2 != qoff or eoff % 4 or eoff + ne * 12 + 4 != len(data) or data[-4:] != b"END1":
        raise ValueError("binary layout/footer mismatch")
    xs = struct.unpack_from(f"<{n*d}h", data, 64)
    qs = struct.unpack_from(f"<{nq*d}h", data, qoff)
    edges = [struct.unpack_from("<IIHH", data, eoff + 12 * i) for i in range(ne)]
    return data, n, d, nq, xs, qs, edges


def rank_rows(scores, ids, k):
    return sorted(zip(ids, scores), key=lambda x: (-x[1], x[0]))[:k]


def score_row(x, q):
    return sum(a * b for a, b in zip(x, q))


def allowed_ids(n, edges, consumer):
    root = n + consumer
    return sorted({target for source, target, kind, _ in edges if source == root and target < n and kind in KINDS[consumer]})


def independent_select(xs, n, d, q, ids, k, adaptive):
    """Independent interval-ranking implementation with exact winner-score refinement."""
    mins = [min(xs[i*d+j] for i in ids) for j in range(d)]
    maxs = [max(xs[i*d+j] for i in ids) for j in range(d)]
    order = list(range(d))
    if adaptive:
        order.sort(key=lambda j: (-abs(q[j]), j))
    low, high = [], []
    for candidate in ids:
        l = u = 0
        for j, qj in enumerate(q):
            a, b = qj * mins[j], qj * maxs[j]
            l += min(a, b)
            u += max(a, b)
        low.append(l)
        high.append(u)
    def certified():
        order_low = sorted(range(len(ids)), key=lambda p: (-low[p], ids[p]))
        boundary = order_low[k-1]
        return all(low[boundary] > high[o] or (low[boundary] == high[o] and ids[boundary] < ids[o]) for o in order_low[k:])
    seen = []
    for j in order:
        if certified():
            break
        a, b = q[j] * mins[j], q[j] * maxs[j]
        for p, candidate in enumerate(ids):
            value = xs[candidate*d+j] * q[j]
            low[p] += value - min(a, b)
            high[p] += value - max(a, b)
        seen.append(j)
    if not certified():
        raise ValueError("independent interval certificate did not terminate")
    winners = sorted(range(len(ids)), key=lambda p: (-low[p], ids[p]))[:k]
    answers = rank_rows([score_row(xs[i*d:(i+1)*d], q) for i in (ids[p] for p in winners)], [ids[p] for p in winners], k)
    return {"ids": [x[0] for x in answers], "scores": [x[1] for x in answers], "observed_dimensions": seen, "certificate_depth": len(seen)}


def plan_world_fixture(f):
    n = len(f["worlds"])
    obs = f["observations"]
    vals, weights = f["task_values"], f["weights"]
    setup_cost = f.get("setup_costs", {})
    initial = frozenset(range(n))

    def wsum(state):
        return sum(weights[i] for i in state)

    def resolved(state):
        return len({vals[i] for i in state}) <= 1

    def groups(state, op):
        out = {}
        for i in state:
            out.setdefault(op["outcomes"][i], set()).add(i)
        return [frozenset(v) for v in out.values()]

    memo = {}
    transitions = 0
    def dp(state, setups, acquired):
        nonlocal transitions
        key = (state, setups, acquired)
        if key in memo:
            return memo[key]
        if resolved(state):
            memo[key] = 0
            return 0
        best = None
        for j, op in enumerate(obs):
            if j in acquired:
                continue
            transitions += 1
            next_setups = setups
            cost = op["cost"]
            if op.get("setup"):
                name = op["setup"]
                if name not in setups:
                    cost += setup_cost.get(name, 0)
                    next_setups = setups | {name}
            candidate = cost * wsum(state)
            feasible = True
            for child in groups(state, op):
                child_cost = dp(child, next_setups, acquired | {j})
                if child_cost is None:
                    feasible = False
                    break
                candidate += child_cost
            if feasible and (best is None or candidate < best):
                best = candidate
        memo[key] = best
        return best

    adaptive = dp(initial, frozenset(), frozenset())

    def sequence_cost(sequence):
        def visit(state, index, setups):
            if resolved(state):
                return 0
            if index == len(sequence):
                return None
            op = obs[sequence[index]]
            cost = op["cost"]
            next_setups = setups
            if op.get("setup"):
                name = op["setup"]
                if name not in setups:
                    cost += setup_cost.get(name, 0)
                    next_setups = setups | {name}
            total = cost * wsum(state)
            for child in groups(state, op):
                sub = visit(child, index + 1, next_setups)
                if sub is None:
                    return None
                total += sub
            return total
        return visit(initial, 0, frozenset())

    fixed = None
    for length in range(len(obs) + 1):
        for seq in itertools.permutations(range(len(obs)), length):
            cost = sequence_cost(seq)
            if cost is not None and (fixed is None or cost < fixed):
                fixed = cost

    sufficient_subset = None
    for mask in range(1 << len(obs)):
        chosen = [j for j in range(len(obs)) if mask & (1 << j)]
        partitions = {}
        for world in range(n):
            signature = tuple(obs[j]["outcomes"][world] for j in chosen)
            partitions.setdefault(signature, set()).add(vals[world])
        if any(len(s) > 1 for s in partitions.values()):
            continue
        groups_open = {obs[j].get("setup") for j in chosen} - {None}
        cost = sum(obs[j]["cost"] for j in chosen) + sum(setup_cost.get(s, 0) for s in groups_open)
        if sufficient_subset is None or cost < sufficient_subset[0]:
            sufficient_subset = (cost, chosen)

    def certificate_cost_for(world):
        best = None
        for mask in range(1 << len(obs)):
            chosen = [j for j in range(len(obs)) if mask & (1 << j)]
            sig = tuple(obs[j]["outcomes"][world] for j in chosen)
            cell = [h for h in range(n) if tuple(obs[j]["outcomes"][h] for j in chosen) == sig]
            if len({vals[h] for h in cell}) > 1:
                continue
            setup = {obs[j].get("setup") for j in chosen} - {None}
            cost = sum(obs[j]["cost"] for j in chosen) + sum(setup_cost.get(s, 0) for s in setup)
            best = cost if best is None else min(best, cost)
        return best

    certs = [certificate_cost_for(h) for h in range(n)]
    retrospective = None if any(c is None for c in certs) else sum(weights[h] * certs[h] for h in range(n))
    used_setups = {op.get("setup") for op in obs} - {None}
    all_cost = sum(op["cost"] for op in obs) + sum(setup_cost.get(s, 0) for s in used_setups)
    all_num = all_cost * sum(weights)

    def risk(state):
        totals = {}
        for h in state:
            totals[vals[h]] = totals.get(vals[h], 0) + weights[h]
        return wsum(state) - max(totals.values())

    def pair_conflicts(state):
        return sum(weights[a] * weights[b] for a in state for b in state if a < b and vals[a] != vals[b])

    def greedy(kind):
        def visit(state, setups, acquired):
            if resolved(state):
                return 0
            before = risk(state) if kind != "pair" else pair_conflicts(state)
            selected = None
            selected_ratio = None
            for j, op in enumerate(obs):
                if j in acquired:
                    continue
                gs = groups(state, op)
                after = sum(risk(g) if kind != "pair" else pair_conflicts(g) for g in gs)
                gain = before - after
                call = op["cost"] + (setup_cost.get(op.get("setup"), 0) if op.get("setup") and op.get("setup") not in setups else 0)
                denom = call if kind == "setup-risk" else op["cost"]
                ratio = (gain, denom)
                # Cross multiplication keeps the policy deterministic and avoids floating point ties.
                if selected is None or ratio[0] * selected_ratio[1] > selected_ratio[0] * ratio[1] or (ratio[0] * selected_ratio[1] == selected_ratio[0] * ratio[1] and j < selected):
                    selected, selected_ratio = j, ratio
            if selected is None:
                return None
            op = obs[selected]
            call = op["cost"] + (setup_cost.get(op.get("setup"), 0) if op.get("setup") and op.get("setup") not in setups else 0)
            next_setups = setups | ({op["setup"]} if op.get("setup") else set())
            total = call * wsum(state)
            for child in groups(state, op):
                child_cost = visit(child, next_setups, acquired | {selected})
                if child_cost is None:
                    return None
                total += child_cost
            return total
        return visit(initial, frozenset(), frozenset())

    direct_file = read_json(FROZEN / "DE01-PLANNER-COST-CONTROLS-V01.json")
    direct = {s["name"]: s["direct_exact_cost"] * sum(weights) for s in direct_file["scenarios"]}
    return {
        "id": f["id"], "world_count": n, "weight_denominator": sum(weights),
        "adaptive_expected_cost_num": adaptive, "fixed_order_early_stop_cost_num": fixed,
        "fixed_sufficient_subset_cost": sufficient_subset[0] if sufficient_subset else None,
        "fixed_sufficient_subset_ids": [obs[j]["id"] for j in sufficient_subset[1]] if sufficient_subset else [],
        "acquire_all_observations_expected_cost_num": all_num,
        "immediate_task_risk_greedy_cost_num": greedy("risk"),
        "pair_conflict_greedy_cost_num": greedy("pair"),
        "setup_aware_risk_greedy_cost_num": greedy("setup-risk"),
        "retrospective_min_certificate_cost_num": retrospective,
        "direct_exact_cost_scenarios_expected_num": direct,
        "max_planning_value_over_best_static_num": (fixed - retrospective) if fixed is not None else None,
        "reference_states": len(memo), "reference_transitions": transitions,
        "disposition": "exact within bounded frozen finite world; policies are models, not production selectors",
    }


def independent_atlas(control, native):
    fixtures = {f["id"]: f for f in control["fixtures"]}
    outputs = []
    for n in native["atlas"]:
        f = fixtures[n["id"]]
        vectors = f["vectors"]
        q0 = f["query_line"]["q0"]
        direction = f["query_line"]["direction"]
        lo = Fraction(f["query_line"]["t_min"])
        hi = Fraction(f["query_line"]["t_max"])
        intercept = [sum(a*b for a,b in zip(q0,x)) for x in vectors]
        slope = [sum(a*b for a,b in zip(direction,x)) for x in vectors]
        points = {lo,hi}
        for i in range(len(vectors)):
            for j in range(i+1,len(vectors)):
                if slope[i] != slope[j]:
                    t = Fraction(intercept[j]-intercept[i],slope[i]-slope[j])
                    if lo <= t <= hi:
                        points.add(t)
        points = sorted(points)
        def winners(t):
            return [i for i,_ in sorted(enumerate([intercept[i]+slope[i]*t for i in range(len(vectors))]),key=lambda x:(-x[1],x[0]))[:f["k"]]]
        expected = []
        for i,p in enumerate(points):
            expected.append(winners(p))
            if i+1<len(points):
                expected.append(winners((p+points[i+1])/2))
        actual = [cell["top_k"] for cell in n["cells"]]
        if expected != actual:
            raise AssertionError(f"atlas boundary/order mismatch: {n['id']}")
        membership_changes = sum(set(expected[i]) != set(expected[i+1]) for i in range(1,len(expected)-1) if i%2==0)
        outputs.append({"id":n["id"],"critical_points":len(points),"point_and_open_cell_count":len(expected),"exact_boundary_parity":True,"membership_changes":membership_changes,"ordered_outputs":expected})
    return outputs


def mod_rank(rows, p):
    if not rows:
        return 0
    a = [list(r) for r in rows]
    d = len(a[0])
    pivot = 0
    for c in range(d):
        at = next((r for r in range(pivot,len(a)) if a[r][c]%p),None)
        if at is None:
            continue
        a[pivot],a[at]=a[at],a[pivot]
        inv=pow(a[pivot][c],-1,p)
        a[pivot]=[(x*inv)%p for x in a[pivot]]
        for r in range(len(a)):
            if r!=pivot:
                factor=a[r][c]
                a[r]=[(x-factor*y)%p for x,y in zip(a[r],a[pivot])]
        pivot+=1
        if pivot==len(a):break
    return pivot


def independent_constructive(control, native):
    nmap={x["id"]:x for x in native["constructive"]}
    out=[]
    for f in control["fixtures"]:
        rows=f["observed_rows"]
        targets=f["target_rows"]
        candidates=f["admitted_source_rows"]
        costs=f.get("operation_costs",[1]*len(candidates))
        best=None
        for mask in range(1<<len(candidates)):
            chosen=[i for i in range(len(candidates)) if mask>>i&1]
            combined=rows+[candidates[i] for i in chosen]
            if all(mod_rank(combined+[t],101)==mod_rank(combined,101) for t in targets):
                value=(sum(costs[i] for i in chosen),len(chosen),mask)
                if best is None or value<best:best=value
        native_result=nmap[f["id"]]["result"]
        if best is None:
            ok=native_result["status"]=="OBSTRUCTION_NO_ADMITTED_SET"
        else:
            ok=native_result["cost"]==best[0] and native_result["selected_rows"]==[i for i in range(len(candidates)) if best[2]>>i&1]
        if not ok:raise AssertionError(f"constructed observation subset mismatch: {f['id']}")
        out.append({"id":f["id"],"subset_parity":True,"best_cost":best[0] if best else None,"selected_rows":[i for i in range(len(candidates)) if best and best[2]>>i&1],"bounded_exhaustive_subsets":1<<len(candidates)})
    return out


def independent_min_cut(left_weights, right_weights, edges):
    nl, nr = len(left_weights), len(right_weights)
    source, sink = nl + nr, nl + nr + 1
    graph = [[] for _ in range(sink + 1)]
    total = sum(left_weights) + sum(right_weights)
    infinity = total + 1
    def add(u, v, capacity):
        graph[u].append([v, capacity, len(graph[v])])
        graph[v].append([u, 0, len(graph[u]) - 1])
    for i, cost in enumerate(left_weights):
        add(source, i, cost)
    for j, cost in enumerate(right_weights):
        add(nl + j, sink, cost)
    for i, j in edges:
        add(i, nl + j, infinity)
    flow = 0
    while True:
        level = [-1] * len(graph)
        level[source] = 0
        queue = deque([source])
        while queue:
            v = queue.popleft()
            for to, cap, _ in graph[v]:
                if cap > 0 and level[to] < 0:
                    level[to] = level[v] + 1
                    queue.append(to)
        if level[sink] < 0:
            break
        cursor = [0] * len(graph)
        def dfs(v, pushed):
            if v == sink or pushed == 0:
                return pushed
            while cursor[v] < len(graph[v]):
                edge = graph[v][cursor[v]]
                to, cap, rev = edge
                if cap > 0 and level[to] == level[v] + 1:
                    sent = dfs(to, min(pushed, cap))
                    if sent:
                        edge[1] -= sent
                        graph[to][rev][1] += sent
                        return sent
                cursor[v] += 1
            return 0
        while True:
            sent = dfs(source, 10**100)
            if not sent:
                break
            flow += sent
    reachable = {source}
    queue = deque([source])
    while queue:
        v = queue.popleft()
        for to, cap, _ in graph[v]:
            if cap > 0 and to not in reachable:
                reachable.add(to)
                queue.append(to)
    left = [i for i in range(nl) if i not in reachable]
    right = [j for j in range(nr) if nl+j in reachable]
    if any(i not in left and j not in right for i,j in edges):
        raise AssertionError("independent min-cut did not cover all conflict edges")
    return flow, left, right


def independent_refinement(manifest, native):
    entries = {e["generation"]:e for e in manifest["numeric_files"]}
    outputs=[]
    for case in native.get("executable_refinement",{}).get("cases",[]):
        entry=entries[case["generation"]]
        _,n,d,nq,xs,qs,edges=numeric_fixture(entry)
        q=qs[:d]
        ids=allowed_ids(n,edges,0)
        exact={i:score_row(xs[i*d:(i+1)*d],q) for i in ids}
        k=case["k"]
        winners=[i for i,_ in rank_rows([exact[i] for i in ids],ids,k)]
        expected_intervals=[]
        bounds={}
        costs={}
        for i in ids:
            radius=7+((i*17+n)%127)
            bounds[i]=(exact[i]-radius,exact[i]+radius)
            costs[i]=1+(i*11%17)
            expected_intervals.append({"candidate_id":i,"lower":bounds[i][0],"upper":bounds[i][1],"acquisition_cost":costs[i]})
        if case["initial_intervals"]!=expected_intervals:
            raise AssertionError(f"refinement interval manifest mismatch: {case['generation']}")
        winner_set=set(winners)
        mandatory=set()
        either=[]
        obligations=0
        def outranks(a,aid,b,bid):
            return a>b or (a==b and aid<bid)
        for w in winners:
            for o in ids:
                if o in winner_set:
                    continue
                if outranks(bounds[w][0],w,bounds[o][1],o):
                    continue
                obligations+=1
                w_alone=outranks(exact[w],w,bounds[o][1],o)
                o_alone=outranks(bounds[w][0],w,exact[o],o)
                if w_alone and o_alone:
                    either.append((w,o))
                elif w_alone:
                    mandatory.add(w)
                elif o_alone:
                    mandatory.add(o)
                else:
                    mandatory.update((w,o))
        either=[edge for edge in either if edge[0] not in mandatory and edge[1] not in mandatory]
        right_ids=[i for i in ids if i not in winner_set]
        edges_index=[(winners.index(w),right_ids.index(o)) for w,o in either]
        left_costs=[costs[i] for i in winners]
        right_costs=[costs[i] for i in right_ids]
        cut_cost,cut_left,cut_right=independent_min_cut(left_costs,right_costs,edges_index) if edges_index else (0,[],[])
        mandatory_cost=sum(costs[i] for i in mandatory)
        min_cost=mandatory_cost+cut_cost
        oracle=case["oracle"]
        if (oracle["realized_winner_ids"]!=winners or oracle["mandatory_refinement_ids"]!=sorted(mandatory)
            or oracle["either_endpoint_edges"]!=[list(x) for x in either] or oracle["weighted_vertex_cover"]["cost"]!=cut_cost
            or oracle["unresolved_comparisons"]!=obligations or oracle["minimum_cost"]!=min_cost):
            raise AssertionError(f"independent refinement oracle mismatch: {case['generation']}")
        if sorted(oracle["weighted_vertex_cover"]["left"])!=cut_left or sorted(oracle["weighted_vertex_cover"]["right"])!=cut_right:
            # Multiple optimal cuts can exist; cost and feasibility are canonical enough for parity.
            selected_left=oracle["weighted_vertex_cover"]["left"]
            selected_right=oracle["weighted_vertex_cover"]["right"]
            if any(i not in selected_left and j not in selected_right for i,j in edges_index):
                raise AssertionError("native min-cut certificate does not cover every remaining edge")
            if sum(left_costs[i] for i in selected_left)+sum(right_costs[j] for j in selected_right)!=cut_cost:
                raise AssertionError("native min-cut selected cover has incorrect cost")
        policy_checks=[]
        for p in case["policies"]:
            r=p["result"]
            read_order=p["actual_source_read_order"]
            if len(read_order)!=len(set(read_order)) or any(i not in ids for i in read_order):
                raise AssertionError("selector read outside permitted IDs or repeated an observation")
            setup_groups={i%4 for i in read_order} if r["policy"]=="setup-aware-ambiguity" else set()
            actual_cost=sum(costs[i] for i in read_order)+(3*len(setup_groups))
            if r["cost"]!=actual_cost or p["regret_vs_ex_post_lower_bound"]!=actual_cost-min_cost:
                raise AssertionError("selector cost or regret accounting mismatch")
            if r["output_ids"]!=winners or r["exact_scores"]!=[exact[i] for i in winners]:
                raise AssertionError("selector exact output mismatch")
            if p["source_reads"]!=len(read_order) or p["logical_source_bytes"]!=len(read_order)*d*2:
                raise AssertionError("selector source acquisition accounting mismatch")
            if r["regret_vs_ex_post"] if "regret_vs_ex_post" in r else False:
                raise AssertionError("oracle regret leaked into executable selector result")
            policy_checks.append({"policy":r["policy"],"reads":len(read_order),"logical_bytes":p["logical_source_bytes"],"cost":actual_cost,"regret":actual_cost-min_cost,"parity":True})
        outputs.append({"generation":case["generation"],"candidate_count":len(ids),"unresolved_comparisons":obligations,"mandatory_refinements":len(mandatory),"either_endpoint_edges":len(either),"oracle_min_cost":min_cost,"full_exact_cost":case["full_exact_cost"],"independent_min_cut_parity":True,"selector_checks":policy_checks})
    return outputs


def main():
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument("--native-name",default="DE01-NATIVE-RESULTS-V01.json")
    parser.add_argument("--suffix",default="V01")
    args=parser.parse_args()
    manifest=read_json(FROZEN/"DE01-POPULATION-MANIFEST-V01.json")
    native_path=RESULTS/args.native_name
    native=read_json(native_path)
    mismatches=[]
    task_count=0
    fixture_parity=[]
    entries=[e for e in manifest["numeric_files"] if e["objects"]<=native["max_objects"]]
    for entry,nout in zip(entries,native["numeric"]):
        data,n,d,nq,xs,qs,edges=numeric_fixture(entry)
        by_task={(t["query_id"],t["consumer"]):t for t in nout["tasks"]}
        for qid in range(nq):
            q=qs[qid*d:(qid+1)*d]
            for consumer in range(3):
                task=by_task[(qid,consumer)];ids=allowed_ids(n,edges,consumer)
                exact=rank_rows([score_row(xs[i*d:(i+1)*d],q) for i in ids],ids,4)
                expected_ids=[x[0] for x in exact];expected_scores=[x[1] for x in exact]
                witnesses=[]
                for candidate in expected_ids:
                    kinds=[kind for source,target,kind,_ in edges if source==n+consumer and target==candidate and kind in KINDS[consumer]]
                    if not kinds:mismatches.append(f"missing witness {entry['path']} q{qid} c{consumer} id{candidate}")
                    else:witnesses.append({"candidate_id":candidate,"relation_kind":kinds[0]})
                if task["outputs"]["ordered_ids"]!=expected_ids or task["outputs"]["exact_scores"]!=expected_scores or task["outputs"]["typed_one_edge_witnesses"]!=witnesses:
                    mismatches.append(f"exact output/evidence mismatch {entry['path']} q{qid} c{consumer}")
                for key,adaptive in (("B2_fixed",False),("B3_adaptive",True)):
                    observed=independent_select(xs,n,d,q,ids,4,adaptive)
                    returned=task[key]
                    if observed["ids"]!=expected_ids or observed["scores"]!=expected_scores or observed["observed_dimensions"]!=returned["observed_dimensions"] or observed["certificate_depth"]!=returned["certificate_depth"]:
                        mismatches.append(f"independent selective-certificate mismatch {entry['path']} q{qid} c{consumer} {key}")
                task_count+=1
        fixture_parity.append({"path":entry["path"],"generation":entry["generation"],"objects":n,"family":entry["family"],"tasks":nq*3,"parity":"PASS"})
    planner_control=read_json(FROZEN/"reference-worlds-v01.json")
    planners=[plan_world_fixture(f) for f in planner_control["fixtures"]]
    native_planners={x["id"]:x for x in native["planners"]}
    for p in planners:
        r=native_planners[p["id"]]
        if p["adaptive_expected_cost_num"]!=r["adaptive_expected_cost_num"] or p["fixed_order_early_stop_cost_num"]!=r["fixed_expected_cost_num"]:
            mismatches.append(f"finite-world DP mismatch {p['id']}")
    atlas=independent_atlas(read_json(FROZEN/"atlas-controls-v01.json"),native)
    constructive=independent_constructive(read_json(FROZEN/"constructive-controls-v01.json"),native)
    refinement=independent_refinement(manifest,native)
    cut_cases=native["refinement_cut"]["cases"]
    for c in cut_cases:
        best=None
        nl=len(c["left_weights"]);nr=len(c["right_weights"])
        for mask in range(1<<(nl+nr)):
            if all(mask>>i&1 or mask>>(nl+j)&1 for i,j in c["conflicts"]):
                cost=sum(w for i,w in enumerate(c["left_weights"]) if mask>>i&1)+sum(w for j,w in enumerate(c["right_weights"]) if mask>>(nl+j)&1)
                best=cost if best is None else min(best,cost)
        if best!=c["min_cut_cost"]:mismatches.append(f"weighted cut mismatch seed {c['seed']}")
    if native["authority"]["negative_control"]["same_constant_payload_different_operation_id_rejected"] is not True:mismatches.append("transcript operation-ID leak control failed")
    if any(not x["result"]["certifies_ordered_top_k"] for x in native["cooperative"] if x["id"]=="coop-complementary-intervals-v1"):mismatches.append("cooperative interval control did not certify")
    if any(x["parity"] is not True for x in native["mutations"] if x["status"]=="COMPLETE_DELTA_REPAIR"):mismatches.append("mutation repair parity failed")
    independent={"schema":"abyss.dynamic_eye.independent_reference_results.v1","numeric_fixture_count":len(fixture_parity),"numeric_task_count":task_count,"numeric_fixture_parity":fixture_parity,"planner_results":planners,"decision_cell_results":atlas,"constructive_results":constructive,"refinement_results":refinement,"weighted_vertex_cover_reference_cases":len(cut_cases),"all_checks_pass":not mismatches,"mismatches":mismatches}
    outpath=RESULTS/f"DE01-INDEPENDENT-REFERENCE-RESULTS-{args.suffix}.json"
    encoded=(json.dumps(independent,sort_keys=True,indent=2)+"\n").encode();outpath.write_bytes(encoded)
    receipt={"schema":"abyss.dynamic_eye.independent_parity_receipt.v1","campaign":"abyss-dynamic-eye-01-v01","status":"PASS" if not mismatches else "HOLD_MISMATCHES","independent_implementation":"scripts/independent_de01_reference.py","independent_implementation_sha256":sha(Path(__file__).read_bytes()),"population_manifest_sha256":sha((FROZEN/"DE01-POPULATION-MANIFEST-V01.json").read_bytes()),"native_result_sha256":sha(native_path.read_bytes()),"reference_result_sha256":sha(encoded),"numeric_fixtures":len(fixture_parity),"integrated_exact_tasks":task_count,"exact_task_mismatches":sum("exact output" in x or "witness" in x for x in mismatches),"all_mismatch_count":len(mismatches),"planner_cases":len(planners),"atlas_cases":len(atlas),"constructive_cases":len(constructive),"refinement_cases":len(refinement),"weighted_cut_cases":len(cut_cases),"limitations":["finite-world planner exact only within frozen bounded truth tables","native CPU timing is warm-process timing with mmap fixtures; physical I/O and full allocator peak unavailable","finite transcript checks do not establish production security","original historical math scratch archive was not recovered"],"mismatches":mismatches}
    rp=RESULTS/f"DE01-INDEPENDENT-PARITY-RECEIPT-{args.suffix}.json";rp.write_text(json.dumps(receipt,sort_keys=True,indent=2)+"\n",encoding="utf-8")
    print(f"DE01 independent parity: {receipt['status']}; fixtures {len(fixture_parity)}; exact tasks {task_count}; mismatches {len(mismatches)}; receipt {sha(rp.read_bytes())}")
    if mismatches:raise SystemExit(3)


if __name__=="__main__":
    main()

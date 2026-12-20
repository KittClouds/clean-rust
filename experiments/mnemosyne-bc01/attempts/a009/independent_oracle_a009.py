"""Independent exact and file-format verifier for MNEM-BC01-B a009.

This module intentionally imports no a009 producer code. It reparses the cold
files, recomputes the exact model claims, and verifies measured read accounting.
"""
from __future__ import annotations

import hashlib
import heapq
import json
import random
import struct
import shutil
import tempfile
from collections import defaultdict
from fractions import Fraction as Q
from itertools import product
from pathlib import Path


H_MAGIC = b"MNEMH009"
C_MAGIC = b"MNCH0090"
I_MAGIC = b"MNIX0090"
ENV_MAGIC = b"CBWAGENV"
RECORD = struct.Struct("<QIBBHQ")
HEADER = struct.Struct("<8sIIIIIIQQ32s32s32s")
CHUNK = struct.Struct("<8sIIII32s8s")
INDEX = struct.Struct("<8sII32s16s")
HEADER_N, ENV_N, CHUNK_N, INDEX_N = HEADER.size, 160, CHUNK.size, INDEX.size
OBS, RET = 0, 1
THRESHOLD = Q(1, 2)
WIDTH = 8
NOBS, NRET = 1000, 50
CAPS = (64, 256, 1024, 4096)
TRANS_Z = ((Q(3, 4), Q(1, 4)), (Q(1, 4), Q(3, 4)))
P_EMIT = (Q(1, 4), Q(3, 4))
PHASE_NEXT = (1, 2, 2)
BASE_P = (
    (Q(3, 4), Q(2, 3), Q(1, 2), Q(2, 3)),
    (Q(3, 5), Q(3, 4), Q(3, 4), Q(3, 4)),
    (Q(1, 2), Q(3, 4), Q(1, 2), Q(3, 4)),
)
HAZARDS = tuple(product((0, 1, 2), repeat=4))
FULL_STATES = tuple((phase, hazard) for phase in range(3) for hazard in HAZARDS)
VIAB_GROUPS = ((0,), (1, 3), (2,))
U64_MAX = (1 << 64) - 1


def posterior_by_path(observations):
    """Enumerate all two-tick latent paths instead of using a forward filter."""
    masses = [Q(0), Q(0)]
    total = Q(0)
    for z0, z1 in product((0, 1), repeat=2):
        mass = Q(1, 2) * TRANS_Z[z0][z1]
        for observation, z in zip(observations, (z0, z1)):
            if observation is not None:
                likelihood = P_EMIT[z] if observation else 1 - P_EMIT[z]
                mass *= likelihood
        masses[z1] += mass
        total += mass
    return tuple(value / total for value in masses)


def predictive_next(posterior):
    return sum(
        posterior[z] * sum(TRANS_Z[z][next_z] * P_EMIT[next_z] for next_z in (0, 1))
        for z in (0, 1)
    )


def verify_coupled_result(receipt):
    a = posterior_by_path((1, 0))
    b = posterior_by_path((0, 1))
    q_a, q_b = predictive_next(a), predictive_next(b)
    after = posterior_by_path((0, None))
    q_after = predictive_next(after)
    probe = receipt["probe_results"]["coupled_latent_factor"]
    assert a[1] == Q(5, 14) and b[1] == Q(9, 14)
    assert (q_a, q_b, q_after) == (Q(13, 28), Q(15, 28), Q(15, 32))
    assert probe["continuation_collision"]["posterior_z1_success_then_failure"] == str(a[1])
    assert probe["continuation_collision"]["posterior_z1_failure_then_success"] == str(b[1])
    assert probe["continuation_collision"]["next_component2_success_probability_first"] == str(q_a)
    assert probe["continuation_collision"]["next_component2_success_probability_second"] == str(q_b)
    assert probe["retraction"]["predictive_after_full_cold_replay"] == str(q_after)
    assert probe["retraction"]["posterior_residual"] == "0"
    assert probe["retraction"]["membership_flipped"] is True
    return {"path_enumeration_exact": True, "same_marginals_distinct_prediction": True,
            "retraction_predictive": str(q_after)}


def hazard_key(hazards, groups):
    return tuple(tuple(sum(hazards[i] == level for i in group) for level in range(3)) for group in groups)


def latent_kernel(state, action):
    phase, z, hazards = state
    if action is not None and hazards[action] == 0:
        raise ValueError("illegal latent action")
    next_h = tuple(0 if i == action or value == 0 else (2 if value == 1 else 0)
                   for i, value in enumerate(hazards))
    if any(value == 2 and i != action for i, value in enumerate(hazards)):
        return {"FATAL": Q(1)}
    if action is None:
        return {(PHASE_NEXT[phase], next_z, next_h): TRANS_Z[z][next_z]
                for next_z in (0, 1)}
    success = BASE_P[phase][action] + (Q(1, 8) if z else -Q(1, 8))
    out = {"FATAL": 1 - success}
    for next_z in (0, 1):
        target = (PHASE_NEXT[phase], next_z, next_h)
        out[target] = out.get(target, Q(0)) + success * TRANS_Z[z][next_z]
    return {target: probability for target, probability in out.items() if probability}


def map_latent_distribution(distribution, groups, preserve_z):
    mapped = defaultdict(Q)
    for target, probability in distribution.items():
        if target == "FATAL":
            key = target
        else:
            phase, z, hazards = target
            key = (phase, z, hazard_key(hazards, groups)) if preserve_z else (phase, hazard_key(hazards, groups))
        mapped[key] += probability
    return dict(mapped)


def verify_latent_lumpability(receipt):
    groups = VIAB_GROUPS
    states = tuple((phase, z, hazard) for phase in range(3) for z in range(2) for hazard in HAZARDS)
    keyed = defaultdict(list)
    for state in states:
        keyed[(state[0], state[1], hazard_key(state[2], groups))].append(state)
    comparisons = 0
    for key, members in keyed.items():
        actions = [None]
        for group_id, counts in enumerate(key[-1]):
            for level in (1, 2):
                if counts[level]:
                    actions.append((group_id, level))
        for abstract_action in actions:
            outputs = []
            for phase, z, hazards in members:
                concrete_action = None
                if abstract_action is not None:
                    group_id, level = abstract_action
                    concrete_action = next(i for i in groups[group_id] if hazards[i] == level)
                outputs.append(map_latent_distribution(latent_kernel((phase, z, hazards), concrete_action), groups, True))
            assert all(output == outputs[0] for output in outputs)
            comparisons += len(outputs)
    blind = defaultdict(list)
    for state in states:
        blind[(state[0], hazard_key(state[2], groups))].append(state)
    found = False
    for (phase, hkey), members in blind.items():
        actions = [None]
        for group_id, counts in enumerate(hkey):
            for level in (1, 2):
                if counts[level]:
                    actions.append((group_id, level))
        for abstract_action in actions:
            outputs = []
            for _phase, z, hazards in members:
                concrete_action = None
                if abstract_action is not None:
                    group_id, level = abstract_action
                    concrete_action = next(i for i in groups[group_id] if hazards[i] == level)
                outputs.append(map_latent_distribution(latent_kernel((phase, z, hazards), concrete_action), groups, False))
            if any(output != outputs[0] for output in outputs[1:]):
                found = True
                break
        if found:
            break
    result = receipt["probe_results"]["latent_quotient"]
    assert len(states) == 486 and len(keyed) == 324 and comparisons == result["concrete_transition_checks"]
    assert found and result["quotient_forgetting_z_lumpable"] is False
    return {"full_states": len(states), "z_preserving_quotient": len(keyed),
            "transition_member_checks": comparisons, "z_blind_counterexample": found}


def next_hazards(phase, hazards, action):
    if action is not None and hazards[action] == 0:
        return None
    if any(value == 2 and i != action for i, value in enumerate(hazards)):
        return None
    settled = tuple(0 if action == i or value == 0 else 2 for i, value in enumerate(hazards))
    return PHASE_NEXT[phase], settled


def state_key(state, groups):
    return state[0], hazard_key(state[1], groups)


def qstates(groups):
    return tuple(sorted({state_key(state, groups) for state in FULL_STATES}))


def representative(qstate, groups):
    phase, grouped = qstate
    hazards = [0] * 4
    for group, counts in zip(groups, grouped):
        values = [level for level, count in enumerate(counts) for _ in range(count)]
        for component, level in zip(sorted(group), values):
            hazards[component] = level
    return phase, tuple(hazards)


def qactions(qstate):
    actions = [None]
    for group_id, counts in enumerate(qstate[1]):
        for level in (1, 2):
            if counts[level]:
                actions.append((group_id, level))
    return actions


def lift_action(state, abstract, groups):
    if abstract is None:
        return None
    group_id, level = abstract
    return next(i for i in groups[group_id] if state[1][i] == level)


def viability_kernel(state, action):
    phase, hazards = state
    target = next_hazards(phase, hazards, action)
    if target is None:
        return {"FATAL": Q(1)}
    if action is None:
        return {target: Q(1)}
    success = BASE_P[phase][action]
    return {"FATAL": 1 - success, target: success}


def viability_fixedpoint(groups=None):
    live = set(FULL_STATES)
    for _ in range(64):
        values = {state: Q(state in live) for state in FULL_STATES}
        for _ in range(4):
            nxt = {}
            for state in FULL_STATES:
                actions = (None,) + tuple(i for i, hazard in enumerate(state[1]) if hazard)
                nxt[state] = max(
                    sum((p * values.get(target, Q(0)) for target, p in viability_kernel(state, action).items() if target != "FATAL"), Q(0))
                    for action in actions
                )
            values = nxt
        reduced = {state for state in live if values[state] >= Q(9, 10)}
        if reduced == live:
            break
        live = reduced
    if groups is None:
        return live
    qlive = set(qstates(groups))
    for _ in range(64):
        values = {state: Q(state in qlive) for state in qlive}
        for _ in range(4):
            nxt = {}
            for qstate in qstates(groups):
                state = representative(qstate, groups)
                outcomes = []
                for abstract in qactions(qstate):
                    action = lift_action(state, abstract, groups)
                    dist = viability_kernel(state, action)
                    score = Q(0)
                    for target, prob in dist.items():
                        if target != "FATAL":
                            score += prob * values.get(state_key(target, groups), Q(0))
                    outcomes.append(score)
                nxt[qstate] = max(outcomes)
            values = nxt
        reduced = {state for state in qlive if values[state] >= Q(9, 10)}
        if reduced == qlive:
            break
        qlive = reduced
    return all((state in live) == (state_key(state, groups) in qlive) for state in FULL_STATES)


def radius_remaining(now, undo_window):
    deadline = U64_MAX if undo_window == U64_MAX else undo_window
    return U64_MAX if deadline == U64_MAX else max(0, deadline - now)


def graph_for(kappa, tau, now):
    graph = defaultdict(dict)
    for phase, hazards in FULL_STATES:
        for action in (None,) + tuple(i for i, hazard in enumerate(hazards) if hazard):
            target = next_hazards(phase, hazards, action)
            if target is None:
                continue
            graph[(phase, hazards)][target] = min(1, graph[(phase, hazards)].get(target, U64_MAX))
            if action is not None and radius_remaining(now, tau[action]) > 0:
                graph[target][(phase, hazards)] = min(max(1, kappa[action]), graph[target].get((phase, hazards), U64_MAX))
    return graph


def qgraph(groups, kappa, tau, now):
    graph = defaultdict(dict)
    for qstate in qstates(groups):
        state = representative(qstate, groups)
        for abstract in qactions(qstate):
            action = lift_action(state, abstract, groups)
            target = next_hazards(state[0], state[1], action)
            if target is None:
                continue
            qt = state_key(target, groups)
            graph[qstate][qt] = min(1, graph[qstate].get(qt, U64_MAX))
            if action is not None and radius_remaining(now, tau[action]) > 0:
                graph[qt][qstate] = min(max(1, kappa[action]), graph[qt].get(qstate, U64_MAX))
    return graph


def all_distances(nodes, graph):
    all_d = {}
    for source in nodes:
        distances = {source: 0}
        queue = [(0, source)]
        while queue:
            distance, node = heapq.heappop(queue)
            if distance != distances[node]:
                continue
            for target, weight in graph.get(node, {}).items():
                candidate = distance + weight
                if candidate < distances.get(target, U64_MAX):
                    distances[target] = candidate
                    heapq.heappush(queue, (candidate, target))
        all_d[source] = distances
    return all_d


def compare_quotient_distances(groups, kappa, tau, now):
    full_dist = all_distances(FULL_STATES, graph_for(kappa, tau, now))
    quotient_nodes = qstates(groups)
    quotient_dist = all_distances(quotient_nodes, qgraph(groups, kappa, tau, now))
    members = defaultdict(list)
    for state in FULL_STATES:
        members[state_key(state, groups)].append(state)
    checked = 0
    for source_class in quotient_nodes:
        for target_class in quotient_nodes:
            expected = quotient_dist[source_class].get(target_class)
            for concrete_source in members[source_class]:
                candidates = [full_dist[concrete_source].get(target) for target in members[target_class]]
                actual = min((value for value in candidates if value is not None), default=None)
                checked += 1
                if actual != expected:
                    return False, checked
    return True, checked


def verify_metric_and_viability(receipt):
    sym_k, sym_t = (2, 1, 3, 1), (2, 5, 4, 5)
    asym_k, asym_t = (2, 1, 3, 10), (2, 5, 4, 1)
    coarse = VIAB_GROUPS
    singleton = ((0,), (1,), (2,), (3,))
    sym0 = compare_quotient_distances(coarse, sym_k, sym_t, 0)
    sym2 = compare_quotient_distances(coarse, sym_k, sym_t, 2)
    asym0 = compare_quotient_distances(coarse, asym_k, asym_t, 0)
    asym2 = compare_quotient_distances(coarse, asym_k, asym_t, 2)
    ref0 = compare_quotient_distances(singleton, asym_k, asym_t, 0)
    ref2 = compare_quotient_distances(singleton, asym_k, asym_t, 2)
    def partitions(items):
        result = [()]
        for item in items:
            grown = []
            for part in result:
                for index in range(len(part)):
                    blocks = list(part)
                    blocks[index] = tuple(sorted(blocks[index] + (item,)))
                    grown.append(tuple(blocks))
                grown.append(part + ((item,),))
            result = grown
        return result
    def signature_partition(costs, windows):
        sig = [tuple(BASE_P[phase][i] for phase in range(3)) + (costs[i], windows[i]) for i in range(4)]
        admissible = []
        for part in partitions(range(4)):
            if all(len({sig[i] for i in block}) == 1 for block in part):
                admissible.append(tuple(sorted((tuple(sorted(block)) for block in part), key=lambda block: block[0])))
        coarsest = min(admissible, key=lambda part: (len(part), part))
        return coarsest, len(admissible), len(partitions(range(4)))
    sym_partition = signature_partition(sym_k, sym_t)
    asym_partition = signature_partition(asym_k, asym_t)
    viability = viability_fixedpoint()
    quotient_viability = viability_fixedpoint(coarse)
    assert sym0[0] and sym2[0] and not asym0[0] and not asym2[0] and ref0[0] and ref2[0]
    assert quotient_viability and radius_remaining(2, 5) == 3 and radius_remaining(2, 1) == 0
    probe = receipt["probe_results"]["viability_vs_quasimetric"]
    assert probe["symmetric_cost_window"]["distance_parity_now_tick_0"]["exact"] == sym0[0]
    assert probe["symmetric_cost_window"]["distance_parity_now_tick_2"]["exact"] == sym2[0]
    assert probe["asymmetric_cost_window"]["coarse_distance_parity_now_tick_0"]["exact"] == asym0[0]
    assert probe["asymmetric_cost_window"]["coarse_distance_parity_now_tick_2"]["exact"] == asym2[0]
    assert probe["asymmetric_cost_window"]["refined_distance_parity_now_tick_0"]["exact"] == ref0[0]
    assert probe["asymmetric_cost_window"]["refined_distance_parity_now_tick_2"]["exact"] == ref2[0]
    assert sym_partition == (coarse, 2, 15)
    assert asym_partition == (singleton, 1, 15)
    assert probe["symmetric_cost_window"]["signature_compatible_partitions"] == sym_partition[1]
    assert probe["asymmetric_cost_window"]["signature_compatible_partitions"] == asym_partition[1]
    return {"viability_quotient_exact": quotient_viability,
            "symmetric_metric_exact": [sym0[0], sym2[0]],
            "asymmetric_coarse_metric_exact": [asym0[0], asym2[0]],
            "asymmetric_refined_metric_exact": [ref0[0], ref2[0]],
            "bell4_coarsest_profile_refinement": {"symmetric": [list(g) for g in sym_partition[0]],
                                                   "asymmetric": [list(g) for g in asym_partition[0]],
                                                   "partitions_examined_each": 15},
            "checked_comparisons": {"sym0": sym0[1], "sym2": sym2[1], "asym0": asym0[1],
                                    "asym2": asym2[1], "ref0": ref0[1], "ref2": ref2[1]}}


def expected_stream():
    rng = random.Random(20261219)
    observations = []
    for item_id in range(NOBS):
        root = item_id % 2
        probability = 0.52 if root == 0 else 0.48
        outcome = int(rng.random() < probability)
        observations.append((item_id, root, outcome))
    stream = []
    queries = []
    schedule = {100 + 18 * j: 2 + 11 * j for j in range(NRET)}
    for prefix, (item_id, root, outcome) in enumerate(observations, 1):
        obs_seq = len(stream)
        stream.append((obs_seq, item_id, OBS, root, outcome, obs_seq))
        retract_id = schedule.get(prefix)
        retract_seq = None
        if retract_id is not None:
            retract_seq = len(stream)
            stream.append((retract_seq, retract_id, RET, 255, 0, retract_seq))
        queries.append((prefix, root, obs_seq, retract_id, retract_seq, len(stream)))
    return observations, stream, queries


def hash_chunk(index, count, payload):
    return hashlib.sha256(struct.pack("<8sIIII", C_MAGIC, index, count, len(payload), 0) + payload).digest()


class AuditReader:
    def __init__(self, path):
        self.file = open(path, "rb", buffering=0)
        self.bytes = 0
        self.hashes = 0
        raw = self.read(HEADER_N)
        if len(raw) != HEADER_N:
            raise AssertionError("short header")
        values = HEADER.unpack(raw)
        magic, version, self.cap, self.record_size, self.count, self.nchunks, flags, self.index_at, self.file_size, self.root, env_hash, header_hash = values
        zero = HEADER.pack(magic, version, self.cap, self.record_size, self.count, self.nchunks,
                           flags, self.index_at, self.file_size, self.root, env_hash, bytes(32))
        self.hashes += 1
        assert magic == H_MAGIC and version == 1 and self.record_size == RECORD.size
        assert hashlib.sha256(zero).digest() == header_hash
        env = self.read(ENV_N)
        self.hashes += 1
        assert len(env) == ENV_N and hashlib.sha256(env).digest() == env_hash
        assert env[:8] == ENV_MAGIC and struct.unpack_from("<I", env, 8)[0] == 0x00020500
        assert env[60] == 3 and env[128:160] == self.root
        self.file.seek(self.index_at)
        ih = self.read(INDEX_N)
        im, n, table_size, root, reserved = INDEX.unpack(ih)
        table = self.read(table_size)
        self.hashes += 1
        assert im == I_MAGIC and n == self.nchunks and root == self.root
        assert hashlib.sha256(table).digest() == self.root
        self.digests = [table[i:i + 32] for i in range(0, len(table), 32)]
        per = max(1, self.cap // RECORD.size)
        self.refs = []
        offset = HEADER_N + ENV_N
        first = 0
        for i, digest in enumerate(self.digests):
            count = min(per, self.count - first)
            payload_len = count * RECORD.size
            self.refs.append((first, count, payload_len, offset, digest))
            offset += CHUNK_N + payload_len
            first += count
        assert first == self.count and offset == self.index_at and self.file_size == path.stat().st_size

    def read(self, size):
        b = self.file.read(size)
        self.bytes += len(b)
        return b

    def chunk(self, ref):
        first, count, payload_len, offset, digest = ref
        self.file.seek(offset)
        header = self.read(CHUNK_N)
        payload = self.read(payload_len)
        self.hashes += 1
        magic, index, n, plen, flags, stated, reserved = CHUNK.unpack(header)
        expected_index = first // max(1, self.cap // RECORD.size)
        assert magic == C_MAGIC and index == expected_index and n == count and plen == payload_len
        assert stated == digest and hash_chunk(index, n, payload) == digest
        return [RECORD.unpack_from(payload, i) for i in range(0, payload_len, RECORD.size)]

    def record(self, seq):
        per = max(1, self.cap // RECORD.size)
        ref = self.refs[seq // per]
        rows = self.chunk(ref)
        return rows[seq - ref[0]]

    def replay(self, cursor, target_root):
        active = {}
        for ref in self.refs:
            if ref[0] >= cursor:
                break
            for row in self.chunk(ref):
                seq, item, kind, root, outcome, tick = row
                if seq >= cursor:
                    continue
                if kind == OBS:
                    active[item] = (root, outcome)
                elif kind == RET:
                    active.pop(item, None)
                else:
                    raise AssertionError("bad event kind")
        return sum(v == target_root for v, _ in active.values()), sum(o for r, o in active.values() if r == target_root)

    def close(self):
        self.file.close()


def bin_bounds(n, low, high):
    if not n:
        return 0, 0
    low = max(0, min(n, low))
    high = max(low, min(n, high))
    return (low // WIDTH) * WIDTH, min(n, ((high // WIDTH) + 1) * WIDTH - 1)


def revise(summary, outcome, sign):
    n, low, high = summary
    if sign > 0:
        n += 1
        low += outcome
        high += outcome
    else:
        n -= 1
        if outcome:
            low = max(0, low - 1)
            high = max(0, high - 1)
    return (n, *bin_bounds(n, low, high))


def decision(count, low, high):
    if count == 0:
        return "UNKNOWN"
    if Q(low + 1, count + 2) >= THRESHOLD:
        return "SAFE"
    if Q(high + 1, count + 2) < THRESHOLD:
        return "UNSAFE"
    return "RECONSTITUTE"


def exact_label(successes, count):
    if not count:
        return "UNKNOWN"
    return "SAFE" if Q(successes + 1, count + 2) >= THRESHOLD else "UNSAFE"


def hash_path(path):
    digest = hashlib.sha256()
    size = 0
    with open(path, "rb", buffering=0) as f:
        while block := f.read(1 << 20):
            digest.update(block)
            size += len(block)
    return digest.hexdigest(), size


def verify_cold_layout(receipt, root, cap, observations, records, queries):
    entry = next(item for item in receipt["cold_h_results"] if item["payload_chunk_cap_bytes"] == cap)
    path = root / "cold-H" / f"layout-{cap}B" / "cold_H.bin"
    file_hash, file_size = hash_path(path)
    assert file_hash == entry["file_sha256"] and file_size == entry["archive_bytes"]
    router, oracle = AuditReader(path), AuditReader(path)
    router_init_bytes, router_init_hashes = router.bytes, router.hashes
    oracle_init_bytes, oracle_init_hashes = oracle.bytes, oracle.hashes
    summaries = [(0, 0, 0), (0, 0, 0)]
    active = {}
    retracted = set()
    router_retract_bytes = router_retract_hashes = 0
    router_reconstitute_bytes = router_reconstitute_hashes = 0
    oracle_bytes = oracle_hashes = 0
    safe = unsafe = reconstitutions = 0
    trace = hashlib.sha256()
    item_to_seq = {row[1]: row[0] for row in records if row[2] == OBS}
    for prefix, root_id, obs_seq, retract_id, retract_seq, cursor in queries:
        row = records[obs_seq]
        _, item, kind, item_root, outcome, _ = row
        assert kind == OBS and item not in active
        active[item] = (item_root, outcome)
        summaries[item_root] = revise(summaries[item_root], outcome, 1)
        if retract_id is not None:
            b, h = router.bytes, router.hashes
            removed = router.record(item_to_seq[retract_id])
            router_retract_bytes += router.bytes - b
            router_retract_hashes += router.hashes - h
            assert removed[2] == OBS and removed[1] == retract_id
            assert retract_id in active and retract_id not in retracted
            del active[retract_id]
            retracted.add(retract_id)
            summaries[removed[3]] = revise(summaries[removed[3]], removed[4], -1)
            assert records[retract_seq][2:4] == (RET, 255)
        current = decision(*summaries[root_id])
        did_reconstitute = current == "RECONSTITUTE"
        if current == "SAFE":
            safe += 1
        elif current == "UNSAFE":
            unsafe += 1
        else:
            reconstitutions += 1
            b, h = router.bytes, router.hashes
            count, successes = router.replay(cursor, root_id)
            router_reconstitute_bytes += router.bytes - b
            router_reconstitute_hashes += router.hashes - h
            assert count == summaries[root_id][0]
            current = exact_label(successes, count)
            summaries[root_id] = (count, *bin_bounds(count, successes, successes))
        b, h = oracle.bytes, oracle.hashes
        oracle_count, oracle_successes = oracle.replay(cursor, root_id)
        oracle_bytes += oracle.bytes - b
        oracle_hashes += oracle.hashes - h
        expected = exact_label(oracle_successes, oracle_count)
        assert current == expected
        trace.update(f"{prefix}:{root_id}:{current}:{int(did_reconstitute)}\n".encode())
    actual_router_bytes = router_init_bytes + router_retract_bytes + router_reconstitute_bytes
    actual_router_hashes = router_init_hashes + router_retract_hashes + router_reconstitute_hashes
    actual_oracle_bytes = oracle_init_bytes + oracle_bytes
    actual_oracle_hashes = oracle_init_hashes + oracle_hashes
    assert actual_router_bytes == entry["router_bytes_read"]
    assert actual_router_hashes == entry["router_sha256_checks"]
    assert actual_oracle_bytes == entry["oracle_full_replay_bytes_read"]
    assert actual_oracle_hashes == entry["oracle_sha256_checks"]
    assert reconstitutions == entry["router_reconstitutions"]
    assert safe == entry["router_fast_safe"] and unsafe == entry["router_fast_unsafe"]
    assert trace.hexdigest() == entry["decision_trace_sha256"]
    assert entry["append_only_retractions"] == NRET and entry["decision_parity_queries"] == NOBS
    router.close(); oracle.close()
    tamper_results = verify_tamper_refusal(path)
    return {"cap": cap, "archive_sha256_verified": True, "router_read_count_recomputed": True,
            "oracle_read_count_recomputed": True, "retractions": NRET, "queries": NOBS,
            "decision_trace_sha256": trace.hexdigest(), "file_bytes_validation_pass": True,
            "tamper_controls": tamper_results}


def verify_tamper_refusal(path):
    results = {}
    with tempfile.TemporaryDirectory(prefix="mnem-a009-tamper-") as temp:
        root = Path(temp)
        offsets = {
            "header": 16,
            "envelope": HEADER_N + 40,
            "chunk_payload": HEADER_N + ENV_N + CHUNK_N + 3,
            "index_table": path.stat().st_size - 32,
        }
        for name, offset in offsets.items():
            mutant = root / f"{name}.bin"
            shutil.copyfile(path, mutant)
            with open(mutant, "r+b", buffering=0) as target:
                target.seek(offset)
                value = target.read(1)
                target.seek(offset)
                target.write(bytes([value[0] ^ 1]))
            rejected = False
            reader = None
            try:
                reader = AuditReader.__new__(AuditReader)
                AuditReader.__init__(reader, mutant)
                if name == "chunk_payload":
                    reader.chunk(reader.refs[0])
            except (AssertionError, ValueError):
                rejected = True
            finally:
                if reader is not None:
                    reader.close()
            if not rejected:
                raise AssertionError(f"tampered {name} accepted")
            results[name] = "refused"
    assert len(results) == 4
    return results


def verify(root: Path):
    receipt_path = root / "MNEM-BC01-B-A009-RECEIPT.json"
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    coupled = verify_coupled_result(receipt)
    quotient = verify_latent_lumpability(receipt)
    metric = verify_metric_and_viability(receipt)
    observations, records, queries = expected_stream()
    cold = [verify_cold_layout(receipt, root, cap, observations, records, queries) for cap in CAPS]
    return {
        "oracle": "independent Python exact rational and raw-file replay implementation",
        "source_independence": "imports no producer or model implementation module",
        "model_probes": {"coupled_latent": coupled, "latent_quotient": quotient, "metric_viability": metric},
        "cold_h": cold,
        "all_checks_passed": True,
    }


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = verify(args.root)
    raw = (json.dumps(result, indent=2, sort_keys=True) + "\n").encode()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(raw)
    print(json.dumps({"all_checks_passed": True, "sha256": hashlib.sha256(raw).hexdigest()}))

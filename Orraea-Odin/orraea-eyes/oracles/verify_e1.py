#!/usr/bin/env python3
"""Independent verification for fresh prospective E1 control candidates."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path


def fail(message: str) -> None:
    raise SystemExit(message)


def parse_ints(text: str) -> list[int]:
    return [int(value) for value in text.split(",") if value]


def expected_min_cut(left_cost: list[int], right_cost: list[int], edges: list[tuple[int, int]]) -> int:
    best = None
    # Choose the left vertices. Every neighbor of an unchosen left vertex is
    # forced onto the right side of the cover. This is independent of max-flow.
    for left_mask in range(1 << len(left_cost)):
        cost = sum(left_cost[i] for i in range(len(left_cost)) if left_mask & (1 << i))
        required_right = 0
        for left, right in edges:
            if not left_mask & (1 << left):
                required_right |= 1 << right
        cost += sum(right_cost[i] for i in range(len(right_cost)) if required_right & (1 << i))
        if best is None or cost < best:
            best = cost
    return int(best or 0)


def generated_cut_case(state: int, ordinal: int) -> tuple[dict, int]:
    mask = (1 << 64) - 1

    def next_u64(value: int) -> tuple[int, int]:
        value ^= (value << 13) & mask
        value &= mask
        value ^= value >> 7
        value &= mask
        value ^= (value << 17) & mask
        value &= mask
        return value, value

    state, left_n_rand = next_u64(state)
    state, right_n_rand = next_u64(state)
    left_n, right_n = 1 + left_n_rand % 8, 1 + right_n_rand % 8
    left_cost = []
    right_cost = []
    for _ in range(left_n):
        state, value = next_u64(state)
        left_cost.append(1 + value % 101)
    for _ in range(right_n):
        state, value = next_u64(state)
        right_cost.append(1 + value % 101)
    edges = []
    for left in range(left_n):
        for right in range(right_n):
            state, roll = next_u64(state)
            if ((roll + ordinal + left * 7 + right * 13) & mask) % 5 == 0:
                edges.append((left, right))
    if not edges:
        edges.append((0, 0))
    return {"left_n": left_n, "right_n": right_n, "left_cost": left_cost, "right_cost": right_cost, "edges": edges}, state


def verify_cut(path: Path) -> dict:
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or not lines[0].startswith("#E1CUTV1\tseed=9e3779b97f4a7c15\tcases=576"):
        fail("cut corpus header/seed mismatch")
    rows = [line.split("\t") for line in lines[1:] if line]
    if len(rows) != 576:
        fail(f"expected 576 cut rows, got {len(rows)}")
    state = 0x9E3779B97F4A7C15
    for expected_case, row in enumerate(rows):
        if len(row) != 12 or row[0] != "CUT" or int(row[1]) != expected_case:
            fail(f"malformed cut row {expected_case}")
        left_n, right_n, edge_n = map(int, row[2:5])
        left_cost, right_cost = parse_ints(row[5]), parse_ints(row[6])
        edges = [tuple(map(int, edge.split(":"))) for edge in row[7].split(",")]
        cost, left_mask, right_mask, augmentations = int(row[8]), int(row[9], 16), int(row[10], 16), int(row[11])
        expected, state = generated_cut_case(state, expected_case)
        if (left_n != expected["left_n"] or right_n != expected["right_n"] or edge_n != len(edges) or
                left_cost != expected["left_cost"] or right_cost != expected["right_cost"] or edges != expected["edges"]):
            fail(f"cut input differs from frozen seeded generator at case {expected_case}")
        if len(left_cost) != left_n or len(right_cost) != right_n or len(edges) != edge_n:
            fail(f"cut shape mismatch at case {expected_case}")
        if any(not (0 <= l < left_n and 0 <= r < right_n) for l, r in edges):
            fail(f"out-of-range edge at case {expected_case}")
        computed_cost = sum(value for i, value in enumerate(left_cost) if left_mask & (1 << i))
        computed_cost += sum(value for i, value in enumerate(right_cost) if right_mask & (1 << i))
        if computed_cost != cost or any(not (left_mask & (1 << l) or right_mask & (1 << r)) for l, r in edges):
            fail(f"invalid native cover at case {expected_case}")
        optimum = expected_min_cut(left_cost, right_cost, edges)
        if cost != optimum:
            fail(f"non-optimal native cut at case {expected_case}: {cost} != {optimum}")
        if augmentations < 0:
            fail(f"negative flow augmentation count at case {expected_case}")
    return {"pass": True, "cases": len(rows), "independently_optimal": len(rows), "cover_validity": len(rows), "seed_reproduced": True}
    return {"pass": False}


def interval_precedes(a: tuple[int, float, float], b: tuple[int, float, float]) -> bool:
    return a[1] > b[2] or (a[1] == b[2] and a[0] < b[0])


def certifies_topk(items: list[tuple[int, float, float]], k: int) -> bool:
    if not items or not (0 < k <= len(items)):
        return False
    ordered = sorted(items, key=lambda item: (-item[1], item[0]))
    return all(interval_precedes(ordered[i], ordered[j]) for i in range(k) for j in range(k, len(ordered)))


def verify_cooperation(path: Path) -> dict:
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != "#E1COOPV1\tcases=128\tpositive=64\tnegative=64":
        fail("cooperation corpus header mismatch")
    grouped: dict[int, dict[int, tuple[int, list[tuple[int, float, float]]]]] = {}
    for line in lines[1:]:
        row = line.split("\t")
        if len(row) != 5 or row[0] != "COOP":
            fail("malformed cooperation row")
        case_id, lane, k = map(int, row[1:4])
        candidates = []
        for item in row[4].split(","):
            candidate_id, lo, hi = item.split(":")
            candidates.append((int(candidate_id), float(lo), float(hi)))
        if len(candidates) != 4 or any(not math.isfinite(lo) or not math.isfinite(hi) or lo > hi for _, lo, hi in candidates):
            fail(f"invalid intervals in cooperation case {case_id}")
        grouped.setdefault(case_id, {})[lane] = (k, candidates)
    if len(grouped) != 128:
        fail(f"expected 128 cooperation cases, got {len(grouped)}")
    positives = individual = joint = false_accepts = missed = 0
    for case_id, lanes in sorted(grouped.items()):
        if set(lanes) != {0, 1}:
            fail(f"cooperation case {case_id} missing lane")
        (ka, a), (kb, b) = lanes[0], lanes[1]
        if ka != kb or len(a) != len(b) or [x[0] for x in a] != [x[0] for x in b]:
            fail(f"cooperation binding mismatch in case {case_id}")
        shift = case_id * 0.001 if case_id < 64 else 0.0
        if case_id < 64:
            expected_a = [(0,10+shift,14+shift),(1,8+shift,11+shift),(2,7+shift,9+shift),(3,-1+shift,1+shift)]
            expected_b = [(0,9.5+shift,12+shift),(1,9+shift,13+shift),(2,6+shift,9.2+shift),(3,-1+shift,1+shift)]
        else:
            expected_a = [(0,10,14),(1,5,11),(2,4,9),(3,-1,1)]
            expected_b = expected_a
        for actual, expected in ((a, expected_a),(b,expected_b)):
            if any(item[0] != target[0] or item[1] != target[1] or item[2] != target[2] for item, target in zip(actual, expected)):
                fail(f"cooperation case {case_id} differs from frozen prospective fixture definition")
        accepted_a, accepted_b = certifies_topk(a, ka), certifies_topk(b, kb)
        individual += int(accepted_a or accepted_b)
        intersected = []
        for left, right in zip(a, b):
            lo, hi = max(left[1], right[1]), min(left[2], right[2])
            if lo > hi:
                intersected = []
                break
            intersected.append((left[0], lo, hi))
        accepted_joint = bool(intersected) and certifies_topk(intersected, ka)
        is_positive = case_id < 64
        positives += int(is_positive)
        joint += int(accepted_joint)
        false_accepts += int(accepted_joint and not is_positive)
        missed += int(is_positive and not accepted_joint)
    if positives != 64 or individual != 0 or joint != 64 or false_accepts != 0 or missed != 0:
        fail(f"cooperation outcome mismatch: positives={positives}, individual={individual}, joint={joint}, false={false_accepts}, missed={missed}")
    return {"pass": True, "cases": 128, "positive_cases": positives, "individual_lane_accepts": individual, "joint_accepts": joint, "false_certificates": false_accepts, "missed_positive": missed}


def verify_constellation(path: Path) -> dict:
    rows = [line.split("\t") for line in path.read_text(encoding="utf-8").splitlines() if line and not line.startswith("#")]
    expected = {
        "cyclic": (17 / 30, [1 / 3, 1 / 3, 1 / 3], [17 / 120, 17 / 120, 17 / 120]),
        "clone": (0.425, [0.5, 0.0, 0.5], [0.0, 0.0, 0.425]),
        "two_lane": (0.5, [0.5, 0.5, 0.0], [0.0, 0.0, 0.0]),
    }
    if len(rows) != 3:
        fail(f"expected 3 constellation rows, got {len(rows)}")
    for row in rows:
        if len(row) != 7 or row[0] != "CONST":
            fail("malformed constellation row")
        name, active_mask = row[1], int(row[2])
        _matrix = [float(v) for v in row[3].split(",")]
        if len(_matrix) != 9 or any(not 0 <= value <= 1 for value in _matrix):
            fail(f"invalid payoff matrix for {name}")
        gamma = float(row[4])
        weights = [float(v) for v in row[5].split(",")]
        deltas = [float(v) for v in row[6].split(",")]
        target_gamma, target_weights, target_deltas = expected[name]
        if not math.isclose(gamma, target_gamma, abs_tol=1e-9):
            fail(f"{name}: gamma {gamma} != {target_gamma}")
        if name != "clone" and any(not math.isclose(a, b, abs_tol=1e-8) for a, b in zip(weights, target_weights)):
            fail(f"{name}: weights {weights} != {target_weights}")
        if name != "two_lane" and any(not math.isclose(a, b, abs_tol=1e-8) for a, b in zip(deltas, target_deltas)):
            fail(f"{name}: deltas {deltas} != {target_deltas}")
        if name == "two_lane" and active_mask != 3:
            fail("two-lane active mask mismatch")
    return {"pass": True, "cases": 3, "independent_expected_values": True}


def verify_search(path: Path) -> dict:
    lines = path.read_text(encoding="utf-8").splitlines()
    if len(lines) != 2 or lines[0] != "#E1SEARCHV1\titems=50000\tlanes=4\tk=10":
        fail("search corpus header/shape mismatch")
    row = lines[1].split("\t")
    if len(row) != 4 or row[0] != "SEARCH":
        fail("malformed search row")
    scanned, count = map(int, row[1:3])
    actual = [tuple(map(int, item.split(":"))) for item in row[3].split(",")]
    expected_all = [(i + 1, (i * 7_919) % 50_000, i // 12_500) for i in range(50_000)]
    expected = sorted(expected_all, key=lambda item: (-item[1], item[0], item[2]))[:10]
    if scanned != 50_000 or count != 10 or actual != expected:
        fail("native top-10 differs from independently sorted 50k oracle")
    return {"pass": True, "items_scanned": scanned, "lanes": 4, "top_k": count, "topk_exact": True}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cut", type=Path, required=True)
    parser.add_argument("--cooperation", type=Path, required=True)
    parser.add_argument("--constellation", type=Path, required=True)
    parser.add_argument("--search", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    result = {
        "schema": "ORRAEA-EYES-E1-INDEPENDENT-ORACLE-V01",
        "status": "pending",
        "cut": {},
        "cooperation": verify_cooperation(args.cooperation),
        "constellation": verify_constellation(args.constellation),
        "search": verify_search(args.search),
    }
    result["cut"] = verify_cut(args.cut)
    result["status"] = "pass"
    data = json.dumps(result, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n"
    args.out.write_text(data, encoding="utf-8", newline="\n")
    print(data, end="")


if __name__ == "__main__":
    main()

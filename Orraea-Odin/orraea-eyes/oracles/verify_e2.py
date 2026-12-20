#!/usr/bin/env python3
"""Independent clean-room checks for the deterministic E2 physical candidate."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

MASK = 0xFFFFFFFF
IV = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
      0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
CHUNK_START, CHUNK_END, PARENT, ROOT = 1, 2, 4, 8


def rotr(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & MASK


def g(v: list[int], a: int, b: int, c: int, d: int, x: int, y: int) -> None:
    v[a] = (v[a] + v[b] + x) & MASK
    v[d] = rotr(v[d] ^ v[a], 16)
    v[c] = (v[c] + v[d]) & MASK
    v[b] = rotr(v[b] ^ v[c], 12)
    v[a] = (v[a] + v[b] + y) & MASK
    v[d] = rotr(v[d] ^ v[a], 8)
    v[c] = (v[c] + v[d]) & MASK
    v[b] = rotr(v[b] ^ v[c], 7)


def compress(cv: list[int], block: list[int], counter: int, block_len: int, flags: int) -> list[int]:
    v = cv[:] + IV[:4] + [counter & MASK, (counter >> 32) & MASK, block_len, flags]
    msg = block[:]
    for round_no in range(7):
        g(v, 0, 4, 8, 12, msg[0], msg[1])
        g(v, 1, 5, 9, 13, msg[2], msg[3])
        g(v, 2, 6, 10, 14, msg[4], msg[5])
        g(v, 3, 7, 11, 15, msg[6], msg[7])
        g(v, 0, 5, 10, 15, msg[8], msg[9])
        g(v, 1, 6, 11, 12, msg[10], msg[11])
        g(v, 2, 7, 8, 13, msg[12], msg[13])
        g(v, 3, 4, 9, 14, msg[14], msg[15])
        if round_no != 6:
            msg = [msg[i] for i in PERM]
    return [(v[i] ^ v[i + 8]) & MASK for i in range(8)] + [
        (v[i + 8] ^ cv[i]) & MASK for i in range(8)
    ]


def block_words(block: bytes) -> list[int]:
    padded = block + bytes(64 - len(block))
    return [int.from_bytes(padded[i:i + 4], "little") for i in range(0, 64, 4)]


def chunk_output(chunk: bytes, counter: int) -> tuple[list[int], list[int], int, int, int]:
    blocks = [chunk[i:i + 64] for i in range(0, len(chunk), 64)] or [b""]
    cv = IV[:]
    for i, block in enumerate(blocks[:-1]):
        flags = CHUNK_START if i == 0 else 0
        cv = compress(cv, block_words(block), counter, 64, flags)[:8]
    last = blocks[-1]
    flags = CHUNK_END | (CHUNK_START if len(blocks) == 1 else 0)
    return cv, block_words(last), counter, len(last), flags


def chaining_value(output: tuple[list[int], list[int], int, int, int]) -> list[int]:
    return compress(*output)[:8]


def parent_output(left: list[int], right: list[int]) -> tuple[list[int], list[int], int, int, int]:
    return IV[:], left + right, 0, 64, PARENT


def subtree_output(chunks: list[bytes], start: int, count: int):
    if count == 1:
        return chunk_output(chunks[start], start)
    split = 1
    while split * 2 < count:
        split *= 2
    left = chaining_value(subtree_output(chunks, start, split))
    right = chaining_value(subtree_output(chunks, start + split, count - split))
    return parent_output(left, right)


def blake3(data: bytes) -> bytes:
    chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
    output = subtree_output(chunks, 0, len(chunks))
    words = compress(output[0], output[1], 0, output[3], output[4] | ROOT)
    return b"".join(word.to_bytes(4, "little") for word in words[:8])


def expected_ranges(ranges: list[tuple[int, int]], lam: int) -> list[tuple[int, int]]:
    out = [ranges[0]]
    for start, end in ranges[1:]:
        pstart, pend = out[-1]
        if start - pend <= lam:
            out[-1] = (pstart, end)
        else:
            out.append((start, end))
    return out


def brute_coalesce_cost(ranges: list[tuple[int, int]], lam: int) -> int:
    n = len(ranges)
    base = sum(end - start for start, end in ranges)
    best = None
    for mask in range(1 << max(0, n - 1)):
        merged_gap = 0
        segments = 1
        for i in range(n - 1):
            gap = ranges[i + 1][0] - ranges[i][1]
            if mask & (1 << i):
                merged_gap += gap
            else:
                segments += 1
        cost = base + merged_gap + lam * segments
        best = cost if best is None else min(best, cost)
    return int(best)


def merkle_count(leaf_count: int, selected: set[int]) -> tuple[int, int, int]:
    width = 1
    while width < leaf_count:
        width *= 2
    active = set(selected)
    valid_width = leaf_count
    siblings = rehashes = levels = 0
    while width > 1:
        levels += 1
        for node in active:
            sibling = node ^ 1
            if sibling < valid_width and sibling not in active:
                siblings += 1
        active = {node // 2 for node in active}
        rehashes += len(active)
        width //= 2
        valid_width = (valid_width + 1) // 2
    return siblings, rehashes, levels


def merkle_root(leaves: list[bytes]) -> bytes:
    width = 1
    while width < len(leaves):
        width *= 2
    level = leaves[:]
    for i in range(len(leaves), width):
        payload = bytes([ord("P"), ord("A"), ord("D"), i & 255, (i >> 8) & 255,
                         len(leaves) & 255, (len(leaves) >> 8) & 255, 0, 1])
        level.append(blake3(payload))
    while len(level) > 1:
        level = [blake3(level[i] + level[i + 1]) for i in range(0, len(level), 2)]
    return level[0]


def verify(path: Path) -> dict:
    lines = path.read_text(encoding="ascii").splitlines()
    if not lines or not lines[0].startswith("#E2PHYSICALV1\tseed=6a09e667f3bcc909\tcoalesce=1280\tmerkle=1000"):
        raise ValueError("candidate header mismatch")
    counts = {"COALESCE": 0, "B3": 0, "MROOT": 0, "MERKLE": 0, "TILE": 0, "PAIR": 0}
    for line in lines[1:]:
        fields = line.split("\t")
        kind = fields[0]
        counts[kind] += 1
        if kind == "COALESCE":
            _, case_id, lam_s, src_s, out_s, cost_s = fields
            lam = int(lam_s)
            src = [tuple(map(int, item.split(":"))) for item in src_s.split(",")]
            actual = [tuple(map(int, item.split(":"))) for item in out_s.split(",")]
            expected = expected_ranges(src, lam)
            if actual != expected:
                raise ValueError(f"coalesced ranges differ at case {case_id}")
            objective = sum(b - a for a, b in actual) + lam * len(actual)
            optimum = brute_coalesce_cost(src, lam)
            if int(cost_s) != objective or objective != optimum:
                raise ValueError(f"coalescing objective differs at case {case_id}")
        elif kind == "B3":
            _, length_s, digest = fields
            length = int(length_s)
            data = bytes((i * 37 + 11) % 256 for i in range(length))
            if blake3(data).hex() != digest:
                raise ValueError(f"BLAKE3 mismatch at length {length}")
        elif kind == "MROOT":
            _, count_s, root_hex = fields
            count = int(count_s)
            leaves = [blake3(bytes([i & 255, (i >> 8) & 255, count, 0xA5])) for i in range(count)]
            if merkle_root(leaves).hex() != root_hex:
                raise ValueError(f"Merkle root mismatch at {count} leaves")
        elif kind == "MERKLE":
            _, case_s, count_s, selected_s, siblings_s, rehash_s, levels_s = fields
            selected = {int(item) for item in selected_s.split(",") if item}
            if not selected:
                raise ValueError(f"empty multiproof selection at case {case_s}")
            actual = tuple(map(int, (siblings_s, rehash_s, levels_s)))
            if merkle_count(int(count_s), selected) != actual:
                raise ValueError(f"multiproof count mismatch at case {case_s}")
        elif kind == "TILE":
            _, shape_s, pages_s = fields
            shape = int(shape_s)
            expected = 1 if shape == 4 else 4
            if int(pages_s) != expected:
                raise ValueError(f"tile page count mismatch for structural tile {shape}")
        elif kind == "PAIR":
            _, left_s, right_s = fields
            left = [tuple(map(int, item.split(":"))) for item in left_s.split(",")]
            right = [tuple(map(int, item.split(":"))) for item in right_s.split(",")]
            def marginals(points):
                first = [sum(x == i for x, _ in points) for i in range(4)]
                second = [sum(y == i for _, y in points) for i in range(4)]
                joint = [[sum(x == i and y == j for x, y in points) for j in range(4)] for i in range(4)]
                return first, second, joint
            lm, rm = marginals(left), marginals(right)
            if lm[0] != rm[0] or lm[1] != rm[1] or lm[2] == rm[2]:
                raise ValueError("pairwise-marginal insufficiency fixture is malformed")
        else:
            raise ValueError(f"unknown candidate record {kind}")
    expected_counts = {"COALESCE": 1280, "B3": 6, "MROOT": 5, "MERKLE": 1000, "TILE": 3, "PAIR": 1}
    if counts != expected_counts:
        raise ValueError(f"record counts differ: {counts}")
    return {"status": "pass", "records": counts, "blake3_vectors": 6,
            "coalescing_exact_oracle_cases": 1280, "multiproof_cases": 1000,
            "merkle_root_cases": 5, "tile_shape_cases": 3,
            "pairwise_marginal_control_cases": 1}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--candidate", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    result = verify(args.candidate)
    args.out.write_text(json.dumps(result, sort_keys=True, separators=(",", ":")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

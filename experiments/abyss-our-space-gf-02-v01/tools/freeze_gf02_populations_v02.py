from __future__ import annotations

import hashlib
import json
import os
import shutil
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "gf02" / "populations-v02"
MANIFEST = ROOT / "results" / "gf02" / "POPULATION-MANIFEST-GF02-V02.json"
MAGIC = b"ABYSSF02"
VERSION = 1
HEADER = struct.Struct("<8sIIQQIIHH20s")
EDGE = struct.Struct("<IIIHH")
MAX_FIXTURE_BYTES = 512 * 1024 * 1024
MIN_FREE_BYTES = 20 * 1024 * 1024 * 1024
SCALES = (128, 1024, 4096, 16384)
ROLE_CODE = {"DEV": 4, "SELECT": 5, "STRESS": 6}
SHAPE_CODE = {
    "balanced_tree": 1, "chain": 2, "star": 3, "imbalanced_tree": 4,
    "sparse_dag": 5, "endpoint_head": 6, "endpoint_tail": 7,
    "matching_residual": 8, "interval_low": 9, "interval_high": 10,
    "narrow_dag": 11, "dense_bipartite": 12, "cycle_control": 13,
    "typed_bridge": 14, "weighted_tree": 15, "zero_weight_tree": 16,
}
TREE_SHAPES = ("balanced_tree", "chain", "star", "imbalanced_tree")
BASE_SEED = 0xAB155D1E20261211


class SplitMix64:
    def __init__(self, seed: int):
        self.state = seed & 0xFFFFFFFFFFFFFFFF

    def next(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
        return z ^ (z >> 31)


def parent_edges(n: int, shape: str) -> list[tuple[int, int, int, int]]:
    out = []
    for v in range(1, n):
        if shape == "chain":
            p = v - 1
        elif shape == "star":
            p = 0
        elif shape == "imbalanced_tree":
            p = max(0, v - (1 + ((v.bit_length() + v % 5) % 7)))
        else:
            p = (v - 1) // 2
        weight = 1 + ((v * 17 + n) % 31)
        if shape == "zero_weight_tree" and v == n // 2:
            weight = 0
        out.append((p, v, 1, weight))
    return out


def preorder(n: int, tree: list[tuple[int, int, int, int]]) -> tuple[list[int], list[int]]:
    children = [[] for _ in range(n)]
    for u, v, _, _ in tree:
        children[u].append(v)
    order = []
    tin = [0] * n
    stack = [(0, 0)]
    while stack:
        node, phase = stack.pop()
        if phase == 0:
            tin[node] = len(order)
            order.append(node)
            stack.append((node, 1))
            for child in reversed(children[node]):
                stack.append((child, 0))
    return order, tin


def forest_subtree(n: int, tree: list[tuple[int, int, int, int]]) -> tuple[list[int], list[int], list[int]]:
    children = [[] for _ in range(n)]
    for u, v, _, _ in tree:
        children[u].append(v)
    tin = [0] * n
    tout = [0] * n
    order = []
    stack = [(0, False)]
    while stack:
        node, leaving = stack.pop()
        if leaving:
            tout[node] = len(order)
            continue
        tin[node] = len(order)
        order.append(node)
        stack.append((node, True))
        for child in reversed(children[node]):
            stack.append((child, False))
    return order, tin, tout


def is_descendant(x: int, y: int, tin: list[int], tout: list[int]) -> bool:
    return tin[x] <= tin[y] < tout[x]


def edge_rows(shape: str, n: int, seed: int):
    if shape in TREE_SHAPES or shape in ("weighted_tree", "zero_weight_tree"):
        return parent_edges(n, shape)
    if shape == "dense_bipartite":
        left = n // 2
        count = left * (n - left)
        def dense():
            for u in range(left):
                for v in range(left, n):
                    yield (u, v, 1, 1)
        return count, dense
    if shape == "cycle_control":
        rows = [(u, u + 1, 1, 1) for u in range(n - 1)]
        rows.append((n - 1, 0, 1, 1))
        return rows
    if shape == "typed_bridge":
        rows = [(0, 1, 1, 1), (1, 2, 2, 1), (2, 3, 1, 1)]
        rows.extend((i, i + 1, 1, 1) for i in range(4, min(n - 1, 12)))
        return rows
    base = parent_edges(n, "balanced_tree")
    rows = list(base)
    existing = {(u, v) for u, v, _, _ in rows}
    if shape == "sparse_dag":
        rng = SplitMix64(seed)
        target = min(5 * n, n * (n - 1) // 4)
        attempts = 0
        while len(rows) - len(base) < target and attempts < target * 20:
            attempts += 1
            u = rng.next() % n
            if u + 1 >= n:
                continue
            v = u + 1 + rng.next() % (n - u - 1)
            if (u, v) not in existing:
                rows.append((u, v, 1, 1))
                existing.add((u, v))
        return rows
    tree_order, tin, tout = forest_subtree(n, base)
    by_tin = [0] * n
    for node in range(n):
        by_tin[tin[node]] = node
    if shape in ("endpoint_head", "endpoint_tail"):
        take = min(256, max(8, n // 4))
        if shape == "endpoint_head":
            head = n - 1
            tails = [u for u in range(head) if not is_descendant(u, head, tin, tout)]
            for u in tails[:take]:
                if (u, head) not in existing:
                    rows.append((u, head, 1, 1))
        else:
            tail = max(1, n // 4)
            heads = [v for v in range(tail + 1, n) if not is_descendant(tail, v, tin, tout)]
            for v in heads[:take]:
                if (tail, v) not in existing:
                    rows.append((tail, v, 1, 1))
        return rows
    if shape == "matching_residual":
        leaves = [node for node in tree_order if not any(is_descendant(node, v, tin, tout) for v in range(n) if v != node)]
        half = len(leaves) // 2
        for u, v in zip(leaves[:half], leaves[half:]):
            if u < v and (u, v) not in existing:
                rows.append((u, v, 1, 1))
        return rows
    if shape in ("interval_low", "interval_high"):
        left_root, right_root = 1, 2
        right_leaves = [v for v in tree_order if v != right_root and is_descendant(right_root, v, tin, tout)
                        and not any(is_descendant(v, c, tin, tout) for c in range(n) if c != v)]
        right_leaves.sort(key=lambda v: tin[v])
        count = min(128, max(4, n // 8))
        if shape == "interval_low":
            start = max(0, (len(right_leaves) - count) // 2)
            targets = right_leaves[start:start + count]
        else:
            step = max(1, len(right_leaves) // count)
            targets = right_leaves[::step][:count]
        for v in targets:
            if left_root < v and (left_root, v) not in existing:
                rows.append((left_root, v, 1, 1))
        return rows
    if shape == "narrow_dag":
        p = min(4, max(2, n // 32))
        positions = (n + p - 1) // p
        node = lambda pos, chain: pos * p + chain
        for c in range(p):
            for pos in range(positions - 1):
                u, v = node(pos, c), node(pos + 1, c)
                if v < n and (u, v) not in existing:
                    rows.append((u, v, 1, 1))
                    existing.add((u, v))
        for c in range(p - 1):
            for pos in range(positions - 1):
                u, v = node(pos, c), node(pos + 1, c + 1)
                if v < n and (u, v) not in existing:
                    rows.append((u, v, 1, 1))
                    existing.add((u, v))
        return rows
    raise ValueError(f"unknown shape: {shape}")


def cases():
    out = []
    for role, role_code in ROLE_CODE.items():
        for shape in TREE_SHAPES:
            for n in SCALES:
                out.append((role, shape, n))
        if role == "DEV":
            plan = {
                "sparse_dag": (128, 1024), "endpoint_head": (128, 1024),
                "endpoint_tail": (128, 1024), "matching_residual": (128, 1024),
                "interval_low": (128, 1024), "interval_high": (128, 1024),
                "narrow_dag": (128, 1024, 4096, 16384), "dense_bipartite": (128, 512),
                "cycle_control": (128,), "typed_bridge": (128,),
                "weighted_tree": (128, 1024), "zero_weight_tree": (128,),
            }
        elif role == "SELECT":
            plan = {
                "sparse_dag": (1024, 4096), "endpoint_head": (1024, 4096),
                "endpoint_tail": (1024, 4096), "matching_residual": (1024,),
                "interval_low": (1024, 4096), "interval_high": (1024, 4096),
                "narrow_dag": (1024, 4096), "dense_bipartite": (512, 1024),
                "cycle_control": (128,), "typed_bridge": (128,),
                "weighted_tree": (1024,), "zero_weight_tree": (128,),
            }
        else:
            plan = {
                "sparse_dag": (4096, 16384), "endpoint_head": (4096,),
                "endpoint_tail": (4096,), "matching_residual": (4096,),
                "interval_low": (4096,), "interval_high": (4096,),
                "narrow_dag": (4096, 16384), "dense_bipartite": (1024, 4096),
                "cycle_control": (1024,), "typed_bridge": (128,),
                "weighted_tree": (4096,), "zero_weight_tree": (128,),
            }
        for shape, sizes in plan.items():
            for n in sizes:
                out.append((role, shape, n))
    return out


def write_case(role: str, shape: str, n: int, seed: int) -> dict:
    rows = edge_rows(shape, n, seed)
    if isinstance(rows, tuple):
        edge_count, make_rows = rows
        iterator = make_rows()
    else:
        iterator = rows
        edge_count = len(rows)
    metadata = (
        f"role={role}\nshape={shape}\nvertices={n}\nedges={edge_count}\n"
        f"seed={seed}\nidentity_base={(ROLE_CODE[role] << 48) | (SHAPE_CODE[shape] << 32) | (n << 8)}\n"
        "source_class=generated_synthetic_control\n"
    ).encode("utf-8")
    edge_offset = (HEADER.size + len(metadata) + 63) & ~63
    byte_count = edge_offset + edge_count * EDGE.size
    if byte_count > MAX_FIXTURE_BYTES:
        raise MemoryError(f"fixture {role}/{shape}/{n} projects to {byte_count} bytes")
    relative = Path(role) / f"{shape}-n{n}.abg"
    path = OUT / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    if path.exists() or tmp.exists():
        raise FileExistsError(f"refusing to overwrite frozen fixture: {path}")
    header = HEADER.pack(MAGIC, VERSION, n, edge_count, seed, len(metadata), edge_offset,
                         ROLE_CODE[role], SHAPE_CODE[shape], b"\0" * 20)
    digest = hashlib.sha256()
    with tmp.open("xb") as f:
        for part in (header, metadata, b"\0" * (edge_offset - HEADER.size - len(metadata))):
            f.write(part)
            digest.update(part)
        actual = 0
        for i, (src, dst, relation, weight) in enumerate(iterator):
            if not (0 <= src < n and 0 <= dst < n and 0 <= relation <= 65535 and 0 <= weight <= 65535):
                raise ValueError(f"invalid edge record {(src, dst, relation, weight)}")
            record = EDGE.pack(src, dst, i + 1, relation, weight)
            f.write(record)
            digest.update(record)
            actual += 1
        if actual != edge_count:
            raise ValueError(f"edge generator declared {edge_count}, emitted {actual}")
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)
    return {
        "role": role, "shape": shape, "vertices": n, "edges": edge_count,
        "seed": seed, "identity_base": (ROLE_CODE[role] << 48) | (SHAPE_CODE[shape] << 32) | (n << 8),
        "file": str(Path("data/gf02/populations-v02") / relative).replace("\\", "/"),
        "bytes": byte_count, "sha256": digest.hexdigest(),
        "relation_types": sorted({row[2] for row in rows}) if not isinstance(rows, tuple) else [1],
    }


def main() -> int:
    if MANIFEST.exists():
        raise FileExistsError(f"refusing to overwrite frozen population manifest: {MANIFEST}")
    if OUT.exists() and any(OUT.rglob("*.abg")):
        raise FileExistsError(f"fixture files already exist without a new manifest: {OUT}")
    if shutil.disk_usage(ROOT.drive or ROOT.anchor).free < MIN_FREE_BYTES:
        raise OSError("disk admission failed: less than 20 GiB free on workspace volume")
    OUT.mkdir(parents=True, exist_ok=True)
    rows = []
    skipped = []
    for role, shape, n in cases():
        if shape == "dense_bipartite" and n == 16384:
            projected = ((n // 2) * (n - n // 2) * EDGE.size)
            skipped.append({"role": role, "shape": shape, "vertices": n,
                            "projected_edge_bytes": projected,
                            "reason": "input fixture exceeds the 512 MiB per-file ceiling"})
            continue
        seed = BASE_SEED ^ (ROLE_CODE[role] << 40) ^ (SHAPE_CODE[shape] << 24) ^ n
        rows.append(write_case(role, shape, n, seed))
    bases = [row["identity_base"] for row in rows]
    if len(bases) != len(set(bases)):
        raise AssertionError("synthetic identity bases collided")
    total = sum(row["bytes"] for row in rows)
    if total > MAX_FIXTURE_BYTES:
        raise MemoryError(f"fixture bundle is {total} bytes; exceeds 512 MiB")
    manifest = {
        "schema": "abyss.gf02.population-manifest.v1",
        "campaign": "abyss-our-space-gf-02-v01",
        "frozen_before_replay_candidate_evaluation": True,
        "generator": "tools/freeze_gf02_populations_v02.py",
        "generator_method": "Python standard library; new fixed SplitMix64 seeds and disjoint V02 identity role codes; deterministic graph families",
        "correction": "V01 zero_weight_tree was routed through the balanced-tree weight branch and contained no zero-weight edge; V02 emits a zero-weight edge and preserves V01 byte-for-byte.",
        "supersedes_for_evaluation": "results/gf02/POPULATION-MANIFEST-GF02-V01.json",
        "binary_format": {"magic_hex": MAGIC.hex(), "version": VERSION,
                          "header_bytes": HEADER.size, "edge_record_bytes": EDGE.size,
                          "edge_layout": "src:u32le,dst:u32le,synthetic_source:u32le,relation:u16le,weight:u16le",
                          "per_file_limit_bytes": MAX_FIXTURE_BYTES},
        "scales": list(SCALES),
        "roles": ["DEV", "SELECT", "STRESS"],
        "role_use": {"DEV": "construction and development only", "SELECT": "held frozen until candidate policies are fixed",
                     "STRESS": "adversarial/resource stress after policies are fixed"},
        "fixtures": rows,
        "skipped_cases": skipped,
        "fixture_count": len(rows),
        "total_bytes": total,
        "identity_partition_check": "pass",
        "archive_census": "not represented; synthetic controls only",
    }
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    tmp = MANIFEST.with_suffix(".tmp")
    with tmp.open("x", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, MANIFEST)
    print(json.dumps({"fixture_count": len(rows), "bytes": total, "manifest": str(MANIFEST),
                      "skipped_cases": len(skipped)}, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Freeze deterministic, integer-grid GF-04 populations before candidate runs."""
from __future__ import annotations

import hashlib
import json
import random
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "gf04-frozen"
FROZEN = (
    ("DEV", 128, 32, 8, 0x0400),
    ("SELECT", 1024, 64, 8, 0x0401),
    ("STRESS", 16384, 64, 4, 0x0402),
    ("SCALE-4096", 4096, 64, 8, 0x0403),
)
FAMILIES = (
    "isotropic", "lowrank", "shifted_energy", "shared_center",
    "ties_duplicates", "zero_query", "heterogeneous_residual",
)
HEADER_BYTES = 64
VALUE_LIMIT = 4095


def bounded(value: int) -> int:
    return max(-VALUE_LIMIT, min(VALUE_LIMIT, value))


def vector(rng: random.Random, dimension: int, radius: int) -> list[int]:
    return [rng.randint(-radius, radius) for _ in range(dimension)]


def make_candidates(rng: random.Random, n: int, d: int, family: str) -> list[list[int]]:
    if family == "isotropic":
        return [vector(rng, d, 32) for _ in range(n)]
    if family == "lowrank":
        rank = min(4, d)
        basis = [vector(rng, d, 3) for _ in range(rank)]
        rows = []
        for _ in range(n):
            weights = [rng.randint(-12, 12) for _ in range(rank)]
            rows.append([bounded(sum(weights[k] * basis[k][j] for k in range(rank))) for j in range(d)])
        return rows
    if family == "shifted_energy":
        rows = [vector(rng, d, 24) for _ in range(n)]
        cut = max(1, d // 4)
        for row in rows:
            for j in range(cut, d):
                row[j] = bounded(row[j] * 5)
        return rows
    if family == "shared_center":
        groups = max(1, (n + 7) // 8)
        centers = [vector(rng, d, 24) for _ in range(groups)]
        return [
            [bounded(x + e) for x, e in zip(centers[i // 8], vector(rng, d, 2))]
            for i in range(n)
        ]
    if family == "ties_duplicates":
        prototypes = [vector(rng, d, 12) for _ in range(max(1, n // 16))]
        return [prototypes[(i // 2) % len(prototypes)] for i in range(n)]
    if family == "zero_query":
        return [vector(rng, d, 32) for _ in range(n)]
    if family == "heterogeneous_residual":
        base = vector(rng, d, 12)
        return [
            [bounded(x + e) for x, e in zip(base, vector(rng, d, 1 if i % 3 else 18))]
            for i in range(n)
        ]
    raise ValueError(family)


def make_queries(rng: random.Random, qn: int, d: int, family: str) -> list[list[int]]:
    rows = [vector(rng, d, 32) for _ in range(qn)]
    if family == "shifted_energy":
        cut = max(1, d // 4)
        for row in rows:
            for j in range(cut):
                row[j] = 0
            for j in range(cut, d):
                row[j] = bounded(row[j] * 5)
    if family == "zero_query":
        rows[0] = [0] * d
    return rows


def encode(role_index: int, family_index: int, n: int, d: int, qn: int, seed: int,
           candidates: list[list[int]], queries: list[list[int]]) -> bytes:
    first_line = (f"AG4|1|R{role_index}|F{family_index}|N{n}|D{d}|Q{qn}|S{seed}\n").encode("ascii")
    if len(first_line) > HEADER_BYTES:
        raise ValueError("header overflow")
    header = first_line + b" " * (HEADER_BYTES - len(first_line))
    payload = bytearray()
    for row in candidates:
        payload.extend(struct.pack(f"<{d}i", *row))
    for row in queries:
        payload.extend(struct.pack(f"<{d}i", *row))
    return header + payload


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    entries = []
    for role, n, d, qn, role_seed in FROZEN:
        for family_index, family in enumerate(FAMILIES):
            seed = role_seed * 100 + family_index
            rng = random.Random(seed)
            candidates = make_candidates(rng, n, d, family)
            queries = make_queries(rng, qn, d, family)
            content = encode(FROZEN.index((role, n, d, qn, role_seed)), family_index,
                             n, d, qn, seed, candidates, queries)
            name = f"{role.lower()}-{family}.abg4"
            target = OUT / name
            if target.exists():
                if target.read_bytes() != content:
                    raise SystemExit(f"Frozen identity conflict; refusing overwrite: {target}")
            else:
                target.write_bytes(content)
            target.chmod(0o444)
            entries.append({
                "role": role, "family": family, "generation": f"gf04-{role.lower()}-{family}-v1",
                "seed": seed, "objects": n, "dimensions": d, "queries": qn,
                "format": "ABYSSGF04-v1; 64-byte ASCII header; little-endian signed i32 Q-grid payload",
                "coordinate_scale": "2^-12", "coordinate_range": [-VALUE_LIMIT, VALUE_LIMIT],
                "path": str(target.relative_to(ROOT)).replace("\\", "/"),
                "bytes": len(content), "sha256": sha256(content),
                "candidate_ids": [0, n - 1], "coverage": "contiguous IDs 0..n-1",
            })
    manifest = {
        "schema": "abyss.gf04.population-manifest.v1",
        "freeze_order": "DEV, SELECT and STRESS identities fixed before candidate implementation runs",
        "candidate_selection_used": False,
        "created_utc_date": "2026-12-12",
        "families": list(FAMILIES), "roles": [x[0] for x in FROZEN],
        "entries": entries,
    }
    target = ROOT / "POPULATION-MANIFEST-GF04-V01.json"
    target.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"entries": len(entries), "objects": sum(e["objects"] for e in entries),
                      "bytes": sum(e["bytes"] for e in entries), "manifest": str(target)}, indent=2))


if __name__ == "__main__":
    main()

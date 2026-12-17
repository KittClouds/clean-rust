from __future__ import annotations
import hashlib
import json
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SYMBOLIC_SEED = 20261217
GEOMETRIC_SEED = 20261218


def seeded_rng(label: str) -> random.Random:
    value = int.from_bytes(hashlib.sha256(label.encode()).digest()[:8], "big")
    return random.Random(value)


def row(rng: random.Random, block: int | None = None) -> list[int]:
    if block is None:
        return [rng.randrange(3) for _ in range(3)]
    return [rng.randrange(3) if j < block else 0 for j in range(3)]


def reference_symbolic_models() -> list[dict]:
    rng = random.Random(20261214)
    models = []
    for block in range(4):
        for rep in range(16):
            task = row(rng, block)
            operations = []
            for _ in range(2):
                matrix = [[rng.randrange(3) if i >= block or j < block else 0 for j in range(3)] for i in range(3)]
                operations.append({"matrix": matrix, "offset": [rng.randrange(3) for _ in range(3)], "receipt": row(rng, block)})
            models.append({"id": f"research-block-{block}-rep-{rep:02d}", "stratum": f"research-block-{block}",
                           "task": task, "operations": operations})
    return models


def fresh_symbolic_models() -> list[dict]:
    models = []
    for i in range(32):
        rng = seeded_rng(f"CHIASMA-BCI01-SYMBOLIC-FRESH-{SYMBOLIC_SEED}-{i}")
        if i < 8:
            matrices = [ [[0,0,0],[0,0,0],[0,0,0]], [[1,0,0],[0,0,0],[0,0,0]] ]
            stratum = "singular-structured"
        elif i < 16:
            matrices = [ [[1,0,0],[0,1,0],[0,0,0]], [[1,1,0],[0,1,0],[0,0,0]] ]
            stratum = "rank-changing-structured"
        else:
            matrices = []
            for j in range(2):
                m = [[rng.randrange(3) for _ in range(3)] for _ in range(3)]
                if i % 3 == 0:
                    m[2] = [0, 0, 0]
                matrices.append(m)
            stratum = "random-affine"
        operations = [{"matrix": matrices[j], "offset": [rng.randrange(3) for _ in range(3)],
                       "receipt": [rng.randrange(3) for _ in range(3)]} for j in range(2)]
        models.append({"id": f"symbolic-fresh-{i:02d}", "stratum": stratum,
                       "task": [rng.randrange(3) for _ in range(3)], "operations": operations})
    return models


def geo_case(i: int, rank: int) -> dict:
    rng = seeded_rng(f"CHIASMA-BCI01-GEOMETRIC-FRESH-{GEOMETRIC_SEED}-{i}")
    def vec() -> list[int]:
        return [rng.randint(-3, 3) for _ in range(2)]
    if rank == 0:
        matrix = [[0, 0], [0, 0]]
    elif rank == 1:
        a, b = vec(), vec()
        while not any(a): a = vec()
        while not any(b): b = vec()
        matrix = [[a[x] * b[y] for y in range(2)] for x in range(2)]
    else:
        matrix = [[0,0],[0,0]]
        while matrix[0][0] * matrix[1][1] - matrix[0][1] * matrix[1][0] == 0:
            matrix = [vec(), vec()]
    d = vec()
    receipt = [*vec(), rng.randint(-6, 6)]
    direction = vec()
    components = []
    for _ in range(1 + rng.randrange(3)):
        constraints = [[1,0,1],[-1,0,1],[0,1,1],[0,-1,1]]
        constraints += [[*vec(), rng.randint(-4, 5)] for _ in range(rng.randrange(4))]
        components.append({"constraints": constraints})

    # Frozen adverse and degeneracy controls; every matrix-rank stratum gets named edge cases.
    if i == 0:
        components = [{"constraints": [[1,0,1],[-1,0,1],[0,1,1],[0,-1,1],[1,0,-2],[-1,0,-2]]}]
        receipt = [0, 0, 8]
    elif i == 1:
        components = [{"constraints": [[1,0,1],[-1,0,1],[0,1,0],[0,-1,0]]}]
        receipt = [0, 0, 8]
    elif i == 2:
        components = [{"constraints": [[1,0,0],[-1,0,0],[0,1,0],[0,-1,0]]}]
        receipt = [0, 0, 8]
    elif i == 3:
        components = [
            {"constraints": [[1,0,1],[-1,0,1],[0,1,1],[0,-1,1],[1,0,-1]]},
            {"constraints": [[1,0,1],[-1,0,1],[0,1,1],[0,-1,1],[-1,0,-1]]},
        ]
        receipt = [0, 0, 10]
    elif i == 4:
        direction = [0, 0]
        components = [{"constraints": [[1,0,0],[-1,0,0],[0,1,0],[0,-1,0]]}]
        receipt = [0, 0, 8]
    elif i == 5:
        components = [
            {"constraints": [[1,0,1],[-1,0,1],[0,1,1],[0,-1,1],[1,0,-2],[-1,0,-2]]},
            {"constraints": [[1,0,0],[-1,0,0],[0,1,0],[0,-1,0]]},
        ]
        receipt = [0, 0, 8]
    return {"id": f"geometric-rank-{rank}-{i:03d}", "map_rank": rank, "matrix": matrix, "offset": d,
            "post_receipt": receipt, "direction": direction, "components": components}


def write_frozen(path: Path, obj: dict) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    encoded = (json.dumps(obj, indent=2, sort_keys=True) + "\n").encode()
    with path.open("xb") as stream:
        stream.write(encoded)
    return hashlib.sha256(encoded).hexdigest()


def main() -> None:
    reference = {"schema": "CHIASMA-BCI01-SYMBOLIC-REFERENCE-POPULATION-V01", "seed_root": 20261214,
                 "generation": "recovered from the unchanged alternative-body source generator; fixture export only",
                 "models": reference_symbolic_models()}
    fresh_symbolic = {"schema": "CHIASMA-BCI01-SYMBOLIC-FRESH-POPULATION-V01", "seed_root": SYMBOLIC_SEED,
                      "generation": "per-model SHA256-derived seeds; frozen before native candidate evaluation",
                      "models": fresh_symbolic_models()}
    geometric_models = [geo_case(i, i // 64) for i in range(192)]
    fresh_geometric = {"schema": "CHIASMA-BCI01-GEOMETRIC-FRESH-POPULATION-V01", "seed_root": GEOMETRIC_SEED,
                       "generation": "per-case SHA256-derived seeds; 64 cases per declared map rank; frozen before candidate evaluation",
                       "models": geometric_models}
    assert len(reference["models"]) == 64 and len(fresh_symbolic["models"]) == 32
    assert len(fresh_geometric["models"]) == 192
    assert [sum(x["map_rank"] == rank for x in geometric_models) for rank in range(3)] == [64,64,64]
    rows = []
    for name, obj in (("FROZEN-SYMBOLIC-REFERENCE-POPULATION-V01.json", reference),
                      ("FROZEN-SYMBOLIC-FRESH-POPULATION-V01.json", fresh_symbolic),
                      ("FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json", fresh_geometric)):
        path = ROOT / "data" / name
        digest = write_frozen(path, obj)
        rows.append({"path": f"data/{name}", "models": len(obj["models"]), "sha256": digest, "bytes": path.stat().st_size})
    manifest = {"schema": "CHIASMA-BCI01-STAGE-CD-FROZEN-POPULATION-MANIFEST-V01", "candidate_evaluation_started": False,
                "symbolic_reference": rows[0], "symbolic_fresh": rows[1], "geometric_fresh": rows[2],
                "geometric_controls": ["globally empty", "line", "point", "disconnected union", "zero-direction tie", "empty component in nonempty union"]}
    manifest_path = ROOT / "results" / "STAGE-CD-FROZEN-POPULATION-MANIFEST-V01.json"
    write_frozen(manifest_path, manifest)
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()

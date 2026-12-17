import hashlib
import json
import pathlib
import random

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "gf05r-populations"
INHERITED = ROOT / "data" / "gf05-v03-ranking"
OUT.mkdir(parents=True, exist_ok=True)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def aligned(query, magnitude):
    return [0 if q == 0 else (magnitude if q > 0 else -magnitude) for q in query]


def fresh_population(role, n, seed):
    rng = random.Random(seed)
    dimension = 64
    query = [rng.randint(-32, 32) for _ in range(dimension)]
    if not any(query):
        query[0] = 1
    vectors = [
        [rng.randint(-32, 32) for _ in range(dimension)] for _ in range(n)
    ]
    inactive = 24
    active_n = n - inactive
    actions = []
    step = 0
    for cycle in range(2):
        first = active_n + cycle * 12
        for offset, magnitude in enumerate(range(32, 20, -1)):
            candidate_id = first + offset
            vector = aligned(query, magnitude)
            vectors[candidate_id] = vector
            actions.append(
                {
                    "kind": "insert",
                    "step": step,
                    "candidate_id": candidate_id,
                    "vector": vector,
                    "complete": True,
                }
            )
            step += 1
        for offset in range(11):
            actions.append(
                {
                    "kind": "delete",
                    "step": step,
                    "candidate_id": first + offset,
                    "complete": True,
                }
            )
            step += 1
    for _ in range(16):
        candidate_id = rng.randrange(active_n)
        vector = [rng.randint(-32, 32) for _ in range(dimension)]
        actions.append(
            {
                "kind": "update",
                "step": step,
                "candidate_id": candidate_id,
                "vector": vector,
                "complete": True,
            }
        )
        step += 1
    return {
        "schema": "gf05r.ranking.fixture.v1",
        "role": role,
        "seed": seed,
        "dimension": dimension,
        "candidate_vectors": vectors,
        "initial_active": list(range(active_n)),
        "query": query,
        "topk": 10,
        "reserve": 24,
        "actions": actions,
    }


def burst_control():
    actions = []
    for step, (kind, candidate_id, vector) in enumerate(
        [
            ("insert", 3, [13]),
            ("insert", 4, [12]),
            ("insert", 5, [11]),
            ("delete", 3, None),
            ("delete", 4, None),
        ]
    ):
        item = {"kind": kind, "step": step, "candidate_id": candidate_id, "complete": True}
        if vector is not None:
            item["vector"] = vector
        actions.append(item)
    return {
        "schema": "gf05r.ranking.fixture.v1",
        "role": "CONTROL-BURST-DELETE",
        "seed": 0xA0050003,
        "dimension": 1,
        "candidate_vectors": [[10], [9], [8], [13], [12], [11]],
        "initial_active": [0, 1, 2],
        "query": [1],
        "topk": 2,
        "reserve": 1,
        "actions": actions,
    }


population_specs = [("DEV", 128, 0x05A200), ("SELECT", 1024, 0x05A201), ("STRESS", 16384, 0x05A202)]
entries = []
for role, n, seed in population_specs:
    path = OUT / f"ranking-{role.lower()}.json"
    payload = json.dumps(fresh_population(role, n, seed), separators=(",", ":"), ensure_ascii=True) + "\n"
    path.write_text(payload, encoding="utf-8", newline="")
    entries.append(
        {
            "role": role,
            "file": path.relative_to(ROOT).as_posix(),
            "sha256": sha(path),
            "bytes": path.stat().st_size,
            "candidate_universe": n,
            "initial_active": n - 24,
            "dimension": 64,
            "topk": 10,
            "reserve": 24,
            "actions": 64,
            "seed": seed,
        }
    )

micro = OUT / "ranking-burst-deletion-control.json"
micro.write_text(json.dumps(burst_control(), separators=(",", ":")) + "\n", encoding="utf-8", newline="")
entries.append(
    {
        "role": "CONTROL-BURST-DELETE",
        "file": micro.relative_to(ROOT).as_posix(),
        "sha256": sha(micro),
        "bytes": micro.stat().st_size,
        "candidate_universe": 6,
        "initial_active": 3,
        "dimension": 1,
        "topk": 2,
        "reserve": 1,
        "actions": 5,
        "seed": 0xA0050003,
    }
)

manifest = {
    "schema": "gf05r.population-manifest.v1",
    "freeze_id": "gf05r-fresh-populations-v01",
    "frozen_date": "2026-12-12",
    "selection_tuning_allowed": False,
    "generator": "scripts/freeze_populations.py",
    "generator_sha256": sha(pathlib.Path(__file__).resolve()),
    "populations": entries,
    "capacity_sweep": "k, k+8, k+reserve, min(n,64), min(n,256), min(n,4096), deduplicated",
    "mutation_schedule": "two complete 12-object high-score insertions, each followed by deletion of the first 11 inserted identities; then 16 seeded updates",
    "guards": {"max_candidates": 16384, "max_dimension": 128, "max_actions": 256, "max_fixture_bytes": 67108864},
    "inherited_v03_regression_inputs": [
        {"file": f"data/gf05-v03-ranking/ranking-{role.lower()}.json", "sha256": sha(INHERITED / f"ranking-{role.lower()}.json")}
        for role in ("DEV", "SELECT", "STRESS")
    ],
}
manifest_path = OUT / "POPULATION-MANIFEST-GF05R-V01.json"
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="")

source_files = [
    ROOT / "reports" / "GF05R-CHARTER-V01.md",
    ROOT / "contracts" / "GF05R-RANKING-CONTRACT-V01.md",
    ROOT / "sources" / "orraenix-agora" / "SOURCE-PINS-V01.json",
    pathlib.Path(__file__).resolve(),
]
source_manifest = {
    "schema": "gf05r.source-manifest.v1",
    "run_id": "gf05r-continuity-reckoning-v01-a001",
    "freeze_manifest": {
        "file": manifest_path.relative_to(ROOT).as_posix(),
        "sha256": sha(manifest_path),
    },
    "pinned_sources": [
        {"file": str(p.relative_to(ROOT)).replace("\\", "/"), "sha256": sha(p)}
        for p in source_files
    ],
    "inherited_workspace": "synthetic GF-05 A005 source and results copied into sources/gf05-v01 and results/inherited-gf05-a005",
    "modification_note": "Only this GF-05R copy contains the six named process-exit injection hooks, gated behind gf05r-fault-injection. Original GF-05 source remains untouched.",
}
source_path = ROOT / "SOURCE-MANIFEST-GF05R-V01.json"
source_path.write_text(json.dumps(source_manifest, indent=2) + "\n", encoding="utf-8", newline="")
print(json.dumps({"population_manifest": str(manifest_path), "source_manifest": str(source_path), "populations": entries}, indent=2))

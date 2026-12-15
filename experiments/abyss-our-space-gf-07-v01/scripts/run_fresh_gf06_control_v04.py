#!/usr/bin/env python3
"""Freeze, run, and independently verify tiny fresh GF-06 native controls."""
from __future__ import annotations

import hashlib
import json
import os
import pathlib
import struct
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
GF06 = ROOT.parent / "abyss-our-space-gf-06-v01"
CONTROL = ROOT / "sources" / "fresh-gf06-control-v04"
FIXTURE_ROOT = ROOT / "results" / "gf07-fresh-gf06-control-v01"
TARGET = pathlib.Path(r"D:\abyss-gf07-target-20261212\gf06")
SEED = 0xA6B75520261212
HEADER = struct.Struct("<8s7I")
NODE = struct.Struct("<Q32hBB6x")
EDGE = struct.Struct("<IIHHI")
CONSUMER = struct.Struct("<II32h4B")


class SplitMix64:
    def __init__(self, seed: int):
        self.state = seed & ((1 << 64) - 1)

    def next(self) -> int:
        self.state = (self.state + 0x9E3779B97F4A7C15) & ((1 << 64) - 1)
        value = self.state
        value = ((value ^ (value >> 30)) * 0xBF58476D1CE4E5B9) & ((1 << 64) - 1)
        value = ((value ^ (value >> 27)) * 0x94D049BB133111EB) & ((1 << 64) - 1)
        return value ^ (value >> 31)

    def small(self, lo: int, hi: int) -> int:
        return lo + self.next() % (hi - lo + 1)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def fresh_payload(generation: int, seed: int, nonfactor: bool) -> tuple[bytes, list, list, list]:
    rng = SplitMix64(seed)
    n = 14
    vectors = [[rng.small(-4, 4) for _ in range(32)] for _ in range(n)]
    visibility = [15] * n
    visibility[11] = 1
    edges = [
        (0, 1, 1), (0, 2, 2), (1, 3, 1), (2, 3, 3), (3, 4, 4),
        (4, 1, 1), (4, 5, 2), (5, 6, 3), (6, 7, 4), (7, 8, 1),
        (8, 9, 2), (9, 7, 3), (10, 11, 4), (12, 13, 1),
    ]
    edges.sort()
    base = [rng.small(-2, 2) for _ in range(24)]
    roots = [0, 3, 5, 7]
    masks = [0b0011, 0b0110, 0b1100, 0b1111]
    consumers = []
    for c, root in enumerate(roots):
        q = base + [0] * 8
        q[24 + (2 * c)] = c + 1
        q[25 + (2 * c)] = -(c + 2)
        if nonfactor and c == 2:
            q[0] += 1
        consumers.append((c, root, q, 1 << c, masks[c], 5, 1))
    if generation:
        vectors[4][0] += 1
        vectors[10][31] -= 1
    out = bytearray(HEADER.pack(b"GF06POP1", 1, 1, generation, n, len(edges), 4, 32))
    for i, vector in enumerate(vectors):
        out.extend(NODE.pack(900000 + 17 * i, *vector, visibility[i], 0))
    for i, (source, target, relation) in enumerate(edges):
        out.extend(EDGE.pack(source, target, relation, 0, 99000 + i))
    for consumer_id, root, query, bit, mask, k, contract in consumers:
        out.extend(CONSUMER.pack(consumer_id, root, *query, bit, mask, k, contract))
    return bytes(out), vectors, edges, consumers


def write_harness() -> None:
    (CONTROL / "src").mkdir(parents=True, exist_ok=True)
    gf06_path = (GF06 / "crates" / "abyss-coop-core").as_posix()
    cargo = f'''[package]\nname = "gf07-fresh-gf06-control"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\nabyss-coop-core = {{ path = "{gf06_path}" }}\nserde_json = "1"\n'''
    main = r'''use abyss_coop_core::{read_population_index, run_common, run_independent, run_shared_acquisition};
use std::{env, fs, path::Path};
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root_arg = env::args().nth(1).ok_or("fixture root missing")?;
    let root = Path::new(&root_arg);
    let entries = read_population_index(&root.join("data/fixtures/POPULATION-INDEX-GF07-FRESH-V01.jsonl"))?;
    let mut all = Vec::new();
    for entry in entries {
        let direct = run_independent(root, &entry)?;
        let shared = run_shared_acquisition(root, &entry)?;
        let common = run_common(root, &entry)?;
        let identity = serde_json::json!({"role":entry.role,"generation":entry.generation,
            "source_snapshot_id":entry.source_snapshot_id,"file":entry.file,
            "sha256":entry.sha256,"bytes":entry.bytes,"objects":entry.objects,
            "typed_relations":entry.typed_relations,"consumers":entry.consumers,"dimension":entry.dimension});
        all.push(serde_json::json!({"entry":identity,"direct":direct,"shared":shared,"common":common}));
    }
    fs::write(root.join("native-receipts.json"), serde_json::to_vec_pretty(&all)?)?;
    Ok(())
}
'''
    (CONTROL / "Cargo.toml").write_text(cargo, encoding="utf-8", newline="\n")
    (CONTROL / "src" / "main.rs").write_text(main, encoding="utf-8", newline="\n")


def expected_outputs(vectors: list, edges: list, consumers: list) -> list[dict]:
    node_ids = [900000 + 17 * i for i in range(len(vectors))]
    visibility = [15] * len(vectors)
    visibility[11] = 1
    outputs = []
    for consumer_id, root, query, bit, mask, k, _contract in consumers:
        outgoing = [[] for _ in vectors]
        for index, (source, target, relation) in enumerate(edges):
            if mask & (1 << (relation - 1)) and visibility[source] & bit and visibility[target] & bit:
                outgoing[source].append((target, relation, 99000 + index))
        seen = {root}
        parent = {}
        queue = [root]
        for source in queue:
            for target, relation, source_id in outgoing[source]:
                if target not in seen:
                    seen.add(target)
                    parent[target] = (source, relation, source_id)
                    queue.append(target)
        scored = []
        for node in queue[1:]:
            score = sum(a * b for a, b in zip(vectors[node], query))
            scored.append((score, node_ids[node], node))
        scored.sort(key=lambda row: (-row[0], row[1]))
        candidates = []
        for score, object_id, node in scored[:k]:
            path = []
            current = node
            while current != root:
                source, relation, source_id = parent[current]
                path.append({"source_id": source_id, "relation": relation,
                             "from_object_id": node_ids[source], "to_object_id": node_ids[current]})
                current = source
            candidates.append({"consumer_id": consumer_id, "object_id": object_id,
                               "score": score, "witness": list(reversed(path))})
        outputs.append({"consumer_id": consumer_id, "root_object_id": node_ids[root],
                        "relation_mask": mask, "visibility_bit": bit, "k": k,
                        "query_sha256": sha(struct.pack("<32h", *query)),
                        "score_contract": "i128-integer-dot-desc-score-asc-object-id",
                        "reachable_count": len(queue) - 1, "candidates": candidates})
    return outputs


def verify_native() -> dict:
    rows = json.loads((FIXTURE_ROOT / "native-receipts.json").read_bytes())
    results = []
    for idx, row in enumerate(rows):
        gen = idx
        seed = SEED + gen * 7919
        payload, vectors, edges, consumers = fresh_payload(gen, seed, nonfactor=bool(gen))
        expected_sha = sha(payload)
        entry = row["entry"]
        if entry["sha256"] != expected_sha or entry["source_snapshot_id"] != f"gf07-fresh-g{gen}-seed-{seed:x}":
            raise AssertionError("fresh fixture identity or digest mismatch")
        wanted = expected_outputs(vectors, edges, consumers)
        for strategy in ("direct", "shared", "common"):
            receipt = row[strategy]
            if receipt["identity"]["source_sha256"] != expected_sha or receipt["identity"]["generation"] != gen:
                raise AssertionError(f"{strategy}: source or generation binding mismatch")
            if receipt["consumers"] != wanted:
                raise AssertionError(f"{strategy}: independent BFS/score/top-k/witness mismatch")
            results.append({"generation": gen, "strategy": strategy, "exact_output_match": True,
                            "fallback_reason": receipt.get("fallback_reason"),
                            "logical_acquisitions": receipt["costs"]["logical_acquisitions"],
                            "logical_source_bytes": receipt["costs"]["logical_source_bytes"],
                            "coordinate_products": receipt["costs"]["coordinate_products"]})
        if bool(row["common"].get("fallback_reason")) != bool(gen):
            raise AssertionError("factor-path admission/refusal boundary mismatch")
    return {"control":"GF07-FRESH-GF06-V01", "seed_base_hex":hex(SEED),
            "fixture_count":len(rows), "native_strategies_verified":len(results),
            "independent_outputs_verified":len(results), "mismatches":0,
            "results":results, "status":"PASS"}


def main() -> None:
    FIXTURE_ROOT.mkdir(parents=True, exist_ok=True)
    data = FIXTURE_ROOT / "data" / "fixtures"
    data.mkdir(parents=True, exist_ok=True)
    entries = []
    for gen in range(2):
        seed = SEED + gen * 7919
        payload, _, edges, consumers = fresh_payload(gen, seed, nonfactor=bool(gen))
        rel = f"data/fixtures/fresh-g{gen}.bin"
        (FIXTURE_ROOT / rel).write_bytes(payload)
        entries.append({"role":"DEV", "generation":gen,
                        "source_snapshot_id":f"gf07-fresh-g{gen}-seed-{seed:x}",
                        "file":rel, "sha256":sha(payload), "bytes":len(payload),
                        "objects":14,"typed_relations":len(edges),"consumers":len(consumers),"dimension":32})
    index = b"".join(json.dumps(e, sort_keys=True, separators=(",", ":")).encode() + b"\n" for e in entries)
    (data / "POPULATION-INDEX-GF07-FRESH-V01.jsonl").write_bytes(index)
    write_harness()
    env = os.environ.copy()
    env["CARGO_TARGET_DIR"] = str(TARGET)
    env["CARGO_BUILD_JOBS"] = "1"
    started = time.perf_counter()
    proc = subprocess.run(["cargo", "run", "--offline", "--release", "--manifest-path",
                           str(CONTROL / "Cargo.toml"), "--", str(FIXTURE_ROOT)],
                          cwd=CONTROL, env=env, text=True, capture_output=True,
                          timeout=180, check=False)
    (ROOT / "results" / "GF07-FRESH-GF06-CARGO-STDOUT-V04.txt").write_text(proc.stdout, encoding="utf-8")
    (ROOT / "results" / "GF07-FRESH-GF06-CARGO-STDERR-V04.txt").write_text(proc.stderr, encoding="utf-8")
    if proc.returncode:
        raise SystemExit(f"native fresh control failed with exit {proc.returncode}: see captured stderr")
    receipt = verify_native()
    receipt.update({"source_index_sha256":sha(index), "elapsed_including_build_seconds":round(time.perf_counter()-started, 6),
                    "harness_source":"sources/fresh-gf06-control/src/main.rs",
                    "candidate_dependency":"GF-06 abyss-coop-core, unchanged local source",
                    "oracle":"fresh independent Python BFS, exact integer score, total-key top-k and witness reconstruction",
                    "claim_limit":"Two tiny synthetic fixtures; not scale, performance, production authority or lifecycle qualification."})
    (ROOT / "results" / "GF07-FRESH-GF06-CONTROL-RECEIPT-V04.json").write_text(
        json.dumps(receipt, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k:v for k,v in receipt.items() if k != "results"}, separators=(",", ":")))


if __name__ == "__main__":
    main()

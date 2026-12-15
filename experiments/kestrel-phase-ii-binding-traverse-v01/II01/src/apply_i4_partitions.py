"""Apply the frozen I4 additive partition to locked pair scores only.

No DEV targets, gold alignments, or metric receipts are read by this stage.
"""
from __future__ import annotations

import gzip
import hashlib
import itertools
import json
import math
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
ATTEMPT = HEAVY / "predictions/IA04-V2/attempt-003"
LOCK = II01 / "II01-I4-PARTITION-CONTRACT-V01.json"
OUTPUT = HEAVY / "predictions/IA04-V2/partition-i4/attempt-001"
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


class DSU:
    def __init__(self, n: int):
        self.parent = list(range(n))
        self.size = [1] * n

    def find(self, x: int) -> int:
        while self.parent[x] != x:
            self.parent[x] = self.parent[self.parent[x]]
            x = self.parent[x]
        return x

    def union(self, a: int, b: int) -> None:
        a, b = self.find(a), self.find(b)
        if a == b:
            return
        if self.size[a] < self.size[b]:
            a, b = b, a
        self.parent[b] = a
        self.size[a] += self.size[b]

    def labels(self) -> list[int]:
        ids: dict[int, int] = {}
        out = []
        for i in range(len(self.parent)):
            r = self.find(i)
            ids.setdefault(r, len(ids))
            out.append(ids[r])
        return out


def signed_partition(n: int, margins: dict[tuple[int, int], float], spans: list[tuple[int, int]]) -> list[int]:
    groups = [{i} for i in range(n)]
    while True:
        choices = []
        for ai in range(len(groups)):
            for bi in range(ai + 1, len(groups)):
                value = sum(margins[tuple(sorted((i, j)))] for i in groups[ai] for j in groups[bi])
                if value > 0.0:
                    tie = min(spans[i] for i in groups[ai] | groups[bi])
                    choices.append((-value, tie, ai, bi))
        if not choices:
            break
        _, _, a, b = min(choices)
        groups[a] |= groups[b]
        del groups[b]
    labels = [-1] * n
    for label, group in enumerate(groups):
        for i in group:
            labels[i] = label
    return labels


def best_partition(nodes: list[int], margins: dict[tuple[int, int], float]) -> list[set[int]]:
    best_score = -math.inf
    best: list[set[int]] | None = None

    def visit(pos: int, groups: list[set[int]]) -> None:
        nonlocal best_score, best
        if pos == len(nodes):
            score = sum(margins[tuple(sorted((i, j)))] for g in groups for i, j in itertools.combinations(sorted(g), 2))
            canon = tuple(tuple(sorted(g)) for g in groups)
            prev = tuple(tuple(sorted(g)) for g in best) if best is not None else ()
            if score > best_score + 1e-12 or (abs(score - best_score) <= 1e-12 and (best is None or (len(groups), canon) < (len(best), prev))):
                best_score = score
                best = [set(g) for g in groups]
            return
        item = nodes[pos]
        for k in range(len(groups)):
            groups[k].add(item)
            visit(pos + 1, groups)
            groups[k].remove(item)
        groups.append({item})
        visit(pos + 1, groups)
        groups.pop()

    visit(0, [])
    return best or [{i} for i in nodes]


def i4_partition(n: int, margins: dict[tuple[int, int], float], spans: list[tuple[int, int]]) -> tuple[list[int], dict]:
    adjacency = [set() for _ in range(n)]
    for (i, j), margin in margins.items():
        if margin > 0.0:
            adjacency[i].add(j)
            adjacency[j].add(i)
    seen: set[int] = set()
    groups: list[set[int]] = []
    exact = fallback = 0
    for start in range(n):
        if start in seen:
            continue
        stack, component = [start], []
        seen.add(start)
        while stack:
            node = stack.pop()
            component.append(node)
            for neighbor in adjacency[node]:
                if neighbor not in seen:
                    seen.add(neighbor)
                    stack.append(neighbor)
        if len(component) <= 8:
            groups.extend(best_partition(sorted(component), margins))
            exact += 1
        else:
            fallback += 1
            local = sorted(component)
            reverse = {old: i for i, old in enumerate(local)}
            local_margins = {tuple(sorted((reverse[i], reverse[j]))): value
                             for (i, j), value in margins.items() if i in reverse and j in reverse}
            local_spans = [spans[i] for i in local]
            labels = signed_partition(len(local), local_margins, local_spans)
            local_groups: dict[int, set[int]] = defaultdict(set)
            for i, label in enumerate(labels):
                local_groups[label].add(local[i])
            groups.extend(local_groups.values())
    result = [-1] * n
    for label, group in enumerate(groups):
        for item in group:
            result[item] = label
    return result, {"exact_components": exact, "large_component_fallbacks": fallback}


def main() -> None:
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    if sha(Path(__file__)) != lock["script_sha256"]:
        raise RuntimeError("partition generator differs from frozen contract")
    manifest_path = ATTEMPT / "II01-NATIVE-PAIR-SCORE-MANIFEST.json"
    if sha(manifest_path) != lock["prediction_manifest_sha256"]:
        raise RuntimeError("native prediction manifest hash mismatch")
    for item in lock["pair_files"]:
        path = ATTEMPT / item["name"]
        if path.stat().st_size != item["bytes"] or sha(path) != item["sha256"]:
            raise RuntimeError(f"pair-score artifact mismatch: {path.name}")
    if OUTPUT.exists() and any(OUTPUT.iterdir()):
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    rows_written = {}
    for seed in SEEDS:
        source = ATTEMPT / f"seed-{seed}-pairwise.jsonl.gz"
        dest = OUTPUT / f"seed-{seed}-i4-partitions.jsonl"
        count = exact = fallback = 0
        with gzip.open(source, "rt", encoding="utf-8") as src, dest.open("x", encoding="utf-8", newline="\n") as out:
            for line in src:
                row = json.loads(line)
                mentions = row["mentions"]
                indices = [i for i, mention in enumerate(mentions) if mention["identity_status"] == "resolved"]
                local = {occ: k for k, occ in enumerate(indices)}
                margins = {}
                for pair in row["pairs"]:
                    i, j = pair["i"], pair["j"]
                    if i in local and j in local:
                        logits = pair["logits"]
                        margins[tuple(sorted((local[i], local[j])))] = float(logits[1] - logits[0])
                if len(margins) != len(indices) * (len(indices) - 1) // 2:
                    raise RuntimeError(f"incomplete resolved-pair evidence for {seed}/{row['document_id']}")
                spans = [(mentions[i]["span"]["start_byte"], mentions[i]["span"]["end_byte"]) for i in indices]
                labels, coverage = i4_partition(len(indices), margins, spans)
                out.write(json.dumps({"document_id": row["document_id"], "seed": seed,
                                      "resolved_mention_indices": indices, "partition_labels": labels,
                                      "components": coverage}, separators=(",", ":")) + "\n")
                count += 1
                exact += coverage["exact_components"]
                fallback += coverage["large_component_fallbacks"]
        rows_written[str(seed)] = {"documents": count, "exact_components": exact, "large_fallbacks": fallback,
                                   "path": str(dest), "sha256": sha(dest), "bytes": dest.stat().st_size}
    result = {"schema": "kestrel.ii01.i4-partition-manifest.v1", "status": "inference_only_partitions_committed",
              "partition_contract_sha256": sha(LOCK), "prediction_manifest_sha256": lock["prediction_manifest_sha256"],
              "target_files_opened": False, "optimizer_updates": 0, "encoder_forward_passes": 0,
              "per_seed": rows_written}
    receipt = OUTPUT / "II01-I4-PARTITION-MANIFEST.json"
    receipt.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "manifest": str(receipt), "manifest_sha256": sha(receipt),
                      "per_seed": rows_written}, sort_keys=True))


if __name__ == "__main__":
    main()

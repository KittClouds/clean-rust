"""Generate target-free top-K identity partitions from locked II01 pair scores."""
from __future__ import annotations

import gzip
import hashlib
import itertools
import json
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
PAIR_DIR = HEAVY / "predictions/IA04-V2/attempt-003"
I4_DIR = HEAVY / "predictions/IA04-V2/partition-i4/attempt-001"
LOCK = II01 / "II01-I5-HYPOTHESIS-GENERATION-CONTRACT-V01.json"
OUTPUT = HEAVY / "predictions/I5/attempt-001"
SEEDS = (101, 202, 303)
TOP_K = 4
MAX_EXACT_COMPONENT = 8
EPS = 1e-12


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def enumerate_set_partitions(nodes: list[int]):
    """Yield each set partition once as canonical sorted member tuples."""
    groups: list[list[int]] = []

    def visit(pos: int):
        if pos == len(nodes):
            yield tuple(tuple(group) for group in groups)
            return
        item = nodes[pos]
        for group in groups:
            group.append(item)
            yield from visit(pos + 1)
            group.pop()
        groups.append([item])
        yield from visit(pos + 1)
        groups.pop()

    yield from visit(0)


def objective(groups: tuple[tuple[int, ...], ...], margins: dict[tuple[int, int], float]) -> float:
    return sum(margins[tuple(sorted((i, j)))]
               for group in groups for i, j in itertools.combinations(group, 2))


def ordered_top(rows: list[dict], limit: int) -> list[dict]:
    """Sort by objective; apply the contract's 1e-12 tie rule deterministically."""
    rows.sort(key=lambda row: -row["score"])
    ordered: list[dict] = []
    cursor = 0
    while cursor < len(rows):
        anchor = rows[cursor]["score"]
        end = cursor + 1
        while end < len(rows) and abs(anchor - rows[end]["score"]) <= EPS:
            end += 1
        tied = rows[cursor:end]
        tied.sort(key=lambda row: (len(row["groups"]), row["groups"]))
        ordered.extend(tied)
        cursor = end
    unique: list[dict] = []
    seen = set()
    for row in ordered:
        key = row["groups"]
        if key in seen:
            continue
        seen.add(key)
        unique.append(row)
        if len(unique) == limit:
            break
    return unique


def positive_components(nodes: list[int], margins: dict[tuple[int, int], float]) -> list[list[int]]:
    adjacency = {node: [] for node in nodes}
    for (i, j), margin in margins.items():
        if margin > 0.0:
            adjacency[i].append(j)
            adjacency[j].append(i)
    seen: set[int] = set()
    components: list[list[int]] = []
    for start in nodes:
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
        components.append(sorted(component))
    return components


def make_component_hypotheses(component: list[int], margins: dict[tuple[int, int], float],
                              i4_labels: dict[int, int]) -> tuple[list[dict], bool]:
    if len(component) > MAX_EXACT_COMPONENT:
        by_label: dict[int, list[int]] = {}
        for node in component:
            by_label.setdefault(i4_labels[node], []).append(node)
        groups = tuple(sorted((tuple(sorted(group)) for group in by_label.values()), key=lambda g: g[0]))
        return [{"score": objective(groups, margins), "groups": groups}], False
    rows = []
    for groups in enumerate_set_partitions(component):
        rows.append({"score": objective(groups, margins), "groups": groups})
    return ordered_top(rows, TOP_K), True


def compose_document_hypotheses(component_hypotheses: list[list[dict]]) -> list[dict]:
    partial = [{"score": 0.0, "groups": tuple()}]
    for alternatives in component_hypotheses:
        products = []
        for left in partial:
            for right in alternatives:
                groups = tuple(sorted(left["groups"] + right["groups"], key=lambda group: group[0]))
                products.append({"score": left["score"] + right["score"], "groups": groups})
        partial = ordered_top(products, TOP_K)
    return partial


def groups_to_labels(resolved: list[int], groups: tuple[tuple[int, ...], ...]) -> list[int]:
    labels = [-1] * len(resolved)
    local = {mention_index: i for i, mention_index in enumerate(resolved)}
    for label, group in enumerate(sorted(groups, key=lambda members: members[0])):
        for mention_index in group:
            labels[local[mention_index]] = label
    if any(label < 0 for label in labels):
        raise RuntimeError("partition failed to assign a resolved occurrence")
    return labels


def verify_lock(lock: dict) -> None:
    if sha(Path(__file__)) != lock["script_sha256"]:
        raise RuntimeError("hypothesis generator differs from frozen contract")
    pair_manifest = PAIR_DIR / "II01-NATIVE-PAIR-SCORE-MANIFEST.json"
    i4_manifest = I4_DIR / "II01-I4-PARTITION-MANIFEST.json"
    if sha(pair_manifest) != lock["pair_manifest_sha256"] or sha(i4_manifest) != lock["i4_manifest_sha256"]:
        raise RuntimeError("locked parent manifest hash mismatch")
    for item in lock["pair_files"]:
        path = PAIR_DIR / item["name"]
        if path.stat().st_size != item["bytes"] or sha(path) != item["sha256"]:
            raise RuntimeError(f"locked pair file mismatch: {path.name}")
    i4_manifest_obj = json.loads(i4_manifest.read_text(encoding="utf-8"))
    for seed in SEEDS:
        record = i4_manifest_obj["per_seed"][str(seed)]
        path = Path(record["path"])
        if sha(path) != record["sha256"]:
            raise RuntimeError(f"locked I4 partition file mismatch: seed {seed}")


def main() -> None:
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    verify_lock(lock)
    if OUTPUT.exists() and any(OUTPUT.iterdir()):
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    OUTPUT.mkdir(parents=True, exist_ok=True)
    i4_manifest_obj = json.loads((I4_DIR / "II01-I4-PARTITION-MANIFEST.json").read_text(encoding="utf-8"))
    started, cpu_started = time.perf_counter(), time.process_time()
    per_seed = {}
    for seed in SEEDS:
        pair_path = PAIR_DIR / f"seed-{seed}-pairwise.jsonl.gz"
        i4_path = Path(i4_manifest_obj["per_seed"][str(seed)]["path"])
        with gzip.open(pair_path, "rt", encoding="utf-8") as stream:
            pair_rows = [json.loads(line) for line in stream if line]
        with i4_path.open("r", encoding="utf-8") as stream:
            i4_rows = [json.loads(line) for line in stream if line]
        if len(pair_rows) != 640 or len(i4_rows) != 640:
            raise RuntimeError(f"seed {seed} row count mismatch")
        output_path = OUTPUT / f"seed-{seed}-hypotheses.jsonl"
        docs = exact_components = fallback_components = top1_parity = component_hyp_count = 0
        with output_path.open("x", encoding="utf-8", newline="\n") as out:
            for pair_row, i4_row in zip(pair_rows, i4_rows, strict=True):
                if pair_row["document_id"] != i4_row["document_id"]:
                    raise RuntimeError(f"document identity mismatch in seed {seed}")
                mentions = pair_row["mentions"]
                resolved = [i for i, mention in enumerate(mentions) if mention["identity_status"] == "resolved"]
                local = {index: position for position, index in enumerate(resolved)}
                margins = {}
                for pair in pair_row["pairs"]:
                    i, j = pair["i"], pair["j"]
                    if i in local and j in local:
                        logits = pair["logits"]
                        margins[tuple(sorted((i, j)))] = float(logits[1] - logits[0])
                if len(margins) != len(resolved) * (len(resolved) - 1) // 2:
                    raise RuntimeError(f"incomplete pair menu for {seed}/{pair_row['document_id']}")
                i4_labels = {mention_index: label for mention_index, label
                             in zip(i4_row["resolved_mention_indices"], i4_row["partition_labels"], strict=True)}
                if list(i4_row["resolved_mention_indices"]) != resolved:
                    raise RuntimeError(f"I4 occurrence list differs for {seed}/{pair_row['document_id']}")
                components = positive_components(resolved, margins)
                per_component = []
                component_rows = []
                for component_id, component in enumerate(components):
                    alternatives, is_exact = make_component_hypotheses(component, margins, i4_labels)
                    exact_components += int(is_exact)
                    fallback_components += int(not is_exact)
                    component_hyp_count += len(alternatives)
                    per_component.append(alternatives)
                    component_rows.append({
                        "component_id": component_id,
                        "occurrence_indices": component,
                        "exact_search": is_exact,
                        "hypothesis_count_retained": len(alternatives),
                        "hypotheses": [{"rank": rank, "score": row["score"], "groups": [list(g) for g in row["groups"]]}
                                       for rank, row in enumerate(alternatives, start=1)],
                    })
                docs_hypotheses = compose_document_hypotheses(per_component)
                rendered = []
                for rank, hypothesis in enumerate(docs_hypotheses, start=1):
                    labels = groups_to_labels(resolved, hypothesis["groups"])
                    rendered.append({"rank": rank, "score": hypothesis["score"], "partition_labels": labels})
                if not rendered:
                    rendered = [{"rank": 1, "score": 0.0, "partition_labels": []}]
                top1_parity += int(rendered[0]["partition_labels"] == i4_row["partition_labels"])
                record = {
                    "document_id": pair_row["document_id"], "seed": seed,
                    "resolved_mention_indices": resolved,
                    "components": component_rows,
                    "document_hypotheses": rendered,
                }
                out.write(json.dumps(record, separators=(",", ":")) + "\n")
                docs += 1
        per_seed[str(seed)] = {
            "documents": docs, "exact_components": exact_components,
            "large_components_fixed_to_i4": fallback_components,
            "component_hypotheses_retained": component_hyp_count,
            "document_hypotheses_top1_matches_i4": top1_parity,
            "output_path": str(output_path), "output_sha256": sha(output_path),
            "output_bytes": output_path.stat().st_size,
        }
    result = {
        "schema": "kestrel.ii01.i5-hypothesis-generation-manifest.v1",
        "status": "target_free_hypotheses_committed",
        "generation_contract_sha256": sha(LOCK),
        "pair_manifest_sha256": lock["pair_manifest_sha256"],
        "i4_manifest_sha256": lock["i4_manifest_sha256"],
        "targets_opened": False, "optimizer_updates": 0, "encoder_forward_passes": 0,
        "top_k": [1, 2, 4], "per_seed": per_seed,
        "elapsed_seconds": round(time.perf_counter() - started, 3),
        "process_cpu_seconds": round(time.process_time() - cpu_started, 3),
        "limitations": [
            "Only resolved predicted occurrences participate in I5 partitions.",
            "Positive-margin components larger than eight use the already locked I4 partition as one fixed alternative.",
            "Candidate-menu scores are raw additive objectives, not calibrated probabilities.",
        ],
    }
    manifest_path = OUTPUT / "II01-I5-HYPOTHESIS-MANIFEST.json"
    manifest_path.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "manifest": str(manifest_path),
                      "manifest_sha256": sha(manifest_path), "elapsed_seconds": result["elapsed_seconds"],
                      "process_cpu_seconds": result["process_cpu_seconds"], "per_seed": per_seed}, sort_keys=True))


if __name__ == "__main__":
    main()

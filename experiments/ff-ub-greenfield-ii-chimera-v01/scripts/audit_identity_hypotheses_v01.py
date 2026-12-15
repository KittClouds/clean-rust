"""Independent structural audit for the synthetic ambiguous-identity receipt."""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
from typing import Any


def require(condition: bool, name: str, checks: list[dict[str, str]]) -> None:
    checks.append({"check": name, "status": "PASS" if condition else "FAIL"})
    if not condition:
        raise AssertionError(f"audit failed: {name}")


def ranking_from(scores: list[float], node_ids: list[str]) -> list[str]:
    return [node_ids[index] for index in sorted(range(len(scores)), key=lambda i: (-scores[i], node_ids[i]))]


def audit(path: Path) -> dict[str, Any]:
    result = json.loads(path.read_text(encoding="utf-8"))
    checks: list[dict[str, str]] = []
    require(result.get("status") == "SMOKE_COMPLETE", "pipeline completed", checks)
    require(result.get("format") == "CHIMERA_FIRST_LIGHT_V05", "versioned result schema", checks)
    require(result.get("resource", {}).get("cuda_used") is False, "CPU-only receipt", checks)

    hypotheses = result.get("identity_hypotheses", {})
    require(hypotheses.get("status") == "AMBIGUOUS_NO_AUTOMATIC_RESOLUTION", "ambiguity retained", checks)
    require(hypotheses.get("resolution") == "NONE", "no resolution operation", checks)
    require(hypotheses.get("selected_entity") is None, "selected entity remains null", checks)

    candidates = hypotheses.get("candidates", [])
    ids = [item.get("canonical_id") for item in candidates]
    require(len(candidates) == 2, "exactly two surface-match candidates", checks)
    require(len(set(ids)) == len(ids), "candidate canonical IDs distinct", checks)
    require(all(item.get("name") == "Acme" for item in candidates), "same surface preserved across candidates", checks)
    require(
        [item.get("node_index") for item in candidates] == hypotheses.get("union_start_node_indices"),
        "candidate ordering matches union start indices",
        checks,
    )

    graph = result.get("graph", {})
    node_ids = [node["canonical_id"] for node in graph.get("nodes", [])]
    width = len(node_ids)
    require(width > 0, "graph has nodes", checks)
    vectors = [item.get("conditioned_scores_raw_by_node") for item in candidates]
    require(all(isinstance(vector, list) and len(vector) == width for vector in vectors), "complete candidate score vectors", checks)
    require(
        all(math.isfinite(value) for vector in vectors for value in vector),
        "candidate score vectors finite",
        checks,
    )
    require(
        all(
            [row["canonical_node_id"] for row in item.get("conditioned_ranking", [])]
            == ranking_from(item["conditioned_scores_raw_by_node"], node_ids)
            for item in candidates
        ),
        "candidate rankings reconstruct from raw vectors",
        checks,
    )

    union_scores = hypotheses.get("union_start_mask_scores_raw_by_node", [])
    require(len(union_scores) == width, "complete union-mask score vector retained", checks)
    require(
        [row["canonical_node_id"] for row in hypotheses.get("union_start_mask_ranking", [])]
        == ranking_from(union_scores, node_ids),
        "union-mask ranking reconstructs from raw vector",
        checks,
    )
    for key in ("request_id_sha256", "graph_snapshot_sha256"):
        value = hypotheses.get(key, "")
        require(len(value) == 64 and all(char in "0123456789abcdef" for char in value), f"{key} is bound", checks)

    return {
        "format": "CHIMERA_IDENTITY_HYPOTHESES_AUDIT_V01",
        "status": "PASS",
        "input": str(path.resolve()),
        "candidate_count": len(candidates),
        "graph_node_count": width,
        "selected_entity": hypotheses.get("selected_entity"),
        "checks": checks,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    receipt = audit(args.result)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": receipt["status"], "checks": len(receipt["checks"]), "output": str(args.output)}))


if __name__ == "__main__":
    main()

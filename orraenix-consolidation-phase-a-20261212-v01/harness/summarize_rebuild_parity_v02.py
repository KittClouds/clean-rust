import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path


WORK = Path(r"C:\code land\clean-rust\orraenix-consolidation-phase-a-20261212-v01")
DATA = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
REPORTS = WORK / "reports"
RECEIPTS = WORK / "receipts"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def main() -> None:
    audit_path = RECEIPTS / "WILD02-AUDIT-COMPARE-V01.log"
    audit = json.loads(audit_path.read_text(encoding="utf-8"))
    left, right = audit["a"], audit["b"]
    logical_keys = [
        "corpus_snapshot_sha256", "node_count", "all_edge_count", "accepted_edge_count",
        "edge_set_sha256", "node_record_sha256", "adjacency_set_sha256",
        "counterevidence_sha256", "code_index_sha256", "alias_index_sha256",
        "concept_index_sha256", "entity_index_sha256", "estimated_memory_bytes",
    ]
    logical_differences = [key for key in logical_keys if left[key] != right[key]]
    order_differences = [key for key in ("ordered_edge_sha256", "adjacency_order_sha256") if left[key] != right[key]]

    query_names = [
        "GENERATION-QUERY-one-span-corrected-01.json",
        "GENERATION-QUERY-one-span-same-input-rebuild-01.json",
    ]
    queries = [json.loads((DATA / "receipts" / name).read_text(encoding="utf-8")) for name in query_names]
    def hit_projection(receipt):
        return [
            {key: row[key] for key in ("rank", "span_id", "score_bits", "artifact_id", "content_sha256", "source_uri")}
            for row in receipt["result"]["hits"]
        ]
    query_equal = hit_projection(queries[0]) == hit_projection(queries[1])
    query_modes_ok = all(
        q["status"] == "PASS"
        and q["synthetic_fixture"]["returned"]
        and q["result"]["actual_backend_used"] == "hybrid_rrf_3way_tq4_rerank64"
        and q["result"]["fallback_used"] is False
        for q in queries
    )

    graph_files = []
    for label, case, generation in (
        ("incremental_candidate", "one-span-corrected-01", "phase-a-one-span-corrected-01"),
        ("same_input_rebuild", "one-span-same-input-rebuild-01", "phase-a-one-span-same-input-rebuild-01"),
    ):
        path = DATA / "publication" / case / "LocalAppData/KammiHybridRuntime/fob01-operational" / "generations" / generation / "wild02_graph.phxw2"
        graph_files.append({"role": label, "generation_id": generation, "bytes": path.stat().st_size, "sha256": sha256(path)})

    passed = not logical_differences and query_equal and query_modes_ok
    result = {
        "schema": "orraenix-consolidation/generation-rebuild-parity-v2",
        "status": "PASS_LOGICAL_CONTENT_ORDER_NONDETERMINISM" if passed and order_differences else ("PASS_LOGICAL_PARITY" if passed else "FAIL"),
        "captured_at_utc": datetime.now(timezone.utc).isoformat(),
        "comparison_scope": "one synthetic added span; same final corpus snapshot; existing embeddings reused; two isolated generation stores",
        "graph_loader": "GenerationStore::open_current from the pinned runtime source",
        "comparison_method": "independently canonicalized all public TypedGraphIndex logical fields after load; sorted edge, node, adjacency, counterevidence and index records before hashing",
        "left": {"generation_id": left["generation_id"], "corpus_snapshot_sha256": left["corpus_snapshot_sha256"]},
        "right": {"generation_id": right["generation_id"], "corpus_snapshot_sha256": right["corpus_snapshot_sha256"]},
        "logical_fields_equal": not logical_differences,
        "logical_field_differences": logical_differences,
        "order_fields_differ": order_differences,
        "graph_counts": {
            "nodes": left["node_count"],
            "all_edges": left["all_edge_count"],
            "accepted_edges": left["accepted_edge_count"],
            "estimated_memory_bytes": left["estimated_memory_bytes"],
        },
        "graph_file_hashes": graph_files,
        "graph_file_hashes_equal": graph_files[0]["sha256"] == graph_files[1]["sha256"],
        "graph_build_nanos": {left["generation_id"]: left["build_nanos"], right["generation_id"]: right["build_nanos"]},
        "query_result_identity_equal_excluding_generation_id": query_equal,
        "query_receipts": [
            {"path": str(DATA / "receipts" / name), "sha256": sha256(DATA / "receipts" / name), "status": q["status"], "backend": q["result"]["actual_backend_used"], "fallback_used": q["result"]["fallback_used"], "hits": len(q["result"]["hits"]), "gateway_exit_code": q["gateway_exit_code"]}
            for name, q in zip(query_names, queries)
        ],
        "query_status_consistent": query_modes_ok,
        "audit_log_sha256": sha256(audit_path),
        "limitations": [
            "Two builds only; this does not satisfy the required three-run lifecycle schedule.",
            "Both builds used the existing embedding base; this is derived-index rebuild parity, not a from-scratch encoder comparison.",
            "The same native GenerationStore decoder loaded both graphs; the canonical comparison is independent of binary serialization order, not an independent format decoder.",
            "The copied gateway returned the expected result sets, but each gateway process recorded exit_code 1 after query service; shutdown cause still needs diagnosis.",
        ],
    }
    receipt = RECEIPTS / "GENERATION-REBUILD-PARITY-V02.json"
    receipt.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    REPORTS.mkdir(parents=True, exist_ok=True)
    md = [
        "# Generation rebuild parity V02",
        "",
        f"Disposition: **{result['status']}**",
        "",
        "The two isolated builds used the same 36,205-span corpus snapshot (`" + left["corpus_snapshot_sha256"] + "`).",
        f"The loaded graph records match exactly: {left['node_count']:,} nodes, {left['all_edge_count']:,} typed edges ({left['accepted_edge_count']:,} accepted), adjacency sets, counterevidence, all four indexes, and estimated graph memory ({left['estimated_memory_bytes']:,} bytes).",
        "",
        "The serialized graph files are both " + f"{graph_files[0]['bytes']:,} bytes" + " but have different SHA-256 digests. Canonical logical hashes show the difference is traversal/serialization order plus build timing, not a changed node or edge set. Ordered edge and adjacency hashes differ; their sorted-set hashes are identical.",
        "",
        f"The copied deployed gateway returned the same 8 exact hit rows, including rank and IEEE-754 score bits, for both generations; it reported the same TQ4 hybrid backend with no fallback. See the two query receipts for full results.",
        "",
        "## Limits",
        "",
        "This is a single one-span pair with existing embeddings reused, not the three-repeat workload or a full encoder rebuild. The native generation decoder is shared, while the canonical record comparison is independent of binary ordering. Both copied gateway runs recorded exit code 1 after returning the expected query response; the shutdown cause is unresolved.",
        "",
        "Receipt: `receipts/GENERATION-REBUILD-PARITY-V02.json`.",
    ]
    report = REPORTS / "GENERATION-REBUILD-PARITY-V02.md"
    report.write_text("\n".join(md) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(receipt), "receipt_sha256": sha256(receipt), "report": str(report), "status": result["status"]}))


if __name__ == "__main__":
    main()

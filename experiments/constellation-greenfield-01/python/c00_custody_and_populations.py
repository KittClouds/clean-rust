import hashlib
import json
import pathlib
from datetime import datetime, timezone

ROOT = pathlib.Path(r"C:\code land\clean-rust")
CG1 = ROOT / "experiments" / "constellation-greenfield-01"
ART = CG1 / "artifacts"
ART.mkdir(parents=True, exist_ok=True)


def file_digest(path: pathlib.Path) -> dict:
    data = path.read_bytes()
    return {
        "path": str(path),
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def load_json(path: pathlib.Path):
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> None:
    ph = ROOT / "experiments" / "phoenix-hybrid-01"
    og1 = ROOT / "experiments" / "orbital-greenfield-01"
    og2 = ROOT / "experiments" / "orbital-greenfield-02"
    of1 = ROOT / "experiments" / "orbital-fusion-01"
    tg1 = ROOT / "experiments" / "transit-greenfield-01"
    tg2 = ROOT / "experiments" / "transit-greenfield-02"
    orraea = pathlib.Path(r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01")

    h0_corp = load_json(ph / "corpus" / "authorized_corpus.json")
    h0_qs = load_json(ph / "queries" / "dev_queries_h0.json")
    h0s_corp = load_json(ph / "corpus" / "h0_scale_corpus.json")
    h0s_qs = load_json(ph / "queries" / "dev_queries_h0_scale.json")
    h0s_v3 = load_json(ph / "corpus" / "h0_scale_v3_graph.json")
    b3_qs = load_json(ph / "queries" / "dev_queries_b3_fresh_dev.json")
    p3_qs = load_json(ph / "queries" / "dev_queries_p3_fresh_dev.json")
    kammi_corp = load_json(tg1 / "data" / "kammi_research_graph_corpus.json")
    gf2_corp = load_json(tg2 / "data" / "gf2_observatory_corpus.json")
    fh_corp = load_json(of1 / "data" / "fresh_holdout_corpus.json")
    obs_corp = load_json(og1 / "data" / "observatory_corpus.json")

    def q_count(obj):
        if isinstance(obj, dict):
            return len(obj.get("queries", []))
        return len(obj)

    populations = [
        {
            "id": "h0",
            "role": "historical_regression",
            "docs": len(h0_corp.get("documents", [])),
            "spans": len(h0_corp.get("spans", [])),
            "queries": q_count(h0_qs),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)"],
            "structural_provider": "heading_path + heading_level + start_byte/16384 (historical) + AST/V3",
            "source_file": file_digest(ph / "corpus" / "authorized_corpus.json"),
            "vector_files": [
                file_digest(og1 / "data" / "h0_gemma300_q4.spans.f32.bin"),
                file_digest(og1 / "data" / "h0_jina_v5_nano_q4f16.spans.f32.bin"),
            ],
        },
        {
            "id": "h0_scale",
            "role": "historical_regression_and_natural_ast_hierarchy",
            "docs": len(h0s_corp.get("documents", [])),
            "spans": len(h0s_corp.get("spans", [])),
            "queries_dev_h0_scale": q_count(h0s_qs),
            "queries_b3_fresh_dev": q_count(b3_qs),
            "queries_p3_fresh_dev": q_count(p3_qs),
            "v3_graph_edges": len(h0s_v3.get("edges", [])),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)", "bge_small_q (384D)"],
            "structural_provider": "rooted_document_ast (parent_span_id, prev_sibling_span_id, heading_level) + v3_graph",
            "source_file": file_digest(ph / "corpus" / "h0_scale_corpus.json"),
            "v3_graph_file": file_digest(ph / "corpus" / "h0_scale_v3_graph.json"),
            "vector_files": [
                file_digest(og2 / "data" / "h0_scale_gemma300_q4.spans.f32.bin"),
                file_digest(og2 / "data" / "h0_scale_jina_v5_nano_q4f16.spans.f32.bin"),
                file_digest(tg1 / "data" / "h0_scale_bge_small_q.spans.f32.bin"),
                file_digest(of1 / "data" / "merged_eval_gemma300_q4.b4.phxq1"),
                file_digest(of1 / "data" / "merged_eval_jina_v5_nano_q4f16.b4.phxq1"),
            ],
        },
        {
            "id": "kammi_research_graph",
            "role": "natural_source_bound_dag_and_lineage",
            "items": len(kammi_corp.get("items", [])),
            "edges": len(kammi_corp.get("edges", [])),
            "edge_kinds": kammi_corp.get("edge_kind_counts", {}),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)"],
            "structural_provider": "kammi_v3_directed_lineage_dag (produced, derived_from, relates_to)",
            "split_policy": "campaign_disjoint",
            "source_file": file_digest(tg1 / "data" / "kammi_research_graph_corpus.json"),
            "vector_files": [
                file_digest(tg1 / "data" / "kammi_research_graph_gemma300_q4.items.f32.bin"),
                file_digest(tg1 / "data" / "kammi_research_graph_jina_v5_nano_q4f16.items.f32.bin"),
            ],
        },
        {
            "id": "gf2_observatory",
            "role": "developmental_factor_and_entity_disjoint_weight_calibration",
            "items": len(gf2_corp.get("items", [])),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)"],
            "structural_provider": "48_entities x 2_templates x 7_hierarchical_roles (synthetic mechanism isolation)",
            "split_policy": "3_way_entity_disjoint (E1!=E2!=DEV!=E3)",
            "source_file": file_digest(tg2 / "data" / "gf2_observatory_corpus.json"),
            "vector_files": [
                file_digest(tg2 / "data" / "gf2_observatory_gemma300_q4.items.f32.bin"),
                file_digest(tg2 / "data" / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin"),
            ],
        },
        {
            "id": "fresh_holdout",
            "role": "independent_synthetic_role_eval",
            "items": len(fh_corp.get("items", [])),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)"],
            "structural_provider": "8_entities x 4_templates x 5_roles",
            "source_file": file_digest(of1 / "data" / "fresh_holdout_corpus.json"),
        },
        {
            "id": "orbital_observatory",
            "role": "historical_observatory_with_natural_boundary",
            "items": len(obs_corp.get("items", [])),
            "producers": ["gemma300_q4 (768D)", "jina_v5_nano_q4f16 (768D)"],
            "source_file": file_digest(og1 / "data" / "observatory_corpus.json"),
        },
    ]

    pinned_sources = [
        file_digest(ROOT / "phoenix-native" / "crates" / "phoenix-hybrid-space" / "src" / "lib.rs"),
        file_digest(ph / "src" / "geometry.rs"),
        file_digest(ph / "src" / "hybrid.rs"),
        file_digest(ROOT / "rust-native" / "phoenix" / "crates" / "phoenix-hyperbolic" / "src" / "hybrid_space.rs"),
        file_digest(ROOT / "rust-native" / "phoenix" / "crates" / "phoenix-hyperbolic" / "src" / "poincare.rs"),
        file_digest(orraea / "docs" / "ORRAEA-III-LONGMEMEVAL-S-REGRESSION-RECEIPT.json"),
        file_digest(orraea / "crates" / "orraea-recall" / "src" / "contract.rs"),
        file_digest(orraea / "crates" / "orraea-recall" / "src" / "organs.rs"),
        file_digest(orraea / "crates" / "orraea-recall" / "src" / "weaver.rs"),
        file_digest(tg2 / "artifacts" / "transit_banked_organ_inventory_receipt.json"),
    ]

    unavailable_artifacts = [
        {
            "artifact": "constellation_math_check.py",
            "origin": "/mnt/data/constellation_math_check.py (owner ChatGPT session referenced in note_8dc3f5a505334190)",
            "local_status": "UNAVAILABLE_IN_LOCAL_REPO_AND_KAMMI_LIBRARY",
            "disposition": "Independently reproduced and extended (CP-01..CP-14, seed=20261210) in experiments/constellation-greenfield-01; clearly labeled as independent reproduction rather than bitwise identical file.",
        },
        {
            "artifact": "constellation_math_check_results.json",
            "origin": "/mnt/data/constellation_math_check_results.json (referenced in note_8dc3f5a505334190)",
            "local_status": "UNAVAILABLE_IN_LOCAL_REPO_AND_KAMMI_LIBRARY",
            "disposition": "Independently reproduced in artifacts/cp_math_verification_results.json.",
        },
        {
            "artifact": "Live ORRÆA Plug CUDA embedding service (phoenix-embedd-v1-d768)",
            "origin": "External Plug CUDA daemon used by ORRAEA-III-LONGMEMEVAL-S-REGRESSION-RECEIPT.json",
            "local_status": "NOT_RUNNING_IN_STANDALONE_ENV",
            "disposition": "Preserve ORRÆA frozen receipts unchanged as B0 reference; run matched B0..B7 comparisons on all cached Gemma/Jina/BGE + AST/V3/Observatory populations without fabricating live Plug measurements.",
        },
    ]

    manifest = {
        "campaign": "constellation-greenfield-01",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "custody_boundaries": {
            "h1_untouched_and_excluded": True,
            "orraea_untouched": True,
            "phoenix_hybrid_01_untouched": True,
            "orbital_and_transit_untouched": True,
            "canonical_crates_untouched": True,
            "production_promoted": False,
        },
        "inherited_references": {
            "constellation_notes": ["note_13059eae21aa43ab", "note_f76402d0d71a4096", "note_8dc3f5a505334190"],
            "architecture_notes_and_artifacts": [
                "note_fec5818ec7c147f9",
                "art_bf3250deee870aad",
                "art_788b0970a4acf0b0",
                "art_9edcc5148908acd6",
            ],
            "orbital_terminal": {"note": "note_16632fd4acb243af", "commit": "ea105b3b"},
            "transit_bank": {
                "note": "note_9834eed18649480d",
                "artifacts": ["art_d5040aef02397a7e", "art_33aa8fea58858441"],
                "commit": "1d6c414c",
            },
        },
        "populations": populations,
        "pinned_sources_and_contracts": pinned_sources,
        "unavailable_artifacts": unavailable_artifacts,
    }

    out = ART / "c00_population_and_custody_manifest.json"
    out.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("Wrote", out, "bytes=", out.stat().st_size, "sha256=", hashlib.sha256(out.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()

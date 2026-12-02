"""V4-04A/C Step 0: source manifest and closure audit (read-only; stdlib only)."""
import datetime
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ENG = HERE.parent
G00 = ENG.parent.parent / "genesis-gen-00" / "data" / "gen00-t1-diagnostic-ge-v02.json"
BUN = ENG.parent / "developmental-inputs" / "gen04-dev-v02-mechanism-discrimination-20261129" / "track1_bundle.json"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def fwd(p):
    return str(p).replace(chr(92), "/")


SRCS = {
    "pack_eval.rs: pack_greedy, finalize_pack, minimum_feasible_alt": ENG / "src" / "pack_eval.rs",
    "direct_runtime.rs: pack_direct, v3 selection, truncate(structural_depth)": ENG / "src" / "direct_runtime.rs",
    "pipeline.rs: budget.items enforcement": ENG / "src" / "pipeline.rs",
    "v3_math.rs: V3Config.structural_depth": ENG / "src" / "v3_math.rs",
    "engine.rs: legacy MAX_QUERY_GROUPS": ENG / "src" / "engine.rs",
}

manifest = {
    "schema": "genesis.gen_v4_04ac.step0_manifest/v1",
    "authority": "OWNER:GO Step 0 (audit only)",
    "retrieval_executed": False,
    "canonical_source_modified": False,
    "art_identifier_art_debcbd9035c2f550": {
        "status": "UNRESOLVED",
        "reason": "library_read_artifact is unavailable in this session, and graph_get_node does not resolve art_ identifiers. Local search by filename and content found no artifact with eight attachment-starvation records.",
    },
    "sources": {k: {"path": fwd(v.relative_to(ENG.parent.parent.parent)), "sha256": sha(v)} for k, v in SRCS.items()},
    "exposed_inputs": {
        "v02_track1_bundle": {"path": fwd(BUN.relative_to(ENG.parent.parent.parent)), "sha256": sha(BUN)},
        "gen00_ge_v02_packet": {"path": fwd(G00.relative_to(ENG.parent.parent.parent)), "sha256": sha(G00)},
    },
    "tokdump": {"path": "gen-v4-04ac/tokdump.json", "sha256": sha(HERE / "tokdump.json"),
                "producer": "gen-engine-v4-instr/src/bin/v4_step0_tokdump.rs (canonical tokenize_qps_exact; no retrieval)"},
    "graph_keys_used": ["research:run:gen-v4-02d:track-b:20261201T020707Z"],
    "independence": {"G0_T2_population_touched": False, "gate4_original_touched": False},
}
(HERE / "GEN_V4_04AC_STEP0_SOURCE_MANIFEST_V01.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8", newline="\n")

closure = {
    "schema": "genesis.gen_v4_04c.closure_audit/v1",
    "step": "Step 0 (source and offline feasibility only)",
    "paths": {
        "pack_greedy (historical two-stage)": {
            "text_first": True, "attachment_reserved_before_text": False,
            "text_admission": "whole passages in order, against item, byte and token budgets",
            "attachment_pass": "after text, for packed text only, if cost <= remaining bytes",
            "stranding_possible": True,
            "completion_check": "finalize_pack requires every span text packed, and every requires_attachment span's attachment packed"},
        "pack_cost_normalized_density (M01.2)": {
            "text_first": True, "attachment_reserved_before_text": False,
            "text_admission_cost": "text tokens and text bytes only; attachment cost excluded from the selection objective",
            "attachment_pass": "after text, as in pack_greedy", "stranding_possible": True},
        "pack_direct and v3 Original delivery (direct_runtime)": {
            "text_first": True, "attachment_reserved_before_text": False,
            "text_admission_cost": "doc_text_bytes and doc_tok_counts; doc_att_bytes used only in the attachment pass",
            "attachment_pass": "after text, for selected documents, if cost <= remaining bytes",
            "stranding_possible": True,
            "completion_check": "complete when some alternative's spans are packed and its required attachments are packed"},
        "V3 feasibility-aware selection (minimum_feasible_alt, alternative_satisfied_by_ids)": {
            "exists": True,
            "checks": "joint text plus required attachment bytes and tokens for an alternative, within the item budget",
            "used_for": "feasibility computation (ranking side and oracle), not a reservation inside the packer",
            "reserves_attachment_capacity": False},
    },
    "mandatory_dependency_metadata_before_selection": {
        "available": True,
        "where": "PassageRecord.attachment_bytes and the witness requires_attachment flag, both known before packing (doc_att_bytes in the index)"},
    "shared_dependency_identity": {
        "unambiguous": True, "key": "passage_id",
        "note": "minimum_feasible_alt counts shared passages once; the packers pack each passage once, so shared cost is not double counted"},
    "offline_exact_feasibility_oracle": {
        "population_A_track1_multi_witness_144_queries": {
            "attachment_requiring_spans": 0,
            "attachment_starvation_possible": False,
            "result": "No witness requires an attachment, so closure is not the binding constraint in this population."},
        "population_B_gen00_ge_v02_packet": {
            "alternatives_with_required_attachment": 24,
            "attachment_bytes_per_alternative": 2048,
            "exact_feasible_under_items_24_bytes_32768": "24 of 24",
            "result": "Mathematically feasible. Any historical failure there is a packing or allocation decision, not an infeasibility."}},
    "historical_attachment_starvation_failures": {
        "eight_failures": "UNRESOLVED. The cited artifact cannot be read here, and no local record of eight attachment-starvation failures was found. Not reconstructed.",
        "ninth_failure": "Preserved as a menu-selection failure. No menu-level evidence was available to re-check it.",
        "local_P5_sentinels": "GEN-00 calibration reports P5_PACKING_STARVATION_DUAL_RESCUE 6 of 6 passed. Reported by that calibration; not re-run here."},
    "budget_decoupling_seam": {
        "structural_depth": "V3Config.structural_depth (K_R), applied once at direct_runtime truncate(v3.structural_depth)",
        "menu_depth": "QueryPlan.menu_depth: search depth, and the Tier-2 target via menu_depth_hint",
        "delivery_item_cap": "QueryPlan.budget.items, enforced in the pack loops (pipeline pack, direct_runtime pack_direct and v3_deliver_into)",
        "independent_now": "K_R and budget.items are already independent controls",
        "coupling": "menu_depth also sets the Tier-2 target, so a depth-24 examination arm with a 10-item cap also changes admission unless menu_depth is held fixed separately"},
    "generated_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
}
(HERE / "GEN_V4_04C_CLOSURE_AUDIT_V01.json").write_text(json.dumps(closure, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
print("ok")

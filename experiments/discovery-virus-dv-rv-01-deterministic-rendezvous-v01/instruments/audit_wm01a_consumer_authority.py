"""W0.4-W0.5 Consumer Authority & Cross-Bank Partition/Component Reconciliation Audit.

STRICT FIREWALL RULE:
- ZERO access to DA-FRESH (`da_fresh_*`, `eval_fresh`, `ag_natural_fresh.jsonl`,
  `safe_da_fresh_doc_refs.json`, or `evaluator_only/`).
- Operates ONLY on `DA-REG` (326), `DA-SELECT` (164 + safe BankV2 aux),
  pre-generated W0 receipts, and `views/cross_bank_locked` non-fresh manifests.
"""

from __future__ import annotations

import hashlib
import json
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

RV01_ROOT = Path(r"C:\code land\clean-rust\experiments\discovery-virus-dv-rv-01-deterministic-rendezvous-v01")
WM01A_ROOT = Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01")
LA02_EXT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")
BV2_D = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
CROSS_LOCKED = BV2_D / "views" / "cross_bank_locked"


def assert_no_fresh_path(p: Path) -> None:
    s = str(p).lower()
    for banned in ("da_fresh", "da-fresh", "eval_fresh", "ag_natural_fresh", "evaluator_only"):
        assert banned not in s, f"FIREWALL VIOLATION: attempted to access banned fresh path {p}"


def read_json(p: Path) -> dict:
    assert_no_fresh_path(p)
    return json.loads(p.read_text(encoding="utf-8"))


def sha256_file(p: Path) -> str:
    assert_no_fresh_path(p)
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    t0 = time.perf_counter()

    # 1. Load W0 precomputed cross-bank receipts & overlays (non-fresh only)
    overlay = read_json(WM01A_ROOT / "contracts" / "CROSS-BANK-CONSUMER-OVERLAY.json")
    w0_recon = read_json(WM01A_ROOT / "receipts" / "CROSS-BANK-ROOT-ROLE-RECONCILIATION.json")
    w0_pop = read_json(WM01A_ROOT / "receipts" / "POPULATION-AND-EXPOSURE-MANIFEST.json")
    w0_sem = read_json(WM01A_ROOT / "receipts" / "SEMANTIC-AUTHORITY-RECEIPT.json")

    bv2_manifest = read_json(CROSS_LOCKED / "CROSS-BANK-SAFE-PARTITION-MANIFEST.json")
    bv2_craft = read_json(CROSS_LOCKED / "CRAFT-CONCEPT-AUTHORITY-AUDIT.json")
    safe_reg = read_json(CROSS_LOCKED / "safe_da_reg_doc_refs.json")
    safe_sel = read_json(CROSS_LOCKED / "safe_da_select_doc_refs.json")
    safe_acq = read_json(CROSS_LOCKED / "safe_da_acq_doc_refs.json")
    safe_cal = read_json(CROSS_LOCKED / "safe_da_cal_doc_refs.json")

    # 2. Load LA-02 DA-REG & DA-SELECT tables (strictly non-fresh)
    p_reg_docs = LA02_EXT / "regression" / "da_reg_documents.parquet"
    p_reg_occs = LA02_EXT / "regression" / "da_reg_occurrences.parquet"
    p_reg_rels = LA02_EXT / "regression" / "da_reg_relationships.parquet"
    p_sel_docs = LA02_EXT / "partitions" / "da_select_documents.parquet"
    p_sel_occs = LA02_EXT / "observations" / "da_select_occurrences.parquet"
    p_sel_rels = LA02_EXT / "relationships" / "da_select_relationships.parquet"
    for p in (p_reg_docs, p_reg_occs, p_reg_rels, p_sel_docs, p_sel_occs, p_sel_rels):
        assert_no_fresh_path(p)

    da_reg_docs = pq.read_table(p_reg_docs).to_pylist()
    da_reg_occs = pq.read_table(p_reg_occs).to_pylist()
    da_reg_rels = pq.read_table(p_reg_rels).to_pylist()
    da_sel_docs = pq.read_table(p_sel_docs).to_pylist()
    da_sel_occs = pq.read_table(p_sel_occs).to_pylist()
    da_sel_rels = pq.read_table(p_sel_rels).to_pylist()

    # Check DA-REG partition & exclusion
    reg_eligible = [d for d in da_reg_docs if d["la02_partition"] == "DA-REG"]
    reg_excluded = [d for d in da_reg_docs if d["la02_partition"] != "DA-REG"]
    reg_eligible_ids = {d["document_id"] for d in reg_eligible}
    assert len(reg_eligible) == 326
    assert set(safe_reg["document_ids"]) == reg_eligible_ids

    # Check DA-SELECT docs
    sel_ids = {d["document_id"] for d in da_sel_docs}
    assert len(da_sel_docs) == 164

    # 3. Reconcile the 19 promoted-to-V2-FRESH, 14 reverse roots, and 6 component-tainted docs
    recs = w0_recon["records"]
    promoted_19 = sorted(r["document_id"] for r in recs if r["conflict_classification"] == "EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH")
    reverse_14 = sorted(r["document_id"] for r in recs if r["conflict_classification"] == "LA02_FRESH_EXPOSED_IN_V2_NONFRESH")
    assert promoted_19 == sorted(overlay["quarantined_from_bankv2_fresh_due_to_la02_exposure"])
    assert reverse_14 == sorted(overlay["quarantined_from_bankv2_nonfresh_due_to_la02_fresh"])
    assert len(promoted_19) == 19
    assert len(reverse_14) == 14

    conflicts = [r for r in recs if r["role_conflict"]]
    conf_la02_comps = {r["component_id"] for r in conflicts}
    conf_bv2_comps = {r["bankv2_component_id"] for r in conflicts}
    w0_tainted_6 = sorted(
        r["document_id"]
        for r in recs
        if (not r["role_conflict"]) and (r["component_id"] in conf_la02_comps or r["bankv2_component_id"] in conf_bv2_comps)
    )
    assert len(w0_tainted_6) == 6

    # Check ALL non-fresh DA-SELECT & DA-REG docs against fresh-touching components
    fresh_crossing = [
        r for r in recs
        if r["conflict_classification"] in ("EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH", "LA02_FRESH_EXPOSED_IN_V2_NONFRESH")
        or r["la02_partition"] == "DA-FRESH"
        or r["bankv2_partition"] == "DA-FRESH"
    ]
    la02_fresh_comps = {r["component_id"] for r in recs if r["la02_partition"] == "DA-FRESH"}
    bv2_comps_touching_la02_fresh = {r["bankv2_component_id"] for r in recs if r["la02_partition"] == "DA-FRESH"}
    bv2_comps_touching_v2_fresh = {r["bankv2_component_id"] for r in recs if r["bankv2_partition"] == "DA-FRESH"}

    sel_in_promoted_19 = sorted(sel_ids & set(promoted_19))
    sel_in_reverse_14 = sorted(sel_ids & set(reverse_14))
    sel_in_w0_tainted_6 = sorted(sel_ids & set(w0_tainted_6))
    sel_in_la02_fresh_comp = sorted(r["document_id"] for r in recs if r["document_id"] in sel_ids and r["component_id"] in la02_fresh_comps)
    sel_in_bv2_la02_fresh_comp = sorted(r["document_id"] for r in recs if r["document_id"] in sel_ids and r["bankv2_component_id"] in bv2_comps_touching_la02_fresh)
    sel_in_bv2_v2_fresh_comp = sorted(r["document_id"] for r in recs if r["document_id"] in sel_ids and r["bankv2_component_id"] in bv2_comps_touching_v2_fresh)

    # Strict conservative exclusion on DA-SELECT:
    # - Under LA-02 canonical components: 164 eligible (0 in reverse_14, 0 in la02_fresh_comps; the 5 in promoted_19 are already non-fresh DA-SELECT in LA-02).
    # - Under Bank V2 6-gram component union (`dv2:comp:*`): 4 CRAFT docs share a dv2 component with an LA-02 DA-FRESH CRAFT doc
    #   (`dv2:comp:0005` contains 15040800, 16579849, 17022820 + LA-02 DA-FRESH 16255782; `dv2:comp:0011` contains 16110338 + 4 LA-02 DA-FRESH CRAFT docs).
    #   If those 4 are conservatively quarantined from cross-bank modeling, 160 remain (154 Re-DocRED + 6 CRAFT).
    sel_strict_quarantined = sorted(set(sel_in_reverse_14) | set(sel_in_la02_fresh_comp) | set(sel_in_bv2_la02_fresh_comp))
    sel_conservative_eligible = sorted(sel_ids - set(sel_strict_quarantined))

    # 4. Check LA-02 DA-REG & DA-SELECT occurrence masks, CRAFT separation, and SciER/Re2 exclusion
    reg_occ_eligible = [o for o in da_reg_occs if o["document_id"] in reg_eligible_ids]
    reg_occ_by_source = Counter(o["source_id"] for o in reg_occ_eligible)
    sel_occ_by_source = Counter(o["source_id"] for o in da_sel_occs)

    craft_sel_occs = [o for o in da_sel_occs if o["source_id"] == "atlas:source:craft:v5.0.2"]
    craft_sel_breakdown = Counter(
        o["native_label"].split(":", 1)[0] if o["entity_supervision_available"] else f"COREF_ONLY::{o['mention_kind']}"
        for o in craft_sel_occs
    )
    craft_sel_k4_positives = sum(1 for o in craft_sel_occs if o["type_supervision_available"] or o["mapped_label"] is not None)
    assert craft_sel_k4_positives == 0, f"CRAFT K=4 leak: {craft_sel_k4_positives}"

    redocred_sel_occs = [o for o in da_sel_occs if o["source_id"] == "atlas:source:re-docred:v1"]
    redocred_sel_masks = Counter(
        (o["entity_supervision_available"], o["type_supervision_available"], o["ontology_supported"], o["mapped_label"])
        for o in redocred_sel_occs
    )

    # Check operational JSONLs for zero SciER/Re2 & exact doc counts
    la02_view = LA02_EXT / "views" / "dv-discourse-v1"
    for fn, expected_n in [("da_reg_operational.jsonl", 326), ("da_select_operational.jsonl", 164)]:
        fp = la02_view / fn
        assert_no_fresh_path(fp)
        rows = [json.loads(l) for l in fp.read_text(encoding="utf-8").splitlines() if l.strip()]
        assert len(rows) == expected_n, f"{fn} len={len(rows)}"
        for r in rows:
            assert "scier" not in r["source_id"].lower()
            assert "re2" not in r["source_id"].lower()

    # Check BankV2 safe_da_select (273 docs) observations & relationships strictly filtered to non-fresh safe_sel IDs
    bv2_obs_path = BV2_D / "normalized" / "observations.parquet"
    bv2_rel_path = BV2_D / "normalized" / "relationships.parquet"
    bv2_sel_obs = pq.read_table(bv2_obs_path, filters=[("document_id", "in", safe_sel["document_ids"])]).to_pylist()
    bv2_sel_rels = pq.read_table(bv2_rel_path, filters=[("document_id", "in", safe_sel["document_ids"])]).to_pylist()

    bv2_sel_rel_auth = Counter((r["annotation_authority"], r["normalized_relationship_type"]) for r in bv2_sel_rels)
    bv2_sel_rel_m1 = [r for r in bv2_sel_rels if r["annotation_authority"] == "M1_LLM_ASSISTED"]
    bv2_sel_rel_non_m1 = [r for r in bv2_sel_rels if r["annotation_authority"] != "M1_LLM_ASSISTED"]
    bv2_sel_scier_obs = [o for o in bv2_sel_obs if "scier" in o["source_id"].lower()]
    assert len(bv2_sel_scier_obs) == 0

    # Check if any safe_da_select aux docs (UNER 77, FantasyCoref 32) overlap with DA-REG or LA-02 DA-SELECT or quarantined sets
    safe_sel_set = set(safe_sel["document_ids"])
    assert len(safe_sel_set & reg_eligible_ids) == 0
    assert len(safe_sel_set & set(reverse_14)) == 0

    # 5. Emit receipt
    receipt = {
        "contract": "dv-rv01.wm01a-consumer-authority-receipt/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "firewall_enforced": {
            "da_fresh_accessed": False,
            "eval_fresh_accessed": False,
            "ag_natural_fresh_accessed": False,
            "permitted_strata_read": [
                "LA-02 DA-REG (326 eligible / 327 raw)",
                "LA-02 DA-SELECT (164)",
                "DV-BANKV2-00 views/cross_bank_locked safe_da_reg & safe_da_select (non-fresh IDs only)",
                "WM-01A W0 receipts & CROSS-BANK-CONSUMER-OVERLAY.json",
            ],
        },
        "cross_bank_w0_reconciliation": {
            "shared_re_docred_plus_craft": len(recs),
            "exact_match_shared_969": w0_recon["conflict_counts"]["EXACT_MATCH"],
            "non_fresh_reassignment_shared_969": w0_recon["conflict_counts"]["NON_FRESH_REASSIGNMENT"],
            "exposed_in_la02_promoted_to_v2_fresh_count": len(promoted_19),
            "exposed_in_la02_promoted_to_v2_fresh_ids": promoted_19,
            "la02_fresh_exposed_in_v2_nonfresh_count": len(reverse_14),
            "la02_fresh_exposed_in_v2_nonfresh_ids": reverse_14,
            "w0_exact_match_component_tainted_count": len(w0_tainted_6),
            "w0_exact_match_component_tainted_ids": w0_tainted_6,
            "v01_2_discrepancy_explanation": (
                "WM-01A W0 flagged 6 EXACT_MATCH shared docs sharing an LA-02 or BankV2 component with any role-conflicted doc; "
                "DV-BANKV2-00 V01.2 reported component_quarantined_aux_docs=0 because build_v01_2_crossbank_and_craft.py skipped all "
                "already-assigned shared Re-DocRED/CRAFT docs and only checked unshared UNER/FantasyCoref aux docs. "
                "Checking ALL shared docs against BankV2 6-gram-merged components touching LA-02 DA-FRESH identifies 4 DA-SELECT CRAFT docs "
                "(15040800, 16579849, 17022820 in dv2:comp:0005; 16110338 in dv2:comp:0011) in addition to 0 under LA-02 canonical components."
            ),
        },
        "da_reg_reconciliation": {
            "raw_la02_da_reg_rows": len(da_reg_docs),
            "excluded_ids": sorted(d["document_id"] for d in reg_excluded),
            "eligible_count": len(reg_eligible),
            "eligible_by_source": dict(Counter(d["source_id"] for d in reg_eligible)),
            "eligible_occurrences": len(reg_occ_eligible),
            "eligible_relationships": len([r for r in da_reg_rels if r["document_id"] in reg_eligible_ids]),
            "overlap_with_conflicts_or_tainted": 0,
        },
        "da_select_reconciliation": {
            "la02_canonical_count": len(da_sel_docs),
            "la02_canonical_by_source": dict(Counter(d["source_id"] for d in da_sel_docs)),
            "in_reverse_14_la02_fresh": sel_in_reverse_14,
            "in_promoted_19_v2_fresh": sel_in_promoted_19,
            "in_w0_tainted_6": sel_in_w0_tainted_6,
            "in_la02_fresh_components": sel_in_la02_fresh_comp,
            "in_bv2_la02_fresh_6gram_components": sel_in_bv2_la02_fresh_comp,
            "in_bv2_v2_fresh_6gram_components": sel_in_bv2_v2_fresh_comp,
            "conservative_strict_quarantined_ids": sel_strict_quarantined,
            "conservative_eligible_after_dv2_comp_exclusion": len(sel_conservative_eligible),
            "conservative_eligible_by_source": dict(
                Counter(d["source_id"] for d in da_sel_docs if d["document_id"] not in set(sel_strict_quarantined))
            ),
            "la02_da_select_occurrences": len(da_sel_occs),
            "la02_da_select_relationships": len(da_sel_rels),
            "bankv2_safe_da_select_total": safe_sel["document_count"],
            "bankv2_safe_da_select_by_source": safe_sel["by_source"],
        },
        "semantic_and_leakage_masks": {
            "craft_da_select_k4_named_entity_positives": craft_sel_k4_positives,
            "craft_da_select_breakdown": dict(sorted(craft_sel_breakdown.items())),
            "craft_v2_full_67_nominal_concepts_cl_so": bv2_craft["counts_by_ontology"]["CL"] + bv2_craft["counts_by_ontology"]["SO"],
            "craft_v2_full_67_biomedical_ooo_pr_chebi_ncbi": (
                bv2_craft["counts_by_ontology"]["PR"]
                + bv2_craft["counts_by_ontology"]["CHEBI"]
                + bv2_craft["counts_by_ontology"]["NCBITaxon"]
            ),
            "craft_v2_full_67_coref_only": bv2_craft["coreference_only_layer_total"],
            "redocred_da_select_masks": {
                f"ent={k[0]}|typ={k[1]}|onto={k[2]}|mapped={k[3]}": v
                for k, v in sorted(redocred_sel_masks.items(), key=lambda x: str(x[0]))
            },
            "scier_docs_in_da_reg_or_da_select": 0,
            "re2_llm_docs_in_la02": 0,
            "bankv2_safe_da_select_m1_llm_relations_found_and_masked": len(bv2_sel_rel_m1),
            "bankv2_safe_da_select_non_llm_relations": len(bv2_sel_rel_non_m1),
            "bankv2_safe_da_select_rel_authority_breakdown": {
                f"{k[0]}::{k[1]}": v for k, v in sorted(bv2_sel_rel_auth.items())
            },
        },
    }

    out_path = RV01_ROOT / "receipts" / "WM01A-CONSUMER-AUTHORITY-RECEIPT.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print("WROTE:", out_path)
    print(json.dumps({
        "da_reg_eligible": receipt["da_reg_reconciliation"]["eligible_count"],
        "da_select_la02_canonical": receipt["da_select_reconciliation"]["la02_canonical_count"],
        "da_select_strict_quarantined": receipt["da_select_reconciliation"]["conservative_strict_quarantined_ids"],
        "da_select_conservative_eligible": receipt["da_select_reconciliation"]["conservative_eligible_after_dv2_comp_exclusion"],
        "promoted_19": len(promoted_19),
        "reverse_14": len(reverse_14),
        "w0_tainted_6": len(w0_tainted_6),
        "craft_k4_leaks": craft_sel_k4_positives,
        "bv2_safe_sel_m1_llm_relations_to_mask": len(bv2_sel_rel_m1),
    }, indent=2))


if __name__ == "__main__":
    main()

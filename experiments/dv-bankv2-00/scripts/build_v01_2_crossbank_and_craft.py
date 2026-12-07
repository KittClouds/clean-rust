"""Append-only V01.2 Hardening for DV-BANKV2-00:
1. Cross-Bank Partition Reconciliation & Safe Overlay (LA-00/01R x LA-02 x DV-BANKV2-00)
2. CRAFT Named-Entity vs Nominal-Concept Authority Overlay
3. DV VII / DV-EK-01 Generation Binding Contract (honest BLOCKED_MISSING_PREREQUISITE)
4. FRAME Disposition (DEFERRED_NON_BLOCKING)

Zero mutation of any V01 or V01.1 physical Parquet table, view, or receipt.
"""

import hashlib
import json
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

LA02_EXT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")
BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
NORM_ROOT = BANK_D_ROOT / "normalized"
CROSS_VIEW_ROOT = BANK_D_ROOT / "views" / "cross_bank_locked"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")
WM01A_ROOT = Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01")


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def main() -> None:
    t0 = time.perf_counter()
    CROSS_VIEW_ROOT.mkdir(parents=True, exist_ok=True)

    # 1. Load LA-02 canonical partitions & DV-BANKV2-00 documents
    la02_part = {}
    la02_comp = {}
    for part in ("DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH"):
        slug = part.lower().replace("-", "_")
        for r in pq.read_table(LA02_EXT / "partitions" / f"{slug}_documents.parquet", columns=["document_id", "component_root_id"]).to_pylist():
            la02_part[r["document_id"]] = part
            la02_comp[r["document_id"]] = r["component_root_id"]
    for r in pq.read_table(LA02_EXT / "regression" / "da_reg_documents.parquet", columns=["document_id", "la02_partition"]).to_pylist():
        la02_part[r["document_id"]] = r["la02_partition"]

    bv2_docs = pq.read_table(
        NORM_ROOT / "documents.parquet",
        columns=["document_id", "root_id", "component_root_id", "source_id", "partition", "native_split", "text_sha256"],
    ).to_pylist()
    bv2_by_comp = defaultdict(list)
    for d in bv2_docs:
        bv2_by_comp[d["component_root_id"]].append(d)

    # Reconcile all 2,277 DV-BANKV2-00 docs against LA-02 conservative authority
    conflict_counts = Counter()
    transition_all = defaultdict(lambda: defaultdict(int))
    transition_by_src = defaultdict(lambda: defaultdict(lambda: defaultdict(int)))
    safe_partition_by_doc = {}
    quarantined_from_fresh = []
    quarantined_from_nonfresh = []
    component_quarantined_aux = []

    # First pass: determine conservative role for every shared doc (Re-DocRED 902, CRAFT 67, GUM 227, LitBank 100)
    shared_conflicted_comps = set()
    for d in bv2_docs:
        did = d["document_id"]
        src = d["source_id"]
        bp = d["partition"]
        lp = la02_part.get(did)
        if lp is None:
            continue
        transition_all[lp][bp] += 1
        transition_by_src[src][lp][bp] += 1
        if lp == bp:
            conflict_counts["EXACT_MATCH"] += 1
            safe_partition_by_doc[did] = lp
        elif lp in ("DA-ACQ", "DA-CAL", "DA-SELECT") and bp == "DA-FRESH":
            conflict_counts["EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH"] += 1
            safe_partition_by_doc[did] = lp  # Conservative: pin to LA-02 non-fresh!
            quarantined_from_fresh.append(did)
            shared_conflicted_comps.add(d["component_root_id"])
        elif lp == "DA-FRESH" and bp in ("DA-ACQ", "DA-CAL", "DA-SELECT"):
            conflict_counts["LA02_FRESH_EXPOSED_IN_V2_NONFRESH"] += 1
            safe_partition_by_doc[did] = "DA-FRESH"  # Conservative: reserve LA-02 DA-FRESH!
            quarantined_from_nonfresh.append(did)
            shared_conflicted_comps.add(d["component_root_id"])
        else:
            conflict_counts["NON_FRESH_REASSIGNMENT"] += 1
            safe_partition_by_doc[did] = lp  # Pin to LA-02 canonical non-fresh!

    # Second pass: assign unshared Bank V2 docs (FantasyCoref 191, UNER 700, SciER 90)
    # Check if any unshared doc shares a DV2 component with a conflicted LA-02 DA-FRESH doc!
    la02_fresh_bv2_comps = {d["component_root_id"] for d in bv2_docs if la02_part.get(d["document_id"]) == "DA-FRESH"}
    for d in bv2_docs:
        did = d["document_id"]
        if did in safe_partition_by_doc:
            continue
        if d["source_id"] == "atlas:source:scier:acl2024":
            safe_partition_by_doc[did] = "LA2-X_RESTRICTED"
            continue
        if d["component_root_id"] in la02_fresh_bv2_comps and d["partition"] != "DA-FRESH":
            # Any aux doc in the same DV2 component as an LA-02 DA-FRESH doc is quarantined from dev/acq
            safe_partition_by_doc[did] = "QUARANTINED_COMPONENT_TAINT"
            component_quarantined_aux.append(did)
        else:
            safe_partition_by_doc[did] = d["partition"]

    # Verify ZERO root overlap across safe partitions!
    safe_by_part = defaultdict(list)
    for d in bv2_docs:
        safe_by_part[safe_partition_by_doc[d["document_id"]]].append(d)

    safe_parts_check = ("DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH", "DA-REG")
    safe_overlaps = {}
    for i in range(len(safe_parts_check)):
        for j in range(i + 1, len(safe_parts_check)):
            p1, p2 = safe_parts_check[i], safe_parts_check[j]
            r1 = {d["root_id"] for d in safe_by_part[p1]}
            r2 = {d["root_id"] for d in safe_by_part[p2]}
            ov = len(r1 & r2)
            safe_overlaps[f"{p1}__vs__{p2}"] = ov
            assert ov == 0, f"Safe overlay root overlap between {p1} and {p2}: {ov}"

    for p in safe_parts_check:
        slug = p.lower().replace("-", "_")
        (CROSS_VIEW_ROOT / f"safe_{slug}_doc_refs.json").write_text(
            json.dumps({
                "contract": "dv-bankv2.cross-bank-safe-partition/v1",
                "governing_authority": "LA-02-V01 for all shared Re-DocRED/CRAFT/GUM/LitBank roots",
                "partition": p,
                "document_count": len(safe_by_part[p]),
                "by_source": dict(Counter(d["source_id"] for d in safe_by_part[p])),
                "document_ids": sorted(d["document_id"] for d in safe_by_part[p]),
            }, indent=2) + "\n",
            encoding="utf-8",
        )

    cross_bank_receipt = {
        "contract": "dv-bankv2.cross-bank-partition-reconciliation/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "governing_policy": "LA-02-V01 canonical partitions govern all 969 shared Re-DocRED (902) + CRAFT (67) and 327 DA-REG (GUM+LitBank) roots; zero in-place mutation of V01/V01.1.",
        "shared_transition_matrix_all": {k: dict(v) for k, v in sorted(transition_all.items())},
        "shared_transition_matrix_by_source": {
            s: {k: dict(v) for k, v in sorted(m.items())}
            for s, m in sorted(transition_by_src.items())
        },
        "conflict_counts": dict(conflict_counts),
        "quarantined_from_v2_fresh_count": len(quarantined_from_fresh),
        "quarantined_from_v2_fresh_docs": sorted(quarantined_from_fresh),
        "quarantined_from_v2_nonfresh_count": len(quarantined_from_nonfresh),
        "quarantined_from_v2_nonfresh_docs": sorted(quarantined_from_nonfresh),
        "component_quarantined_aux_docs": sorted(component_quarantined_aux),
        "safe_partition_counts": {
            p: {"documents": len(safe_by_part[p]), "by_source": dict(Counter(d["source_id"] for d in safe_by_part[p]))}
            for p in safe_parts_check + ("LA2-X_RESTRICTED", "DA-REG-EXCLUDED")
        },
        "safe_cross_partition_root_overlaps": safe_overlaps,
    }
    (CROSS_VIEW_ROOT / "CROSS-BANK-SAFE-PARTITION-MANIFEST.json").write_text(json.dumps(cross_bank_receipt, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "CROSS-BANK-PARTITION-RECONCILIATION.json").write_text(json.dumps(cross_bank_receipt, indent=2) + "\n", encoding="utf-8")

    # 2. CRAFT Named-Entity vs Nominal-Concept Authority Overlay
    obs_tbl = pq.read_table(
        NORM_ROOT / "observations.parquet",
        columns=["observation_id", "document_id", "source_id", "annotation_layer", "native_label", "mention_kind", "dv_disposition", "surface_text", "entity_supervision_available", "type_supervision_available", "identity_supervision_available"],
    ).to_pylist()
    craft_obs = [o for o in obs_tbl if o["source_id"] == "atlas:source:craft:v5.0.2"]

    ONT_ROLE = {
        "CL": ("GROUNDED_NOMINAL_CONCEPT_CELL_TYPE", False, True, "Concept recognition + containment/identity ONLY; excluded from DV named-entity positive admission."),
        "UBERON": ("GROUNDED_NOMINAL_CONCEPT_ANATOMY", False, True, "Concept recognition + containment/identity ONLY; excluded from DV named-entity positive admission."),
        "SO": ("GROUNDED_NOMINAL_CONCEPT_SEQUENCE", False, True, "Concept recognition + containment/identity ONLY; excluded from DV named-entity positive admission."),
        "PR": ("BIOMEDICAL_CONCEPT_PROTEIN_GENE", False, True, "Biomedical domain OOO concept + identity ONLY; not DV K=4 Person/ORG/Place/NamedArtifact."),
        "CHEBI": ("BIOMEDICAL_CONCEPT_CHEMICAL", False, True, "Biomedical domain OOO concept + identity ONLY; not DV K=4 Person/ORG/Place/NamedArtifact."),
        "NCBITaxon": ("BIOMEDICAL_CONCEPT_ORGANISM", False, True, "Biomedical domain OOO organism/taxon concept + identity ONLY; not DV K=4."),
        "MONDO": ("BIOMEDICAL_CONCEPT_DISEASE", False, True, "Biomedical domain OOO disease concept + identity ONLY; not DV K=4."),
    }

    ont_counts = Counter()
    casing_by_ont = defaultdict(Counter)
    role_counts = Counter()
    craft_overlay_records = []
    for o in craft_obs:
        if o["entity_supervision_available"]:
            ont = o["native_label"].split(":", 1)[0]
            role, k4_ne, dom_concept, _ = ONT_ROLE[ont]
            ont_counts[ont] += 1
            role_counts[role] += 1
            cs = "lowercase" if o["surface_text"].islower() else ("uppercase" if o["surface_text"].isupper() else "mixed_or_cap")
            casing_by_ont[ont][cs] += 1
            craft_overlay_records.append({
                "observation_id": o["observation_id"],
                "ontology": ont,
                "authority_role": role,
                "dv_k4_named_entity": k4_ne,
                "domain_ontology_concept": dom_concept,
            })
        else:
            role = f"COREFERENCE_ONLY::{o['mention_kind']}"
            role_counts[role] += 1

    craft_audit = {
        "contract": "dv-bankv2.craft-concept-authority-audit/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "total_craft_observations": len(craft_obs),
        "concept_entity_layer_total": sum(ont_counts.values()),
        "coreference_only_layer_total": len(craft_obs) - sum(ont_counts.values()),
        "counts_by_ontology": dict(sorted(ont_counts.items())),
        "casing_by_ontology": {k: dict(v) for k, v in sorted(casing_by_ont.items())},
        "counts_by_authority_role": dict(sorted(role_counts.items())),
        "ontology_authority_rules": {
            k: {"authority_role": v[0], "dv_k4_named_entity": v[1], "domain_ontology_concept": v[2], "policy": v[3]}
            for k, v in ONT_ROLE.items()
        },
        "summary_verdict": "ZERO_DV_K4_NAMED_ENTITY_SUPERVISION_IN_CRAFT__SEPARATED_INTO_NOMINAL_CONCEPT_VS_BIOMEDICAL_OOO_VS_COREF_ONLY",
    }
    (WS_ROOT / "receipts" / "CRAFT-CONCEPT-AUTHORITY-AUDIT.json").write_text(json.dumps(craft_audit, indent=2) + "\n", encoding="utf-8")
    (CROSS_VIEW_ROOT / "CRAFT-CONCEPT-AUTHORITY-AUDIT.json").write_text(json.dumps(craft_audit, indent=2) + "\n", encoding="utf-8")

    # 3. DV VII / DV-EK-01 Generation Binding Contract (Honest BLOCKED_MISSING_PREREQUISITE)
    wm01a_rgm_path = WM01A_ROOT / "receipts" / "RECOGNITION-GENERATION-MANIFEST.json"
    wm01a_rgm = json.loads(wm01a_rgm_path.read_text(encoding="utf-8")) if wm01a_rgm_path.exists() else {}

    dv_vii_binding = {
        "contract": "dv-bankv2.dv-vii-ek01-generation-binding/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "binding_status": "BLOCKED_MISSING_PREREQUISITE_GENERATION",
        "silent_waiver_applied": False,
        "bank_side_frozen_anchors": {
            "bank_v01_run_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01:a001",
            "bank_v01_1_run_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001",
            "la02_run_key": "research:run:linguistic-atlas-la-02-discourse-foundation:la-02-discourse-v01:a001",
            "documents_parquet_sha256": sha256_file(NORM_ROOT / "documents.parquet"),
            "observations_parquet_sha256": sha256_file(NORM_ROOT / "observations.parquet"),
            "relationships_parquet_sha256": sha256_file(NORM_ROOT / "relationships.parquet"),
            "geometry_parquet_sha256": sha256_file(NORM_ROOT / "geometry.parquet"),
            "cross_bank_safe_manifest_sha256": sha256_file(WS_ROOT / "receipts" / "CROSS-BANK-PARTITION-RECONCILIATION.json"),
            "craft_concept_authority_sha256": sha256_file(WS_ROOT / "receipts" / "CRAFT-CONCEPT-AUTHORITY-AUDIT.json"),
        },
        "prerequisite_verification": {
            "DV_VII_composed_recognition": {
                "found": False,
                "expected_composition": "GE6 + RF3 + RF1 + BC1 + U4",
                "run_key": None,
                "model_artifact_sha256": None,
            },
            "DV_EK_01_exact_kernel": {
                "found": False,
                "expected_contract": "Exact flat-table open-addressed lookup kernel with semantic parity receipt",
                "run_key": None,
                "semantic_parity_receipt_sha256": None,
            },
            "wm01a_cross_check": {
                "path": str(wm01a_rgm_path),
                "status": wm01a_rgm.get("status"),
                "wa_g1_passed": wm01a_rgm.get("wa_g1_passed"),
            },
        },
        "frame_acquisition_status": {
            "disposition": "DEFERRED_NON_BLOCKING",
            "target_successor": "DV-BANKV2-01 (immutable successor when manual drop arrives)",
        },
        "unblock_condition": "Commission and verify DV VII + DV-EK-01 (or issue explicit Owner waiver in downstream consumer contract) and bind their run keys + SHA-256 receipts into a successor binding record.",
    }
    (WS_ROOT / "receipts" / "DV-VII-EK01-GENERATION-BINDING.json").write_text(json.dumps(dv_vii_binding, indent=2) + "\n", encoding="utf-8")
    (CROSS_VIEW_ROOT / "DV-VII-EK01-GENERATION-BINDING.json").write_text(json.dumps(dv_vii_binding, indent=2) + "\n", encoding="utf-8")

    print(f"V01.2 DONE in {time.perf_counter() - t0:.2f}s")
    print("Cross-bank conflicts:", dict(conflict_counts), "safe_overlaps:", safe_overlaps)
    print("CRAFT roles:", dict(role_counts))
    print("DV VII / DV-EK-01 status:", dv_vii_binding["binding_status"])


if __name__ == "__main__":
    main()

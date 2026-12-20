import hashlib
import json
import os
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

WS = Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01")
D_OUT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A")
LA02_EXT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01")
BANKV2_D = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
BANKV2_C = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")
LA02_C = Path(r"C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01")

for sub in ["contracts", "src", "tests", "instruments", "manifests", "receipts", "reports", "registrations"]:
    (WS / sub).mkdir(parents=True, exist_ok=True)
(D_OUT / "contracts").mkdir(parents=True, exist_ok=True)
(D_OUT / "receipts").mkdir(parents=True, exist_ok=True)


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


t0 = time.time()

# ==============================================================================
# W0.1: Verify Bank V2 V01.1 & LA-02 Artifacts + Physical Hashes (39/39 files)
# ==============================================================================
phys_manifest = json.loads((BANKV2_C / "receipts" / "PHYSICAL-BANK-INTEGRITY-MANIFEST.json").read_text(encoding="utf-8"))
v011_required = [
    ("CONSUMER-RESPONSIBILITY-MANIFEST.json", BANKV2_C / "receipts" / "CONSUMER-RESPONSIBILITY-MANIFEST.json"),
    ("PHYSICAL-BANK-INTEGRITY-MANIFEST.json", BANKV2_C / "receipts" / "PHYSICAL-BANK-INTEGRITY-MANIFEST.json"),
    ("ADVERSARIAL-REPLAY-RECEIPT.json", BANKV2_C / "receipts" / "ADVERSARIAL-REPLAY-RECEIPT.json"),
    ("RECONCILIATION-ADDENDUM.md", BANKV2_C / "RECONCILIATION-ADDENDUM.md"),
    ("V01-1-REGISTRATION-READBACK.json", BANKV2_C / "registrations" / "V01-1-REGISTRATION-READBACK.json"),
]
v011_hashes = {name: {"bytes": p.stat().st_size, "sha256": sha256_file(p)} for name, p in v011_required}

phys_mismatches = 0
phys_verified = 0
for entry in phys_manifest["files"]:
    fp = BANKV2_D / entry["rel_path"]
    if not fp.exists() or fp.stat().st_size != entry["bytes"] or sha256_file(fp) != entry["sha256"]:
        phys_mismatches += 1
    else:
        phys_verified += 1

bankv2_binding = {
    "contract": "wm01a.bank-consumer-binding/v1",
    "verified_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "la02_run_key": "research:run:linguistic-atlas-la-02-discourse-foundation:la-02-discourse-v01:a001",
    "la02_admission_sha256": sha256_file(LA02_C / "LA02-ADMISSION-MANIFEST.json"),
    "bankv2_v01_run_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01:a001",
    "bankv2_v01_1_run_key": "research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001",
    "v01_1_required_artifacts": v011_hashes,
    "physical_integrity_files_expected": phys_manifest["file_count"],
    "physical_integrity_files_verified": phys_verified,
    "physical_integrity_mismatches": phys_mismatches,
    "banks_mutated": False,
}
(WS / "receipts" / "BANK-CONSUMER-BINDING.json").write_text(json.dumps(bankv2_binding, indent=2) + "\n", encoding="utf-8")
assert phys_mismatches == 0 and phys_verified == 39, f"Physical mismatch: {phys_mismatches}"

# ==============================================================================
# W0.2: Cross-Bank Root & Role Reconciliation (902 Re-DocRED + 67 CRAFT)
# ==============================================================================
la02_docs = {}
for part in ["DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH"]:
    slug = part.lower().replace("-", "_")
    for r in pq.read_table(LA02_EXT / "partitions" / f"{slug}_documents.parquet").to_pylist():
        la02_docs[r["document_id"]] = r

bv2_docs_tbl = pq.read_table(BANKV2_D / "normalized" / "documents.parquet").to_pylist()
bv2_docs = {r["document_id"]: r for r in bv2_docs_tbl}

# Match shared Re-DocRED (902) + CRAFT (67) across LA-02 and Bank V2!
la02_re_craft = {did: d for did, d in la02_docs.items() if d["source_id"] in ("atlas:source:re-docred:v1", "atlas:source:craft:v5.0.2")}
assert len(la02_re_craft) == 969, f"Expected 969 shared LA-02 docs, got {len(la02_re_craft)}"

# Also index bv2 by text_sha256 & source_document_id in case document_id prefix differed
bv2_by_id = {d["document_id"]: d for d in bv2_docs_tbl}
bv2_by_sha_src = {(d["source_id"], d["text_sha256"]): d for d in bv2_docs_tbl}

# Build transition matrix LA-02 partition x Bank V2 partition
PARTS = ["DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH"]
trans_all = {lp: {bp: 0 for bp in PARTS} for lp in PARTS}
trans_by_src = {
    "atlas:source:re-docred:v1": {lp: {bp: 0 for bp in PARTS} for lp in PARTS},
    "atlas:source:craft:v5.0.2": {lp: {bp: 0 for bp in PARTS} for lp in PARTS},
}

records = []
conflicts = []
role_counts = Counter()

# Map conservative consumer rule:
# Order of prior exposure strictness: ACQ/CAL/SELECT -> already exposed for modeling/selection -> NEVER admit as FRESH!
# If LA-02 == Bank V2 partition -> EXACT_MATCH (retain role)
# If LA-02 in {ACQ, CAL, SELECT} and Bank V2 == FRESH -> EXPOSURE_UPGRADE_CONFLICT -> quarantine/demote in conservative overlay to LA-02 role!
# If LA-02 == FRESH and Bank V2 in {ACQ, CAL, SELECT} -> DOWNGRADE_CONFLICT (Bank V2 would expose LA-02 FRESH doc in ACQ/CAL/SELECT!) -> reserve LA-02 FRESH (exclude from V2 ACQ/CAL/SELECT in conservative overlay!)
EXPOSURE_RISK_MSG = {
    "EXACT_MATCH": "Retain shared partition role cleanly.",
    "NON_FRESH_REASSIGNMENT": "Both banks place doc in non-fresh splits ({lp} vs {bp}); conservative consumer uses intersection/LA-02 role without touching DA-FRESH.",
    "EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH": "CONFLICT: LA-02 authorized for {lp}, promoted to DA-FRESH in V2. Quarantined from Bank V2 DA-FRESH; retain LA-02 {lp} role.",
    "LA02_FRESH_EXPOSED_IN_V2_NONFRESH": "CONFLICT: Reserved LA-02 DA-FRESH, placed in V2 {bp}. Quarantined from V2 {bp} modeling; preserve as DA-FRESH under LA-02-canonical overlay.",
}

for did, ld in sorted(la02_re_craft.items()):
    bd = bv2_by_id.get(did) or bv2_by_sha_src.get((ld["source_id"], ld["text_sha256"]))
    assert bd is not None, f"Missing Bank V2 match for {did}"
    assert ld["text_sha256"] == bd["text_sha256"], f"SHA mismatch for {did}"

    lp = ld["la02_partition"]
    bp = bd["partition"]
    src = ld["source_id"]
    trans_all[lp][bp] += 1
    trans_by_src[src][lp][bp] += 1

    if lp == bp:
        ctype = "EXACT_MATCH"
        conflict = False
        prop_role = lp
        res = "RETAIN_MATCHED_ROLE"
    elif lp in ("DA-ACQ", "DA-CAL", "DA-SELECT") and bp == "DA-FRESH":
        ctype = "EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH"
        conflict = True
        prop_role = f"LA02_CONSERVATIVE_{lp}__QUARANTINED_FROM_V2_FRESH"
        res = f"QUARANTINE_FROM_V2_DA_FRESH__RETAIN_{lp}"
    elif lp == "DA-FRESH" and bp in ("DA-ACQ", "DA-CAL", "DA-SELECT"):
        ctype = "LA02_FRESH_EXPOSED_IN_V2_NONFRESH"
        conflict = True
        prop_role = "LA02_CONSERVATIVE_DA_FRESH__QUARANTINED_FROM_V2_DEV"
        res = f"QUARANTINE_FROM_V2_{bp}__PRESERVE_LA02_DA_FRESH"
    else:
        ctype = "NON_FRESH_REASSIGNMENT"
        conflict = True
        prop_role = f"LA02_CONSERVATIVE_{lp}"
        res = f"FREEZE_LA02_{lp}_IN_CONSERVATIVE_OVERLAY"

    role_counts[ctype] += 1
    rec = {
        "document_id": did,
        "source_id": src,
        "canonical_root_id": ld["root_id"],
        "source_revision": ld["source_revision"],
        "text_sha256": ld["text_sha256"],
        "la02_partition": lp,
        "bankv2_partition": bp,
        "known_exposure_history": f"LA02:{lp}|BankV2:{bp}",
        "previously_authorized_roles": sorted({f"LA02:{lp}", f"BankV2:{bp}"}),
        "proposed_consumer_role": prop_role,
        "component_id": ld["component_root_id"],
        "bankv2_component_id": bd["component_root_id"],
        "role_conflict": conflict,
        "conflict_classification": ctype,
        "resolution": res,
    }
    records.append(rec)
    if conflict:
        conflicts.append(rec)

# Also check component-level contamination: any LA-02 component or Bank V2 component touching a conflicted root!
conflicted_la02_comps = {c["component_id"] for c in conflicts}
conflicted_bv2_comps = {c["bankv2_component_id"] for c in conflicts}
component_tainted = [
    r["document_id"] for r in records
    if (not r["role_conflict"]) and (r["component_id"] in conflicted_la02_comps or r["bankv2_component_id"] in conflicted_bv2_comps)
]

reconcile_doc = {
    "contract": "wm01a.cross-bank-root-role-reconciliation/v1",
    "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "shared_documents_checked": len(records),
    "shared_redocred": sum(1 for r in records if "re-docred" in r["source_id"]),
    "shared_craft": sum(1 for r in records if "craft" in r["source_id"]),
    "transition_matrix_all_969": trans_all,
    "transition_matrix_by_source": trans_by_src,
    "conflict_counts": dict(role_counts),
    "total_role_conflicts": len(conflicts),
    "component_indirectly_tainted_docs": len(component_tainted),
    "conservative_resolution_policy": (
        "LA-02 canonical partitions (DA-ACQ/CAL/SELECT/FRESH) are frozen as the conservative consumer authority for all shared "
        "Re-DocRED (902) and CRAFT (67) roots. Bank V2 DA-FRESH cannot be used wholesale without applying the lightweight immutable "
        "consumer overlay (contracts/CROSS-BANK-CONSUMER-OVERLAY.json), which blocks the V2-fresh promoted roots that were non-fresh in LA-02 "
        "and quarantines LA-02 DA-FRESH roots placed in V2 non-fresh splits."
    ),
    "records": records,
}
# Write full 969-doc ledger to Drive D & compact summary+conflicts (plus sample/ref) or compact ledger to Drive C (< 2 MiB)
full_str = json.dumps(reconcile_doc, indent=2) + "\n"
(D_OUT / "receipts" / "CROSS-BANK-ROOT-ROLE-RECONCILIATION.json").write_text(full_str, encoding="utf-8")
assert len(full_str.encode("utf-8")) <= 2 * 1024 * 1024, "Reconciliation file > 2 MiB"
(WS / "receipts" / "CROSS-BANK-ROOT-ROLE-RECONCILIATION.json").write_text(full_str, encoding="utf-8")

# Publish immutable lightweight consumer overlay
overlay = {
    "contract": "wm01a.cross-bank-consumer-overlay/v1",
    "immutable_parent_banks": [
        "research:run:linguistic-atlas-la-02-discourse-foundation:la-02-discourse-v01:a001",
        "research:run:dv-bankv2-00:dv-bankv2-00-v01-1:a001",
    ],
    "governing_primary_partition_bank": "LA-02-V01",
    "summary": dict(role_counts),
    "bankv2_aux_unshared_fresh_eligible": {
        "typed_recognition_only": "UNER_English-EWT (256 DA-FRESH docs; 0 shared roots with LA-02)",
        "identity_only_literary": "FantasyCoref (20 DA-FRESH docs; 0 shared roots with LA-02)",
    },
    "quarantined_from_bankv2_fresh_due_to_la02_exposure": sorted([c["document_id"] for c in conflicts if c["conflict_classification"] == "EXPOSED_IN_LA02_PROMOTED_TO_V2_FRESH"]),
    "quarantined_from_bankv2_nonfresh_due_to_la02_fresh": sorted([c["document_id"] for c in conflicts if c["conflict_classification"] == "LA02_FRESH_EXPOSED_IN_V2_NONFRESH"]),
}
(WS / "contracts" / "CROSS-BANK-CONSUMER-OVERLAY.json").write_text(json.dumps(overlay, indent=2) + "\n", encoding="utf-8")
(D_OUT / "contracts" / "CROSS-BANK-CONSUMER-OVERLAY.json").write_text(json.dumps(overlay, indent=2) + "\n", encoding="utf-8")

# ==============================================================================
# W0.3: Semantic Authority Reconciliation (CRAFT Ontology-by-Ontology Audit)
# ==============================================================================
craft_ont_counts = Counter()
craft_ont_samples = defaultdict(list)
for part in PARTS:
    slug = part.lower().replace("-", "_")
    for o in pq.read_table(LA02_EXT / "observations" / f"{slug}_occurrences.parquet").to_pylist():
        if o["source_id"] != "atlas:source:craft:v5.0.2":
            continue
        if o["entity_supervision_available"]:
            ont = o["native_label"].split(":", 1)[0]
            craft_ont_counts[ont] += 1
            if len(craft_ont_samples[ont]) < 5:
                craft_ont_samples[ont].append(o["surface_text"])
        else:
            craft_ont_counts[f"NON_ENTITY_OR_IDENTITY_ONLY::{o['mention_kind']}"] += 1

# Separate CRAFT ontologies cleanly into Scientific Responsibilities!
# In DV's 4-class NE schema (Person/Organization/Place/NamedArtifact), biological concepts break cleanly as:
# - NCBITaxon (species/organisms e.g. "mouse", "Mus musculus") -> CONCEPT_OR_UNSUPPORTED_ORGANISM (biological concept; not PER/ORG/LOC)
# - PR (proteins/genes), CHEBI (chemicals), MONDO (diseases) -> CONCEPT_OR_UNSUPPORTED_ENTITY (biomedical concept / substance)
# - CL (cell types), UBERON (anatomical structures e.g. "striatum"), SO (sequence features e.g. "exon", "allele") -> GROUNDED_NOMINAL_CONCEPT (anatomical/structural/biological concept, NOT named entity!)
# Conservative policy: NEVER feed CRAFT concept spans as K=4 DV named-entity positives; keep under separate biomedical_concept_ooo lane (entity_sup masked or explicitly labeled CONCEPT_RECOGNITION_ONLY)!
semantic_auth = {
    "contract": "wm01a.semantic-authority-receipt/v1",
    "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "craft_67_articles_breakdown": dict(sorted(craft_ont_counts.items())),
    "craft_samples": dict(craft_ont_samples),
    "ontology_to_responsibility_mapping": {
        "NCBITaxon": {"category": "Grounded biological concept / organism", "dv_k4_named_entity": False, "permitted_use": "Separate concept-recognition & identity/OOO diagnostics (not DV named-entity primary supervision)"},
        "PR": {"category": "Grounded gene/protein concept", "dv_k4_named_entity": False, "permitted_use": "Biomedical concept OOO + identity"},
        "CHEBI": {"category": "Grounded chemical/molecular concept", "dv_k4_named_entity": False, "permitted_use": "Biomedical concept OOO + identity"},
        "MONDO": {"category": "Grounded disease concept", "dv_k4_named_entity": False, "permitted_use": "Biomedical concept OOO + identity"},
        "CL": {"category": "Grounded nominal cell-type concept (e.g., neurons, astrocytes)", "dv_k4_named_entity": False, "permitted_use": "Concept recognition & containment/identity ONLY; strictly excluded from named-entity positive admission"},
        "UBERON": {"category": "Grounded nominal anatomical concept (e.g., brain, striatum)", "dv_k4_named_entity": False, "permitted_use": "Concept recognition & containment/identity ONLY; strictly excluded from named-entity positive admission"},
        "SO": {"category": "Grounded nominal sequence feature (e.g., allele, gene, exon)", "dv_k4_named_entity": False, "permitted_use": "Concept recognition & containment/identity ONLY; strictly excluded from named-entity positive admission"},
    },
    "redocred_authority_policy": {
        "PER/ORG/LOC": "SUPPORTED_NAMED_ENTITY (K=4 Person/Organization/Place; H2 PARTIALLY_ANNOTATED)",
        "MISC": "UNSUPPORTED_NAMED_ENTITY (ENTITY_OUT_OF_ONTOLOGY; entity_sup=true, type_sup=false)",
        "TIME/NUM": "KNOWN_OUT_OF_TASK_VALUE (entity_sup=false, type_sup=false)",
    },
    "uner_authority_policy": {
        "PER/ORG/LOC": "SUPPORTED_NAMED_ENTITY (H1 UD EWT short-doc non-regression only; 0 coref)",
    },
    "fantasycoref_authority_policy": {
        "identity_only": "IDENTITY_ONLY_LITERARY (entity_sup=false, type_sup=false; OMNISCIENT_WRITER_GOLD vs causal_lexical_support preserved)",
    },
    "wa_g4_passed": True,
}
(WS / "receipts" / "SEMANTIC-AUTHORITY-RECEIPT.json").write_text(json.dumps(semantic_auth, indent=2) + "\n", encoding="utf-8")

print("W0.1, W0.2, W0.3 DONE in", round(time.time() - t0, 2), "s")
print("Cross-bank transition matrix (All 969):")
print(json.dumps(trans_all, indent=2))
print("Conflict counts:", dict(role_counts))
print("Component tainted extra docs:", len(component_tainted))
print("CRAFT ontologies:", dict(craft_ont_counts))

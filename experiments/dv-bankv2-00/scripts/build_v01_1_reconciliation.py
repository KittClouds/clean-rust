"""Append-only V01.1 Hardening: Responsibility-Stratified Consumer Manifests & Physical Bank Integrity Hashes.

Strictly non-mutating with respect to DV-BANKV2-00 normalized/*.parquet, partitions/*,
and existing views/la2_*_view.json artifacts.
"""

import hashlib
import json
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
NORM_ROOT = BANK_D_ROOT / "normalized"
PART_ROOT = BANK_D_ROOT / "partitions"
VIEW_ROOT = BANK_D_ROOT / "views"
OP_ROOT = VIEW_ROOT / "operational"
STRAT_ROOT = OP_ROOT / "stratified"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")

RESPONSIBILITY_BY_SOURCE = {
    "atlas:source:re-docred:v1": {
        "stratum": "joint_general_domain",
        "typing_supported": True,
        "identity_supported": True,
        "relations_supported": True,
        "discourse_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "PARTIALLY_ANNOTATED",
        "note": "Principal fresh joint general-domain supervision (K=4 PER/ORG/LOC + IDENTITY + Wikidata SEMANTIC_RELATION).",
    },
    "atlas:source:uner:en_ewt:v2": {
        "stratum": "typed_recognition_only",
        "typing_supported": True,
        "identity_supported": False,
        "relations_supported": False,
        "discourse_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "PARTIALLY_ANNOTATED",
        "note": "Typed recognition only (PER/ORG/LOC); zero coreference/identity or NamedArtifact supervision.",
    },
    "atlas:source:fantasycoref:v1": {
        "stratum": "identity_only_literary",
        "typing_supported": False,
        "identity_supported": True,
        "relations_supported": False,
        "discourse_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "note": "Literary identity supervision only (OMNISCIENT_WRITER_GOLD vs causal_lexical_support); zero NER typing.",
    },
    "atlas:source:craft:v5.0.2": {
        "stratum": "biomedical_ooo_plus_identity",
        "typing_supported": False,
        "identity_supported": True,
        "relations_supported": True,
        "discourse_geometry": "original_paragraph_geometry",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "note": "Biomedical OOO entities (type_supervision_available=false) + IDENTITY + APPOSITION + nested CONTAINMENT.",
    },
}


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def build_operational_projection(docs: list[dict]) -> list[dict]:
    return [
        {
            "document_id": d["document_id"],
            "root_id": d["root_id"],
            "source_id": d["source_id"],
            "partition": d["partition"],
            "coordinate_origin": d["coordinate_origin"],
            "paragraph_geometry": d["paragraph_geometry"],
            "byte_length": d["byte_length"],
            "text_sha256": d["text_sha256"],
        }
        for d in sorted(docs, key=lambda x: x["document_id"])
    ]


def main() -> None:
    t0 = time.perf_counter()
    STRAT_ROOT.mkdir(parents=True, exist_ok=True)

    docs = pq.read_table(
        NORM_ROOT / "documents.parquet",
        columns=[
            "document_id", "root_id", "component_root_id", "source_id", "partition",
            "coordinate_origin", "paragraph_geometry", "byte_length", "text_sha256",
            "sentence_count", "token_count", "authority_tier", "coverage_status",
        ],
    ).to_pylist()

    partitions = ("DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH")
    strata_counts = defaultdict(lambda: defaultdict(int))
    excluded_scier_counts = defaultdict(int)
    stratified_files = []

    for part in partitions:
        part_docs = [d for d in docs if d["partition"] == part]
        slug_p = part.lower().replace("-", "_")
        by_stratum = defaultdict(list)
        for d in part_docs:
            src = d["source_id"]
            if src == "atlas:source:scier:acl2024":
                excluded_scier_counts[part] += 1
                continue
            spec = RESPONSIBILITY_BY_SOURCE[src]
            strata_counts[part][spec["stratum"]] += 1
            by_stratum[spec["stratum"]].append(d)

        for stratum, s_docs in sorted(by_stratum.items()):
            proj = build_operational_projection(s_docs)
            out_p = STRAT_ROOT / f"{slug_p}__{stratum}.json"
            src_id = s_docs[0]["source_id"]
            spec = RESPONSIBILITY_BY_SOURCE[src_id]
            out_p.write_text(
                json.dumps({
                    "contract": "dv-bankv2.responsibility-stratified-view/v1",
                    "partition": part,
                    "stratum": stratum,
                    "source_id": src_id,
                    "capabilities": {
                        "typing_supported": spec["typing_supported"],
                        "identity_supported": spec["identity_supported"],
                        "relations_supported": spec["relations_supported"],
                        "discourse_geometry": spec["discourse_geometry"],
                        "coverage_status": spec["coverage_status"],
                    },
                    "note": spec["note"],
                    "document_count": len(proj),
                    "documents": proj,
                }, indent=2) + "\n",
                encoding="utf-8",
            )
            stratified_files.append(str(out_p.relative_to(BANK_D_ROOT)))

    consumer_manifest = {
        "contract": "dv-bankv2.consumer-responsibility-manifest/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "scientific_rule": (
            "DV-BANKV2-00 is a collection of separated scientific responsibilities, NOT a single homogeneous "
            "training or evaluation population. For example, DA-FRESH contains 431 cleared operational documents "
            "(excluding 10 restricted SciER papers in LA2-X), of which ONLY 133 (Re-DocRED) carry fresh joint "
            "general-domain K=4 typing + identity supervision."
        ),
        "responsibility_definitions": RESPONSIBILITY_BY_SOURCE,
        "partition_responsibility_breakdown": {
            part: {
                "total_partition_docs": sum(strata_counts[part].values()) + excluded_scier_counts[part],
                "cleared_operational_docs": sum(strata_counts[part].values()),
                "excluded_scier_la2x_docs": excluded_scier_counts[part],
                "by_responsibility_stratum": dict(sorted(strata_counts[part].items())),
            }
            for part in partitions
        },
        "historical_regression_da_reg": {
            "partition": "DA-REG",
            "lane": "LA2-H",
            "documents": sum(1 for d in docs if d["partition"] == "DA-REG"),
            "excluded_gum_doc": [d["document_id"] for d in docs if d["partition"] == "DA-REG-EXCLUDED"],
            "exposure_status": "EXPOSED_REGRESSION_ONLY",
        },
        "stratified_view_files": sorted(stratified_files),
    }
    (OP_ROOT / "CONSUMER-RESPONSIBILITY-MANIFEST.json").write_text(json.dumps(consumer_manifest, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "CONSUMER-RESPONSIBILITY-MANIFEST.json").write_text(json.dumps(consumer_manifest, indent=2) + "\n", encoding="utf-8")

    # Physical Bank Integrity Manifest: exact byte sizes + SHA-256 for ALL Parquet tables, partitions, views & manifests
    physical_entries = []
    target_globs = [
        ("normalized", NORM_ROOT.glob("*.parquet")),
        ("partitions", PART_ROOT.glob("*.json")),
        ("views", VIEW_ROOT.glob("*.json")),
        ("views_operational", OP_ROOT.glob("*.json")),
        ("views_stratified", STRAT_ROOT.glob("*.json")),
        ("sources_manifests", (BANK_D_ROOT / "sources" / "manifests").glob("*")),
    ]
    for group_name, paths in target_globs:
        for p in sorted(paths):
            if p.is_file():
                physical_entries.append({
                    "group": group_name,
                    "rel_path": str(p.relative_to(BANK_D_ROOT)),
                    "bytes": p.stat().st_size,
                    "sha256": sha256_file(p),
                })

    integrity_manifest = {
        "contract": "dv-bankv2.physical-bank-integrity/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "drive_d_root": str(BANK_D_ROOT),
        "file_count": len(physical_entries),
        "total_verified_bytes": sum(e["bytes"] for e in physical_entries),
        "files": physical_entries,
    }
    (BANK_D_ROOT / "receipts" / "PHYSICAL-BANK-INTEGRITY-MANIFEST.json").write_text(json.dumps(integrity_manifest, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "PHYSICAL-BANK-INTEGRITY-MANIFEST.json").write_text(json.dumps(integrity_manifest, indent=2) + "\n", encoding="utf-8")
    print(f"V01.1 manifests DONE in {time.perf_counter() - t0:.2f}s | physical files hashed={len(physical_entries)}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Independent GNRF v2 size model computed from a GNRF v1 artifact's logical content.

The model applies the GNRF v2 primitive widths documented in
reports/GNRF-V2-FORMAT-SPECIFICATION-V01.md to the decoded logical fields of the
v1 artifact and sums them per field. It does not read any v2 bytes. Agreement
with the measured v2 section lengths validates the specification's layout
arithmetic, and the per-field sums give the binary payload estimate required by
the persistent-state census.

Usage: casting_v2_size_model.py <v1-artifact.gnr> <out.json>
"""

import hashlib
import json
import struct
import sys
from pathlib import Path

HEADER_BYTES = 156
NS_COUNT = 5


def s_len(text: str) -> int:
    return 4 + len(text.encode("utf-8"))


def u64vec(n: int) -> int:
    return 8 + 8 * n


def u32vec(n: int) -> int:
    return 8 + 4 * n


def boolvec(n: int) -> int:
    return 8 + n


def dictionary(entries) -> int:
    return 8 + sum(s_len(key) + 4 for key, _ in entries)


def postings(lists) -> int:
    return 8 + sum(8 + 8 * len(rows) for rows in lists)


def positions(pos) -> dict:
    total = 4
    per_ns = []
    for ns in pos["namespaces"]:
        offsets = u32vec(len(ns["offsets"]))
        directory = 8 + 12 * len(ns["directory"])
        encoded = 8 + len(ns["encoded_spans"])
        for value in ns["encoded_spans"]:
            if not (0 <= value <= 255):
                raise ValueError("encoded span value outside one byte")
        per_ns.append(offsets + directory + encoded)
        total += offsets + directory + encoded
    return {"total": total, "per_namespace": per_ns}


def helpers(docs) -> int:
    return 8 + sum(8 + 9 * len(rows) for rows in docs)


def temporal(rows) -> int:
    total = 8
    for from_value, to_value, group in rows:
        total += 1 + (8 if from_value is not None else 0)
        total += 1 + (8 if to_value is not None else 0)
        total += 1 + (4 if group is not None else 0)
    return total


def metadata_size(meta) -> dict:
    fields = {
        "tag": 4,
        "generation_id": s_len(meta["generation_id"]),
        "configuration_id": s_len(meta["configuration_id"]),
        "configuration_sha256": 32,
        "multi_field": 1,
        "source_count": 8,
        "sources": 0,
    }
    per_source = 0
    for src in meta["sources"]:
        per_source += (s_len(src["namespace"]) + s_len(src["resource_id"])
                       + 8 + 8 + 32 + 4)
    fields["sources"] = per_source
    return {"total": sum(fields.values()), "fields": fields}


def state_size(state) -> dict:
    lit_dict = state["lit_dict"]
    alias_dict = state["alias_dict"]
    morph_dict = state["morph_dict"]
    stem_dict = state["stem_dict"]
    compound_dict = state["compound_dict"]
    fields = {
        "schema_tag": 4,
        "external_ids": u64vec(len(state["external_ids"])),
        "doc_text_bytes": u64vec(len(state["doc_text_bytes"])),
        "doc_tok_counts": u64vec(len(state["doc_tok_counts"])),
        "doc_att_bytes": u64vec(len(state["doc_att_bytes"])),
        "doc_is_stale": boolvec(len(state["doc_is_stale"])),
        "lit_dict": dictionary(lit_dict),
        "lit_df": u32vec(len(state["lit_df"])),
        "lit_postings": postings(state["lit_postings"]),
        "pos": positions(state["pos"])["total"],
        "alias_dict": dictionary(alias_dict),
        "alias_postings": postings(state["alias_postings"]),
        "morph_dict": dictionary(morph_dict),
        "morph_postings": postings(state["morph_postings"]),
        "helper_docs": helpers(state["helper_docs"]),
        "temporal_docs": temporal(state["temporal_docs"]),
        "n_rev_groups": 8,
        "text_stale_marker": boolvec(len(state["text_stale_marker"])),
        "stem_dict": dictionary(stem_dict),
        "stem_postings": postings(state["stem_postings"]),
        "compound_dict": dictionary(compound_dict),
        "compound_postings": postings(state["compound_postings"]),
    }
    per_namespace = positions(state["pos"])["per_namespace"]
    return {"total": sum(fields.values()), "fields": fields,
            "positions_per_namespace": per_namespace}


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    artifact = Path(sys.argv[1])
    raw = artifact.read_bytes()
    if raw[:8] != b"GNRF0001":
        raise ValueError("not a GNRF v1 artifact")
    _version, metadata_len, state_len = struct.unpack_from("<IQQ", raw, 8)
    metadata_end = HEADER_BYTES + metadata_len
    state_end = metadata_end + state_len
    if state_end != len(raw):
        raise ValueError("section lengths do not reconcile")
    if hashlib.sha256(raw[HEADER_BYTES:metadata_end]).digest() != raw[28:60]:
        raise ValueError("metadata digest mismatch")
    if hashlib.sha256(raw[metadata_end:state_end]).digest() != raw[92:124]:
        raise ValueError("state digest mismatch")
    meta = json.loads(raw[HEADER_BYTES:metadata_end])
    state = json.loads(raw[metadata_end:state_end])
    del raw
    meta_model = metadata_size(meta)
    state_model = state_size(state)
    receipt = {
        "schema": "genesis.foundry.casting.v2-size-model/v1",
        "artifact": artifact.name,
        "v1_artifact_bytes": HEADER_BYTES + metadata_len + state_len,
        "modelled_metadata_section_bytes": meta_model["total"],
        "modelled_state_section_bytes": state_model["total"],
        "modelled_v2_total_bytes": 184 + meta_model["total"] + (-(184 + meta_model["total"]) % 8) + state_model["total"],
        "metadata_fields": meta_model["fields"],
        "state_fields": state_model["fields"],
        "positions_per_namespace_bytes": state_model["positions_per_namespace"],
        "document_count": len(state["external_ids"]),
        "dictionary_terms": sum(len(state[k]) for k in ("lit_dict", "alias_dict", "morph_dict", "stem_dict", "compound_dict")),
        "posting_incidences": sum(len(row) for k in ("lit_postings", "alias_postings", "morph_postings", "stem_postings", "compound_postings") for row in state[k]),
    }
    out = Path(sys.argv[2])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"modelled_metadata": meta_model["total"], "modelled_state": state_model["total"]}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

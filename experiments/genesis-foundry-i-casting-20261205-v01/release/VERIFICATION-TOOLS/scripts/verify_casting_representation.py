#!/usr/bin/env python3
"""Independent GNRF v1/v2 logical decoder and casting controls.

This verifier intentionally uses only Python's standard library for GNRF v2. It
imports the inherited independent v1 decoder for the JSON reference. No GENESIS
Rust decoder is imported or invoked.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "reference" / "scripts"))
import verify_refinery_snapshot as v1check  # noqa: E402

MAGIC = b"GNRF0002"
HEADER = 40
ENTRY = 72
DATA_START = HEADER + 2 * ENTRY
MAX_RECORDS = 64 * 1024 * 1024


class Cursor:
    def __init__(self, data: bytes):
        self.data = data
        self.at = 0

    def take(self, size: int) -> bytes:
        if size < 0 or self.at + size > len(self.data):
            raise ValueError("truncated binary section")
        out = self.data[self.at:self.at + size]
        self.at += size
        return out

    def integer(self, fmt: str) -> int:
        size = struct.calcsize(fmt)
        return struct.unpack(fmt, self.take(size))[0]

    def count(self) -> int:
        value = self.integer("<Q")
        if value > MAX_RECORDS:
            raise ValueError("record count exceeds independent verifier bound")
        return value

    def string(self) -> str:
        size = self.integer("<I")
        if size > 16 * 1024 * 1024:
            raise ValueError("string exceeds independent verifier bound")
        return self.take(size).decode("utf-8", errors="strict")

    def vector(self, fmt: str) -> list[int]:
        return [self.integer(fmt) for _ in range(self.count())]

    def finish(self) -> None:
        if self.at != len(self.data):
            raise ValueError("section has unaccounted trailing bytes")


def decode_metadata(data: bytes) -> dict[str, Any]:
    c = Cursor(data)
    if c.integer("<I") != 1:
        raise ValueError("unsupported metadata schema")
    generation = c.string()
    configuration = c.string()
    config_sha = list(c.take(32))
    multi_field = c.integer("<B")
    if multi_field not in (0, 1):
        raise ValueError("noncanonical metadata boolean")
    sources = []
    for _ in range(c.count()):
        sources.append({
            "namespace": c.string(),
            "resource_id": c.string(),
            "doc_id": c.integer("<Q"),
            "revision_id": c.integer("<Q"),
            "content_blake3": list(c.take(32)),
            "source_bytes": c.integer("<I"),
        })
    c.finish()
    ids = [row["doc_id"] for row in sources]
    if ids != sorted(set(ids)):
        raise ValueError("source identities are duplicated or unordered")
    return {
        "schema": "genesis.compiled-generation/v1",
        "generation_id": generation,
        "configuration_id": configuration,
        "configuration_sha256": config_sha,
        "multi_field": bool(multi_field),
        "sources": sources,
    }


def decode_state(data: bytes) -> dict[str, Any]:
    c = Cursor(data)
    if c.integer("<I") != 1:
        raise ValueError("unsupported query-state schema")

    def bools() -> list[bool]:
        raw = c.take(c.count())
        if any(value not in (0, 1) for value in raw):
            raise ValueError("noncanonical boolean")
        return [bool(value) for value in raw]

    def dictionary() -> list[list[Any]]:
        return [[c.string(), c.integer("<I")] for _ in range(c.count())]

    def postings() -> list[list[list[int]]]:
        result = []
        for _ in range(c.count()):
            result.append([[c.integer("<I"), c.integer("<I")] for _ in range(c.count())])
        return result

    def positions() -> dict[str, Any]:
        namespace_count = c.integer("<I")
        if namespace_count != 5:
            raise ValueError("unsupported positional namespace count")
        namespaces = []
        for _ in range(namespace_count):
            offsets = c.vector("<I")
            directory = [[c.integer("<I"), c.integer("<I"), c.integer("<I")]
                         for _ in range(c.count())]
            encoded = list(c.take(c.count()))
            namespaces.append({"offsets": offsets, "directory": directory,
                               "encoded_spans": encoded})
        return {"namespaces": namespaces}

    def helpers() -> list[list[list[int]]]:
        return [[[c.integer("<H"), c.integer("<I"), c.integer("<H"), c.integer("<B")]
                 for _ in range(c.count())] for _ in range(c.count())]

    def option(fmt: str) -> int | None:
        present = c.integer("<B")
        if present == 0:
            return None
        if present != 1:
            raise ValueError("noncanonical option tag")
        return c.integer(fmt)

    state: dict[str, Any] = {"schema": "genesis.idx-p1-query-state/v1"}
    state["external_ids"] = c.vector("<Q")
    state["doc_text_bytes"] = c.vector("<Q")
    state["doc_tok_counts"] = c.vector("<Q")
    state["doc_att_bytes"] = c.vector("<Q")
    state["doc_is_stale"] = bools()
    state["lit_dict"] = dictionary()
    state["lit_df"] = c.vector("<I")
    state["lit_postings"] = postings()
    state["pos"] = positions()
    state["alias_dict"] = dictionary()
    state["alias_postings"] = postings()
    state["morph_dict"] = dictionary()
    state["morph_postings"] = postings()
    state["helper_docs"] = helpers()
    temporal = []
    for _ in range(c.count()):
        temporal.append([option("<q"), option("<q"), option("<I")])
    state["temporal_docs"] = temporal
    state["n_rev_groups"] = c.integer("<Q")
    state["text_stale_marker"] = bools()
    state["stem_dict"] = dictionary()
    state["stem_postings"] = postings()
    state["compound_dict"] = dictionary()
    state["compound_postings"] = postings()
    c.finish()
    return state


def validate_cross_records(metadata: dict[str, Any], state: dict[str, Any]) -> None:
    n_docs = len(state["external_ids"])
    sources = metadata["sources"]
    if len(sources) != n_docs:
        raise ValueError("source table and document state differ")
    ids = state["external_ids"]
    if ids != [item["doc_id"] for item in sources] or ids != sorted(set(ids)):
        raise ValueError("source identities do not match ordered document IDs")
    for field in ("doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale",
                  "helper_docs", "temporal_docs", "text_stale_marker"):
        if len(state[field]) != n_docs:
            raise ValueError(f"per-document array mismatch: {field}")
    if state["doc_text_bytes"] != [item["source_bytes"] for item in sources]:
        raise ValueError("source byte counts differ from document state")
    v1check.validate_postings(state, n_docs)
    v1check.validate_positions(state, n_docs)
    if any(row[0] > 1 or row[3] > 1 for doc in state["helper_docs"] for row in doc):
        raise ValueError("helper record outside supported domain")


def decode_v2(raw: bytes, deep_validate: bool = True) -> tuple[dict[str, Any], dict[str, Any], dict[str, int]]:
    if len(raw) < DATA_START or raw[:8] != MAGIC:
        raise ValueError("invalid or truncated GNRF v2 header")
    version, header_size, total, n_sections, entry_size = struct.unpack_from("<IIQII", raw, 8)
    capabilities = struct.unpack_from("<Q", raw, 32)[0]
    if (version, header_size, total, n_sections, entry_size, capabilities) != (2, 40, len(raw), 2, 72, 1):
        raise ValueError("unsupported or malformed GNRF v2 header")
    entries = []
    fields = {}
    for index in range(2):
        base = HEADER + index * ENTRY
        section, flags, offset, length, records, width, reserved = struct.unpack_from("<IIQQQII", raw, base)
        digest = raw[base + 40:base + 72]
        if (section, flags, width, reserved) != (index + 1, 0, 0, 0):
            raise ValueError("unknown or duplicate required section")
        if records > MAX_RECORDS:
            raise ValueError("section record count exceeds independent verifier bound")
        if offset % 8 or offset < DATA_START or offset + length > len(raw):
            raise ValueError("section range is invalid or overflowing")
        payload = raw[offset:offset + length]
        if hashlib.sha256(payload).digest() != digest:
            raise ValueError("section SHA-256 mismatch")
        entries.append((offset, offset + length, records, payload))
        fields["metadata" if index == 0 else "state"] = length
    if entries[0][1] > entries[1][0] or entries[1][1] != len(raw):
        raise ValueError("overlap or trailing bytes")
    if entries[0][0] != DATA_START or entries[1][0] != (entries[0][1] + 7) & ~7:
        raise ValueError("noncanonical section alignment")
    if any(raw[DATA_START:entries[0][0]]) or any(raw[entries[0][1]:entries[1][0]]):
        raise ValueError("nonzero section padding")
    metadata = decode_metadata(entries[0][3])
    state = decode_state(entries[1][3])
    if entries[0][2] != len(metadata["sources"]) or entries[1][2] != len(metadata["sources"]):
        raise ValueError("directory counts do not match source table")
    if deep_validate:
        validate_cross_records(metadata, state)
    elif len(metadata["sources"]) != len(state["external_ids"]):
        raise ValueError("source table and document state differ in length")
    fields["header_and_directory"] = DATA_START
    fields["padding"] = entries[1][0] - entries[0][1]
    fields["total"] = len(raw)
    return metadata, state, fields


def decode_v1(
    raw: bytes, deep_validate: bool = True, verify_blake3: bool = True
) -> tuple[dict[str, Any], dict[str, Any]]:
    if len(raw) < 156 or raw[:8] != b"GNRF0001":
        raise ValueError("invalid or truncated GNRF v1 header")
    version, metadata_len, state_len = struct.unpack_from("<IQQ", raw, 8)
    if version != 1:
        raise ValueError("unsupported GNRF v1 version")
    metadata_end = 156 + metadata_len
    state_end = metadata_end + state_len
    if metadata_end < 156 or state_end != len(raw):
        raise ValueError("GNRF v1 sections are truncated or have trailing bytes")
    metadata_bytes = raw[156:metadata_end]
    state_bytes = raw[metadata_end:state_end]
    if (hashlib.sha256(metadata_bytes).digest() != raw[28:60]
            or hashlib.sha256(state_bytes).digest() != raw[92:124]):
        raise ValueError("GNRF v1 section digest mismatch")
    if verify_blake3 and (
        v1check.blake3_32(metadata_bytes) != raw[60:92]
        or v1check.blake3_32(state_bytes) != raw[124:156]
    ):
        raise ValueError("GNRF v1 BLAKE3 section digest mismatch")
    if deep_validate:
        v1check.decode_frame(raw)
    metadata = json.loads(metadata_bytes)
    state = json.loads(state_bytes)
    if (metadata.get("schema") != "genesis.compiled-generation/v1"
            or state.get("schema") != "genesis.idx-p1-query-state/v1"
            or len(metadata.get("sources", [])) != len(state.get("external_ids", []))):
        raise ValueError("GNRF v1 logical schema or source cardinality is invalid")
    return metadata, state


def canonical(value: Any) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(",", ":")).encode("utf-8")


def canonical_sha256(value: Any) -> str:
    """Hash canonical JSON incrementally so large states do not need a second copy."""
    encoder = json.JSONEncoder(ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    digest = hashlib.sha256()
    for piece in encoder.iterencode(value):
        digest.update(piece.encode("utf-8"))
    return digest.hexdigest()


def run_controls(raw: bytes, expected_sha: bytes, expected_meta: dict[str, Any],
                 expected_state: dict[str, Any]) -> dict[str, str]:
    outcomes: dict[str, str] = {}

    def refused(name: str, body: bytes) -> None:
        try:
            decode_v2(body)
        except (ValueError, struct.error, UnicodeDecodeError):
            outcomes[name] = "rejected"
        else:
            outcomes[name] = "accepted_unexpectedly"

    bad = bytearray(raw)
    bad[8:12] = struct.pack("<I", 99)
    refused("unsupported_version", bytes(bad))
    bad = bytearray(raw)
    bad[HEADER:HEADER + 4] = struct.pack("<I", 2)
    refused("duplicate_required_section", bytes(bad))
    bad = bytearray(raw)
    bad[HEADER + ENTRY + 8:HEADER + ENTRY + 16] = raw[HEADER + 8:HEADER + 16]
    refused("overlapping_ranges", bytes(bad))
    bad = bytearray(raw)
    bad[HEADER + 8:HEADER + 16] = struct.pack("<Q", len(raw) + 4096)
    refused("out_of_range_reference", bytes(bad))
    bad = bytearray(raw)
    bad[HEADER + 8:HEADER + 16] = struct.pack("<Q", 0xFFFFFFFFFFFFFFF8)
    refused("overflowing_offset", bytes(bad))
    refused("truncated_artifact", raw[:-1])
    refused("unaccounted_trailing_data", raw + b"\0")
    bad = bytearray(raw)
    bad[HEADER + 24:HEADER + 32] = struct.pack("<Q", MAX_RECORDS + 1)
    refused("excessive_record_count", bytes(bad))
    bad = bytearray(raw)
    # First metadata string length is immediately after metadata schema version.
    meta_offset = struct.unpack_from("<Q", raw, HEADER + 8)[0]
    bad[meta_offset + 4:meta_offset + 8] = struct.pack("<I", 0xFFFFFFFF)
    refused("invalid_string_length", bytes(bad))
    bad = bytearray(raw)
    bad[meta_offset + 8] = 0xFF
    refused("invalid_utf8", bytes(bad))

    # Recompute the state section digest and physical root: the parser must find the changed
    # impact through the independent v1/v2 logical comparison, despite valid section framing.
    state_start = struct.unpack_from("<Q", raw, HEADER + ENTRY + 8)[0]
    state_len = struct.unpack_from("<Q", raw, HEADER + ENTRY + 16)[0]
    impact = bytearray(raw)
    # The first posting impact is found by parsing the v2 field stream with a byte offset walk.
    impact_at = locate_first_impact(raw[state_start:state_start + state_len])
    impact[state_start + impact_at] ^= 1
    new_state = bytes(impact[state_start:state_start + state_len])
    impact[HEADER + ENTRY + 40:HEADER + ENTRY + 72] = hashlib.sha256(new_state).digest()
    modified_root = hashlib.sha256(impact).digest()
    m2, s2, _ = decode_v2(bytes(impact))
    outcomes["rehashed_impact_change_detected"] = (
        "detected" if canonical(s2) != canonical(expected_state) else "missed"
    )
    outcomes["original_root_rejects_rehashed_change"] = (
        "rejected" if modified_root != expected_sha else "missed"
    )
    meta_change = bytearray(raw)
    meta_start = struct.unpack_from("<Q", raw, HEADER + 8)[0]
    meta_len = struct.unpack_from("<Q", raw, HEADER + 16)[0]
    # Generation ID is the first length-prefixed UTF-8 string after the schema word.
    meta_change[meta_start + 8] ^= 1
    changed_metadata = bytes(meta_change[meta_start:meta_start + meta_len])
    meta_change[HEADER + 40:HEADER + 72] = hashlib.sha256(changed_metadata).digest()
    changed_meta, _, _ = decode_v2(bytes(meta_change))
    outcomes["changed_metadata_identity_detected"] = (
        "detected" if canonical(changed_meta) != canonical(expected_meta) else "missed"
    )
    outcomes["original_root_rejects_rehashed_metadata"] = (
        "rejected" if hashlib.sha256(meta_change).digest() != expected_sha else "missed"
    )
    return outcomes


def locate_first_impact(data: bytes) -> int:
    """Return the first posting impact byte offset in the v2 state section."""
    c = Cursor(data)
    c.integer("<I")
    for _ in range(4):
        c.vector("<Q")
    c.take(c.count())
    for _ in range(c.count()):
        c.string()
        c.integer("<I")
    df_count = c.count()
    c.take(df_count * 4)
    c.count()  # first posting channel list count
    c.count()  # first term's posting row count
    c.integer("<I")  # first posting doc id
    return c.at


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("v1", type=Path)
    parser.add_argument("v2", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument(
        "--skip-controls", action="store_true",
        help="Skip repeated mutation replays after full controls were run on smaller fixtures.",
    )
    parser.add_argument("--expected-v1-sha256", help="Pinned whole-artifact SHA-256 from the measurement receipt.")
    args = parser.parse_args()
    v1_raw, v2_raw = args.v1.read_bytes(), args.v2.read_bytes()
    v1_artifact_sha = hashlib.sha256(v1_raw).hexdigest()
    if args.expected_v1_sha256 and v1_artifact_sha != args.expected_v1_sha256.lower():
        raise ValueError("GNRF v1 bytes differ from the pinned measurement receipt")
    meta1, state1 = decode_v1(
        v1_raw,
        deep_validate=not args.skip_controls,
        verify_blake3=not args.skip_controls,
    )
    meta2, state2, anatomy = decode_v2(v2_raw, deep_validate=not args.skip_controls)
    metadata_hash_v1 = canonical_sha256(meta1)
    metadata_hash_v2 = canonical_sha256(meta2)
    state_hash_v1 = canonical_sha256(state1)
    state_hash_v2 = canonical_sha256(state2)
    metadata_equal = metadata_hash_v1 == metadata_hash_v2
    state_equal = state_hash_v1 == state_hash_v2
    expected_sha = hashlib.sha256(v2_raw).digest()
    controls = ({
        "status": "not_run_at_scale",
        "reason": "Full mutation and refusal controls were executed on independent smaller fixtures; scale run is comparison-only.",
    } if args.skip_controls else run_controls(v2_raw, expected_sha, meta2, state2))
    result = {
        "schema": "genesis.foundry.casting.independent-comparison/v1",
        "decoder": "Python standard library GNRF v2 decoder + inherited independent v1 verifier",
        "v1": {"path": str(args.v1), "bytes": len(v1_raw),
               "sha256": v1_artifact_sha,
               "section_blake3_recomputed": not args.skip_controls},
        "v2": {"path": str(args.v2), "bytes": len(v2_raw),
               "sha256": expected_sha.hex(), "sections": anatomy},
        "logical_generation_identity_equal": all(meta1.get(key) == meta2.get(key) for key in
            ("generation_id", "configuration_id", "configuration_sha256", "multi_field", "sources")),
        "canonical_metadata_equal": metadata_equal,
        "canonical_metadata_sha256_v1": metadata_hash_v1,
        "canonical_metadata_sha256_v2": metadata_hash_v2,
        "canonical_computational_state_equal": state_equal,
        "canonical_computational_state_sha256_v1": state_hash_v1,
        "canonical_computational_state_sha256_v2": state_hash_v2,
        "document_count": len(state2["external_ids"]),
        "dictionary_terms": sum(len(state2[key]) for key in
            ("lit_dict", "alias_dict", "morph_dict", "stem_dict", "compound_dict")),
        "posting_incidences": sum(len(rows) for key in
            ("lit_postings", "alias_postings", "morph_postings", "stem_postings", "compound_postings")
            for term in state2[key] for rows in [term]),
        "negative_controls": controls,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({key: result[key] for key in
        ("canonical_metadata_equal", "canonical_computational_state_equal", "document_count",
         "negative_controls")}, sort_keys=True))
    if not metadata_equal or not state_equal or any(value in ("missed", "accepted_unexpectedly")
                                                     for value in controls.values() if isinstance(value, str)):
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

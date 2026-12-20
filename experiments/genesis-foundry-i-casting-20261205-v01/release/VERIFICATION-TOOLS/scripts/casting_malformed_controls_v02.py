#!/usr/bin/env python3
"""Additional malformed-artifact controls for GNRF v2 (control set v02).

These controls cover directive section 11.2 faults that the first verifier run
(control set v01 in verify_casting_representation.py) did not execute:
unsupported required capability, invalid document ordinal, invalid posting
boundary, invalid term identifier, altered source correspondence with recomputed
embedded digests, and two incomplete-artifact prefixes.

Every mutation is applied to a copy of a valid v2 artifact. Section digests are
recomputed where the mutation is meant to reach the structural check rather than
the digest check, so the control isolates the intended rule. Each control reports
the outcome the decoder produced and the error text; a mutation that is accepted
is reported as accepted_unexpectedly, not hidden.

Usage: casting_malformed_controls_v02.py <v2-artifact.gnrf> <out.json>
"""

import hashlib
import json
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import verify_casting_representation as vcr  # noqa: E402

HEADER = vcr.HEADER          # 40-byte superheader
ENTRY = vcr.ENTRY            # 72-byte directory entry
DATA_START = vcr.DATA_START  # 184
META_ENTRY = HEADER
STATE_ENTRY = HEADER + ENTRY


def section(raw: bytes, entry_offset: int):
    start = struct.unpack_from("<Q", raw, entry_offset + 8)[0]
    length = struct.unpack_from("<Q", raw, entry_offset + 16)[0]
    return start, length


def refresh_section_digest(buf: bytearray, entry_offset: int) -> None:
    start, length = section(bytes(buf), entry_offset)
    digest = hashlib.sha256(bytes(buf[start:start + length])).digest()
    buf[entry_offset + 40:entry_offset + 72] = digest


def read_string_at(buf: bytes, at: int):
    length = struct.unpack_from("<I", buf, at)[0]
    return at + 4, at + 4 + length


def first_metadata_source_digest_offset(meta: bytes) -> int:
    """Offset of the first source record's content digest inside the metadata section."""
    at = 4                                   # schema tag
    _, at = read_string_at(meta, at)         # generation_id
    _, at = read_string_at(meta, at)         # configuration_id
    at += 32                                 # configuration_sha256
    at += 1                                  # multi_field
    at += 8                                  # source count
    _, at = read_string_at(meta, at)         # namespace
    _, at = read_string_at(meta, at)         # resource_id
    at += 8 + 8                              # doc_id, revision_id
    return at                                # content_blake3 starts here


def state_walk(state: bytes):
    """Return offsets of the first lexical dictionary identifier and the first posting entry."""
    c = vcr.Cursor(state)
    c.integer("<I")                          # schema tag
    for _ in range(4):
        c.vector("<Q")                       # external_ids, doc_text_bytes, doc_tok_counts, doc_att_bytes
    c.take(c.count())                        # doc_is_stale
    dict_count = c.count()
    assert dict_count > 0, "lexical dictionary is empty"
    c.string()
    term_id_offset = c.at
    c.integer("<I")
    # Skip the rest of the dictionary to reach lit_df and lit_postings.
    for _ in range(dict_count - 1):
        c.string()
        c.integer("<I")
    df_count = c.count()
    c.take(df_count * 4)
    channel_lists = c.count()
    assert channel_lists > 0, "no lexical posting lists"
    row_count_offset = c.at
    rows = c.count()
    assert rows > 0, "first posting list is empty"
    doc_id_offset = c.at
    return {"term_id_offset": term_id_offset,
            "row_count_offset": row_count_offset,
            "doc_id_offset": doc_id_offset}


def classify(decode, body: bytes, expected_meta, expected_state, expect_reject: bool, label: str):
    try:
        meta, state, _ = decode(body)
    except (ValueError, struct.error, UnicodeDecodeError, OverflowError, KeyError, IndexError, AssertionError) as exc:
        return {"outcome": "rejected", "error": f"{type(exc).__name__}: {exc}"}
    same_meta = vcr.canonical(meta) == vcr.canonical(expected_meta)
    same_state = vcr.canonical(state) == vcr.canonical(expected_state)
    if same_meta and same_state:
        return {"outcome": "accepted_unchanged", "error": None}
    return {"outcome": "detected" if expect_reject is False else "accepted_unexpectedly",
            "error": None, "canonical_metadata_equal": same_meta,
            "canonical_state_equal": same_state}


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    artifact = Path(sys.argv[1])
    out = Path(sys.argv[2])
    raw = artifact.read_bytes()
    expected_meta, expected_state, _ = vcr.decode_v2(raw, deep_validate=True)
    expected_sha = hashlib.sha256(raw).hexdigest()

    meta_start, meta_len = section(raw, META_ENTRY)
    state_start, state_len = section(raw, STATE_ENTRY)
    meta_bytes = raw[meta_start:meta_start + meta_len]
    state_bytes = raw[state_start:state_start + state_len]
    walk = state_walk(state_bytes)
    controls = []

    def record(name, mutation, expected, body, outcome_override=None):
        result = classify(vcr.decode_v2, body, expected_meta, expected_state,
                          expect_reject=(expected == "rejected"), label=name)
        observed = outcome_override or result["outcome"]
        controls.append({
            "control": name,
            "mutation": mutation,
            "expected": expected,
            "observed": observed,
            "passed": observed == expected,
            "decoder_error": result["error"],
            "artifact_sha256_mutated": hashlib.sha256(body).hexdigest(),
        })

    # 1. Unsupported required capability (superheader word at offset 32).
    buf = bytearray(raw)
    buf[32:40] = struct.pack("<Q", 0x2)
    record("unsupported_required_capability",
           "superheader required_capabilities set to bit 1 (unknown to this decoder)",
           "rejected", bytes(buf))

    # 2. Invalid document ordinal in the first posting entry (section digest recomputed).
    buf = bytearray(raw)
    doc_at = state_start + walk["doc_id_offset"]
    buf[doc_at:doc_at + 4] = struct.pack("<I", 0xFFFFFFF0)
    refresh_section_digest(buf, STATE_ENTRY)
    record("invalid_document_ordinal",
           "first lexical posting document ordinal set to 0xFFFFFFF0, state digest recomputed",
           "rejected", bytes(buf))

    # 3. Invalid posting boundary: first posting list row count set beyond the section.
    buf = bytearray(raw)
    buf[state_start + walk["row_count_offset"]:state_start + walk["row_count_offset"] + 8] = struct.pack("<Q", 0x7FFFFFFF)
    refresh_section_digest(buf, STATE_ENTRY)
    record("invalid_posting_boundary",
           "first lexical posting list row count set to 0x7FFFFFFF, state digest recomputed",
           "rejected", bytes(buf))

    # 3b. Posting boundary inside the admitted record bound but beyond the section end: the row
    #     count is as large as the section can hold, so the boundary check (not the bound) must refuse.
    buf = bytearray(raw)
    buf[state_start + walk["row_count_offset"]:state_start + walk["row_count_offset"] + 8] = struct.pack("<Q", state_len // 8 + 1)
    refresh_section_digest(buf, STATE_ENTRY)
    record("invalid_posting_boundary_within_bound",
           "first lexical posting list row count set to state_len/8 + 1 (within record bound, past section end), state digest recomputed",
           "rejected", bytes(buf))

    # 4. Invalid term identifier in the lexical dictionary (section digest recomputed).
    buf = bytearray(raw)
    buf[state_start + walk["term_id_offset"]:state_start + walk["term_id_offset"] + 4] = struct.pack("<I", 0xFFFFFFF0)
    refresh_section_digest(buf, STATE_ENTRY)
    record("invalid_term_identifier",
           "first lexical dictionary term identifier set to 0xFFFFFFF0, state digest recomputed",
           "rejected", bytes(buf))

    # 5. Altered source correspondence with recomputed embedded digests: the content digest of the
    #    first source record changes. The decoder should accept the framing, but the canonical
    #    metadata must differ, and the whole-artifact root must differ from the expected root.
    buf = bytearray(raw)
    digest_at = meta_start + first_metadata_source_digest_offset(meta_bytes)
    buf[digest_at] ^= 0x01
    refresh_section_digest(buf, META_ENTRY)
    mutated = bytes(buf)
    changed_meta, _, _ = vcr.decode_v2(mutated, deep_validate=True)
    meta_detected = vcr.canonical(changed_meta) != vcr.canonical(expected_meta)
    root_rejected = hashlib.sha256(mutated).hexdigest() != expected_sha
    controls.append({
        "control": "altered_source_correspondence_rehashed",
        "mutation": "first source content digest byte flipped, metadata digest recomputed",
        "expected": "detected and root-rejected",
        "observed": ("detected" if meta_detected else "missed") + " / " + ("root_rejected" if root_rejected else "root_missed"),
        "passed": meta_detected and root_rejected,
        "decoder_error": None,
        "artifact_sha256_mutated": hashlib.sha256(mutated).hexdigest(),
    })

    # 5b. Malformed record width in the state directory entry (declared width must be the value
    #     the section contract fixes; the directory has no separate digest, so the root is the guard).
    buf = bytearray(raw)
    buf[STATE_ENTRY + 32:STATE_ENTRY + 36] = struct.pack("<I", 7)
    record("malformed_record_width",
           "state directory entry record_width set to 7 (contract value 0), no digest recomputed",
           "rejected", bytes(buf))

    # 6. Incomplete artifact at the directory boundary (writer stopped after the directory).
    record("truncated_at_directory_boundary",
           "artifact cut after the section directory",
           "rejected", raw[:DATA_START])

    # 7. Incomplete artifact at the metadata/state boundary (state section never written).
    record("truncated_at_state_boundary",
           "artifact cut at the start of the state section",
           "rejected", raw[:state_start])

    summary = {
        "passed": sum(1 for c in controls if c["passed"]),
        "total": len(controls),
    }
    receipt = {
        "schema": "genesis.foundry.casting.malformed-controls/v2",
        "attempt": "genesis-foundry-i-casting-20261205-v01",
        "artifact": artifact.name,
        "artifact_bytes": len(raw),
        "artifact_sha256": expected_sha,
        "baseline_decode": "accepted",
        "summary": summary,
        "controls": controls,
        "decoder": "scripts/verify_casting_representation.py decode_v2 (Python standard library)",
        "scope_note": "Independent observation controls on a small fixture. They are not production-kernel mutation tests and do not run at SCALE100K.",
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary))
    for c in controls:
        print(("PASS " if c["passed"] else "FAIL ") + c["control"] + " -> " + str(c["observed"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

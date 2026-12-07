#!/usr/bin/env python3
"""Logical-to-bytes encoder for GNRF v2, used only to construct controlled test artifacts.

The independent verifier decodes artifacts; this module does the reverse so that negative
controls can be built from a decoded, valid logical state, mutated in one controlled way,
and re-framed with consistent section digests. That lets each control reach the logical
check it is meant to exercise, rather than being rejected by an incidental framing error.

Correctness is tested, not assumed: encode(decode(artifact)) must reproduce the measured
Casting artifact byte-for-byte (see self_test). Only the layout documented in
reports/GNRF-V2-FORMAT-SPECIFICATION-V01.md and implemented by the inherited decoder is used.
"""
from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "casting-v01-reference"))
import verify_casting_representation as V  # noqa: E402  inherited decoder, unmodified

MAGIC = b"GNRF0002"
HEADER = 40
ENTRY = 72
DATA_START = HEADER + 2 * ENTRY


class Writer:
    def __init__(self) -> None:
        self.parts: list[bytes] = []

    def integer(self, fmt: str, value: int) -> None:
        self.parts.append(struct.pack(fmt, value))

    def count(self, value: int) -> None:
        self.integer("<Q", value)

    def string(self, text: str) -> None:
        raw = text.encode("utf-8")
        self.integer("<I", len(raw))
        self.parts.append(raw)

    def raw(self, data: bytes) -> None:
        self.parts.append(data)

    def vector(self, fmt: str, values) -> None:
        self.count(len(values))
        self.parts.append(struct.pack("<" + fmt[-1] * len(values), *values) if values else b"")

    def bools(self, values) -> None:
        self.count(len(values))
        self.parts.append(bytes(1 if v else 0 for v in values))

    def dictionary(self, rows) -> None:
        self.count(len(rows))
        for text, term_id in rows:
            self.string(text)
            self.integer("<I", term_id)

    def postings(self, terms) -> None:
        self.count(len(terms))
        for rows in terms:
            self.count(len(rows))
            for doc, bits in rows:
                self.integer("<I", doc)
                self.integer("<I", bits)

    def option(self, fmt: str, value) -> None:
        if value is None:
            self.integer("<B", 0)
        else:
            self.integer("<B", 1)
            self.integer(fmt, value)

    def value(self) -> bytes:
        return b"".join(self.parts)


def encode_metadata(meta: dict[str, Any]) -> bytes:
    w = Writer()
    w.integer("<I", 1)
    w.string(meta["generation_id"])
    w.string(meta["configuration_id"])
    w.raw(bytes(meta["configuration_sha256"]))
    w.integer("<B", 1 if meta["multi_field"] else 0)
    w.count(len(meta["sources"]))
    for row in meta["sources"]:
        w.string(row["namespace"])
        w.string(row["resource_id"])
        w.integer("<Q", row["doc_id"])
        w.integer("<Q", row["revision_id"])
        w.raw(bytes(row["content_blake3"]))
        w.integer("<I", row["source_bytes"])
    return w.value()


def encode_state(state: dict[str, Any]) -> bytes:
    w = Writer()
    w.integer("<I", 1)
    w.vector("<Q", state["external_ids"])
    w.vector("<Q", state["doc_text_bytes"])
    w.vector("<Q", state["doc_tok_counts"])
    w.vector("<Q", state["doc_att_bytes"])
    w.bools(state["doc_is_stale"])
    w.dictionary(state["lit_dict"])
    w.vector("<I", state["lit_df"])
    w.postings(state["lit_postings"])
    pos = state["pos"]["namespaces"]
    w.integer("<I", len(pos))
    for namespace in pos:
        w.vector("<I", namespace["offsets"])
        w.count(len(namespace["directory"]))
        for term, start, count in namespace["directory"]:
            w.integer("<I", term)
            w.integer("<I", start)
            w.integer("<I", count)
        encoded = bytes(namespace["encoded_spans"])
        w.count(len(encoded))
        w.raw(encoded)
    w.dictionary(state["alias_dict"])
    w.postings(state["alias_postings"])
    w.dictionary(state["morph_dict"])
    w.postings(state["morph_postings"])
    w.count(len(state["helper_docs"]))
    for rows in state["helper_docs"]:
        w.count(len(rows))
        for helper in rows:
            w.integer("<H", helper[0])
            w.integer("<I", helper[1])
            w.integer("<H", helper[2])
            w.integer("<B", helper[3])
    w.count(len(state["temporal_docs"]))
    for first, second, third in state["temporal_docs"]:
        w.option("<q", first)
        w.option("<q", second)
        w.option("<I", third)
    w.integer("<Q", state["n_rev_groups"])
    w.bools(state["text_stale_marker"])
    w.dictionary(state["stem_dict"])
    w.postings(state["stem_postings"])
    w.dictionary(state["compound_dict"])
    w.postings(state["compound_postings"])
    return w.value()


def encode_v2(meta: dict[str, Any], state: dict[str, Any], *, records: tuple[int, int] | None = None,
              digests: tuple[bytes | None, bytes | None] = (None, None)) -> bytes:
    """Frame metadata and state as GNRF v2.

    records: optional (metadata_records, state_records) override for controls; default is the
    document count for both sections, as the format specifies.
    digests: optional override of the section SHA-256 values for controls; default is correct.
    """
    meta_bytes = encode_metadata(meta)
    state_bytes = encode_state(state)
    documents = len(meta["sources"])
    meta_records, state_records = records if records else (documents, documents)
    meta_offset = DATA_START
    state_offset = (meta_offset + len(meta_bytes) + 7) & ~7
    total = state_offset + len(state_bytes)
    header = MAGIC + struct.pack("<IIQII", 2, HEADER, total, 2, ENTRY) + struct.pack("<Q", 1)
    meta_digest = digests[0] or hashlib.sha256(meta_bytes).digest()
    state_digest = digests[1] or hashlib.sha256(state_bytes).digest()
    entries = (
        struct.pack("<IIQQQII", 1, 0, meta_offset, len(meta_bytes), meta_records, 0, 0) + meta_digest,
        struct.pack("<IIQQQII", 2, 0, state_offset, len(state_bytes), state_records, 0, 0) + state_digest,
    )
    padding = b"\0" * (state_offset - (meta_offset + len(meta_bytes)))
    return header + entries[0] + entries[1] + meta_bytes + padding + state_bytes


def self_test(paths: dict[str, Path]) -> dict:
    report = {}
    for label, (v2_path) in paths.items():
        raw = v2_path.read_bytes()
        meta, state, _ = V.decode_v2(raw, deep_validate=False)
        rebuilt = encode_v2(meta, state)
        report[label] = {"bytes_original": len(raw), "bytes_rebuilt": len(rebuilt),
                         "byte_identical": rebuilt == raw,
                         "sha256_original": hashlib.sha256(raw).hexdigest(),
                         "sha256_rebuilt": hashlib.sha256(rebuilt).hexdigest()}
        assert rebuilt == raw, f"encoder is not byte-identical for {label}"
    return report


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", nargs="+", metavar="LABEL=PATH")
    args = parser.parse_args()
    if args.self_test:
        pairs = {}
        for item in args.self_test:
            label, _, path = item.partition("=")
            pairs[label] = Path(path)
        import json
        print(json.dumps(self_test(pairs), indent=2, sort_keys=True))

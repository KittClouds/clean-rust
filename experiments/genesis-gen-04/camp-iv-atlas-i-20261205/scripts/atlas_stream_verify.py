#!/usr/bin/env python3
"""ATLAS-00 independent streaming verifier for IG-01M exact-record sidecars.

Implements the on-disk format read from source-convergence/src/ig01m_atlas.rs independently
in Python. It never materialises a stream: it reads one record at a time, keeps only running
digests, counts and bounded mismatch witnesses (offsets, lengths and record hashes, never record
bytes), and writes no copy of the input.

Format (little-endian):
  header (115 bytes): b"IG01MA03" | version u8 (=2) | kind u8 (1 postings, 2 occurrences, 3 p2 headers)
                      | complete u8 | source_sha256 (64 ASCII hex) | record_count u64 | records_sha256 (32 bytes)
  records: repeated (length u32 | bytes[length]); length <= 64 MiB
  records_sha256 = SHA-256 over every length prefix and record, in order (header excluded).

Modes:
  verify  FILE --kind K [--source HEX64] [--expect-count N] [--expect-sha256 HEX64]
  compare A B  --kind K   (lockstep record comparison; same header kind required)
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import sys
import time

MAGIC = b"IG01MA03"
VERSION = 2
HEADER_BYTES = 115
MAX_RECORD_BYTES = 64 * 1024 * 1024
KINDS = {"postings": 1, "occurrences": 2, "p2": 3}
KIND_NAMES = {v: k for k, v in KINDS.items()}
HEX64 = re.compile(r"^[0-9a-f]{64}$")
WITNESS_LIMIT = 16


class StreamError(Exception):
    pass


def read_header(handle) -> dict:
    raw = handle.read(HEADER_BYTES)
    if len(raw) != HEADER_BYTES:
        raise StreamError(f"truncated header: {len(raw)} of {HEADER_BYTES} bytes")
    if raw[:8] != MAGIC:
        raise StreamError("bad magic")
    if raw[8] != VERSION:
        raise StreamError(f"unsupported version {raw[8]}")
    if raw[9] not in KIND_NAMES:
        raise StreamError(f"unknown kind {raw[9]}")
    try:
        source = raw[11:75].decode("ascii")
    except UnicodeDecodeError as exc:
        raise StreamError("source digest is not ASCII") from exc
    if not HEX64.match(source):
        raise StreamError("source digest is not 64 lowercase hex")
    return {
        "kind": KIND_NAMES[raw[9]],
        "kind_code": raw[9],
        "complete": raw[10] == 1,
        "complete_flag_raw": raw[10],
        "source_sha256": source,
        "record_count": struct.unpack("<Q", raw[75:83])[0],
        "records_sha256": raw[83:115].hex(),
    }


def next_record(handle, index: int):
    """Return (offset, length_prefix_bytes, record_bytes) or None at clean EOF."""
    offset = handle.tell()
    prefix = handle.read(4)
    if not prefix:
        return None
    if len(prefix) < 4:
        raise StreamError(f"truncated length prefix at record {index}, offset {offset}")
    length = struct.unpack("<I", prefix)[0]
    if length > MAX_RECORD_BYTES:
        raise StreamError(f"record {index} at offset {offset} declares {length} bytes, above cap")
    record = handle.read(length)
    if len(record) != length:
        raise StreamError(f"truncated record {index} at offset {offset}: {len(record)} of {length} bytes")
    return offset, prefix, record


def verify(path: Path, kind: str, source: str | None, expect_count: int | None,
           expect_sha256: str | None) -> dict:
    started = time.monotonic()
    size = path.stat().st_size
    with path.open("rb") as handle:
        header = read_header(handle)
        digest = hashlib.sha256()
        count = 0
        data_bytes = HEADER_BYTES
        index = 0
        while True:
            item = next_record(handle, index)
            if item is None:
                break
            _offset, prefix, record = item
            digest.update(prefix)
            digest.update(record)
            data_bytes += 4 + len(record)
            count += 1
            index += 1
    computed = digest.hexdigest()
    checks = {
        "complete_flag_is_1": header["complete"],
        "kind_matches": header["kind"] == kind,
        "source_matches": (source is None) or (header["source_sha256"] == source),
        "header_count_matches_scan": header["record_count"] == count,
        "header_digest_matches_scan": header["records_sha256"] == computed,
        "file_size_matches_scan": size == data_bytes,
        "expected_count_matches": (expect_count is None) or (count == expect_count),
        "expected_digest_matches": (expect_sha256 is None) or (computed == expect_sha256),
    }
    return {
        "mode": "verify",
        "path": str(path),
        "file_bytes": size,
        "header": header,
        "scanned_record_count": count,
        "scanned_data_bytes": data_bytes,
        "scanned_records_sha256": computed,
        "checks": checks,
        "all_checks_passed": all(checks.values()),
        "seconds": round(time.monotonic() - started, 2),
    }


def compare(path_a: Path, path_b: Path, kind: str) -> dict:
    started = time.monotonic()
    mismatches = 0
    witnesses: list[dict] = []
    with path_a.open("rb") as ha, path_b.open("rb") as hb:
        head_a = read_header(ha)
        head_b = read_header(hb)
        if head_a["kind"] != kind or head_b["kind"] != kind:
            raise StreamError("kind differs from requested kind")
        digest_a = hashlib.sha256()
        digest_b = hashlib.sha256()
        index = 0
        while True:
            item_a = next_record(ha, index)
            item_b = next_record(hb, index)
            if item_a is None and item_b is None:
                break
            if item_a is None or item_b is None:
                mismatches += 1
                if len(witnesses) < WITNESS_LIMIT:
                    witnesses.append({"index": index, "reason": "record_count_differs",
                                      "a_present": item_a is not None, "b_present": item_b is not None})
                break
            off_a, pre_a, rec_a = item_a
            off_b, pre_b, rec_b = item_b
            digest_a.update(pre_a)
            digest_a.update(rec_a)
            digest_b.update(pre_b)
            digest_b.update(rec_b)
            if rec_a != rec_b:
                mismatches += 1
                if len(witnesses) < WITNESS_LIMIT:
                    # Metadata only: offsets, lengths and record hashes, never record bytes.
                    witnesses.append({
                        "index": index, "a_offset": off_a, "b_offset": off_b,
                        "a_length": len(rec_a), "b_length": len(rec_b),
                        "a_record_sha256": hashlib.sha256(rec_a).hexdigest(),
                        "b_record_sha256": hashlib.sha256(rec_b).hexdigest(),
                    })
            index += 1
    identical_digests = digest_a.hexdigest() == digest_b.hexdigest()
    return {
        "mode": "compare",
        "a": str(path_a),
        "b": str(path_b),
        "kind": kind,
        "records_compared": index,
        "mismatch_count": mismatches,
        "first_mismatch_index": witnesses[0]["index"] if witnesses else None,
        "witnesses_retained": len(witnesses),
        "witnesses": witnesses,
        "a_scanned_records_sha256": digest_a.hexdigest(),
        "b_scanned_records_sha256": digest_b.hexdigest(),
        "a_header_count": head_a["record_count"],
        "b_header_count": head_b["record_count"],
        "a_header_records_sha256": head_a["records_sha256"],
        "b_header_records_sha256": head_b["records_sha256"],
        "identical": mismatches == 0 and identical_digests,
        "seconds": round(time.monotonic() - started, 2),
    }


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="mode", required=True)
    v = sub.add_parser("verify")
    v.add_argument("path", type=Path)
    v.add_argument("--kind", choices=sorted(KINDS), required=True)
    v.add_argument("--source")
    v.add_argument("--expect-count", type=int)
    v.add_argument("--expect-sha256")
    c = sub.add_parser("compare")
    c.add_argument("a", type=Path)
    c.add_argument("b", type=Path)
    c.add_argument("--kind", choices=sorted(KINDS), required=True)
    return parser


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.mode == "verify":
            if args.source and not HEX64.match(args.source):
                raise StreamError("--source must be 64 lowercase hex")
            if args.expect_sha256 and not HEX64.match(args.expect_sha256):
                raise StreamError("--expect-sha256 must be 64 lowercase hex")
            receipt = verify(args.path, args.kind, args.source, args.expect_count, args.expect_sha256)
            ok = receipt["all_checks_passed"]
        else:
            receipt = compare(args.a, args.b, args.kind)
            ok = receipt["identical"]
    except (StreamError, OSError) as exc:
        print(json.dumps({"error": str(exc)}), file=sys.stderr)
        return 2
    print(json.dumps(receipt, indent=2))
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

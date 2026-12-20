from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path

HEADER_BYTES = 115
MAX_RECORD_BYTES = 64 * 1024 * 1024


def exact_record(handle, path: Path, index: int) -> tuple[bytes, bytes] | None:
    prefix = handle.read(4)
    if not prefix:
        return None
    if len(prefix) != 4:
        raise ValueError(f"{path}: truncated length at record {index}")
    length = struct.unpack("<I", prefix)[0]
    if length > MAX_RECORD_BYTES:
        raise ValueError(f"{path}: record {index} declares unsafe length {length}")
    record = handle.read(length)
    if len(record) != length:
        raise ValueError(f"{path}: truncated record {index}")
    return prefix, record


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("left", type=Path)
    parser.add_argument("right", type=Path)
    args = parser.parse_args()
    files = [args.left.open("rb"), args.right.open("rb")]
    headers = [f.read(HEADER_BYTES) for f in files]
    if any(len(h) != HEADER_BYTES or h[:8] != b"IG01MA03" for h in headers):
        raise ValueError("invalid or truncated IG-01M header")
    if any(h[8] != 2 or h[10] != 1 for h in headers):
        raise ValueError("expected complete version-2 posting streams")
    if headers[0][11:75] != headers[1][11:75]:
        raise ValueError("source identity mismatch")
    expected = [struct.unpack_from("<Q", h, 75)[0] for h in headers]
    digests = [hashlib.sha256(), hashlib.sha256()]
    counts = [0, 0]
    first_difference = None
    max_lengths = [0, 0]
    try:
        while True:
            records = [exact_record(files[i], [args.left, args.right][i], counts[i]) for i in range(2)]
            if records == [None, None]:
                break
            for i, item in enumerate(records):
                if item is None:
                    continue
                prefix, record = item
                digests[i].update(prefix)
                digests[i].update(record)
                max_lengths[i] = max(max_lengths[i], len(record))
                counts[i] += 1
            if records[0] is None or records[1] is None:
                first_difference = first_difference if first_difference is not None else min(counts)
                break
            if records[0] != records[1] and first_difference is None:
                first_difference = counts[0] - 1
    finally:
        for handle in files:
            handle.close()
    actual_digests = [digest.hexdigest() for digest in digests]
    expected_digests = [h[83:115].hex() for h in headers]
    result = {
        "schema": "genesis.monolith.ig01m-stream-comparison/v1",
        "left": str(args.left),
        "right": str(args.right),
        "source_sha256": headers[0][11:75].decode("ascii"),
        "record_counts": counts,
        "header_record_counts": expected,
        "record_digests": actual_digests,
        "header_record_digests": expected_digests,
        "maximum_record_bytes": max_lengths,
        "first_differing_record": first_difference,
        "exact_records_equal": first_difference is None and counts[0] == counts[1],
        "both_stream_integrities_valid": counts == expected and actual_digests == expected_digests,
    }
    print(json.dumps(result, indent=2))
    if not result["both_stream_integrities_valid"]:
        raise SystemExit(2)


if __name__ == "__main__":
    main()

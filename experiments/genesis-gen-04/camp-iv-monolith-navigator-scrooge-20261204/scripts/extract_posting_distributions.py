from __future__ import annotations

import argparse
import hashlib
import json
import struct
from collections import Counter
from pathlib import Path
from typing import Iterator, TextIO


MAGIC = b"IG01MA03"
HEADER_BYTES = 115
MAX_RECORD_BYTES = 64 * 1024 * 1024


def read_varint(data: bytes, offset: int) -> tuple[int, int]:
    value = 0
    shift = 0
    while True:
        if offset >= len(data):
            raise ValueError("truncated varint")
        byte = data[offset]
        offset += 1
        if shift >= 64 or (shift == 63 and byte > 1):
            raise ValueError("varint overflow")
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, offset
        shift += 7


def records(path: Path) -> tuple[dict, Iterator[tuple[int, bytes]]]:
    handle = path.open("rb")
    header = handle.read(HEADER_BYTES)
    if len(header) != HEADER_BYTES or header[:8] != MAGIC:
        handle.close()
        raise ValueError(f"{path}: invalid or truncated IG-01M header")
    if header[8] != 2 or header[9] != 1 or header[10] != 1:
        handle.close()
        raise ValueError(f"{path}: expected complete version-2 postings stream")
    expected_count = struct.unpack_from("<Q", header, 75)[0]
    expected_digest = header[83:115]
    source_sha256 = header[11:75].decode("ascii")
    integrity = hashlib.sha256()

    def iterate() -> Iterator[tuple[int, bytes]]:
        try:
            index = 0
            while True:
                offset = handle.tell()
                length_bytes = handle.read(4)
                if not length_bytes:
                    break
                if len(length_bytes) != 4:
                    raise ValueError(f"{path}: truncated record length at offset {offset}")
                length = struct.unpack("<I", length_bytes)[0]
                if length > MAX_RECORD_BYTES:
                    raise ValueError(
                        f"{path}: reference record {index} declares {length} bytes "
                        f"at offset {offset}, exceeding {MAX_RECORD_BYTES}"
                    )
                data = handle.read(length)
                if len(data) != length:
                    raise ValueError(f"{path}: truncated record {index} at offset {offset}")
                integrity.update(length_bytes)
                integrity.update(data)
                yield index, data
                index += 1
            actual_digest = integrity.digest()
            if index != expected_count:
                raise ValueError(f"{path}: header count {expected_count}, read {index}")
            if actual_digest != expected_digest:
                raise ValueError(f"{path}: record digest does not match the header")
        finally:
            handle.close()

    file_hash = hashlib.sha256()
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            file_hash.update(chunk)
    metadata = {
        "path": str(path),
        "sha256": file_hash.hexdigest(),
        "source_sha256": source_sha256,
        "record_count_header": expected_count,
        "record_digest_header": expected_digest.hex(),
        "file_bytes": path.stat().st_size,
    }
    return metadata, iterate()


def extract(path: Path, term_output: TextIO) -> tuple[dict, dict]:
    metadata, stream = records(path)
    gap_by_channel: list[Counter[int]] = [Counter() for _ in range(5)]
    impact_by_channel: list[Counter[int]] = [Counter() for _ in range(5)]
    current_key: tuple[int, int] | None = None
    current_expected = 0
    current_seen = 0
    current_gaps: Counter[int] = Counter()
    descriptor_count = 0
    posting_count = 0

    def flush() -> None:
        if current_key is None:
            return
        if current_seen != current_expected:
            raise ValueError(
                f"term {current_key} declares {current_expected} postings, saw {current_seen}"
            )
        term_output.write(json.dumps({
            "record_type": "term_gap_distribution",
            "channel": current_key[0],
            "term_id": current_key[1],
            "posting_count": current_seen,
            "gap_value_count": sum(current_gaps.values()),
            "distinct_gap_values": len(current_gaps),
            "gap_histogram": [[gap, count] for gap, count in sorted(current_gaps.items())],
        }, separators=(",", ":")) + "\n")

    for index, record in stream:
        if not record:
            raise ValueError(f"empty record {index}")
        kind = record[0]
        if kind == 0x10:
            if len(record) != 46:
                raise ValueError(f"term descriptor {index} has {len(record)} bytes, expected 46")
            flush()
            channel = record[1]
            term_id, declared, _stored_df = struct.unpack_from("<III", record, 2)
            if channel >= 5:
                raise ValueError(f"term descriptor {index} has invalid channel {channel}")
            current_key = (channel, term_id)
            current_expected = declared
            current_seen = 0
            current_gaps = Counter()
            descriptor_count += 1
        elif kind == 0x11:
            if current_key is None or len(record) < 3:
                raise ValueError(f"posting {index} appears before its term descriptor")
            channel = record[1]
            term_id, offset = read_varint(record, 2)
            _external_doc, offset = read_varint(record, offset)
            gap, offset = read_varint(record, offset)
            if offset + 4 != len(record):
                raise ValueError(f"posting {index} has malformed impact-bit tail")
            impact_bits = struct.unpack_from("<I", record, offset)[0]
            if (channel, term_id) != current_key:
                raise ValueError(f"posting {index} key does not match the active term descriptor")
            current_gaps[gap] += 1
            gap_by_channel[channel][gap] += 1
            impact_by_channel[channel][impact_bits] += 1
            current_seen += 1
            posting_count += 1
        else:
            raise ValueError(f"record {index} has unknown type {kind}")
    flush()
    summary = {
        "schema": "genesis.monolith.posting-distributions/v1",
        "classification": "exact distributions decoded from a SHA-256-verified record stream",
        "input": metadata,
        "term_count": descriptor_count,
        "posting_count": posting_count,
        "channels": [
            {
                "channel": channel,
                "posting_count": sum(gap_by_channel[channel].values()),
                "distinct_gap_values": len(gap_by_channel[channel]),
                "gap_histogram": [[value, count] for value, count in sorted(gap_by_channel[channel].items())],
                "distinct_impact_bit_patterns": len(impact_by_channel[channel]),
                "impact_bits_histogram": [[f"0x{bits:08x}", count] for bits, count in sorted(impact_by_channel[channel].items())],
            }
            for channel in range(5)
        ],
        "limitations": [
            "This records the exact marginal gap and IEEE-754 impact-bit distributions; it does not select or evaluate a codec.",
            "Per-term gap histograms preserve posting-list context; impact bit histograms are exact unsigned bit patterns.",
        ],
    }
    return metadata, summary


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("stream", type=Path)
    parser.add_argument("term_output", type=Path)
    parser.add_argument("summary_output", type=Path)
    args = parser.parse_args()
    with args.term_output.open("x", encoding="utf-8", newline="\n") as handle:
        metadata, summary = extract(args.stream, handle)
    with args.summary_output.open("x", encoding="utf-8", newline="\n") as handle:
        json.dump(summary, handle, indent=2)
        handle.write("\n")
    print(json.dumps({
        "input": metadata,
        "term_output": str(args.term_output),
        "term_output_bytes": args.term_output.stat().st_size,
        "summary_output": str(args.summary_output),
        "summary_output_bytes": args.summary_output.stat().st_size,
        "term_count": summary["term_count"],
        "posting_count": summary["posting_count"],
    }, indent=2))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Offline, streaming Cartographer cost atlas from the frozen ordered posting sidecar."""

from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import struct


EXPECTED_FILE_SHA = "3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e"
EXPECTED_DISTRIBUTION_SHA = "aedbca443ff81f2bb5d5e74c1705ff9bf40a4b67ad7ffdcc732803ec2febef6f"
EXPECTED_SUMMARY_SHA = "9d9977d2f1c9f99ab7fbe0ee8494934faa2509a2420c0bf03be61a0eb93f5f43"
EXPECTED_SOURCE_SHA = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef"
EXPECTED_FILE_BYTES = 99_937_567
EXPECTED_DOCS = 100_000
EXPECTED_POSTINGS = 5_894_854
EXPECTED_TERMS = 83_280
EXPECTED_RECORDS = EXPECTED_POSTINGS + EXPECTED_TERMS
HEADER_BYTES = 115
CHANNELS = ("lexical", "alias", "morph", "stem", "compound")


def uvarint(data: bytes, pos: int) -> tuple[int, int]:
    value = 0
    shift = 0
    while pos < len(data) and shift <= 63:
        byte = data[pos]
        pos += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, pos
        shift += 7
    raise ValueError("truncated or overlong unsigned varint")


def varint_bytes(value: int) -> int:
    width = 1
    while value >= 0x80:
        value >>= 7
        width += 1
    return width


def ef_payload_bytes(count: int, universe: int) -> int:
    """Exact Elias-Fano low/high bit-vector payload; excludes select acceleration."""
    if count == 0:
        return 0
    if universe < count or universe <= 0:
        raise ValueError("invalid Elias-Fano population/universe")
    low_width = 0
    while (1 << (low_width + 1)) * count <= universe:
        low_width += 1
    high_bits = count + ((universe - 1) >> low_width)
    return (count * low_width + high_bits + 7) // 8


def gap_vbyte_bytes(histogram: Counter[int]) -> int:
    return sum(varint_bytes(value) * count for value, count in histogram.items())


def block_gap_pack_bytes(gaps: list[int], block_size: int) -> int:
    total = 0
    for start in range(0, len(gaps), block_size):
        block = gaps[start : start + block_size]
        width = max(block, default=0).bit_length()
        total += (len(block) * width + 7) // 8
        total += 12  # restart doc u32, payload byte offset u32, width, count, flags, pad
    return total


def partitioned_ef_bytes(docs: list[int], block_size: int) -> int:
    total = 0
    for start in range(0, len(docs), block_size):
        block = docs[start : start + block_size]
        base = block[0]
        universe = block[-1] - base + 1
        total += ef_payload_bytes(len(block), universe)
        total += 12  # block base u32, payload offset u32, l, count/flags, pad
    return total


def entropy(histogram: Counter[int]) -> float:
    total = sum(histogram.values())
    if total == 0:
        return 0.0
    return -sum((n / total) * math.log2(n / total) for n in histogram.values())


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def finish_term(
    current: dict | None,
    distribution_stream,
    totals: dict,
) -> None:
    if current is None:
        return
    if current["seen"] != current["posting_count"]:
        raise ValueError("posting count differs from preceding term descriptor")
    key = (current["channel"], current["term_id"])
    row = json.loads(distribution_stream.readline())
    if (row.get("record_type"), row.get("channel"), row.get("term_id")) != (
        "term_gap_distribution", key[0], key[1]
    ):
        raise ValueError(f"distribution lineage/order mismatch at {key}")
    row_hist = Counter({int(gap): int(count) for gap, count in row["gap_histogram"]})
    if row_hist != current["gaps"] or int(row["posting_count"]) != current["seen"]:
        raise ValueError(f"distribution artifact disagrees with ordered stream at {key}")

    channel = current["channel"]
    n = current["seen"]
    docs = current["docs"]
    gaps = current["gap_values"]
    span = (docs[-1] - docs[0] + 1) if docs else 0
    raw = 4 * n
    vbyte = gap_vbyte_bytes(current["gaps"]) + 8  # list byte-offset and byte-length
    pack_costs = {b: block_gap_pack_bytes(gaps, b) for b in (32, 64, 128, 256)}
    ef_global = ef_payload_bytes(n, EXPECTED_DOCS) + 8 if n else 0
    ef_local = ef_payload_bytes(n, span) + 12 if n else 0  # base plus list decoder descriptor
    pef = {b: partitioned_ef_bytes(docs, b) for b in (32, 64, 128, 256)}
    bitmap_local = ((span + 7) // 8 + 8) if n else 0  # local base and stream offset
    candidates = {
        "raw_u32": raw,
        "vbyte_gaps": vbyte,
        "block_gap_pack_32": pack_costs[32],
        "block_gap_pack_64": pack_costs[64],
        "block_gap_pack_128": pack_costs[128],
        "block_gap_pack_256": pack_costs[256],
        "elias_fano_global_universe": ef_global,
        "elias_fano_local_universe": ef_local,
        "partitioned_ef_32": pef[32],
        "partitioned_ef_64": pef[64],
        "partitioned_ef_128": pef[128],
        "partitioned_ef_256": pef[256],
        "local_bitmap": bitmap_local,
    }
    winner, winning_bytes = min(candidates.items(), key=lambda item: (item[1], item[0]))
    totals["postings"][channel] += n
    totals["term_lists"][channel] += 1
    totals["empty_lists"][channel] += int(n == 0)
    totals["singleton_lists"][channel] += int(n == 1)
    totals["raw_u32_bytes"][channel] += raw
    totals["vbyte_gaps_bytes"][channel] += vbyte
    totals["global_ef_bytes"][channel] += ef_global
    totals["local_ef_bytes"][channel] += ef_local
    totals["local_bitmap_bytes"][channel] += bitmap_local
    totals["gap_entropy_weighted_bits"][channel] += entropy(current["gaps"]) * n
    for b in (32, 64, 128, 256):
        totals["block_gap_pack_bytes"][str(b)][channel] += pack_costs[b]
        totals["partitioned_ef_bytes"][str(b)][channel] += pef[b]
    totals["adaptive_bytes"][channel] += winning_bytes
    totals["adaptive_choice_lists"][channel][winner] += 1
    if n:
        totals["list_lengths"][channel].append(n)
        totals["densities"][channel].append(n / EXPECTED_DOCS)
        totals["spans"][channel].append(span)
        totals["gap_max"][channel] = max(totals["gap_max"][channel], max(gaps))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--postings", type=Path, required=True)
    parser.add_argument("--distributions", type=Path, required=True)
    parser.add_argument("--summary", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    input_hash = hashlib.sha256()
    channel_index = {name: i for i, name in enumerate(CHANNELS)}
    totals = {
        "postings": [0] * 5,
        "term_lists": [0] * 5,
        "empty_lists": [0] * 5,
        "singleton_lists": [0] * 5,
        "raw_u32_bytes": [0] * 5,
        "vbyte_gaps_bytes": [0] * 5,
        "global_ef_bytes": [0] * 5,
        "local_ef_bytes": [0] * 5,
        "local_bitmap_bytes": [0] * 5,
        "gap_entropy_weighted_bits": [0.0] * 5,
        "block_gap_pack_bytes": {str(b): [0] * 5 for b in (32, 64, 128, 256)},
        "partitioned_ef_bytes": {str(b): [0] * 5 for b in (32, 64, 128, 256)},
        "adaptive_bytes": [0] * 5,
        "adaptive_choice_lists": [Counter() for _ in range(5)],
        "list_lengths": [[] for _ in range(5)],
        "densities": [[] for _ in range(5)],
        "spans": [[] for _ in range(5)],
        "gap_max": [0] * 5,
    }
    channel_gaps = [Counter() for _ in range(5)]
    zero_gaps = 0
    duplicate_steps = 0
    nonmonotone_steps = 0
    descriptor_count = 0
    posting_count = 0
    current = None
    previous_term_key = (-1, -1)

    with args.postings.open("rb") as stream, args.distributions.open("r", encoding="utf-8") as distribution_stream:
        header = stream.read(HEADER_BYTES)
        if len(header) != HEADER_BYTES or header[:8] != b"IG01MA03":
            raise ValueError("bad or truncated IG-01M stream header")
        if header[8] != 2 or header[9] != 1 or header[10] != 1:
            raise ValueError("unexpected sidecar version, kind, or incomplete status")
        source_sha = header[11:75].decode("ascii")
        expected_records = struct.unpack_from("<Q", header, 75)[0]
        expected_record_digest = header[83:115]
        if source_sha != EXPECTED_SOURCE_SHA or expected_records != EXPECTED_RECORDS:
            raise ValueError("sidecar source or record-count binding mismatch")

        for record_index in range(expected_records):
            length_bytes = stream.read(4)
            if len(length_bytes) != 4:
                raise ValueError(f"truncated record length at {record_index}")
            record_len = struct.unpack("<I", length_bytes)[0]
            record = stream.read(record_len)
            if len(record) != record_len or record_len < 2:
                raise ValueError(f"truncated or malformed record {record_index}")
            input_hash.update(length_bytes)
            input_hash.update(record)
            if record[0] == 0x10:
                finish_term(current, distribution_stream, totals)
                channel = record[1]
                # IG-01M term descriptors are fixed-width after the tag/channel:
                # term_id, posting_count, and stored_df are little-endian u32s,
                # followed by the 32-byte term digest. Posting records use varints.
                if len(record) != 46 or channel >= 5:
                    raise ValueError("invalid term descriptor layout")
                term_id, count, stored_df = struct.unpack_from("<III", record, 2)
                key = (channel, term_id)
                if key <= previous_term_key:
                    raise ValueError("term descriptors are not in strict native order")
                previous_term_key = key
                if current is not None:
                    descriptor_count += 1
                current = {
                    "channel": channel,
                    "term_id": term_id,
                    "posting_count": count,
                    "stored_df": stored_df,
                    "seen": 0,
                    "previous_doc": 0,
                    "docs": [],
                    "gap_values": [],
                    "gaps": Counter(),
                }
            elif record[0] == 0x11:
                if current is None or record[1] != current["channel"]:
                    raise ValueError("posting outside its channel/term descriptor")
                term_id, pos = uvarint(record, 2)
                doc, pos = uvarint(record, pos)
                gap, pos = uvarint(record, pos)
                if term_id != current["term_id"] or len(record) - pos != 4:
                    raise ValueError("posting term binding or payload width mismatch")
                _impact_bits = struct.unpack_from("<I", record, pos)[0]
                if doc != current["previous_doc"] + gap:
                    raise ValueError("stored gap does not reconstruct ordered document ID")
                if current["seen"] and doc <= current["previous_doc"]:
                    nonmonotone_steps += 1
                    raise ValueError("duplicate or nonmonotone document IDs")
                if gap == 0:
                    zero_gaps += 1
                    if current["seen"] != 0 or doc != 0:
                        raise ValueError("zero gap is not a first document ID of zero")
                if doc >= EXPECTED_DOCS:
                    raise ValueError("external document ID outside declared universe")
                c = current["channel"]
                channel_gaps[c][gap] += 1
                current["gaps"][gap] += 1
                current["gap_values"].append(gap)
                current["docs"].append(doc)
                current["previous_doc"] = doc
                current["seen"] += 1
                posting_count += 1
            else:
                raise ValueError(f"unknown record tag {record[0]:#x}")

        finish_term(current, distribution_stream, totals)
        descriptor_count += 1 if current is not None else 0
        if distribution_stream.readline() != "":
            raise ValueError("unmatched trailing per-term distribution rows")
        if stream.read(1):
            raise ValueError("trailing bytes after declared exact-record stream")

    expected_summary = json.loads(args.summary.read_text(encoding="utf-8"))
    if expected_summary.get("schema") != "genesis.monolith.posting-distributions/v1":
        raise ValueError("unexpected existing summary schema")
    summary_agreement = True
    for row in expected_summary["channels"]:
        c = int(row["channel"])
        old_hist = Counter({int(gap): int(count) for gap, count in row["gap_histogram"]})
        summary_agreement &= old_hist == channel_gaps[c]

    whole_digest = sha256_file(args.postings)
    distribution_digest = sha256_file(args.distributions)
    summary_digest = sha256_file(args.summary)
    stream_digest = input_hash.hexdigest()
    if whole_digest != EXPECTED_FILE_SHA or args.postings.stat().st_size != EXPECTED_FILE_BYTES:
        raise ValueError("whole ordered sidecar hash mismatch")
    if distribution_digest != EXPECTED_DISTRIBUTION_SHA or summary_digest != EXPECTED_SUMMARY_SHA:
        raise ValueError("existing distribution-artifact hash mismatch")
    if stream_digest != expected_record_digest.hex():
        raise ValueError("ordered record digest does not match completed sidecar header")
    if not summary_agreement:
        raise ValueError("channel gap summary differs from ordered stream")
    if posting_count != EXPECTED_POSTINGS or descriptor_count != EXPECTED_TERMS:
        raise ValueError("term or logical posting total mismatch")

    channel_rows = []
    sum_varint = sum(totals["vbyte_gaps_bytes"])
    sum_raw = sum(totals["raw_u32_bytes"])
    for c, name in enumerate(CHANNELS):
        n = totals["postings"][c]
        hist = channel_gaps[c]
        lengths = sorted(totals["list_lengths"][c])
        densities = sorted(totals["densities"][c])
        quantile = lambda values, p: values[min(len(values) - 1, math.ceil(p * len(values)) - 1)] if values else 0
        channel_rows.append({
            "channel": c,
            "name": name,
            "posting_count": n,
            "term_list_count": totals["term_lists"][c],
            "empty_list_count": totals["empty_lists"][c],
            "singleton_list_count": totals["singleton_lists"][c],
            "distinct_gap_values": len(hist),
            "zero_gap_count": hist.get(0, 0),
            "max_gap": max(hist, default=0),
            "gap_entropy_bits_per_value": entropy(hist),
            "term_conditioned_gap_entropy_bits_per_value": (
                totals["gap_entropy_weighted_bits"][c] / n if n else 0.0
            ),
            "list_length_p50_p95_p99": [quantile(lengths, p) for p in (0.5, 0.95, 0.99)],
            "list_density_p50_p95_p99": [quantile(densities, p) for p in (0.5, 0.95, 0.99)],
            "raw_u32_payload_bytes": totals["raw_u32_bytes"][c],
            "vbyte_gaps_including_8B_per_list_directory": totals["vbyte_gaps_bytes"][c],
            "block_gap_pack_bytes_including_12B_per_block": {
                b: totals["block_gap_pack_bytes"][b][c] for b in ("32", "64", "128", "256")
            },
            "elias_fano_global_universe_bytes_including_8B_per_list": totals["global_ef_bytes"][c],
            "elias_fano_local_span_bytes_including_12B_per_list": totals["local_ef_bytes"][c],
            "partitioned_ef_bytes_including_12B_per_block": {
                b: totals["partitioned_ef_bytes"][b][c] for b in ("32", "64", "128", "256")
            },
            "local_bitmap_bytes_including_8B_per_list": totals["local_bitmap_bytes"][c],
            "per_list_adaptive_min_bytes": totals["adaptive_bytes"][c],
            "per_list_adaptive_choice_counts": dict(sorted(totals["adaptive_choice_lists"][c].items())),
        })

    output = {
        "schema": "genesis.monolith.cartographer.offline-atlas/v1",
        "classification": "developmental_offline_preparation",
        "native_identifier_codec_authorized": False,
        "ordered_stream": {
            "path": str(args.postings),
            "bytes": args.postings.stat().st_size,
            "sha256": whole_digest,
            "source_sha256": source_sha,
            "record_count_including_term_descriptors": expected_records,
            "logical_postings": posting_count,
            "term_descriptors": descriptor_count,
            "ordered_record_sha256": stream_digest,
            "existing_distribution_histograms_match": summary_agreement,
        },
        "inherited_distribution_artifacts": {
            "per_term_path": str(args.distributions),
            "per_term_bytes": args.distributions.stat().st_size,
            "per_term_sha256": distribution_digest,
            "summary_path": str(args.summary),
            "summary_bytes": args.summary.stat().st_size,
            "summary_sha256": summary_digest,
            "ordered_stream_reconciliation": "per-term JSONL histograms and aggregate channel histograms matched a streaming parse of every frozen posting record",
        },
        "population": {
            "documents": EXPECTED_DOCS,
            "logical_postings": posting_count,
            "zero_gaps": zero_gaps,
            "duplicate_doc_ids": duplicate_steps,
            "nonmonotone_doc_steps": nonmonotone_steps,
            "zero_gap_interpretation": "first document ID is zero under previous-ID initialized to zero; subsequent IDs are strictly increasing",
            "internal_external_correspondence": {
                "scope": "SCALE100K seed 102 only",
                "result": "identity",
                "basis": "source construction enumerates passages in order with id=i; DenseIndex preserves external_ids in input order and stores posting.doc as the input document ordinal; the ordered sidecar confirms external IDs are in [0,100000) and per-list monotone",
                "generalization": "not established for arbitrary external IDs or input order",
                "external_id_mapping_bytes_at_u64": EXPECTED_DOCS * 8,
                "posting_internal_ordinal_bytes_at_u32": EXPECTED_POSTINGS * 4,
            },
        },
        "aggregate_cost_models": {
            "raw_u32_identifier_payload_bytes": sum_raw,
            "variable_byte_gap_payload_plus_list_directories_bytes": sum_varint,
            "variable_byte_payload_saving_vs_raw_bytes": sum_raw - sum_varint,
            "per_list_adaptive_min_payload_plus_declared_codec_metadata_bytes": sum(totals["adaptive_bytes"]),
            "global_dense_bitmap_payload_bytes": EXPECTED_TERMS * ((EXPECTED_DOCS + 7) // 8),
            "identity_mapping_bytes_separate_from_posting_payload": EXPECTED_DOCS * 8,
            "metadata_and_access_limits": "These are exact payload calculations under the stated metadata assumptions, not measured allocations. Elias-Fano figures exclude select acceleration. Bitpack and partitioned-EF figures include 12 bytes per block; VByte includes 8 bytes per list; global EF includes 8 bytes per list; local EF includes 12 bytes per list; local bitmap includes 8 bytes per list. Existing engine term/dictionary/source-map costs are reported separately and are not claimed reclaimed.",
        },
        "cost_assumptions": {
            "raw_u32": "four bytes per posting ordinal; direct access",
            "vbyte_gaps": "unsigned LEB128 over exact nonnegative gaps; 8-byte per-list offset/length directory; sequential decoding from restart only",
            "block_gap_pack": "fixed posting blocks; width is bit_length(max gap); low-bit packed gaps; 12-byte restart/base/offset/width/count metadata per block",
            "elias_fano": "exact monotone IDs; low/high bitvectors only plus declared per-list metadata; no select acceleration included",
            "partitioned_ef": "exact local monotone blocks; local base; low/high bitvectors plus 12-byte block metadata; no select acceleration included",
            "dense_bitmap": "one bit per position in each list's local doc-ID span plus an 8-byte base/offset; membership and ordered enumeration, not constant-time ordinal select",
            "singleton": "one u32 ID is the same four-byte payload as raw; any inline encoding must charge equivalent descriptor width and does not imply free storage",
            "adaptive": "offline lower-envelope selector chooses the smallest modeled candidate independently per term; selector execution, alignment, allocator capacity, construction peak, and select/rank accelerators are not measured",
        },
        "channels": channel_rows,
        "limitations": [
            "Only the exposed SCALE100K seed-102 population is analyzed.",
            "The ordered sidecar stores external IDs, not internal ordinal fields; identity is established for this synthetic input by source construction and runtime mapping, not inferred from the record bytes alone.",
            "No native document-ID codec was implemented, benchmarked, or authorized.",
            "Payload models do not establish a complete engine footprint or access-time Pareto frontier.",
        ],
    }
    args.output.write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(args.output),
        "postings": posting_count,
        "terms": descriptor_count,
        "zero_gaps": zero_gaps,
        "raw_u32_bytes": sum_raw,
        "varbyte_gaps_bytes": sum_varint,
        "adaptive_model_bytes": sum(totals["adaptive_bytes"]),
        "sidecar_sha256": whole_digest,
    }, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

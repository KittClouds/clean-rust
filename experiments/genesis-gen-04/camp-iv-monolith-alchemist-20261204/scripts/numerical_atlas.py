"""Stream the preserved P2 posting sidecar into an exact-impact structure atlas."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
from collections import Counter, defaultdict
from pathlib import Path

EXPECTED_FILE_SHA = "3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e"
EXPECTED_RECORD_SHA = "eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe"
EXPECTED_SIDECAR_SOURCE_SHA = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef"
EXPECTED_LINEAGE_SOURCE_SHA = "76e1c56f6b0accf7b278b257215d39409f86e8f72e02401dbdeadcc49f8f67ef"
BLOCK_SIZES = (32, 64, 128, 256)
CHANNEL_NAMES = {0: "lexical", 1: "alias", 2: "morph", 3: "stem", 4: "compound"}


def read_varint(data: bytes, offset: int) -> tuple[int, int]:
    value = 0
    shift = 0
    while offset < len(data) and shift <= 63:
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, offset
        shift += 7
    raise ValueError("invalid or truncated varint")


def bits_required(n: int) -> int:
    return max(1, (n - 1).bit_length()) if n > 1 else 0


def entropy(hist: Counter[int]) -> float:
    total = sum(hist.values())
    if not total:
        return 0.0
    return -sum((n / total) * math.log2(n / total) for n in hist.values())


def packed_bytes(count: int, width: int) -> int:
    return (count * width + 7) // 8


def consume(path: Path) -> dict:
    file_hash = hashlib.sha256()
    records_hash = hashlib.sha256()
    with path.open("rb") as stream:
        header = stream.read(115)
        if len(header) != 115 or header[:8] != b"IG01MA03":
            raise ValueError("bad or truncated IG-01M header")
        if header[8] != 2 or header[9] != 1 or header[10] != 1:
            raise ValueError("unexpected stream version/kind/completion state")
        source_sha = header[11:75].decode("ascii")
        expected_count = struct.unpack_from("<Q", header, 75)[0]
        expected_records_sha = header[83:115].hex()
        if source_sha != EXPECTED_SIDECAR_SOURCE_SHA:
            raise ValueError(f"unexpected sidecar source binding: {source_sha}")
        file_hash.update(header)
        channels: dict[int, dict] = defaultdict(lambda: {
            "patterns": Counter(), "postings": 0, "terms": 0,
            "term_unique_sum": 0, "term_code_bits": 0,
            "term_dictionary_bytes": 0, "term_constant_count": 0,
            "term_constant_postings": 0, "global_pairs": 0,
            "term_code_bytes": 0, "term_entropy_bits": 0.0,
            "term_unique_values": [],
            "xor_width_hist": Counter(), "xor_adjacent_count": 0,
            "xor_packed_bits": 0, "run_count": 0, "run_saved_postings": 0,
            "run_encoding_bytes": 0,
            "run_length_hist": Counter(), "zero_gap_count": 0,
            "first_zero_gap_count": 0, "duplicate_doc_count": 0,
            "nonmonotone_doc_count": 0, "strict_term_count": 0,
            "nondecreasing_term_count": 0, "term_ids": set(),
        })
        current = None
        current_bits = None
        current_run = 0
        previous_doc = None
        previous_bits = None
        record_count = 0
        posting_count = 0
        descriptor_count = 0
        zero_gaps = 0
        duplicate_docs = 0
        nonmonotone_docs = 0
        gap_formula_mismatches = 0
        block_costs: dict[int, dict[int, dict]] = defaultdict(dict)

        def init_block_costs(channel: int) -> None:
            for size in BLOCK_SIZES:
                block_costs[channel][size] = {
                    "blocks": 0, "postings": 0, "palette_values": 0,
                    "code_bits": 0, "constant_blocks": 0,
                    "run_count": 0, "run_encoding_bytes": 0,
                    "xor_bits_plus_restart": 0, "for_bits_plus_base": 0,
                    "range_width_hist": Counter(),
                }

        def finish_run() -> None:
            nonlocal current_run
            if current_run:
                c = channels[current[0]]
                c["run_count"] += 1
                c["run_saved_postings"] += max(0, current_run - 1)
                c["run_length_hist"][current_run] += 1
                c["run_encoding_bytes"] += 4 + max(1, (current_run.bit_length() + 6) // 7)
                current_run = 0

        def finish_term() -> None:
            nonlocal current, current_bits, previous_bits, previous_doc
            if current is None:
                return
            finish_run()
            ch, tid, declared, stored_df, bits_list, docs = current
            c = channels[ch]
            hist = Counter(bits_list)
            n = len(bits_list)
            uniq = len(hist)
            width = bits_required(uniq)
            c["terms"] += 1
            c["term_ids"].add(tid)
            c["term_unique_sum"] += uniq
            c["term_code_bits"] += n * width
            c["term_dictionary_bytes"] += 4 * uniq
            c["global_pairs"] += sum(hist.values())
            if uniq == 1 and n:
                c["term_constant_count"] += 1
                c["term_constant_postings"] += n
            strict = all(a < b for a, b in zip(docs, docs[1:]))
            nondec = all(a <= b for a, b in zip(docs, docs[1:]))
            c["strict_term_count"] += int(strict)
            c["nondecreasing_term_count"] += int(nondec)
            c["term_code_bytes"] += packed_bytes(n, width)
            c["term_entropy_bits"] += n * entropy(hist)
            c["term_unique_values"].append(uniq)
            for size in BLOCK_SIZES:
                out = block_costs[ch][size]
                for start in range(0, n, size):
                    block_bits = bits_list[start:start + size]
                    bh = Counter(block_bits)
                    bn = len(block_bits)
                    bu = len(bh)
                    bw = bits_required(bu)
                    out["blocks"] += 1
                    out["postings"] += bn
                    out["palette_values"] += bu
                    out["code_bits"] += bn * bw
                    out["constant_blocks"] += int(bu == 1 and bn > 0)
                    run_n = 0
                    last = None
                    for b in block_bits:
                        if b != last:
                            run_n += 1
                            last = b
                    out["run_count"] += run_n
                    rle_bytes = 0
                    run_value = None
                    run_length = 0
                    for value in block_bits:
                        if value == run_value:
                            run_length += 1
                        else:
                            if run_value is not None:
                                rle_bytes += 4 + max(1, (run_length.bit_length() + 6) // 7)
                            run_value = value
                            run_length = 1
                    if run_value is not None:
                        rle_bytes += 4 + max(1, (run_length.bit_length() + 6) // 7)
                    out["run_encoding_bytes"] += rle_bytes
                    xbits = 32 + sum(max(1, (a ^ b).bit_length()) for a, b in zip(block_bits, block_bits[1:]))
                    out["xor_bits_plus_restart"] += xbits
                    if bn:
                        lo, hi = min(block_bits), max(block_bits)
                        delta = hi - lo
                        range_width = delta.bit_length()
                        out["range_width_hist"][range_width] += 1
                        out["for_bits_plus_base"] += 32 + bn * range_width
            current = None
            current_bits = None
            previous_bits = None
            previous_doc = None

        while True:
            prefix = stream.read(4)
            if not prefix:
                break
            if len(prefix) != 4:
                raise ValueError("truncated record length")
            length = struct.unpack("<I", prefix)[0]
            if length > 64 * 1024 * 1024:
                raise ValueError("record exceeds sidecar safety limit")
            record = stream.read(length)
            if len(record) != length:
                raise ValueError("truncated record")
            file_hash.update(prefix)
            file_hash.update(record)
            records_hash.update(prefix)
            records_hash.update(record)
            record_count += 1
            if not record:
                raise ValueError("empty record")
            if record[0] == 0x10:
                finish_term()
                if len(record) != 46:
                    raise ValueError("unexpected term descriptor width")
                ch = record[1]
                tid, declared, stored_df = struct.unpack_from("<III", record, 2)
                current = (ch, tid, declared, stored_df, [], [])
                channels[ch]["terms"]  # initialize
                if ch not in block_costs:
                    init_block_costs(ch)
                descriptor_count += 1
            elif record[0] == 0x11:
                if current is None or len(record) < 8:
                    raise ValueError("posting without descriptor or too short")
                ch = record[1]
                tid, offset = read_varint(record, 2)
                doc, offset = read_varint(record, offset)
                gap, offset = read_varint(record, offset)
                if offset + 4 != len(record):
                    raise ValueError("unexpected posting payload length")
                bits = struct.unpack_from("<I", record, offset)[0]
                cch, ctid, declared, stored_df, vals, docs = current
                if ch != cch or tid != ctid:
                    raise ValueError("posting ownership/order mismatch")
                vals.append(bits)
                docs.append(doc)
                c = channels[ch]
                c["patterns"][bits] += 1
                c["postings"] += 1
                c["zero_gap_count"] += int(gap == 0)
                zero_gaps += int(gap == 0)
                if len(docs) == 1:
                    c["first_zero_gap_count"] += int(gap == 0)
                    gap_formula_mismatches += int(gap != doc)
                if previous_doc is not None:
                    if doc == previous_doc:
                        c["duplicate_doc_count"] += 1
                        duplicate_docs += 1
                    if doc < previous_doc:
                        c["nonmonotone_doc_count"] += 1
                        nonmonotone_docs += 1
                    if doc >= previous_doc:
                        gap_formula_mismatches += int(gap != doc - previous_doc)
                previous_doc = doc
                if previous_bits is not None:
                    xor = previous_bits ^ bits
                    width = xor.bit_length()
                    c["xor_width_hist"][width] += 1
                    c["xor_adjacent_count"] += 1
                    c["xor_packed_bits"] += max(1, width)
                if bits == current_bits:
                    current_run += 1
                else:
                    finish_run()
                    current_bits = bits
                    current_run = 1
                previous_bits = bits
                posting_count += 1
                if posting_count != record_count - descriptor_count:
                    raise ValueError("record accounting invariant failed")
            else:
                raise ValueError(f"unknown record tag {record[0]:#x}")
        finish_term()
        if record_count != expected_count:
            raise ValueError(f"record count mismatch {record_count} != {expected_count}")
        if records_hash.hexdigest() != expected_records_sha or expected_records_sha != EXPECTED_RECORD_SHA:
            raise ValueError("record digest mismatch")
        actual_file_sha = file_hash.hexdigest()
        if actual_file_sha != EXPECTED_FILE_SHA:
            raise ValueError(f"file SHA mismatch {actual_file_sha}")

    channel_rows = []
    for ch in sorted(channels):
        c = channels[ch]
        hist = c["patterns"]
        n, u = c["postings"], len(hist)
        global_width = bits_required(u)
        entropy_bits = entropy(hist)
        term_conditional_bits = c["term_entropy_bits"]
        local_global_dict_bytes = c["term_dictionary_bytes"]
        palette_bytes = sum(packed_bytes(uniq, global_width) for uniq in c["term_unique_values"])
        global_dictionary = 4 * u
        global_packed = packed_bytes(n, global_width)
        global_aligned = n * (2 if global_width > 8 else (1 if global_width > 0 else 0))
        global_32 = 4 * n
        # Local dictionaries pay byte rounding independently per term.
        term_codes_exact = c["term_code_bytes"]
        palette_code_bytes = c["term_code_bytes"]
        block_rows = {}
        for size, b in block_costs[ch].items():
            if not n:
                block_rows[str(size)] = {"blocks": 0, "palette_values": 0, "code_bytes": 0}
                continue
            # Charge byte rounding independently per block by recomputing from per-block bit widths
            # would require retaining those widths; aggregate bit rounding below is a lower bound.
            block_rows[str(size)] = {
                "blocks": b["blocks"], "postings": b["postings"],
                "palette_values": b["palette_values"],
                "code_bytes_lower_bound": packed_bytes(b["code_bits"], 1),
                "dictionary_bytes": 4 * b["palette_values"],
                "constant_blocks": b["constant_blocks"],
                "rle_bytes_with_raw_pattern_and_varint_length": b["run_encoding_bytes"],
                "xor_bits_plus_32bit_restart": b["xor_bits_plus_restart"],
                "for_bits_plus_32bit_base": b["for_bits_plus_base"],
                "range_width_hist": dict(sorted(b["range_width_hist"].items())),
            }
        channel_rows.append({
            "channel": ch, "name": CHANNEL_NAMES.get(ch, str(ch)),
            "postings": n, "terms": c["terms"], "distinct_patterns": u,
            "impact_entropy_bits_per_posting": entropy_bits,
            "impact_entropy_total_bits": n * entropy_bits,
            "conditional_term_entropy_bits_per_posting": term_conditional_bits / n if n else 0.0,
            "conditional_term_entropy_total_bits": term_conditional_bits,
            "term_unique_sum": c["term_unique_sum"],
            "constant_terms": c["term_constant_count"],
            "constant_term_postings": c["term_constant_postings"],
            "global_dictionary_and_ids": {
                "dictionary_bytes": global_dictionary,
                "packed_id_width_bits": global_width,
                "packed_ids_bytes": global_packed,
                "packed_total_bytes_ex_metadata": global_dictionary + global_packed,
                "aligned_id_width_bytes": 2 if global_width > 8 else (1 if global_width > 0 else 0),
                "aligned_ids_bytes": global_aligned,
                "aligned_total_bytes_ex_metadata": global_dictionary + global_aligned,
                "raw_impact_bytes": global_32,
            },
            "per_term_dictionary": {
                "dictionary_bytes": local_global_dict_bytes,
                "packed_ids_bytes": term_codes_exact,
                "total_bytes_ex_metadata": local_global_dict_bytes + term_codes_exact,
                "metadata_examples_8_bytes_per_term": 8 * c["terms"],
            },
            "global_palette_plus_term_local_codes": {
                "global_dictionary_bytes": global_dictionary,
                "palette_global_id_bytes": palette_bytes,
                "local_code_bytes": palette_code_bytes,
                "total_bytes_ex_metadata": global_dictionary + palette_bytes + palette_code_bytes,
                "metadata_examples_8_bytes_per_term": 8 * c["terms"],
            },
            "xor": {
                "adjacent_pairs": c["xor_adjacent_count"],
                "xor_significant_width_hist": dict(sorted(c["xor_width_hist"].items())),
                "bitpacked_significant_width_bytes_lower_bound": packed_bytes(c["xor_packed_bits"], 1),
                "raw_bytes": global_32,
            },
            "runs": {"run_count": c["run_count"], "saved_repeated_positions": c["run_saved_postings"],
                     "estimated_run_encoding_bytes_raw_pattern_plus_varint_length": c["run_encoding_bytes"],
                     "run_length_hist": dict(sorted(c["run_length_hist"].items()))},
            "document_order": {
                "zero_gaps": c["zero_gap_count"], "first_record_zero_gaps": c["first_zero_gap_count"],
                "duplicate_doc_ids": c["duplicate_doc_count"], "nonmonotone_doc_steps": c["nonmonotone_doc_count"],
                "strictly_increasing_terms": c["strict_term_count"],
                "nondecreasing_terms": c["nondecreasing_term_count"],
            },
            "block_local": block_rows,
        })
    return {
        "schema": "genesis.monolith.alchemist.numerical-atlas/v1",
        "input": {"path": str(path), "file_sha256": actual_file_sha,
                  "record_sha256": records_hash.hexdigest(), "source_sha256": source_sha,
                  "source_binding_matches_lineage": source_sha == EXPECTED_LINEAGE_SOURCE_SHA,
                  "lineage_source_sha256": EXPECTED_LINEAGE_SOURCE_SHA,
                  "records": record_count, "term_descriptors": descriptor_count,
                  "logical_postings": posting_count, "expected_record_count": expected_count,
                  "record_accounting": "term descriptors + logical posting records"},
        "document_gap_summary": {"zero_gaps": zero_gaps, "duplicate_document_ids": duplicate_docs,
                                 "nonmonotone_steps": nonmonotone_docs,
                                 "gap_formula_mismatches": gap_formula_mismatches,
                                 "gap_convention": "first external document ID minus zero; subsequent current minus previous within term"},
        "channels": channel_rows,
        "method_limitations": [
            "Entropy and dictionary figures are information/economic models, not measured allocations.",
            "Block code byte totals are lower bounds when aggregate widths are byte-rounded after summing.",
            "Metadata examples use 8 bytes per term and omit allocator rounding, cache alignment, and engine integration overhead.",
            "XOR and frame-of-reference figures are simple bit-width models, not qualified codecs.",
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("sidecar", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = consume(args.sidecar)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "postings": result["input"]["logical_postings"],
                      "terms": result["input"]["term_descriptors"],
                      "channels": len(result["channels"]), "file_sha256": result["input"]["file_sha256"]}))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Independent RFC-01 portable snapshot decoder and integrity verifier."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import struct
from pathlib import Path

IV = (0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
      0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19)
PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
CHUNK_START, CHUNK_END, PARENT, ROOT = 1, 2, 4, 8
MASK = 0xFFFFFFFF


def rotr(x: int, n: int) -> int:
    return ((x >> n) | (x << (32 - n))) & MASK


def mix(s: list[int], a: int, b: int, c: int, d: int, x: int, y: int) -> None:
    s[a] = (s[a] + s[b] + x) & MASK
    s[d] = rotr(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & MASK
    s[b] = rotr(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b] + y) & MASK
    s[d] = rotr(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & MASK
    s[b] = rotr(s[b] ^ s[c], 7)


def compress(cv: tuple[int, ...], words: tuple[int, ...], counter: int,
             block_len: int, flags: int) -> tuple[int, ...]:
    state = list(cv) + list(IV[:4]) + [counter & MASK, counter >> 32, block_len, flags]
    message = list(words)
    for round_no in range(7):
        mix(state, 0, 4, 8, 12, message[0], message[1])
        mix(state, 1, 5, 9, 13, message[2], message[3])
        mix(state, 2, 6, 10, 14, message[4], message[5])
        mix(state, 3, 7, 11, 15, message[6], message[7])
        mix(state, 0, 5, 10, 15, message[8], message[9])
        mix(state, 1, 6, 11, 12, message[10], message[11])
        mix(state, 2, 7, 8, 13, message[12], message[13])
        mix(state, 3, 4, 9, 14, message[14], message[15])
        if round_no != 6:
            message = [message[i] for i in PERM]
    return tuple((state[i] ^ state[i + 8]) & MASK for i in range(8)) + tuple(
        (state[i + 8] ^ cv[i]) & MASK for i in range(8)
    )


class Output:
    def __init__(self, cv: tuple[int, ...], words: tuple[int, ...], counter: int,
                 block_len: int, flags: int):
        self.cv, self.words = cv, words
        self.counter, self.block_len, self.flags = counter, block_len, flags

    def chaining_value(self) -> tuple[int, ...]:
        return compress(self.cv, self.words, self.counter, self.block_len, self.flags)[:8]

    def root32(self) -> bytes:
        block = compress(self.cv, self.words, 0, self.block_len, self.flags | ROOT)
        return struct.pack("<16I", *block)[:32]


def words64(block: bytes) -> tuple[int, ...]:
    padded = block + b"\0" * (64 - len(block))
    return struct.unpack("<16I", padded)


def chunk_output(chunk: bytes, chunk_counter: int) -> Output:
    blocks = [chunk[i:i + 64] for i in range(0, len(chunk), 64)] or [b""]
    cv = IV
    for index, block in enumerate(blocks[:-1]):
        flags = CHUNK_START if index == 0 else 0
        cv = compress(cv, words64(block), chunk_counter, len(block), flags)[:8]
    last = blocks[-1]
    flags = CHUNK_END | (CHUNK_START if len(blocks) == 1 else 0)
    return Output(cv, words64(last), chunk_counter, len(last), flags)


def parent_output(left: Output, right: Output) -> Output:
    return Output(IV, left.chaining_value() + right.chaining_value(), 0, 64, PARENT)


def blake3_32(data: bytes) -> bytes:
    chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
    outputs = [chunk_output(chunk, i) for i, chunk in enumerate(chunks)]
    while len(outputs) > 1:
        split = 1 << ((len(outputs) - 1).bit_length() - 1)
        if split == len(outputs):
            split //= 2
        left = outputs[:split]
        right = outputs[split:]
        while len(left) > 1:
            left = [parent_output(left[i], left[i + 1]) for i in range(0, len(left), 2)]
        while len(right) > 1:
            next_right = []
            paired = len(right) - (len(right) % 2)
            for i in range(0, paired, 2):
                next_right.append(parent_output(right[i], right[i + 1]))
            if paired != len(right):
                next_right.append(right[-1])
            right = next_right
        outputs = [parent_output(left[0], right[0])]
    return outputs[0].root32()


def varint(data: bytes, offset: int) -> tuple[int, int]:
    value, shift = 0, 0
    while offset < len(data) and shift <= 63:
        byte = data[offset]
        offset += 1
        value |= (byte & 0x7F) << shift
        if byte < 0x80:
            return value, offset
        shift += 7
    raise ValueError("truncated or overflowing varint")


def validate_positions(dense: dict, n_docs: int) -> dict:
    pos = dense["pos"]["namespaces"]
    dictionaries = [dense["lit_dict"], dense["alias_dict"], dense["morph_dict"],
                    dense["stem_dict"], dense["compound_dict"]]
    occurrence_total = 0
    if len(pos) != 5:
        raise ValueError("expected five positional namespaces")
    for ns_index, namespace in enumerate(pos):
        offsets, directory, encoded = namespace["offsets"], namespace["directory"], bytes(namespace["encoded_spans"])
        terms = len(dictionaries[ns_index])
        if terms == 0 and offsets == [0] and not directory and not encoded:
            continue
        if len(offsets) != n_docs + 1 or not offsets or offsets[0] != 0:
            raise ValueError("invalid per-document positional offsets")
        if offsets[-1] != len(directory) or any(a > b or b > len(directory) for a, b in zip(offsets, offsets[1:])):
            raise ValueError("positional offsets exceed the directory")
        prior_start = -1
        for doc in range(n_docs):
            prior_term = -1
            for term, start, count in directory[offsets[doc]:offsets[doc + 1]]:
                if term >= terms or term <= prior_term or start <= prior_start or count == 0 or start >= len(encoded):
                    raise ValueError("invalid positional directory record")
                prior_term, prior_start = term, start
                next_start = len(encoded)
                for row in directory[offsets[doc]:]:
                    if row[1] > start:
                        next_start = row[1]
                        break
                if next_start <= start or next_start > len(encoded):
                    raise ValueError("invalid encoded span range")
                span = encoded[start:next_start]
                declared, cursor = varint(span, 0)
                if declared != count:
                    raise ValueError("span count does not match directory")
                previous_pos = previous_seg = 0
                for _ in range(count):
                    packed, cursor = varint(span, cursor)
                    seg_delta, cursor = varint(span, cursor)
                    field = packed & 1
                    delta = packed >> 1
                    pos_delta = (delta >> 1) ^ -(delta & 1)
                    seg_delta = (seg_delta >> 1) ^ -(seg_delta & 1)
                    previous_pos += pos_delta
                    previous_seg += seg_delta
                    if field > 1 or previous_pos < 0 or previous_pos > 0xFFFFFFFF or previous_seg < 0 or previous_seg > 0xFFFF:
                        raise ValueError("decoded positional value is outside the supported domain")
                if cursor != len(span):
                    raise ValueError("encoded span has trailing bytes")
                occurrence_total += count
    return {"namespaces": len(pos), "directory_records": sum(len(n["directory"]) for n in pos),
            "encoded_position_bytes": sum(len(n["encoded_spans"]) for n in pos),
            "decoded_occurrences": occurrence_total}


def validate_postings(dense: dict, n_docs: int) -> dict:
    result = {"terms": 0, "postings": 0}
    for dict_name, postings_name, df_name in [
        ("lit_dict", "lit_postings", "lit_df"),
        ("alias_dict", "alias_postings", None),
        ("morph_dict", "morph_postings", None),
        ("stem_dict", "stem_postings", None),
        ("compound_dict", "compound_postings", None),
    ]:
        dictionary, postings = dense[dict_name], dense[postings_name]
        if len(dictionary) != len(postings) or (df_name and len(dense[df_name]) != len(postings)):
            raise ValueError(f"{dict_name}: term and postings lengths differ")
        if [row[0] for row in dictionary] != sorted(set(row[0] for row in dictionary)):
            raise ValueError(f"{dict_name}: dictionary keys are not unique and ordered")
        ids = sorted(row[1] for row in dictionary)
        if ids != list(range(len(dictionary))):
            raise ValueError(f"{dict_name}: term ids are not contiguous")
        for rows in postings:
            docs = [row[0] for row in rows]
            if docs != sorted(set(docs)) or any(doc >= n_docs for doc in docs):
                raise ValueError(f"{postings_name}: document ids are invalid")
            if any(not math.isfinite(struct.unpack("<f", struct.pack("<I", bits))[0]) for _, bits in rows):
                raise ValueError(f"{postings_name}: non-finite impact")
            result["postings"] += len(rows)
        result["terms"] += len(dictionary)
    return result


def decode_frame(raw: bytes) -> dict:
    if len(raw) < 156 or raw[:8] != b"GNRF0001":
        raise ValueError("invalid or truncated compiled header")
    version, meta_len, state_len = struct.unpack_from("<IQQ", raw, 8)
    if version != 1:
        raise ValueError("unsupported format version")
    end_meta, end_state = 156 + meta_len, 156 + meta_len + state_len
    if end_state != len(raw) or meta_len > 256 * 1024 * 1024 or state_len > 64 * 1024 * 1024 * 1024:
        raise ValueError("section lengths are invalid")
    metadata, state = raw[156:end_meta], raw[end_meta:end_state]
    checks = [hashlib.sha256(metadata).digest() == raw[28:60],
              blake3_32(metadata) == raw[60:92],
              hashlib.sha256(state).digest() == raw[92:124],
              blake3_32(state) == raw[124:156]]
    if not all(checks):
        raise ValueError("section digest mismatch")
    meta_obj, state_obj = json.loads(metadata), json.loads(state)
    dense = state_obj
    n_docs = len(dense["external_ids"])
    if dense["schema"] != "genesis.idx-p1-query-state/v1" or meta_obj["schema"] != "genesis.compiled-generation/v1":
        raise ValueError("unknown metadata or engine state schema")
    if len(meta_obj["configuration_sha256"]) != 32 or any(not 0 <= value <= 255 for value in meta_obj["configuration_sha256"]):
        raise ValueError("configuration fingerprint is malformed")
    if len(meta_obj["sources"]) != n_docs:
        raise ValueError("source table and document state differ in length")
    ids = dense["external_ids"]
    sources = meta_obj["sources"]
    if ids != [source["doc_id"] for source in sources] or ids != sorted(set(ids)):
        raise ValueError("source identities do not bind to ordered document IDs")
    for value in ("doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale", "helper_docs", "temporal_docs", "text_stale_marker"):
        if len(dense[value]) != n_docs:
            raise ValueError(f"inconsistent per-document array: {value}")
    if dense["doc_text_bytes"] != [source["source_bytes"] for source in sources]:
        raise ValueError("source byte lengths differ from query state")
    postings = validate_postings(dense, n_docs)
    positions = validate_positions(dense, n_docs)
    if any(helper[0] > 1 or helper[3] > 1 for rows in dense["helper_docs"] for helper in rows):
        raise ValueError("helper record outside supported domain")
    return {"format_version": version, "generation_id": meta_obj["generation_id"],
            "configuration_id": meta_obj["configuration_id"], "documents": n_docs,
            "metadata_bytes": meta_len, "state_bytes": state_len, **postings, **positions}


def self_test() -> None:
    assert blake3_32(b"").hex() == "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
    assert blake3_32(b"abc").hex() == "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("artifact", type=Path)
    parser.add_argument("--self-test", action="store_true", help="check BLAKE3 vectors and a rehashed structural defect")
    args = parser.parse_args()
    self_test()
    raw = args.artifact.read_bytes()
    report = decode_frame(raw)
    report["file_bytes"] = len(raw)
    report["file_sha256"] = hashlib.sha256(raw).hexdigest()
    if args.self_test:
        meta_len = struct.unpack_from("<Q", raw, 12)[0]
        metadata, state = raw[156:156 + meta_len], raw[156 + meta_len:]
        state_obj = json.loads(state)
        state_obj["pos"]["namespaces"][0]["offsets"][1] = 0xFFFFFFFF
        bad_state = json.dumps(state_obj, separators=(",", ":")).encode()
        bad = bytearray(156)
        bad[:8] = b"GNRF0001"
        struct.pack_into("<IQQ", bad, 8, 1, len(metadata), len(bad_state))
        bad[28:60] = hashlib.sha256(metadata).digest()
        bad[60:92] = blake3_32(metadata)
        bad[92:124] = hashlib.sha256(bad_state).digest()
        bad[124:156] = blake3_32(bad_state)
        bad.extend(metadata)
        bad.extend(bad_state)
        try:
            decode_frame(bytes(bad))
        except (ValueError, KeyError, IndexError):
            report["rehash_structural_corruption_rejected"] = True
        else:
            raise ValueError("independent decoder accepted a correctly rehashed invalid offset")
    print(json.dumps(report, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

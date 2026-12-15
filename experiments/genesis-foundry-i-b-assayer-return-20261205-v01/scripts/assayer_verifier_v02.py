#!/usr/bin/env python3
"""Assayer independent comparison verifier, successor v02 (CR-01B).

This verifier decodes the GNRF v1 and GNRF v2 artifacts of one generation, verifies every
inherited responsibility, and compares the two logical representations. It is independent of
the GENESIS native decoder: it imports no genesis-core code, only the inherited Python
decoders in scripts/casting-v01-reference (unmodified) and the standard library.

Changes from the inherited verifier, each measured or tested (see reports/):
  1. Each section digest is computed once. The inherited path ran BLAKE3 over the v1 sections
     four times (decode_v1 and decode_frame each hashed both sections).
  2. The v1 JSON is parsed once per section. The inherited path parsed it twice.
  3. BLAKE3 over the v1 state runs as parallel chunk ranges read directly from the file
     (assayer_blake3.blake3_32_file_section). The result is the same digest.
  4. Positional validation is linear in the directory length. The inherited code copied the
     directory tail for every record, which is quadratic. A slow path with the inherited scan
     semantics remains for invalid input so that accept and reject outcomes match.
  5. Canonical hashing encodes each top-level field with the C JSON encoder. The bytes are the
     same as the inherited pure-Python iterencode, and equality is tested on measured fixtures.
  6. The v1 and v2 logical objects are never alive together. The v1 state is released before
     the v2 artifact is decoded; only the small metadata and the digests are retained.
  7. Directory record counts are enforced for both sections against document_count.

Run:
  python -I scripts/assayer_verifier_v02.py V1 V2 --out OUT.json --log LOG.jsonl [--workers 6]
         [--expected-v1-sha256 X] [--expected-v2-sha256 Y] [--controls none|small]
Exit 0 when every check passes; exit 2 when any check fails.
"""
from __future__ import annotations

import argparse
import ctypes
import gc
import hashlib
import json
import struct
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "casting-v01-reference"))
sys.path.insert(0, str(HERE))
import verify_casting_representation as V  # noqa: E402  inherited decoder, unmodified
import verify_refinery_snapshot as R  # noqa: E402  inherited v1 helpers, unmodified
import assayer_blake3 as B3  # noqa: E402  same-algorithm BLAKE3, tested against R.blake3_32

SCHEMA = "genesis.foundry.assayer.independent-comparison/v2"
MAGIC_V1 = b"GNRF0001"
MAGIC_V2 = V.MAGIC
V1_HEADER = 156
HEADER = V.HEADER
ENTRY = V.ENTRY
DATA_START = V.DATA_START
FIELDS_PER_DOCUMENT = ("doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale",
                       "helper_docs", "temporal_docs", "text_stale_marker")


# ---------------------------------------------------------------- instrumentation

class _ProcessMemoryCounters(ctypes.Structure):
    _fields_ = [
        ("cb", ctypes.c_uint32), ("PageFaultCount", ctypes.c_uint32),
        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
        ("PrivateUsage", ctypes.c_size_t),
    ]


_KERNEL32 = ctypes.WinDLL("kernel32", use_last_error=True)
_PSAPI = ctypes.WinDLL("psapi", use_last_error=True)
_KERNEL32.GetCurrentProcess.restype = ctypes.c_void_p
_KERNEL32.GetCurrentProcess.argtypes = []
_PSAPI.GetProcessMemoryInfo.restype = ctypes.c_int
_PSAPI.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(_ProcessMemoryCounters), ctypes.c_uint32]


def memory_mib() -> dict:
    counters = _ProcessMemoryCounters()
    counters.cb = ctypes.sizeof(counters)
    if not _PSAPI.GetProcessMemoryInfo(_KERNEL32.GetCurrentProcess(), ctypes.byref(counters), counters.cb):
        raise OSError(ctypes.get_last_error(), "GetProcessMemoryInfo failed")
    mib = 1024 * 1024
    return {"working_set_mib": round(counters.WorkingSetSize / mib, 1),
            "peak_working_set_mib": round(counters.PeakWorkingSetSize / mib, 1),
            "private_mib": round(counters.PrivateUsage / mib, 1)}


class Progress:
    def __init__(self, log: Path | None) -> None:
        self.rows: list[dict] = []
        self.log = None
        if log is not None:
            log.parent.mkdir(parents=True, exist_ok=True)
            self.log = log.open("w", encoding="utf-8")
        self._wall = time.perf_counter()
        self._cpu = time.process_time()

    def phase(self, name: str, **fields) -> None:
        wall, cpu = time.perf_counter(), time.process_time()
        row = {"phase": name, "wall_s": round(wall - self._wall, 3),
               "cpu_s": round(cpu - self._cpu, 3), **memory_mib(), **fields}
        self.rows.append(row)
        if self.log is not None:
            self.log.write(json.dumps(row, sort_keys=True) + "\n")
            self.log.flush()
        self._wall, self._cpu = wall, cpu


# ---------------------------------------------------------------- canonical form

def canonical_sha256(value: dict) -> str:
    """SHA-256 of the canonical JSON text of a dict, computed one top-level field at a time.

    The bytes equal those of the inherited canonical_sha256 (sorted keys, compact separators,
    UTF-8, ensure_ascii=False). Each field is encoded by the C encoder, which is much faster
    than the inherited pure-Python iterencode; equality is tested in self_test.
    """
    digest = hashlib.sha256()
    digest.update(b"{")
    for index, key in enumerate(sorted(value)):
        piece = json.dumps(key, ensure_ascii=False) + ":" + json.dumps(
            value[key], sort_keys=True, separators=(",", ":"), ensure_ascii=False)
        if index:
            digest.update(b",")
        digest.update(piece.encode("utf-8"))
    digest.update(b"}")
    return digest.hexdigest()


# ---------------------------------------------------------------- logical validation

def validate_positions_linear(state: dict, n_docs: int) -> dict:
    """Positional validation with the inherited rules and linear cost.

    The inherited check computed the next span start by scanning a copy of the directory tail
    for every record. In a valid artifact the next directory row always has the next start
    (starts strictly increase across the namespace), so the next row is used directly. If that
    row does not satisfy the inherited condition, the inherited scan is run instead, so
    rejected inputs are rejected for the same reason.
    """
    pos = state["pos"]["namespaces"]
    dictionaries = [state["lit_dict"], state["alias_dict"], state["morph_dict"],
                    state["stem_dict"], state["compound_dict"]]
    if len(pos) != 5:
        raise ValueError("expected five positional namespaces")
    occurrences = 0
    directory_records = 0
    encoded_bytes = 0
    for ns_index, namespace in enumerate(pos):
        offsets = namespace["offsets"]
        rows = namespace["directory"]
        encoded = bytes(namespace["encoded_spans"])
        directory_records += len(rows)
        encoded_bytes += len(encoded)
        terms = len(dictionaries[ns_index])
        if terms == 0 and offsets == [0] and not rows and not encoded:
            continue
        if len(offsets) != n_docs + 1 or not offsets or offsets[0] != 0:
            raise ValueError("invalid per-document positional offsets")
        if offsets[-1] != len(rows) or any(a > b or b > len(rows) for a, b in zip(offsets, offsets[1:])):
            raise ValueError("positional offsets exceed the directory")
        span_end = len(encoded)
        row_count = len(rows)
        prior_start = -1
        for doc in range(n_docs):
            prior_term = -1
            for index in range(offsets[doc], offsets[doc + 1]):
                term, start, count = rows[index]
                if term >= terms or term <= prior_term or start <= prior_start or count == 0 or start >= span_end:
                    raise ValueError("invalid positional directory record")
                prior_term, prior_start = term, start
                if index + 1 < row_count and rows[index + 1][1] > start:
                    next_start = rows[index + 1][1]
                else:
                    next_start = span_end
                    for row in rows[index + 1:]:
                        if row[1] > start:
                            next_start = row[1]
                            break
                if next_start <= start or next_start > span_end:
                    raise ValueError("invalid encoded span range")
                span = encoded[start:next_start]
                declared, cursor = V_varint(span, 0)
                if declared != count:
                    raise ValueError("span count does not match directory")
                previous_pos = previous_seg = 0
                for _ in range(count):
                    packed, cursor = V_varint(span, cursor)
                    seg_delta, cursor = V_varint(span, cursor)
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
                occurrences += count
    return {"directory_records": directory_records, "encoded_position_bytes": encoded_bytes,
            "decoded_occurrences": occurrences}


def V_varint(data: bytes, offset: int) -> tuple[int, int]:
    return R.varint(data, offset)


def validate_dense_logical(meta: dict, state: dict) -> dict:
    """Checks common to both representations, following the inherited decode_frame and
    validate_cross_records rules, with linear positional validation."""
    n_docs = len(state["external_ids"])
    sources = meta["sources"]
    if len(sources) != n_docs:
        raise ValueError("source table and document state differ in length")
    ids = state["external_ids"]
    if ids != [row["doc_id"] for row in sources] or ids != sorted(set(ids)):
        raise ValueError("source identities do not bind to ordered document IDs")
    for field in FIELDS_PER_DOCUMENT:
        if len(state[field]) != n_docs:
            raise ValueError(f"per-document array mismatch: {field}")
    if state["doc_text_bytes"] != [row["source_bytes"] for row in sources]:
        raise ValueError("source byte counts differ from document state")
    postings = R.validate_postings(state, n_docs)
    positions = validate_positions_linear(state, n_docs)
    if any(helper[0] > 1 or helper[3] > 1 for rows in state["helper_docs"] for helper in rows):
        raise ValueError("helper record outside supported domain")
    return {"postings": postings, "positions": positions}


def validate_v1_logical(meta: dict, state: dict) -> dict:
    if meta.get("schema") != "genesis.compiled-generation/v1" or state.get("schema") != "genesis.idx-p1-query-state/v1":
        raise ValueError("unknown metadata or engine state schema")
    if len(meta["configuration_sha256"]) != 32 or any(not 0 <= value <= 255 for value in meta["configuration_sha256"]):
        raise ValueError("configuration fingerprint is malformed")
    return validate_dense_logical(meta, state)


def validate_v2_logical(meta: dict, state: dict) -> dict:
    return validate_dense_logical(meta, state)


# ---------------------------------------------------------------- artifact decoders

def read_v1_header(raw: bytes, size: int) -> dict:
    if len(raw) < V1_HEADER or raw[:8] != MAGIC_V1:
        raise ValueError("invalid or truncated GNRF v1 header")
    version, meta_len, state_len = struct.unpack_from("<IQQ", raw, 8)
    if version != 1:
        raise ValueError("unsupported GNRF v1 version")
    if meta_len > 256 * 1024 * 1024 or state_len > 64 * 1024 * 1024 * 1024:
        raise ValueError("GNRF v1 section lengths exceed the verifier bounds")
    if V1_HEADER + meta_len + state_len != size:
        raise ValueError("GNRF v1 sections are truncated or have trailing bytes")
    return {"meta_len": meta_len, "state_len": state_len,
            "meta_sha": raw[28:60], "meta_blake3": raw[60:92],
            "state_sha": raw[92:124], "state_blake3": raw[124:156]}


def decode_v2_bytes(raw: bytes, deep: bool = True) -> tuple[dict, dict, dict]:
    if len(raw) < DATA_START or raw[:8] != MAGIC_V2:
        raise ValueError("invalid or truncated GNRF v2 header")
    version, header_size, total, n_sections, entry_size = struct.unpack_from("<IIQII", raw, 8)
    capabilities = struct.unpack_from("<Q", raw, 32)[0]
    if (version, header_size, total, n_sections, entry_size, capabilities) != (2, 40, len(raw), 2, 72, 1):
        raise ValueError("unsupported or malformed GNRF v2 header")
    entries = []
    for index in range(2):
        base = HEADER + index * ENTRY
        section, flags, offset, length, records, width, reserved = struct.unpack_from("<IIQQQII", raw, base)
        digest = raw[base + 40:base + 72]
        if (section, flags, width, reserved) != (index + 1, 0, 0, 0):
            raise ValueError("unknown or duplicate required section")
        if records > V.MAX_RECORDS:
            raise ValueError("section record count exceeds independent verifier bound")
        if offset % 8 or offset < DATA_START or offset + length > len(raw):
            raise ValueError("section range is invalid or overflowing")
        payload = raw[offset:offset + length]
        if hashlib.sha256(payload).digest() != digest:
            raise ValueError("section SHA-256 mismatch")
        entries.append((offset, offset + length, records, payload))
    if entries[0][1] > entries[1][0] or entries[1][1] != len(raw):
        raise ValueError("overlap or trailing bytes")
    if entries[0][0] != DATA_START or entries[1][0] != (entries[0][1] + 7) & ~7:
        raise ValueError("noncanonical section alignment")
    if any(raw[DATA_START:entries[0][0]]) or any(raw[entries[0][1]:entries[1][0]]):
        raise ValueError("nonzero section padding")
    meta = V.decode_metadata(entries[0][3])
    documents = len(meta["sources"])
    if entries[0][2] != documents or entries[1][2] != documents:
        raise ValueError("directory record counts do not equal document_count")
    state = V.decode_state(entries[1][3])
    if deep:
        validate_v2_logical(meta, state)
    elif documents != len(state["external_ids"]):
        raise ValueError("source table and document state differ in length")
    return meta, state, {"metadata_bytes": entries[0][3].__len__(), "state_bytes": entries[1][3].__len__(),
                         "directory_records": [entries[0][2], entries[1][2]], "padding": entries[1][0] - entries[0][1]}


# ---------------------------------------------------------------- verification

def verify(v1_path: Path, v2_path: Path, workers: int, progress: Progress,
           expected_v1: str | None, expected_v2: str | None) -> dict:
    checks: dict[str, bool] = {}
    details: dict = {}

    # v1: whole-artifact identity, header and section digests
    size1 = v1_path.stat().st_size
    raw1 = v1_path.read_bytes()
    progress.phase("v1_read", bytes=size1)
    v1_sha = hashlib.sha256(raw1).hexdigest()
    progress.phase("v1_whole_sha256", bytes=size1)
    if expected_v1:
        checks["v1_pinned_whole_artifact_sha256"] = v1_sha == expected_v1.lower()
    header = read_v1_header(raw1, size1)
    meta_bytes = raw1[V1_HEADER:V1_HEADER + header["meta_len"]]
    state_start = V1_HEADER + header["meta_len"]
    checks["v1_metadata_sha256"] = hashlib.sha256(meta_bytes).digest() == header["meta_sha"]
    checks["v1_state_sha256"] = hashlib.sha256(memoryview(raw1)[state_start:]).digest() == header["state_sha"]
    progress.phase("v1_section_sha256")
    checks["v1_metadata_blake3"] = B3.blake3_32(meta_bytes) == header["meta_blake3"]
    progress.phase("v1_metadata_blake3", bytes=len(meta_bytes))
    del raw1
    gc.collect()
    state_blake3 = B3.blake3_32_file_section(v1_path, state_start, header["state_len"], workers=workers)
    checks["v1_state_blake3"] = state_blake3 == header["state_blake3"]
    progress.phase("v1_state_blake3_parallel", bytes=header["state_len"], workers=workers)
    details["v1"] = {"path": str(v1_path), "bytes": size1, "sha256": v1_sha,
                     "meta_bytes": header["meta_len"], "state_bytes": header["state_len"]}

    # v1: one JSON parse per section, logical validation, canonical hash, then release
    with v1_path.open("rb") as handle:
        handle.seek(V1_HEADER)
        meta1 = json.loads(handle.read(header["meta_len"]))
        handle.seek(state_start)
        state_blob = handle.read(header["state_len"])
    progress.phase("v1_json_parsed", meta_bytes=header["meta_len"], state_bytes=header["state_len"])
    state1 = json.loads(state_blob)
    del state_blob
    gc.collect()
    progress.phase("v1_state_json_parsed")
    v1_detail = validate_v1_logical(meta1, state1)
    progress.phase("v1_logical_validated", **{k: v for k, v in v1_detail["positions"].items()})
    checks["v1_logical_valid"] = True
    meta1_hash = canonical_sha256(meta1)
    state1_hash = canonical_sha256(state1)
    progress.phase("v1_canonical_hashed")
    v1_documents = len(state1["external_ids"])
    v1_dictionary_terms = sum(len(state1[k]) for k in ("lit_dict", "alias_dict", "morph_dict", "stem_dict", "compound_dict"))
    v1_postings = sum(len(rows) for k in ("lit_postings", "alias_postings", "morph_postings", "stem_postings", "compound_postings")
                      for rows in state1[k])
    identity1 = {k: meta1.get(k) for k in ("generation_id", "configuration_id", "configuration_sha256", "multi_field", "sources")}
    del state1
    gc.collect()
    progress.phase("v1_state_released")

    # v2: whole-artifact identity, section digests, decode, logical validation
    raw2 = v2_path.read_bytes()
    size2 = len(raw2)
    progress.phase("v2_read", bytes=size2)
    v2_sha = hashlib.sha256(raw2).hexdigest()
    if expected_v2:
        checks["v2_pinned_whole_artifact_sha256"] = v2_sha == expected_v2.lower()
    meta2, state2, v2_fields = decode_v2_bytes(raw2, deep=True)
    checks["v2_structure_and_logical_valid"] = True
    progress.phase("v2_decoded_validated", bytes=size2)
    meta2_hash = canonical_sha256(meta2)
    state2_hash = canonical_sha256(state2)
    progress.phase("v2_canonical_hashed")
    identity2 = {k: meta2.get(k) for k in ("generation_id", "configuration_id", "configuration_sha256", "multi_field", "sources")}
    v2_documents = len(state2["external_ids"])
    v2_dictionary_terms = sum(len(state2[k]) for k in ("lit_dict", "alias_dict", "morph_dict", "stem_dict", "compound_dict"))
    v2_postings = sum(len(rows) for k in ("lit_postings", "alias_postings", "morph_postings", "stem_postings", "compound_postings")
                      for rows in state2[k])
    details["v2"] = {"path": str(v2_path), "bytes": size2, "sha256": v2_sha, "sections": v2_fields}
    controls_inputs = (raw2, meta2, state2)
    del raw2
    gc.collect()

    checks["logical_generation_identity_equal"] = identity1 == identity2
    checks["canonical_metadata_equal"] = meta1_hash == meta2_hash
    checks["canonical_computational_state_equal"] = state1_hash == state2_hash
    checks["document_counts_equal"] = v1_documents == v2_documents
    checks["dictionary_term_counts_equal"] = v1_dictionary_terms == v2_dictionary_terms
    checks["posting_incidence_counts_equal"] = v1_postings == v2_postings
    details["canonical"] = {
        "canonical_metadata_sha256_v1": meta1_hash, "canonical_metadata_sha256_v2": meta2_hash,
        "canonical_computational_state_sha256_v1": state1_hash, "canonical_computational_state_sha256_v2": state2_hash,
    }
    details["population"] = {"documents": v2_documents, "dictionary_terms": v2_dictionary_terms,
                             "posting_incidences": v2_postings}
    return {"checks": checks, "details": details, "controls_inputs": controls_inputs}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("v1", type=Path)
    parser.add_argument("v2", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--log", type=Path)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--expected-v1-sha256")
    parser.add_argument("--expected-v2-sha256")
    parser.add_argument("--controls", choices=("none", "small"), default="none")
    args = parser.parse_args()
    started = time.perf_counter()
    progress = Progress(args.log)
    outcome = verify(args.v1, args.v2, args.workers, progress,
                     args.expected_v1_sha256, args.expected_v2_sha256)
    controls = {"status": "not_run", "reason": "controls are run only on small fixtures (--controls small)"}
    if args.controls == "small":
        import assayer_controls_v02 as C  # noqa: E402
        raw2, meta2, state2 = outcome.pop("controls_inputs")
        controls = C.run_all(raw2, meta2, state2)
        progress.phase("controls_run", controls=len(controls.get("outcomes", {})))
    else:
        outcome.pop("controls_inputs", None)
    checks = outcome["checks"]
    checks_ok = all(checks.values())
    controls_ok = controls.get("status") in ("not_run", "pass")
    result = {
        "schema": SCHEMA,
        "decoder": "Python standard library GNRF v2 decoder (inherited) + independent v1 checks (inherited, linear positional rule)",
        "verifier_version": "assayer-v02",
        "workers": args.workers,
        "checks": checks,
        "all_checks_passed": checks_ok,
        "negative_controls": controls,
        "details": outcome["details"],
        "phases": progress.rows,
        "wall_seconds": round(time.perf_counter() - started, 3),
        "result": "pass" if checks_ok and controls_ok else "fail",
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"result": result["result"], "documents": outcome["details"]["population"]["documents"],
                      "failed_checks": [k for k, v in checks.items() if not v],
                      "controls": controls.get("status")}, sort_keys=True))
    return 0 if result["result"] == "pass" else 2


if __name__ == "__main__":
    raise SystemExit(main())

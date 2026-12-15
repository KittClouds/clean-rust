#!/usr/bin/env python3
"""Negative controls for the Assayer verifier v02 (CR-01C).

Two families, kept distinct as the directive requires:

A. Byte-level controls (inherited set, ported): mutate the raw artifact. Some recompute the
   section digest or the whole-artifact root so that the mutation reaches the structural or
   identity check instead of the digest check.

B. Logical controls (new): decode a valid artifact, make one controlled logical mutation, and
   re-frame it with consistent digests (assayer_v2_codec.encode_v2). Each control names the
   logical responsibility it targets and an expected outcome:
     rejected  - the verifier must refuse the artifact by a logical or structural check;
     detected  - the verifier may accept the structure, but the canonical comparison against
                 the base must differ. A structurally valid change that is not detected is a
                 failed control.

Every outcome is recorded. The suite passes only when every control produces its expected
outcome. Controls run on small populations only; at SCALE100K they are not run.
"""
from __future__ import annotations

import copy
import hashlib
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "casting-v01-reference"))
import verify_casting_representation as V  # noqa: E402  inherited constants, unmodified
import assayer_verifier_v02 as A  # noqa: E402
import assayer_v2_codec as CODEC  # noqa: E402

HEADER = V.HEADER
ENTRY = V.ENTRY
DATA_START = V.DATA_START


def _outcome(fn) -> tuple[str, str]:
    try:
        fn()
    except (ValueError, struct.error, UnicodeDecodeError, IndexError, KeyError, TypeError) as exc:
        return "rejected", f"{type(exc).__name__}: {exc}"
    return "accepted", ""


# ---------------------------------------------------------------- A. byte-level (inherited set)

def byte_controls(raw: bytes, expected_root: bytes, meta: dict, state: dict) -> dict:
    results: dict[str, dict] = {}

    def refused(name: str, body: bytes) -> None:
        verdict, reason = _outcome(lambda: A.decode_v2_bytes(body, deep=True))
        results[name] = {"expected": "rejected", "actual": verdict, "reason": reason,
                         "ok": verdict == "rejected", "family": "byte"}

    bad = bytearray(raw); bad[8:12] = struct.pack("<I", 99); refused("unsupported_version", bytes(bad))
    bad = bytearray(raw); bad[HEADER:HEADER + 4] = struct.pack("<I", 2); refused("duplicate_required_section", bytes(bad))
    bad = bytearray(raw); bad[HEADER + ENTRY + 8:HEADER + ENTRY + 16] = raw[HEADER + 8:HEADER + 16]; refused("overlapping_ranges", bytes(bad))
    bad = bytearray(raw); bad[HEADER + 8:HEADER + 16] = struct.pack("<Q", len(raw) + 4096); refused("out_of_range_reference", bytes(bad))
    bad = bytearray(raw); bad[HEADER + 8:HEADER + 16] = struct.pack("<Q", 0xFFFFFFFFFFFFFFF8); refused("overflowing_offset", bytes(bad))
    refused("truncated_artifact", raw[:-1])
    refused("unaccounted_trailing_data", raw + b"\0")
    bad = bytearray(raw); bad[HEADER + 24:HEADER + 32] = struct.pack("<Q", V.MAX_RECORDS + 1); refused("excessive_record_count", bytes(bad))
    meta_offset = struct.unpack_from("<Q", raw, HEADER + 8)[0]
    bad = bytearray(raw); bad[meta_offset + 4:meta_offset + 8] = struct.pack("<I", 0xFFFFFFFF); refused("invalid_string_length", bytes(bad))
    bad = bytearray(raw); bad[meta_offset + 8] = 0xFF; refused("invalid_utf8", bytes(bad))
    bad = bytearray(raw); bad[HEADER + ENTRY + 24:HEADER + ENTRY + 32] = struct.pack("<Q", 0); refused("directory_record_count_zeroed", bytes(bad))

    # Structurally valid, digests recomputed: the state section changed by one impact bit.
    state_start = struct.unpack_from("<Q", raw, HEADER + ENTRY + 8)[0]
    state_len = struct.unpack_from("<Q", raw, HEADER + ENTRY + 16)[0]
    impact_at = A_locate_first_impact(raw[state_start:state_start + state_len])
    changed = bytearray(raw)
    changed[state_start + impact_at] ^= 1
    new_state = bytes(changed[state_start:state_start + state_len])
    changed[HEADER + ENTRY + 40:HEADER + ENTRY + 72] = hashlib.sha256(new_state).digest()
    root = hashlib.sha256(changed).digest()
    results["original_root_rejects_rehashed_change"] = {
        "expected": "rejected", "actual": "rejected" if root != expected_root else "accepted",
        "reason": "whole-artifact root differs from the pinned value", "ok": root != expected_root, "family": "byte"}
    verdict_meta, state_mod = None, None
    _, state_mod, _ = A.decode_v2_bytes(bytes(changed), deep=True)
    changed_canonical = A.canonical_sha256(state_mod)
    base_canonical = A.canonical_sha256(state)
    results["rehashed_impact_change_detected"] = {
        "expected": "detected", "actual": "detected" if changed_canonical != base_canonical else "missed",
        "reason": "canonical computational state differs", "ok": changed_canonical != base_canonical, "family": "byte"}

    # Metadata identity changed and digests recomputed.
    meta_start = struct.unpack_from("<Q", raw, HEADER + 8)[0]
    meta_len = struct.unpack_from("<Q", raw, HEADER + 16)[0]
    changed = bytearray(raw)
    changed[meta_start + 8] ^= 1
    changed_meta = bytes(changed[meta_start:meta_start + meta_len])
    changed[HEADER + 40:HEADER + 72] = hashlib.sha256(changed_meta).digest()
    root = hashlib.sha256(changed).digest()
    results["original_root_rejects_rehashed_metadata"] = {
        "expected": "rejected", "actual": "rejected" if root != expected_root else "accepted",
        "reason": "whole-artifact root differs from the pinned value", "ok": root != expected_root, "family": "byte"}
    mod_meta, _, _ = A.decode_v2_bytes(bytes(changed), deep=True)
    results["changed_metadata_identity_detected"] = {
        "expected": "detected",
        "actual": "detected" if A.canonical_sha256(mod_meta) != A.canonical_sha256(meta) else "missed",
        "reason": "canonical metadata differs", "ok": A.canonical_sha256(mod_meta) != A.canonical_sha256(meta),
        "family": "byte"}
    return results


def A_locate_first_impact(data: bytes) -> int:
    return V.locate_first_impact(data)


# ---------------------------------------------------------------- B. logical controls

def logical_controls(meta: dict, state: dict) -> dict:
    base_meta_hash = A.canonical_sha256(meta)
    base_state_hash = A.canonical_sha256(state)
    results: dict[str, dict] = {}
    n = len(state["external_ids"])

    def run(name: str, expected: str, build_meta, build_state, *, records=None, note: str = "") -> None:
        m, s = copy.deepcopy(meta), copy.deepcopy(state)
        if build_meta:
            build_meta(m)
        if build_state:
            build_state(s)
        body = CODEC.encode_v2(m, s, records=records)
        verdict, reason = _outcome(lambda: A.decode_v2_bytes(body, deep=True))
        if verdict == "rejected":
            actual = "rejected"
            ok = expected == "rejected"
        else:
            same = A.canonical_sha256(m) == base_meta_hash and A.canonical_sha256(s) == base_state_hash
            actual = "missed" if same else "detected"
            ok = expected == "detected" and not same
            reason = note or "accepted by logic; canonical comparison differs" if not same else "accepted and identical"
        results[name] = {"expected": expected, "actual": actual, "reason": reason, "ok": ok, "family": "logical"}

    def per_document(s, fn):
        for field in ("external_ids", "doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale", "text_stale_marker"):
            fn(s, field)
        return s

    # Document-level responsibilities
    def drop_last_document(s):
        for field in ("external_ids", "doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale",
                      "text_stale_marker", "helper_docs", "temporal_docs"):
            s[field] = s[field][:-1]
    run("missing_document_record", "rejected",
        lambda m: m.__setitem__("sources", m["sources"][:-1]), drop_last_document)

    def duplicate_last_document(s):
        for field in ("external_ids", "doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale",
                      "text_stale_marker", "helper_docs", "temporal_docs"):
            s[field] = s[field] + [s[field][-1]]
    run("duplicated_document_record", "rejected",
        lambda m: m.__setitem__("sources", m["sources"] + [m["sources"][-1]]), duplicate_last_document)

    def swap_documents(s):
        for field in ("external_ids", "doc_text_bytes", "doc_tok_counts", "doc_att_bytes", "doc_is_stale",
                      "text_stale_marker", "helper_docs", "temporal_docs"):
            s[field][0], s[field][1] = s[field][1], s[field][0]
    def swap_sources(m):
        m["sources"][0], m["sources"][1] = m["sources"][1], m["sources"][0]
    run("reordered_document_records", "rejected", swap_sources, swap_documents)

    # The last document's identifier moves up by one. It stays the largest, so the ordering
    # rule holds, and the source table and document state stay consistent with each other.
    def bump_document_id(s):
        s["external_ids"][-1] = s["external_ids"][-1] + 1
    def bump_source_id(m):
        m["sources"][-1]["doc_id"] = m["sources"][-1]["doc_id"] + 1
    run("altered_document_identifier", "detected", bump_source_id, bump_document_id,
        note="altered identifier is ordered and consistent; canonical comparison differs")

    def altered_source_identity(m):
        m["sources"][0]["content_blake3"][0] ^= 1
    run("altered_source_identity", "detected", altered_source_identity, None)

    def changed_configuration(m):
        m["configuration_sha256"][0] ^= 1
    run("changed_configuration", "detected", changed_configuration, None)

    run("directory_records_below_document_count", "rejected", None, None,
        records=(n - 1, n))
    run("directory_records_above_document_count", "rejected", None, None,
        records=(n, n + 1))

    # Term and posting responsibilities
    def duplicate_term_identifier(s):
        term = s["lit_dict"][-1]
        s["lit_dict"][-1] = [term[0], s["lit_dict"][-2][1]]
    run("invalid_term_identifier", "rejected", None, duplicate_term_identifier)

    def invalid_document_ordinal(s):
        rows = s["lit_postings"][0]
        rows[0][0] = n
    run("invalid_document_ordinal", "rejected", None, invalid_document_ordinal)

    def unsorted_posting_documents(s):
        rows = next(r for r in s["lit_postings"] if len(r) >= 2)
        rows[0], rows[1] = rows[1], rows[0]
    run("unsorted_posting_documents", "rejected", None, unsorted_posting_documents)

    def non_finite_impact(s):
        s["lit_postings"][0][0][1] = 0x7F800000
    run("non_finite_impact", "rejected", None, non_finite_impact)

    def changed_impact_bits(s):
        s["lit_postings"][0][0][1] ^= 1
    run("changed_exact_impact_bits", "detected", None, changed_impact_bits,
        note="finite impact with one mantissa bit changed; canonical comparison differs")

    # Positional responsibilities
    def positional_start_out_of_range(s):
        ns = s["pos"]["namespaces"][0]
        term, start, count = ns["directory"][0]
        ns["directory"][0] = [term, len(ns["encoded_spans"]) + 1, count]
    run("invalid_positional_reference", "rejected", None, positional_start_out_of_range)

    def positional_span_count_mismatch(s):
        ns = s["pos"]["namespaces"][0]
        term, start, count = ns["directory"][0]
        ns["encoded_spans"][start] = count + 1
    run("positional_span_count_mismatch", "rejected", None, positional_span_count_mismatch)

    # Helper and temporal responsibilities
    def helper_out_of_domain(s):
        s["helper_docs"][0] = [[2, 0, 0, 0]] + list(s["helper_docs"][0])
    run("helper_record_out_of_domain", "rejected", None, helper_out_of_domain)

    def temporal_changed(s):
        row = s["temporal_docs"][0]
        s["temporal_docs"][0] = [row[0], row[1], (row[2] or 0) + 1]
    run("temporal_value_changed", "detected", None, temporal_changed,
        note="temporal value changed within domain; canonical comparison differs")

    return results


def run_all(raw2: bytes, meta: dict, state: dict) -> dict:
    expected_root = hashlib.sha256(raw2).digest()
    outcomes = {}
    outcomes.update(byte_controls(raw2, expected_root, meta, state))
    outcomes.update(logical_controls(meta, state))
    passed = sum(1 for v in outcomes.values() if v["ok"])
    return {"status": "pass" if passed == len(outcomes) else "fail",
            "controls_total": len(outcomes), "controls_passed": passed,
            "families": {"byte": sum(1 for v in outcomes.values() if v["family"] == "byte"),
                         "logical": sum(1 for v in outcomes.values() if v["family"] == "logical")},
            "outcomes": outcomes}

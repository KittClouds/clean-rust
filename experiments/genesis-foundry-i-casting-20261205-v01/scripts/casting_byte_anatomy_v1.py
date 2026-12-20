#!/usr/bin/env python3
"""Byte anatomy and logical field inventory for a GNRF v1 artifact.

Independent of the GENESIS runtime. Reads the 156-byte GNRF v1 header, checks
both section SHA-256 digests, decodes the two JSON documents strictly as UTF-8,
then walks their structure with exact byte spans (json raw_decode returns the
end offset of every value). Every token inside a span is classified without
re-interpreting it:

  key            property-name strings (followed by ':')
  string         other string literals
  number         numeric literals (integers and decimals)
  literal        true / false / null
  structural     '[', ']', '{', '}', ':', ','  (JSON syntax)
  whitespace     any other byte (expected zero for compact serde output)

Breakdown depth: top-level fields; dict-valued fields recurse into members; a
list of objects is aggregated per member name across its elements (so repeated
property names are counted per member, not per element).

Usage: casting_byte_anatomy_v1.py <artifact.gnr> <out.json>
"""

import hashlib
import json
import re
import struct
import sys
from pathlib import Path

HEADER_BYTES = 156
WS = " \t\r\n"
DECODER = json.JSONDecoder()
TOKEN_RE = re.compile(
    r'(?P<key>"(?:[^"\\]|\\.)*"(?=\s*:))'
    r'|(?P<string>"(?:[^"\\]|\\.)*")'
    r'|(?P<number>-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)'
    r'|(?P<literal>true|false|null)'
    r'|(?P<structural>[\[\]{}:,])'
)
CLASSES = ("key", "string", "number", "literal", "structural")


def utf8_len(text: str) -> int:
    return len(text) if text.isascii() else len(text.encode("utf-8"))


def empty_classes() -> dict:
    return {name: [0, 0] for name in CLASSES}


def add_span(totals: dict, span: str) -> None:
    """Accumulate token classes of span into totals (name -> [tokens, bytes])."""
    covered = 0
    for match in TOKEN_RE.finditer(span):
        token = match.group(0)
        length = utf8_len(token)
        totals[match.lastgroup][0] += 1
        totals[match.lastgroup][1] += length
        covered += length
    totals.setdefault("whitespace", [0, 0])
    totals["whitespace"][1] += utf8_len(span) - covered


def totals_to_json(totals: dict) -> dict:
    out = {}
    for name in CLASSES:
        tokens, size = totals[name]
        out[name] = {"tokens": tokens, "bytes": size}
    out["whitespace"] = {"bytes": totals.get("whitespace", [0, 0])[1]}
    return out


def skip_ws(text: str, i: int) -> int:
    while text[i] in WS:
        i += 1
    return i


def iter_object(text: str, i: int):
    """Members of the object starting at text[i] == '{'.

    Returns (members, end) where members is a list of
    (key, key_start, key_end, value_start, value_end, value).
    """
    if text[i] != "{":
        raise ValueError("expected object")
    i = skip_ws(text, i + 1)
    members = []
    if text[i] == "}":
        return members, i + 1
    while True:
        i = skip_ws(text, i)
        key, key_end = DECODER.raw_decode(text, i)
        key_start = i
        i = skip_ws(text, key_end)
        if text[i] != ":":
            raise ValueError("expected ':' after member name")
        i = skip_ws(text, i + 1)
        value_start = i
        value, value_end = DECODER.raw_decode(text, i)
        members.append((key, key_start, key_end, value_start, value_end, value))
        i = skip_ws(text, value_end)
        if text[i] == ",":
            i += 1
            continue
        if text[i] == "}":
            return members, i + 1
        raise ValueError("malformed object")


def iter_array(text: str, i: int):
    """Elements of the array starting at text[i] == '['.

    Returns (elements, end) where elements is a list of (start, end, value).
    """
    if text[i] != "[":
        raise ValueError("expected array")
    i = skip_ws(text, i + 1)
    elements = []
    if text[i] == "]":
        return elements, i + 1
    while True:
        i = skip_ws(text, i)
        value, value_end = DECODER.raw_decode(text, i)
        elements.append((i, value_end, value))
        i = skip_ws(text, value_end)
        if text[i] == ",":
            i += 1
            continue
        if text[i] == "]":
            return elements, i + 1
        raise ValueError("malformed array")


def shape_of(value) -> dict:
    if isinstance(value, list):
        shape = {"kind": "array", "cardinality": len(value),
                 "element_types": sorted({type(item).__name__ for item in value[:1000]})}
        if value and isinstance(value[0], dict):
            shape["element_member_names"] = sorted(value[0].keys())
        elif value and isinstance(value[0], list):
            shape["element_arity_first"] = len(value[0])
        return shape
    if isinstance(value, dict):
        return {"kind": "object", "members": len(value), "member_names": sorted(value.keys())}
    return {"kind": type(value).__name__, "scalar_value": value}


def node(text: str, start: int, end: int, value, depth: int) -> dict:
    totals = empty_classes()
    span = text[start:end]
    add_span(totals, span)
    entry = {"bytes": utf8_len(span), "classes": totals_to_json(totals), "shape": shape_of(value)}
    if depth <= 0:
        return entry
    if isinstance(value, dict):
        members, _ = iter_object(text, start)
        entry["members"] = {
            key: node(text, vs, ve, val, depth - 1)
            for key, _ks, _ke, vs, ve, val in members
        }
    elif isinstance(value, list) and value and isinstance(value[0], dict):
        elements, _ = iter_array(text, start)
        agg = {}
        element_overhead = 0
        for es, ee, ev in elements:
            members, _ = iter_object(text, es)
            member_value_bytes = 0
            for key, ks, ke, vs, ve, _val in members:
                slot = agg.setdefault(key, {"key_bytes": 0, "value_bytes": 0,
                                            "classes": empty_classes(), "count": 0})
                slot["key_bytes"] += utf8_len(text[ks:ke])
                slot["value_bytes"] += utf8_len(text[vs:ve])
                slot["count"] += 1
                add_span(slot["classes"], text[vs:ve])
                member_value_bytes += utf8_len(text[vs:ve])
        entry["element_member_aggregate"] = {
            key: {
                "occurrences": slot["count"],
                "key_bytes": slot["key_bytes"],
                "value_bytes": slot["value_bytes"],
                "value_classes": totals_to_json(slot["classes"]),
            }
            for key, slot in sorted(agg.items())
        }
    return entry


def analyse_section(name: str, document: bytes) -> dict:
    text = document.decode("utf-8", errors="strict")
    if not text.startswith("{"):
        raise ValueError(f"{name}: not a JSON object")
    members, end = iter_object(text, 0)
    if end != len(text):
        raise ValueError(f"{name}: trailing data after top-level object")
    fields = {}
    member_bytes = 0
    for key, _ks, _ke, vs, ve, value in members:
        fields[key] = node(text, vs, ve, value, depth=3)
        member_bytes += utf8_len(text[vs:ve])
        del value
    return {
        "section": name,
        "bytes": len(document),
        "top_level_member_value_bytes": member_bytes,
        "enclosing_object_bytes": len(document) - member_bytes,
        "non_ascii_document": not document.isascii(),
        "fields": fields,
    }


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    artifact = Path(sys.argv[1])
    out = Path(sys.argv[2])
    raw = artifact.read_bytes()
    if raw[:8] != b"GNRF0001":
        raise ValueError("not a GNRF v1 artifact")
    _version, metadata_len, state_len = struct.unpack_from("<IQQ", raw, 8)
    metadata_end = HEADER_BYTES + metadata_len
    state_end = metadata_end + state_len
    if state_end != len(raw):
        raise ValueError("GNRF v1 section lengths do not reconcile to file length")
    metadata_bytes = raw[HEADER_BYTES:metadata_end]
    state_bytes = raw[metadata_end:state_end]
    if hashlib.sha256(metadata_bytes).digest() != raw[28:60]:
        raise ValueError("metadata SHA-256 does not match header")
    if hashlib.sha256(state_bytes).digest() != raw[92:124]:
        raise ValueError("query-state SHA-256 does not match header")
    receipt = {
        "schema": "genesis.foundry.casting.byte-anatomy/v1",
        "artifact": artifact.name,
        "artifact_bytes": len(raw),
        "artifact_sha256": hashlib.sha256(raw).hexdigest(),
        "header_bytes": HEADER_BYTES,
        "metadata_bytes": len(metadata_bytes),
        "query_state_bytes": len(state_bytes),
        "reconciliation_exact": HEADER_BYTES + len(metadata_bytes) + len(state_bytes) == len(raw),
        "metadata": analyse_section("metadata", metadata_bytes),
        "query_state": analyse_section("query_state", state_bytes),
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"artifact_bytes": len(raw), "metadata_bytes": len(metadata_bytes),
                      "query_state_bytes": len(state_bytes),
                      "reconciliation_exact": receipt["reconciliation_exact"]}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

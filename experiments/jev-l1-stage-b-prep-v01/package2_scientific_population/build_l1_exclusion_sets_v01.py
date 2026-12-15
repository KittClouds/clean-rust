"""JEV-L1 Stage B Package 2: Target-free 5-field freshness exclusion set builder (PREPARED ONLY).

DO NOT EXECUTE UNTIL STAGE B ADMISSION IS GRANTED.
Extends the sealed R3 exclusion domain-hash payload (`e206a995...`, covering R3 training, E1 + E1 denylist,
P-R2, Q, Q-R1, Q-R2, and R3 calibration panel) with the 5 domain-hashed identity fields from the
target-free `r3-panel-inference-manifest.jsonl` (`debe6ac5...`), using the exact allowlisted bytewise
JSON field parser from `build_r3_v03_exclusion_sets_v02.py`. Never opens `r3-panel-targets-v01.jsonl`
or `r3-panel-views.jsonl`, and never emits raw historical IDs.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path
from typing import Any


R3_RUN = Path(r"D:\codex-runs\jev-information-density-v08q-r3-selectivity-v03")
R3_BASE_EXCLUSIONS = R3_RUN / "identity-exclusions-v02/field-exclusion-domain-hashes.json"
R3_PANEL_INFERENCE_MANIFEST = R3_RUN / "panel-v03/r3-panel-inference-manifest.jsonl"

EXPECTED_BASE_EXCLUSIONS_SHA256 = "e206a995582cd47a50f5b6c6411f8660fafd985ab80a1620f4db4caed0066ac3"
EXPECTED_R3_INFERENCE_MANIFEST_SHA256 = "debe6ac5367315990d8a8751728ec9498d0a6b7c37a7ef718744e1d4d986bd54"

FIELDS = ("world_id", "root_id", "episode_id", "full_rendered_input_hash", "selector_input_hash")
IDENTITY_FIELDS = set(FIELDS)


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def domain_digest(field: str, value: str) -> str:
    return sha_bytes(f"jev-v08q-exclusion-v01:{field}:{value}".encode("utf-8"))


def _read_string(raw: bytes, start: int) -> tuple[str, int]:
    if raw[start] != 0x22:
        raise ValueError("expected JSON string")
    escaped = False
    end = start + 1
    while end < len(raw):
        b = raw[end]
        if escaped:
            escaped = False
        elif b == 0x5C:
            escaped = True
        elif b == 0x22:
            return json.loads(raw[start : end + 1]), end + 1
        end += 1
    raise ValueError("unterminated JSON string")


def _skip_value(raw: bytes, start: int) -> int:
    if raw[start] == 0x22:
        return _read_string(raw, start)[1]
    if raw[start] in (0x7B, 0x5B):
        stack = [raw[start]]
        cursor = start + 1
        in_str = escaped = False
        while cursor < len(raw) and stack:
            b = raw[cursor]
            if in_str:
                if escaped:
                    escaped = False
                elif b == 0x5C:
                    escaped = True
                elif b == 0x22:
                    in_str = False
            elif b == 0x22:
                in_str = True
            elif b in (0x7B, 0x5B):
                stack.append(b)
            elif b in (0x7D, 0x5D):
                opened = stack.pop()
                if (opened, b) not in ((0x7B, 0x7D), (0x5B, 0x5D)):
                    raise ValueError("mismatched JSON container")
            cursor += 1
        if stack or in_str:
            raise ValueError("unterminated JSON container")
        return cursor
    cursor = start
    while cursor < len(raw) and raw[cursor] not in b",}:] \t\r\n":
        cursor += 1
    if cursor == start:
        raise ValueError("empty JSON primitive")
    return cursor


def allowlisted_string_fields(raw: bytes, wanted: set[str]) -> dict[str, str]:
    """Parse ONLY allowlisted top-level string fields; skip all other values bytewise."""
    result: dict[str, str] = {}
    cursor = 0
    while cursor < len(raw) and raw[cursor] in b" \t\r\n":
        cursor += 1
    if cursor >= len(raw) or raw[cursor] != 0x7B:
        raise ValueError("row is not a JSON object")
    cursor += 1
    while True:
        while cursor < len(raw) and raw[cursor] in b" \t\r\n,":
            cursor += 1
        if cursor >= len(raw):
            raise ValueError("unterminated JSON object")
        if raw[cursor] == 0x7D:
            break
        key, cursor = _read_string(raw, cursor)
        while cursor < len(raw) and raw[cursor] in b" \t\r\n":
            cursor += 1
        if cursor >= len(raw) or raw[cursor] != 0x3A:
            raise ValueError("expected ':' after key")
        cursor += 1
        while cursor < len(raw) and raw[cursor] in b" \t\r\n":
            cursor += 1
        if key in wanted:
            val, cursor = _read_string(raw, cursor)
            result[key] = val
        else:
            cursor = _skip_value(raw, cursor)
    return result


def build(output_dir: Path) -> None:
    if output_dir.exists():
        raise RuntimeError(f"Refusing to overwrite create-only directory: {output_dir}")
    if not R3_BASE_EXCLUSIONS.is_file() or not R3_PANEL_INFERENCE_MANIFEST.is_file():
        raise RuntimeError("FRESHNESS_NOT_EVALUABLE: required exclusion authority file missing")

    base_sha = sha_file(R3_BASE_EXCLUSIONS)
    if base_sha != EXPECTED_BASE_EXCLUSIONS_SHA256:
        raise RuntimeError(f"FRESHNESS_NOT_EVALUABLE: base exclusion hash mismatch {base_sha}")
    inf_sha = sha_file(R3_PANEL_INFERENCE_MANIFEST)
    if inf_sha != EXPECTED_R3_INFERENCE_MANIFEST_SHA256:
        raise RuntimeError(f"FRESHNESS_NOT_EVALUABLE: R3 inference manifest hash mismatch {inf_sha}")

    base = json.loads(R3_BASE_EXCLUSIONS.read_text(encoding="utf-8"))
    if base.get("schema") != "jev-v08q-r3-field-exclusion-domain-hash-sets-v02":
        raise RuntimeError("FRESHNESS_NOT_EVALUABLE: unexpected base exclusion schema")

    merged: dict[str, set[str]] = {f: set(base["fields"][f]) for f in FIELDS}
    r3_panel_added: dict[str, set[str]] = {f: set() for f in FIELDS}
    row_count = 0

    with R3_PANEL_INFERENCE_MANIFEST.open("rb") as stream:
        for line in stream:
            if not line.strip():
                continue
            parsed = allowlisted_string_fields(line, IDENTITY_FIELDS)
            if set(parsed.keys()) != IDENTITY_FIELDS:
                raise RuntimeError("FRESHNESS_NOT_EVALUABLE: missing identity field in R3 inference manifest")
            for f in FIELDS:
                d = domain_digest(f, parsed[f])
                r3_panel_added[f].add(d)
                merged[f].add(d)
            row_count += 1

    if row_count != 4000:
        raise RuntimeError(f"FRESHNESS_NOT_EVALUABLE: expected 4000 R3 manifest rows, saw {row_count}")

    output_dir.mkdir(parents=True, exist_ok=False)
    payload_path = output_dir / "l1-field-exclusion-domain-hashes-v01.json"
    receipt_path = output_dir / "l1-exclusion-receipt-v01.json"

    payload = {
        "schema": "jev-l1-field-exclusion-domain-hash-sets-v01",
        "fields": {f: sorted(merged[f]) for f in FIELDS},
        "e1_neighborhood_hashes": sorted(set(base["e1_neighborhood_hashes"])),
    }
    payload_bytes = (json.dumps(payload, separators=(",", ":"), sort_keys=True) + "\n").encode("utf-8")
    payload_path.write_bytes(payload_bytes)
    payload_sha = sha_bytes(payload_bytes)

    receipt = {
        "schema": "jev-l1-exclusion-receipt-v01",
        "status": "L1_V01_IDENTITY_EXCLUSIONS_SEALED",
        "base_r3_exclusions_path": str(R3_BASE_EXCLUSIONS),
        "base_r3_exclusions_sha256": base_sha,
        "r3_panel_inference_manifest_path": str(R3_PANEL_INFERENCE_MANIFEST),
        "r3_panel_inference_manifest_sha256": inf_sha,
        "r3_panel_rows_scanned": row_count,
        "r3_panel_targets_opened": False,
        "raw_historical_ids_emitted": False,
        "r3_panel_unique_digests": {f: len(r3_panel_added[f]) for f in FIELDS},
        "merged_field_counts": {f: len(merged[f]) for f in FIELDS},
        "e1_neighborhood_denylist_count": len(payload["e1_neighborhood_hashes"]),
        "payload_path": str(payload_path),
        "payload_sha256": payload_sha,
    }
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] != "--authorized-output-dir":
        raise SystemExit(
            "PREPARED ONLY — requires explicit Stage B admission.\n"
            "Usage: build_l1_exclusion_sets_v01.py --authorized-output-dir <create-only-dir>"
        )
    build(Path(sys.argv[2]))

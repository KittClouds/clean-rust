"""Verify every path declared by the immutable GF-06 source manifest."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
GF06 = HERE.parent / "abyss-our-space-gf-06-v01"
MANIFEST = GF06 / "SOURCE-MANIFEST-GF06-V01.json"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    manifest_bytes = MANIFEST.read_bytes()
    manifest = json.loads(manifest_bytes)
    rows = []
    for entry in manifest["files"]:
        path = (GF06 / entry["path"]).resolve()
        if GF06.resolve() not in path.parents:
            rows.append({"path": entry["path"], "status": "PATH_ESCAPE"})
            continue
        if not path.is_file():
            rows.append({"path": entry["path"], "status": "MISSING"})
            continue
        size = path.stat().st_size
        digest = sha256(path)
        expected_size = entry.get("bytes", entry.get("size"))
        expected_digest = entry.get("sha256")
        rows.append({
            "path": entry["path"],
            "bytes": size,
            "expected_bytes": expected_size,
            "sha256": digest,
            "expected_sha256": expected_digest,
            "match": size == expected_size and digest == expected_digest,
        })
    checked = sum(row.get("match") is True for row in rows)
    missing = [row for row in rows if row.get("status")]
    mismatches = [row for row in rows if row.get("match") is False]
    receipt = {
        "schema": "gf07.predecessor-manifest-verification.v1",
        "campaign": "abyss-our-space-gf-07-v01",
        "predecessor": "abyss-our-space-gf-06-v01",
        "manifest_path": str(MANIFEST),
        "manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
        "declared_entries": len(manifest["files"]),
        "checked_exact": checked,
        "missing_or_unsafe": missing,
        "mismatches": mismatches,
        "declared_total_bytes": sum(row.get("expected_bytes") or 0 for row in rows),
        "verified_total_bytes": sum(row.get("bytes") or 0 for row in rows if row.get("match") is True),
        "status": "PASS" if checked == len(rows) and not missing and not mismatches else "FAIL",
        "entries": rows,
    }
    output = HERE / "results" / "GF07-GF06-SOURCE-MANIFEST-VERIFICATION-V01.json"
    output.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: value for key, value in receipt.items() if key != "entries"}, indent=2))
    if receipt["status"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()

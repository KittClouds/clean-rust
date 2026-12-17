#!/usr/bin/env python3
"""Build a deterministic SHA-256 inventory for the complete GF-06 workspace."""
from __future__ import annotations

import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
MANIFEST = "SOURCE-MANIFEST-GF06-V01.json"
READBACK = "LIBRARY/ORRAENIX-READBACK-GF06-V01.json"


def digest(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def main() -> None:
    entries = []
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        if rel in (MANIFEST, READBACK) or any(part in ("target", ".git") for part in path.parts):
            continue
        entries.append({"path": rel, "bytes": path.stat().st_size, "sha256": digest(path)})

    report = {
        "schema": "gf06.source-manifest.v1",
        "campaign": "abyss-our-space-gf-06-v01",
        "authority": "ORRÆNIX Workbench R02",
        "scientific_qualification": "HOLD",
        "authorization_attachment_sha256": "ef7a726e4b30ef208c5f322edf3320cb4848540d82dd8ff0d737aee0bd8322ba",
        "inventory_rule": "SHA-256 every regular file under this workspace; sorted by relative POSIX path; stream in 1 MiB blocks",
        "excluded_to_avoid_self_reference": [MANIFEST, READBACK],
        "file_count": len(entries),
        "total_bytes": sum(item["bytes"] for item in entries),
        "files": entries,
    }
    out = ROOT / MANIFEST
    out.write_text(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"manifest": MANIFEST, "file_count": len(entries), "total_bytes": report["total_bytes"],
                      "manifest_bytes": out.stat().st_size, "sha256": digest(out)}))


if __name__ == "__main__":
    main()

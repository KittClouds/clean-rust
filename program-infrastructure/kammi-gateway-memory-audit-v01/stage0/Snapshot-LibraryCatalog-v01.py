from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("receipt", type=Path)
    args = parser.parse_args()
    if args.destination.exists():
        raise SystemExit("destination already exists; refusing to overwrite")

    source_uri = f"file:{args.source.resolve().as_posix()}?mode=ro"
    source = sqlite3.connect(source_uri, uri=True)
    destination = sqlite3.connect(args.destination)
    try:
        source.backup(destination)
        integrity = destination.execute("PRAGMA integrity_check").fetchone()[0]
        page_count = destination.execute("PRAGMA page_count").fetchone()[0]
        page_size = destination.execute("PRAGMA page_size").fetchone()[0]
    finally:
        destination.close()
        source.close()
    if integrity != "ok":
        raise SystemExit(f"SQLite integrity check failed: {integrity}")

    digest = hashlib.sha256()
    with args.destination.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    record = {
        "schema": "kammi-gateway-memory-stage0-catalog-snapshot/v1",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "source_path": str(args.source.resolve()),
        "snapshot_path": str(args.destination.resolve()),
        "snapshot_sha256": digest.hexdigest(),
        "snapshot_bytes": args.destination.stat().st_size,
        "sqlite_page_count": page_count,
        "sqlite_page_size": page_size,
        "integrity_check": integrity,
        "source_open_mode": "read-only SQLite online backup",
    }
    args.receipt.parent.mkdir(parents=True, exist_ok=True)
    args.receipt.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: record[key] for key in (
        "snapshot_sha256", "snapshot_bytes", "sqlite_page_count",
        "sqlite_page_size", "integrity_check", "source_open_mode",
    )}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

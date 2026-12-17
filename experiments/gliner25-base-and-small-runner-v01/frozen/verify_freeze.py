"""Verify 100% SHA-256 integrity of every file in frozen/FREEZE-MANIFEST.json."""
import hashlib
import json
import sys
from pathlib import Path

MANIFEST = Path(__file__).parent / "FREEZE-MANIFEST.json"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def check_entries(entries: list[dict], checked: set[str]) -> tuple[int, int]:
    ok = 0
    fail = 0
    for e in entries:
        p = Path(e["path"])
        key = str(p).lower()
        if key in checked:
            continue
        checked.add(key)
        if not p.exists():
            print(f"MISSING: {p}")
            fail += 1
            continue
        sz = p.stat().st_size
        sha = sha256_file(p)
        if sz != e["bytes"] or sha != e["sha256"]:
            print(f"MISMATCH: {p} (got {sz} B / {sha}, expected {e['bytes']} B / {e['sha256']})")
            fail += 1
        else:
            ok += 1
    return ok, fail


def main():
    m = json.loads(MANIFEST.read_text(encoding="utf-8"))
    checked: set[str] = set()
    total_ok = 0
    total_fail = 0

    for group in [
        [m["frozen_binary"]],
        m["runner_source_files"],
    ]:
        ok, fail = check_entries(group, checked)
        total_ok += ok
        total_fail += fail

    for c in m["candidates"]:
        for group in (c["source_checkpoint_files"], c["onnx_bundle_files"]):
            ok, fail = check_entries(group, checked)
            total_ok += ok
            total_fail += fail

    print(f"Freeze integrity check: {total_ok} unique files VERIFIED, {total_fail} FAILED.")
    if total_fail > 0:
        sys.exit(1)


if __name__ == "__main__":
    main()

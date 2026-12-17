from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results/TERMINAL-ARTIFACT-SHA256-MANIFEST-V01.json"


def main() -> None:
    if OUT.exists():
        raise SystemExit("refusing to overwrite frozen terminal artifact manifest")
    rows = []
    paths = sorted(
        (p for p in ROOT.rglob("*") if p.is_file() and p != OUT and "__pycache__" not in p.parts),
        key=lambda p: p.relative_to(ROOT).as_posix(),
    )
    for path in paths:
        raw = path.read_bytes()
        rows.append({
            "path": path.relative_to(ROOT).as_posix(),
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
        })
    manifest = {
        "schema": "CHIASMA-BCI01-TERMINAL-ARTIFACT-SHA256-MANIFEST-V01",
        "campaign": "abyss-chiasma-bci-01-first-incarnation-v01",
        "attempt": "bci01-first-incarnation-terminal-a001",
        "scope": "All local workspace files present at the Stage F scientific packet freeze. The manifest excludes its own bytes and out-of-workspace Cargo target artifacts. It does not imply ORRÆNIX binary custody.",
        "artifact_count": len(rows),
        "stage_a_manifest_sha256": hashlib.sha256((ROOT / "results/ARTIFACT-SHA256-MANIFEST-V01.json").read_bytes()).hexdigest(),
        "stage_b_source_manifest_sha256": hashlib.sha256((ROOT / "results/STAGE-B-SOURCE-MANIFEST-V01.json").read_bytes()).hexdigest(),
        "artifacts": rows,
    }
    raw = (json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")
    with OUT.open("xb") as stream:
        stream.write(raw)
    print(json.dumps({
        "artifact_count": len(rows),
        "manifest_bytes": len(raw),
        "manifest_sha256": hashlib.sha256(raw).hexdigest(),
    }, indent=2))


if __name__ == "__main__":
    main()

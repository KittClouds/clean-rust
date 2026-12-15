#!/usr/bin/env python3
"""Pre-terminal freeze for GR-03: hashes all GR-03 sources, contracts, tests, scripts,
and frozen GR-00/GR-01 dependencies, writes manifests/terminal/GR03-SOURCE-MANIFEST.sha256,
and only AFTER hashing draws fresh cryptographic seeds into GR03-TERMINAL-FREEZE.json.
Refuses to overwrite an existing freeze file.
"""

import datetime
import hashlib
import json
import secrets
import sys
from pathlib import Path


CAMPAIGN_DIR = Path(__file__).resolve().parent.parent
EXPERIMENTS_DIR = CAMPAIGN_DIR.parent
TERM_MANIFEST_DIR = CAMPAIGN_DIR / "manifests" / "terminal"
SOURCE_MANIFEST = TERM_MANIFEST_DIR / "GR03-SOURCE-MANIFEST.sha256"
FREEZE_JSON = TERM_MANIFEST_DIR / "GR03-TERMINAL-FREEZE.json"
RELEASE_BIN = CAMPAIGN_DIR / "grimoire-induction" / "target" / "release" / "gr03.exe"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def collect_frozen_files():
    files = []
    # 1. GR-03 contracts & amendments
    files.extend(sorted(CAMPAIGN_DIR.glob("GR03-*.md")))
    # 2. GR-03 crate manifest, lockfile, source, tests
    crate = CAMPAIGN_DIR / "grimoire-induction"
    files.append(crate / "Cargo.toml")
    files.append(crate / "Cargo.lock")
    files.extend(sorted((crate / "src").rglob("*.rs")))
    files.extend(sorted((crate / "tests").rglob("*.rs")))
    # 3. GR-03 scripts (excluding terminal freeze outputs)
    files.extend(sorted((CAMPAIGN_DIR / "scripts").glob("*.py")))
    # 4. Frozen dependencies (GR-00 K0, GR-01 bridge & registry)
    k0_dir = EXPERIMENTS_DIR / "grimoire-gr00-sisa-kernel-v01" / "workspace" / "crates" / "grimoire-k0"
    files.append(k0_dir / "Cargo.toml")
    files.extend(sorted((k0_dir / "src").rglob("*.rs")))
    gr01_dir = EXPERIMENTS_DIR / "grimoire-gr01-construction-bridge-v01"
    files.append(gr01_dir / "GR01-CONSTRUCTION-REGISTRY.json")
    files.append(gr01_dir / "grimoire-construction" / "Cargo.toml")
    files.extend(sorted((gr01_dir / "grimoire-construction" / "src").rglob("*.rs")))
    return files


def main():
    if FREEZE_JSON.exists():
        print(f"ERROR: freeze already exists at {FREEZE_JSON}; refusing to redraw seeds.", file=sys.stderr)
        sys.exit(1)
    if not RELEASE_BIN.exists():
        print(f"ERROR: release binary missing at {RELEASE_BIN}; build before freezing.", file=sys.stderr)
        sys.exit(1)

    TERM_MANIFEST_DIR.mkdir(parents=True, exist_ok=True)
    frozen = collect_frozen_files()
    lines = []
    for p in frozen:
        rel = p.resolve().relative_to(EXPERIMENTS_DIR.resolve()).as_posix()
        lines.append(f"{sha256_file(p)}  {p.stat().st_size:8d}  {rel}")

    SOURCE_MANIFEST.write_text("\n".join(lines) + "\n", encoding="utf-8")
    manifest_sha = sha256_file(SOURCE_MANIFEST)
    bin_sha = sha256_file(RELEASE_BIN)

    # Fresh seeds drawn AFTER source, dependencies, checker, scorer, baselines and binary are hashed.
    terminal_seed = secrets.randbits(64)
    p2_seed = secrets.randbits(64)

    freeze_record = {
        "campaign": "grimoire-gr03-construction-inducer-v01",
        "freeze_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "manifest": "manifests/terminal/GR03-SOURCE-MANIFEST.sha256",
        "manifest_sha256": manifest_sha,
        "frozen_file_count": len(lines),
        "release_binary": "grimoire-induction/target/release/gr03.exe",
        "release_binary_sha256": bin_sha,
        "terminal_seed": terminal_seed,
        "p2_seed": p2_seed,
        "seed_source": "python secrets.randbits(64) drawn post-freeze",
        "status": "FROZEN_FOR_TERMINAL_A001",
    }
    FREEZE_JSON.write_text(json.dumps(freeze_record, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(freeze_record, indent=2))


if __name__ == "__main__":
    main()

"""GR-02 terminal freeze.

Usage: python -I scripts/freeze.py <freeze_dir>

Hashes every file that the terminal run depends on into one manifest, then draws the terminal seed
from the operating system's CSPRNG. The seed is drawn after the manifest is written, so no earlier
run could have depended on it. Writes:
  <freeze_dir>/GR02-SOURCE-MANIFEST.sha256   one line per frozen file
  <freeze_dir>/GR02-TERMINAL-FREEZE.json     manifest digest, dependency pins, seed and time
"""

import datetime
import hashlib
import json
import secrets
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
CRATE = HERE.parent  # grimoire-correspondence
EXPERIMENT = CRATE.parent  # gr02 experiment folder
EXPERIMENTS = EXPERIMENT.parent  # experiments folder


def frozen_files():
    files = []
    files += [CRATE / "Cargo.toml", CRATE / "Cargo.lock"]
    files += sorted((CRATE / "src").glob("*.rs"))
    files += sorted((CRATE / "tests").glob("*.rs"))
    files += sorted((CRATE / "examples").glob("*.rs"))
    files += [HERE / "defect_inject.py", HERE / "freeze.py"]
    for name in [
        "GR02-EXPERIMENTAL-CONTRACT.md",
        "GR02-LEXICAL-PUBLICATION-CONTRACT.md",
        "GR02-OBSERVATION-CONTRACT.md",
        "GR02-ARCHITECTURE.md",
        "GR02-ACQUISITION-CALCULUS.md",
    ]:
        files.append(EXPERIMENT / name)
    gr00 = EXPERIMENTS / "grimoire-gr00-sisa-kernel-v01" / "workspace" / "crates" / "grimoire-k0"
    files += [gr00 / "Cargo.toml"] + sorted((gr00 / "src").glob("*.rs"))
    gr01 = EXPERIMENTS / "grimoire-gr01-construction-bridge-v01"
    files += [gr01 / "grimoire-construction" / "Cargo.toml"]
    files += sorted((gr01 / "grimoire-construction" / "src").glob("*.rs"))
    files.append(gr01 / "GR01-CONSTRUCTION-REGISTRY.json")
    return [f for f in files if f.is_file()]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    freeze_dir = Path(sys.argv[1]).resolve()
    freeze_dir.mkdir(parents=True, exist_ok=True)
    files = frozen_files()
    lines = []
    for f in files:
        rel = f.relative_to(EXPERIMENTS).as_posix()
        lines.append(f"{sha256(f)}  {rel}")
    manifest_text = "\n".join(lines) + "\n"
    manifest_path = freeze_dir / "GR02-SOURCE-MANIFEST.sha256"
    manifest_path.write_text(manifest_text, encoding="utf-8", newline="\n")
    manifest_digest = hashlib.sha256(manifest_text.encode("utf-8")).hexdigest()

    # Drawn only now, after the manifest exists. OS randomness, 64 bits.
    seed = secrets.randbits(64)
    record = {
        "freeze_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "manifest": manifest_path.name,
        "manifest_sha256": manifest_digest,
        "files": len(files),
        "terminal_seed": seed,
        "seed_source": "secrets.randbits(64) (operating system CSPRNG), drawn after the manifest was written",
        "python": sys.version.split()[0],
    }
    (freeze_dir / "GR02-TERMINAL-FREEZE.json").write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(record, indent=2))


if __name__ == "__main__":
    main()

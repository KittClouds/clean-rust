"""Checks every packaged file against MANIFEST.sha256.

    python -I -B verify_checkpoint.py
"""
import hashlib
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent
# Directories that building and reproducing create.
GENERATED = {"reproduction", "target", "__pycache__"}


def main():
    listed = {}
    for line in (ROOT / "MANIFEST.sha256").read_text(encoding="utf-8").splitlines():
        digest, path = line.split("  ", 1)
        listed[path] = digest
    changed = [p for p, d in listed.items()
               if not (ROOT / p).is_file() or hashlib.sha256((ROOT / p).read_bytes()).hexdigest() != d]
    present = {f.relative_to(ROOT).as_posix() for f in ROOT.rglob("*")
               if f.is_file() and not GENERATED & set(f.relative_to(ROOT).parts[:-1])}
    # Vendored crates may legitimately contain directories with generated-looking names.
    present -= {"MANIFEST.sha256"}
    extra = sorted(p for p in present - set(listed) if not p.startswith("vendor/"))
    for p in changed:
        print("CHANGED OR MISSING", p)
    for p in extra:
        print("NOT IN MANIFEST", p)
    print(f"{len(listed)} files listed, {len(changed)} changed or missing, {len(extra)} extra")
    return 1 if changed or extra else 0


if __name__ == "__main__":
    sys.exit(main())

"""Check the complete frozen public source tree for the Stage 5 runner."""

from hashlib import file_digest
import os
from pathlib import Path
import re
import stat
import sys


DIGEST = re.compile(r"[0-9a-f]{64}")
COMPONENT = re.compile(r"[A-Za-z0-9_.()+@-]+")
DEVICES = {"AUX", "CON", "NUL", "PRN", *(f"{prefix}{n}" for prefix in ("COM", "LPT") for n in range(1, 10))}


def path_components(relative):
    parts = relative.split("/")
    if any(
        not COMPONENT.fullmatch(part) or part.endswith(".")
        or part.partition(".")[0].upper() in DEVICES
        for part in parts
    ):
        raise ValueError("UNSAFE_SOURCE_PATH")
    return parts


def parse_manifest(path):
    entries, casefolded = {}, set()
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            digest, count, relative = line.rstrip("\n").split("\t")
            path_components(relative)
            if not DIGEST.fullmatch(digest) or not count.isascii() or not count.isdecimal():
                raise ValueError("INVALID_SOURCE_MANIFEST_ENTRY")
            if relative.casefold() in casefolded:
                raise ValueError("DUPLICATE_SOURCE_MANIFEST_PATH")
            casefolded.add(relative.casefold())
            entries[relative] = (int(count), digest)
    if not entries:
        raise ValueError("EMPTY_SOURCE_MANIFEST")
    return entries


def _walk(root, prefix=""):
    with os.scandir(root) as entries:
        for entry in entries:
            name = prefix + entry.name
            # Windows DirEntry.stat can omit st_nlink; lstat reads the real link count.
            info = os.lstat(entry.path)
            if getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
                raise ValueError("SOURCE_REPARSE_POINT")
            if stat.S_ISDIR(info.st_mode):
                yield from _walk(entry.path, name + "/")
            elif stat.S_ISREG(info.st_mode) and info.st_nlink == 1:
                yield name, entry.path, info.st_size
            else:
                raise ValueError("NON_REGULAR_SOURCE_FILE")


def verify(manifest, checkout):
    expected = parse_manifest(manifest)
    missing = set(expected)
    for name, file_path, count in _walk(checkout):
        if name not in missing or count != expected[name][0]:
            raise ValueError("SOURCE_INVENTORY_MISMATCH")
        with open(file_path, "rb") as stream:
            if file_digest(stream, "sha256").hexdigest() != expected[name][1]:
                raise ValueError("SOURCE_CONTENT_MISMATCH")
        missing.remove(name)
    if missing:
        raise ValueError("SOURCE_MANIFEST_INCOMPLETE")
    return len(expected)


if __name__ == "__main__":
    try:
        count = verify(Path(sys.argv[1]), Path(sys.argv[2]))
    except (IndexError, ValueError, OSError):
        print("SOURCE_MANIFEST_MISMATCH", file=sys.stderr)
        sys.exit(1)
    print(f"VERIFIED {count} FILES")

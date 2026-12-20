"""Compares deterministic scientific fields of regenerated control results with the reference results.

    python -I -B compare_reference.py <reference-dir> <regenerated-dir>

Timing fields (any key containing 'elapsed' or 'seconds') are excluded, as the handoff README requires.
Reports every differing path; never overwrites either directory.
"""
import json
import pathlib
import sys

FILES = ["AD-law-development-control-results.json",
         "AD-law-batch-control-results.json",
         "AD-dive-controls-results.json"]
TIMING_MARKERS = ("elapsed", "seconds")


def scrub(node, path=""):
    if isinstance(node, dict):
        out = {}
        for key, value in node.items():
            if any(marker in key for marker in TIMING_MARKERS):
                continue
            out[key] = scrub(value, f"{path}/{key}")
        return out
    if isinstance(node, list):
        return [scrub(value, f"{path}[{i}]") for i, value in enumerate(node)]
    return node


def differences(a, b, path=""):
    if type(a) is not type(b):
        yield f"{path}: type {type(a).__name__} vs {type(b).__name__}"
        return
    if isinstance(a, dict):
        for key in sorted(set(a) | set(b)):
            if key not in a:
                yield f"{path}/{key}: missing in reference"
            elif key not in b:
                yield f"{path}/{key}: missing in regenerated"
            else:
                yield from differences(a[key], b[key], f"{path}/{key}")
    elif isinstance(a, list):
        if len(a) != len(b):
            yield f"{path}: length {len(a)} vs {len(b)}"
        for i, (x, y) in enumerate(zip(a, b)):
            yield from differences(x, y, f"{path}[{i}]")
    elif a != b:
        yield f"{path}: {a!r} vs {b!r}"


def main(reference_dir, regenerated_dir):
    ref, new = pathlib.Path(reference_dir), pathlib.Path(regenerated_dir)
    total = 0
    for name in FILES:
        a = scrub(json.loads((ref / name).read_text(encoding="utf-8")))
        b = scrub(json.loads((new / name).read_text(encoding="utf-8")))
        diffs = list(differences(a, b, name))
        total += len(diffs)
        print(f"{name}: {'IDENTICAL' if not diffs else f'{len(diffs)} differences'}")
        for line in diffs[:40]:
            print("   ", line)
    print(f"total deterministic differences: {total}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

#!/usr/bin/env python3
"""Differential and metamorphic comparison for GR-00 SISA-K0 v02 (Python standard library only).

Runs the Rust fixture runner and the independent Python reference on the same fixture file,
compares stdout byte for byte, checks the metamorphic pairs (ASK ids `mxa-*` / `mxb-*`: operands of
an AND or OR swapped, so the status and the semantic identity must agree), and writes a JSON receipt.

Usage: python -I compare_v02.py <fixture> <rust-runner> <reference.py> <receipt-json> <artifact-prefix>
Exit status 0 only when every check passes.
"""

import hashlib
import json
import subprocess
import sys
from collections import Counter


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def run(cmd):
    proc = subprocess.run(cmd, capture_output=True)
    return proc.returncode, proc.stdout, proc.stderr


def parse_ask(line):
    """Returns (label, semantic) for a COMPLETE ASK line, else None."""
    fields = line.split("\t")
    if len(fields) < 9 or fields[2] != "ASK" or fields[3] != "COMPLETE":
        return None
    sem = [f for f in fields if f.startswith("semantic=")][0][len("semantic="):]
    return fields[4], sem


def main(argv):
    if len(argv) != 6:
        sys.stderr.write("usage: compare_v02.py <fixture> <rust-runner> <reference.py> <receipt-json> <artifact-prefix>\n")
        return 2
    fixture, runner, reference, receipt_path, prefix = argv[1:]

    rc_rust, out_rust, err_rust = run([runner, fixture])
    rc_ref, out_ref, err_ref = run([sys.executable, "-I", reference, fixture])

    rust_path = prefix + "-kernel.txt"
    ref_path = prefix + "-reference.txt"
    with open(rust_path, "wb") as fh:
        fh.write(out_rust)
    with open(ref_path, "wb") as fh:
        fh.write(out_ref)

    byte_equal = out_rust == out_ref and rc_rust == rc_ref
    lines = out_rust.decode("utf-8").splitlines()

    classes = Counter()
    for line in lines:
        f = line.split("\t")
        if len(f) >= 4 and f[2] == "OP_ERROR":
            classes["error:" + f[3]] += 1
        elif len(f) >= 4:
            classes[f[2] + ":" + f[3]] += 1

    # Metamorphic pairs: operand swap must preserve label and semantic identity.
    asks = {}
    for line in lines:
        f = line.split("\t")
        if len(f) >= 2 and (f[1].startswith("mxa-") or f[1].startswith("mxb-")):
            fid = f[0]
            key = (fid, f[1][4:])
            asks.setdefault(key, {})[f[1][:3]] = parse_ask(line)
    pairs_checked = 0
    pairs_failed = []
    for key, sides in asks.items():
        a, b = sides.get("mxa"), sides.get("mxb")
        if a is None and b is None:
            continue
        pairs_checked += 1
        if a is None or b is None or a[0] != b[0] or a[1] != b[1]:
            pairs_failed.append({"fixture": key[0], "query": key[1], "a": a, "b": b})

    receipt = {
        "schema": "grimoire.gr00.v02.differential-receipt.v01",
        "fixture": fixture.replace("\\", "/"),
        "fixture_sha256": sha256_file(fixture),
        "rust_runner_exit": rc_rust,
        "reference_exit": rc_ref,
        "rust_stdout_sha256": hashlib.sha256(out_rust).hexdigest(),
        "reference_stdout_sha256": hashlib.sha256(out_ref).hexdigest(),
        "output_lines": len(lines),
        "byte_equal": byte_equal,
        "outcome_histogram": dict(sorted(classes.items())),
        "metamorphic_pairs_checked": pairs_checked,
        "metamorphic_pairs_failed": pairs_failed,
        "rust_stderr": err_rust.decode("utf-8", "replace").strip(),
        "reference_stderr": err_ref.decode("utf-8", "replace").strip(),
        "verdict": "PASS" if byte_equal and not pairs_failed else "FAIL",
    }
    with open(receipt_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(receipt, fh, indent=2, sort_keys=True)
        fh.write("\n")
    print("verdict=%s byte_equal=%s lines=%d pairs=%d pair_failures=%d" % (
        receipt["verdict"], byte_equal, len(lines), pairs_checked, len(pairs_failed)))
    return 0 if receipt["verdict"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))

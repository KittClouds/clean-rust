"""GR-01 freeze: record or verify the identity of everything the terminal run depends on.

usage: python -I freeze.py make|verify RUNNER_EXE
Run from anywhere. `make` writes GR01-SOURCE-MANIFEST.sha256.
"""
import glob
import hashlib
import os
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(HERE, "GR01-SOURCE-MANIFEST.sha256")
PATTERNS = [
    "../grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0/Cargo.toml",
    "../grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0/src/*.rs",
    "../grimoire-gr00-sisa-kernel-v01/manifests/terminal/GR00-TERMINAL-FREEZE.json",
    "grimoire-construction/Cargo.*", "grimoire-construction/src/*.rs",
    "grimoire-construction/tests/*.rs", "grimoire-construction/examples/terminal.rs",
    "GR01-CONSTRUCTION-REGISTRY.json", "GR01-*-CONTRACT.md", "GR01-CONSTRUCTION-CALCULUS.md",
    "GR01-AMENDMENT-01-VERB-FORM.md", "GR01-OWNER-DECISION-RECORD-*.md",
    "scripts/gen.py", "scripts/gen_terminal.py", "scripts/score.py",
    "runs/dev-a5-rehearsal/data/*.jsonl",
    "runs/terminal-a001/data/*", "runs/terminal-a001/SEED.json",
]


def digest(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def current(runner):
    rows = {"runner:terminal": digest(runner)}
    for pattern in PATTERNS:
        found = glob.glob(os.path.join(HERE, pattern))
        assert found, pattern
        for path in found:
            rows[os.path.relpath(path, HERE).replace(os.sep, "/")] = digest(path)
    return rows


def main(mode, runner):
    rows = current(runner)
    text = "".join("%s  %s\n" % (v, k) for k, v in sorted(rows.items()))
    if mode == "make":
        assert not os.path.exists(OUT), "already frozen"
        with open(OUT, "w", newline="\n") as f:
            f.write(text)
        print("frozen", len(rows))
    else:
        with open(OUT) as f:
            same = f.read() == text
        print("verified" if same else "MISMATCH", len(rows))
        sys.exit(0 if same else 1)


if __name__ == "__main__":
    main(*sys.argv[1:3])

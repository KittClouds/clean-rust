"""Writes freeze/SOURCE-FREEZE.json: the identity of everything a terminal run uses.

    python -I build_freeze.py <source-commit>

Run after `cargo build --release` and after the binary is copied to workspace/target/freeze/.
"""
import json
import pathlib
import subprocess
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from run_terminal import MANIFEST, REPO, ROOT, sha256, source_sha256  # noqa: E402

KERNEL = ROOT.parent / "grimoire-gr00-sisa-kernel-v01" / "workspace"
KERNEL_COMMIT = "2106f34e"


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], capture_output=True, check=True,
                          encoding="utf-8").stdout.strip()


def files():
    workspace = ROOT / "workspace"
    out = [workspace / "Cargo.toml", workspace / "Cargo.lock", KERNEL / "Cargo.toml", KERNEL / "Cargo.lock"]
    for crate in [*sorted((workspace / "crates").iterdir()), KERNEL / "crates" / "grimoire-k0"]:
        out.append(crate / "Cargo.toml")
        out.extend(sorted(crate.rglob("*.rs")))
    out.extend(ROOT / "scripts" / n for n in
               ("run_terminal.py", "adjudicate.py", "test_adjudicate.py", "defect_controls.py", "build_freeze.py"))
    out.extend(ROOT / n for n in
               ("GR04-TERMINAL-CONTRACT.md", "GR04-EXPOSURE-LEDGER.md", "GR04-DESIGN-A0.md",
                "GR04-AMENDMENT-A1.md", "GR04-DEVELOPMENT-REPORT.md"))
    return out


def main():
    commit = git("rev-parse", sys.argv[1])
    listed = [p.relative_to(REPO).as_posix() for p in files()]
    dirty = git("status", "--porcelain", "--", *listed)
    assert not dirty, "uncommitted frozen files:\n" + dirty
    assert not git("diff", "--name-only", commit, "--", *listed), "files differ from the source commit"
    assert not git("diff", "--name-only", KERNEL_COMMIT, "--",
                   (KERNEL / "crates" / "grimoire-k0").relative_to(REPO).as_posix()), "kernel changed"
    binary = ROOT / "workspace" / "target" / "freeze" / "grimoire-gr04-harness.exe"

    def tool(*command):
        return subprocess.run(command, capture_output=True, check=True, encoding="utf-8").stdout.strip()

    MANIFEST.parent.mkdir(exist_ok=True)
    MANIFEST.write_text(json.dumps({
        "campaign": "grimoire-gr04-abstraction-forge-v01",
        "status": "PROPOSED_NOT_AUTHORIZED",
        "source_commit": commit,
        "kernel_frozen_commit": git("rev-parse", KERNEL_COMMIT),
        "toolchain": {"rustc": tool("rustc", "-V"), "cargo": tool("cargo", "-V"),
                      "python": sys.version.split()[0], "profile": "release"},
        "hashing": "sha256; text files with LF line endings, the binary as is",
        "binary": {"path": binary.relative_to(REPO).as_posix(), "sha256": sha256(binary),
                   "bytes": binary.stat().st_size},
        "files": [{"path": p.relative_to(REPO).as_posix(), "sha256": source_sha256(p)} for p in files()],
    }, indent=2) + "\n", encoding="utf-8", newline="\n")
    print("manifest sha256", source_sha256(MANIFEST), "files", len(listed))


if __name__ == "__main__":
    main()

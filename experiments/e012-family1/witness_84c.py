"""Execute a public witness against two exact patched copies of the qualified source file."""

from hashlib import sha256
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent
PUBLIC = Path("C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification")
SOURCE_SHA = "0acab5bd3dce2029814492233ed3189e0fcf2b865d4bb9d0a99c509ff400c545"
PATCHES = [
    (0, PUBLIC / "chief-84c-attempt9-public-review-v1/candidate-ordinal-0.patch",
     "2ed294a942a49fe23d85e5db959939aa4d9331bb6578227efd9375dee5f3dd5d"),
    (2, ROOT / "84c-fresh-public-author-v01/candidate-ordinal-2.patch",
     "c62bb28b9ea0dd5df6b5eb0042d685525447ba94159765b026e12b566472d2d5"),
]
WITNESS = b"""#[path = "src/fix/frame.rs"]
mod frame;
use frame::FixMessage;
fn main() {
    for (label, value) in [("absent", None), ("number", Some("73")),
                           ("text", Some("bad")), ("space_padded", Some(" 73 "))] {
        let m = FixMessage {
            begin_string: "FIX.4.2".into(),
            fields: value.into_iter().map(|v| (34, v.to_string())).collect(),
            raw: String::new(),
        };
        let result = match m.try_seq() {
            Ok(Some(n)) => format!("Some({n})"),
            Ok(None) => "None".into(),
            Err(e) => format!("Err({:?})", e.kind()),
        };
        println!("{label}|{result}|{:?}", m.seq());
    }
}
"""


def digest(data):
    return sha256(data).hexdigest()


def run(output):
    if output.exists():
        raise FileExistsError(output)
    source = (PUBLIC / "fresh-author-84c-distinct-input-v1/frame.rs").read_bytes()
    if digest(source) != SOURCE_SHA:
        raise ValueError("source identity drift")
    env = dict(os.environ, RUSTUP_HOME="C:/pc-rust/repo0-rustup", CARGO_HOME="C:/pc-rust/repo0-cargo")
    rustup, git = shutil.which("rustup"), shutil.which("git")
    version = subprocess.check_output([rustup, "run", "1.98.1", "rustc", "--version"], env=env, text=True).strip()
    if not version.startswith("rustc 1.98.1 "):
        raise ValueError("unexpected compiler")
    rows = []
    output.mkdir()
    (output / "public-witness.rs").write_bytes(WITNESS)
    with tempfile.TemporaryDirectory(prefix="e012-84c-witness-") as local, tempfile.TemporaryDirectory(
        prefix="e012-84c-witness-target-", dir="D:/codex-runs"
    ) as target:
        for ordinal, path, expected in PATCHES:
            patch = path.read_bytes()
            if digest(patch) != expected:
                raise ValueError("candidate identity drift")
            work = Path(local) / str(ordinal)
            frame = work / "src/fix/frame.rs"
            frame.parent.mkdir(parents=True)
            frame.write_bytes(source)
            subprocess.run([git, "apply", "-"], input=patch, cwd=work, check=True, timeout=10)
            patched_source = frame.read_bytes()
            # Compile the exact FixMessage type and methods. The later,
            # unrelated timestamp formatter depends on a third-party crate.
            end = patched_source.index(b"/// Maximum supported wire frame")
            interface = patched_source[:end]
            frame.write_bytes(interface)
            (work / "main.rs").write_bytes(WITNESS)
            compiled = Path(target) / f"witness-{ordinal}.exe"
            argv = [rustup, "run", "1.98.1", "rustc", "--edition=2024", "-A", "dead_code",
                    "main.rs", "-o", str(compiled)]
            compile_result = subprocess.run(argv, cwd=work, env=env, capture_output=True, timeout=60)
            (output / f"compile-{ordinal}.log").write_bytes(compile_result.stdout + compile_result.stderr)
            if compile_result.returncode:
                raise RuntimeError(compile_result.stderr.decode("utf-8", errors="replace"))
            exe = work / "witness.exe"
            shutil.copyfile(compiled, exe)
            results = subprocess.check_output([str(exe)], cwd=work, text=True, timeout=10).splitlines()
            rows.append({"producer_ordinal": ordinal, "patch_sha256": expected,
                         "patched_source_sha256": digest(patched_source),
                         "compiled_source_prefix_sha256": digest(interface), "results": results})
    if (rows[0]["results"][:3] != rows[1]["results"][:3]
            or rows[0]["results"][3:] != ["space_padded|Err(InvalidDigit)|None"]
            or rows[1]["results"][3:] != ["space_padded|Some(73)|None"]):
        raise RuntimeError("public witness did not demonstrate the declared difference")
    receipt = {"scope": "public behavioral witness; not a frozen visible check",
               "source_sha256": SOURCE_SHA, "witness_sha256": digest(WITNESS),
               "compiler": version, "candidates": rows}
    with (output / "WITNESS.json").open("x", encoding="utf-8") as stream:
        json.dump(receipt, stream, indent=2)
    print(json.dumps(receipt))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    run(parser.parse_args().output)

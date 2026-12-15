"""Chief metadata/source preservation and exact stage preparation; no workloads."""
from pathlib import Path
import hashlib
import json
import os
import sys
import zipfile

REPO = Path(r"C:\code land\clean-rust")
GOV = REPO / "program-infrastructure/governance"
HERE = Path(__file__).resolve().parent
INBOX = GOV / "inbox/20261020/rp02-projection-completion-v1"
CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v2"
CLOSURE = INBOX / "RUST-V2-SOURCE-CLOSURE-v1.json"
SNAPSHOT = INBOX / "RUST-V2-SOURCE-SNAPSHOT-v1.zip"
ROOTS = (CRATE, GOV / "rp02_projection_engineering_v1",
         GOV / "rp02_projection_audit_control_v1", HERE)
OUTPUTS = {
    "resolve": r"C:\rp02-v2-resolve-evidence-20261020-v1",
    "build": r"C:\rp02-v2-build-evidence-20261020-v1",
    "test": r"C:\rp02-v2-test-evidence-20261020-v1",
    "fixtures": r"C:\rp02-v2-fixture-evidence-20261020-v1",
}


def file_id(p):
    p = p.resolve(strict=True)
    with p.open("rb") as stream:
        sha = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(p), "bytes": p.stat().st_size, "sha256": "sha256:" + sha}


def tree(root):
    for current, directories, names in os.walk(root, followlinks=False):
        current = Path(current)
        directories[:] = sorted(n for n in directories if n not in {".git", "target", "__pycache__"})
        for name in directories + sorted(names):
            p = current / name
            assert not p.is_symlink() and not (p.lstat().st_file_attributes & 0x400)
        for name in sorted(names):
            yield current / name


def save(path, obj):
    raw = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode()
    with path.open("xb") as stream:
        stream.write(raw)
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def freeze_sources():
    assert not CLOSURE.exists() and not SNAPSHOT.exists()
    roots = [{"path": str(root), "files": [file_id(p) for p in tree(root)]} for root in ROOTS]
    identity = save(CLOSURE, {"schema": "RP02_ROOT_SOURCE_CLOSURE_V2", "roots": roots})
    with zipfile.ZipFile(SNAPSHOT, "x", compression=zipfile.ZIP_DEFLATED) as archive:
        for index, root in enumerate(roots):
            for record in root["files"]:
                p = Path(record["path"])
                assert file_id(p) == record
                info = zipfile.ZipInfo(f"root-{index}/" + p.relative_to(root["path"]).as_posix(), (2026, 10, 20, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                archive.writestr(info, p.read_bytes())
    return identity


def expected(mode):
    common = ["README.json", "ROOT-SOURCE-BINDING.json", "STEP-RECEIPTS.json", "RUN-RECEIPT.json", "FILE-INVENTORY.json"]
    if mode == "resolve":
        return common + ["cargo-metadata.stdout.txt", "cargo-metadata.stderr.txt", "DEPENDENCY-CLOSURE.json", "Cargo.lock"]
    common += ["DEPENDENCY-SOURCE-BINDING.json"]
    if mode == "build":
        return common + ["BINARY-MANIFEST.json"] + [f"bins/{n}.exe" for n in ("collector", "verifier", "boundary", "consumer-probe", "signer", "synthetic-fixtures")] + [f"cargo-build-{g}.{s}.txt" for g in ("default-roles", "signer-role", "fixture-role") for s in ("stdout", "stderr")]
    if mode == "test":
        return common + ["TEST-BINARY-MANIFEST.json", "tests/lib.exe", "tests/integration.exe"] + [f"{n}.{s}.txt" for n in ("cargo-compile-tests", "test-lib", "test-integration") for s in ("stdout", "stderr")]
    return common + ["FIXTURE-MANIFEST.json", "fixture-generator.stdout.txt", "fixture-generator.stderr.txt"]


def main():
    assert len(sys.argv) == 2 and sys.argv[1] in OUTPUTS
    mode = sys.argv[1]
    if mode == "resolve":
        freeze_sources()
    frozen = json.loads(CLOSURE.read_bytes())
    for root in frozen["roots"]:
        assert {str(p.resolve()) for p in tree(Path(root["path"]))} == {r["path"] for r in root["files"]}
        assert all(file_id(Path(record["path"])) == record for record in root["files"])
    old = json.loads((INBOX / "LPAC-ACCESSCHECK-OPERATION-v2.json").read_bytes())
    source_files = {Path(p) for p in old["source_files"]}
    source_files.update(Path(r["path"]) for root in frozen["roots"] for r in root["files"])
    source_files.update({CLOSURE, SNAPSHOT, Path(r"C:\rp02-resolve-evidence-20261020-v3\DEPENDENCY-CLOSURE.json")})
    # Compiler/linker executables are explicit; complete transitive source/tool
    # membership is checked by the hash-bound dependency verifier around tools.
    prior = json.loads((GOV / "inbox/20261020/rp02-projection-engineering-v1/ROLE-BUILD-OPERATION-v3.json").read_bytes())
    source_files.update(Path(p) for p in prior["source_files"] if "\\rp02-synthetic-" not in p and Path(p).is_file())
    if mode != "resolve":
        source_files.add(Path(OUTPUTS["resolve"]) / "DEPENDENCY-CLOSURE.json")
    if mode in {"test", "fixtures"}:
        manifest_path = Path(OUTPUTS["build"]) / "BINARY-MANIFEST.json"
        source_files.add(manifest_path)
        source_files.update(Path(r["path"]) for r in json.loads(manifest_path.read_bytes())["binaries"])
    operation = dict(old)
    operation.update(stage_id=f"RP02_SYNTHETIC_RUST_V2_{mode.upper()}_V1",
        attempt_id=f"rp02.synthetic.rust-v2-{mode}.v1",
        request_prefix=f"chief-rp02-rust-v2-{mode}-20261020-v1",
        registration_root=str(INBOX / f"rust-v2-{mode}-v1"),
        output_root=OUTPUTS[mode],
        command=[old["command"][0], "-B", str(HERE / "stage_rust_v2.py"), mode],
        expected_outputs=expected(mode), timeout_seconds=1800, max_output_bytes=134217728,
        scope=f"Exact isolated synthetic Rust V2 {mode} stage under prospective LPAC access-semantics amendment. New standalone clone only; preserve all V1 source, attempts, setup and binaries. Frozen offline tools/dependencies and exact complete root membership verified. Build D target; execute tests only from C staged identity-bound copies. No role isolation exercise, private key, historical source, model, network or deployment access in this stage.",
        source_files=sorted(map(str, source_files)),
        operation_limits={"synthetic_only": True, "historical_access": False, "model_execution": False,
            "cargo_jobs": 2, "outer_job_memory_bytes": 8589934592, "network": False,
            "target_dir": r"D:\codex-runs\rp02-projection-20261020-v1-target",
            "role_process_execution": False})
    oid = save(INBOX / f"RUST-V2-{mode.upper()}-OPERATION-v1.json", operation)
    print(json.dumps({"mode": mode, "operation": oid, "source_files": len(source_files), "outputs": len(operation["expected_outputs"])}))


if __name__ == "__main__":
    main()

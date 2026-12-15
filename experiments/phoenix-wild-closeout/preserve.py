"""Capture a byte-verified custody snapshot without running the campaigns."""

import hashlib
import json
import shutil
import stat
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent
CAMPAIGNS = tuple(Path(f"experiments/phoenix-wild-0{number}") for number in (1, 2))
DEPENDENCIES = (
    Path("experiments/fabrique-runtime-00/src"),
    Path("experiments/fabrique-runtime-00/Cargo.toml"),
    Path("experiments/fabrique-runtime-00/Cargo.lock"),
    Path("experiments/fabrique-runtime-00/artifacts/runtime00_weights.bin"),
    Path("phoenix-native/crates/phoenix-lexical-qps/src"),
    Path("phoenix-native/crates/phoenix-lexical-qps/Cargo.toml"),
    Path("phoenix-native/Cargo.toml"),
    Path("phoenix-native/Cargo.lock"),
)
SKIP_DIRS = {".git", "target", "__pycache__"}
BUFFER = 1024 * 1024


def command(*args):
    return subprocess.check_output(args, cwd=ROOT, encoding="utf-8").rstrip()


def ordinary(path):
    info = path.lstat()
    if path.is_symlink() or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise ValueError(f"Refusing reparse point: {path}")
    return info


def walk(path):
    info = ordinary(path)
    if stat.S_ISDIR(info.st_mode):
        for child in sorted(path.iterdir()):
            if child.name not in SKIP_DIRS:
                yield from walk(child)
    elif stat.S_ISREG(info.st_mode):
        yield path
    else:
        raise ValueError(f"Unexpected file type: {path}")


def add_file(archive, source):
    name = source.relative_to(ROOT).as_posix()
    before = ordinary(source)
    digest = hashlib.sha256()
    count = 0
    with source.open("rb") as src, archive.open(name, "w", force_zip64=True) as dst:
        while block := src.read(BUFFER):
            digest.update(block)
            count += len(block)
            dst.write(block)
    after = ordinary(source)
    if (count, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns) or count != before.st_size:
        raise RuntimeError(f"File changed during capture: {name}")
    return {"path": name, "bytes": count, "source_mtime_ns": before.st_mtime_ns, "sha256": digest.hexdigest()}


def verify(archive_path, records):
    with ZipFile(archive_path) as archive:
        if archive.namelist() != [record["path"] for record in records]:
            raise ValueError("Archive membership differs from manifest.")
        for record in records:
            info = archive.getinfo(record["path"])
            with archive.open(info) as stream:
                if info.file_size != record["bytes"] or hashlib.file_digest(stream, "sha256").hexdigest() != record["sha256"]:
                    raise ValueError(f"Archive identity mismatch: {info.filename}")


def write_json(path, value):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, indent=2)
        stream.write("\n")


def main():
    inputs = {path for root in (*CAMPAIGNS, *DEPENDENCIES) for path in walk(ROOT / root)}
    for campaign in CAMPAIGNS:
        release = ROOT / campaign / "target/release"
        if release.is_dir():
            for path in release.iterdir():
                if path.suffix in {".exe", ".pdb", ".rlib", ".d"} and stat.S_ISREG(ordinary(path).st_mode):
                    inputs.add(path)
    script = Path(__file__).resolve()
    inputs.add(script)
    git_args = ("git", "status", "--porcelain=v1", "--untracked-files=all", "--")
    status_paths = tuple(str(p) for p in (*CAMPAIGNS, *DEPENDENCIES))
    head = command("git", "rev-parse", "HEAD")
    status = command(*git_args, *status_paths).splitlines()
    archive_path = OUT / "PHOENIX-WILD-01-02-RESTRICTED-v01.zip"
    with ZipFile(archive_path, "x", compression=ZIP_DEFLATED, compresslevel=3) as archive:
        records = [add_file(archive, path) for path in sorted(inputs)]
    verify(archive_path, records)
    with archive_path.open("rb") as stream:
        archive_digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if head != command("git", "rev-parse", "HEAD") or status != command(*git_args, *status_paths).splitlines():
        raise RuntimeError("Scoped Git state changed during capture.")
    backup = Path("D:/phoenix-wild-preservation/wild-01-02-v01")
    backup.mkdir(parents=True, exist_ok=False)
    copy = backup / archive_path.name
    with archive_path.open("rb") as src, copy.open("xb") as dst:
        shutil.copyfileobj(src, dst, BUFFER)
    with copy.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != archive_digest:
            raise RuntimeError("Second archive copy hash mismatch.")
    verify(copy, records)
    result = {
        "schema": "phoenix.wild.preservation.v1",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "source_root": str(ROOT),
        "git_head": head,
        "scoped_git_status": status,
        "files": records,
        "excluded": ["Cargo target intermediates", "Git internals", "Python bytecode"],
        "archive": {"path": archive_path.name, "sha256": archive_digest, "bytes": archive_path.stat().st_size},
        "archive_copy": {"path": str(copy), "sha256": archive_digest, "verified": True},
        "capture_host_rustc": command("rustc", "-Vv"),
        "capture_host_cargo": command("cargo", "-V"),
        "historical_toolchain_identity": "Unverified",
        "reproduction": "Capture and byte verification only. No tests, rebuild, scoring, or timing replay.",
        "terminal_chronology": "Unresolved. Current file metadata is not proof of blind evaluation.",
    }
    manifest = OUT / "ARCHIVE-MANIFEST.json"
    write_json(manifest, result)
    with manifest.open("rb") as src, (backup / manifest.name).open("xb") as dst:
        shutil.copyfileobj(src, dst, BUFFER)
    print(json.dumps({"members": len(records), **result["archive"]}))


if __name__ == "__main__":
    main()

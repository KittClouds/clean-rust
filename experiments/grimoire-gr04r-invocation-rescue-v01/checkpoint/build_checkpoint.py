"""Builds the portable checkpoint archive from committed bytes at HEAD.

    python -I -B build_checkpoint.py <staging-dir>

The staging directory must not exist. Writes out/GR04R-CHECKPOINT-v1.zip and its sha256 beside this
script. The archive is deterministic for a given commit, toolchain and dependency cache.
"""
import datetime
import hashlib
import io
import json
import pathlib
import re
import subprocess
import sys
import tarfile
import zipfile
import gzip

HERE = pathlib.Path(__file__).resolve().parent
CAMPAIGN = "experiments/grimoire-gr04r-invocation-rescue-v01"
PARENT = "experiments/grimoire-gr04-abstraction-forge-v01"
KERNEL = "experiments/grimoire-gr00-sisa-kernel-v01"
NAME = "GR04R-CHECKPOINT-v1"
K0_FROZEN, GR04_FROZEN = "2106f34e", "818cd610"
# Nothing personal or machine-specific may leave the originating lab.
PRIVATE = re.compile(rb"shuga|sirtuxedo|KittClouds|[A-Za-z]:[\\/]{1,2}(Users|code land)|AppData|orraenix-workbench-r02"
                     rb"|BEGIN [A-Z ]*PRIVATE KEY", re.I)


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), "-c", "core.autocrlf=false", "-c", "core.eol=lf", *args],
                          capture_output=True, check=True).stdout


def wanted(path):
    if path.startswith(KERNEL + "/workspace/"):
        return True
    if path.startswith(PARENT + "/"):
        rel = path[len(PARENT) + 1:]
        return (rel.startswith(("workspace/", "scripts/", "design-checks/", "freeze/"))
                or re.fullmatch(r"GR04-[A-Z0-9-]+\.md", rel) is not None
                or re.fullmatch(r"receipts/dev-run-a002/(w4-certificates\.json|w4-rows\.jsonl)", rel) is not None
                or re.fullmatch(r"receipts/terminal-q001/(run|attempts|adjudication)\.json", rel) is not None
                or re.fullmatch(r"receipts/terminal-q001/seed-\d/(seeds\.json|certify/w4-certificates\.json"
                                r"|result/w4-rows\.jsonl)", rel) is not None)
    if path.startswith(CAMPAIGN + "/"):
        rel = path[len(CAMPAIGN) + 1:]
        return rel != "custody/register.py" and not rel.startswith("checkpoint/")
    return False


def main(staging):
    repo = HERE.parents[2]
    staging = pathlib.Path(staging).resolve()
    assert not staging.exists(), f"{staging} already exists"
    head = git(repo, "rev-parse", "HEAD").decode().strip()
    for frozen, path in [(K0_FROZEN, f"{KERNEL}/workspace"), (GR04_FROZEN, f"{PARENT}/workspace")]:
        assert not git(repo, "diff", "--name-only", frozen, head, "--", path).strip(), f"{path} is not {frozen}"
    tracked = git(repo, "ls-tree", "-r", "--name-only", head, "--", KERNEL, PARENT, CAMPAIGN).decode().split("\n")
    paths = [p for p in tracked if p and wanted(p)]

    root = staging / NAME
    with tarfile.open(fileobj=io.BytesIO(git(repo, "archive", "--format=tar", head, "--", *paths))) as tar:
        tar.extractall(root, filter="data")
    package = f"{CAMPAIGN}/checkpoint/package"
    for name in ["README.md", "verify_checkpoint.py", "reproduce.py"]:
        (root / name).write_bytes(git(repo, "show", f"{head}:{package}/{name}"))

    subprocess.run(["cargo", "vendor", "--offline", "--locked", "--manifest-path",
                    str(root / CAMPAIGN / "workspace/Cargo.toml"), str(root / "vendor")],
                   check=True, capture_output=True, cwd=root)
    (root / ".cargo").mkdir()
    (root / ".cargo/config.toml").write_bytes(
        b'[source.crates-io]\nreplace-with = "vendored"\n\n[source.vendored]\ndirectory = "vendor"\n')

    version = lambda tool: subprocess.run([tool, "-V"], capture_output=True, text=True, check=True).stdout.strip()
    (root / "CHECKPOINT.json").write_bytes((json.dumps({
        "checkpoint": NAME,
        "source_commit": head,
        "source_commit_date": git(repo, "show", "-s", "--format=%cI", head).decode().strip(),
        "frozen_identities": {f"{KERNEL}/workspace": K0_FROZEN, f"{PARENT}/workspace": GR04_FROZEN},
        "toolchain": {"rustc": version("rustc"), "cargo": version("cargo"), "host": "windows 11 x86_64"},
        "status": "development research; proposed evidence; AI-only review; not a terminal qualification",
        "files_from_repository": len(paths),
    }, indent=2) + "\n").encode())

    leaks = []
    for f in sorted(root.rglob("*")):
        if f.is_file() and "vendor" not in f.relative_to(root).parts[:1]:
            data = f.read_bytes()
            data = gzip.decompress(data) if f.suffix == ".gz" else data
            # The builder's own pattern list is not packaged, so any match is a real one.
            if PRIVATE.search(data):
                leaks.append(f.relative_to(root).as_posix())
    assert not leaks, f"personal or machine-specific content: {leaks}"

    files = sorted(f for f in root.rglob("*") if f.is_file())
    (root / "MANIFEST.sha256").write_bytes("".join(
        f"{hashlib.sha256(f.read_bytes()).hexdigest()}  {f.relative_to(root).as_posix()}\n" for f in files).encode())

    out = HERE / "out"
    out.mkdir(exist_ok=True)
    archive = out / f"{NAME}.zip"
    stamp = datetime.datetime(2026, 12, 13).timetuple()[:6]
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for f in sorted(files + [root / "MANIFEST.sha256"]):
            info = zipfile.ZipInfo(f"{NAME}/{f.relative_to(root).as_posix()}", stamp)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            z.writestr(info, f.read_bytes(), compresslevel=9)
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    (out / f"{NAME}.zip.sha256").write_bytes(f"{digest}  {NAME}.zip\n".encode())
    print(f"{archive}\n{len(files) + 1} files, {archive.stat().st_size} bytes, sha256 {digest}")


if __name__ == "__main__":
    main(sys.argv[1])

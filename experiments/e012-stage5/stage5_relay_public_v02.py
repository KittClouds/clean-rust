"""Build the worker template from the sealed public manifest, without panel access."""

from hashlib import sha256
import os
from pathlib import Path
import stat
import tarfile

from stage5_relay import (
    PRODUCTION_PANELS, RelayDenied, VARIANTS, create_file, digest_file,
    load_public_binding,
)
from verify_relay_source_v02 import parse_manifest, path_components, verify


def _record_copy(item, dest):
    source = Path(item["path"])
    info = source.lstat()
    if (not stat.S_ISREG(info.st_mode) or
            getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT or
            info.st_size != item["bytes"]):
        raise RelayDenied("BOUND_PUBLIC_FILE_SHAPE_MISMATCH")
    # Write only to trusted staging. Do not release a partially verified tree.
    remaining = item["bytes"]
    digest = sha256()
    with source.open("rb") as stream, dest.open("xb") as target:
        while remaining:
            block = stream.read(min(remaining, 1024 * 1024))
            if not block:
                raise RelayDenied("BOUND_PUBLIC_FILE_TRUNCATED")
            digest.update(block)
            target.write(block)
            remaining -= len(block)
        if stream.read(1) or digest.hexdigest() != item["sha256"]:
            raise RelayDenied("BOUND_PUBLIC_FILE_DIGEST_MISMATCH")
        target.flush()
        os.fsync(target.fileno())
    return {"path": str(dest), "sha256": item["sha256"]}


def unpack_source(archive, manifest, destination):
    expected = parse_manifest(manifest)
    remaining = set(expected)
    archive_members = set()
    destination.mkdir()
    with tarfile.open(archive, "r:") as tar:
        for member in tar:
            relative = member.name.removeprefix("./")
            if relative == "." and member.isdir():
                continue
            target = destination.joinpath(*path_components(relative))
            folded = relative.casefold()
            if folded in archive_members:
                raise RelayDenied("DUPLICATE_SOURCE_ARCHIVE_MEMBER")
            archive_members.add(folded)
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
                continue
            if not member.isfile() or relative not in remaining or member.size != expected[relative][0]:
                raise RelayDenied("SOURCE_ARCHIVE_INVENTORY_MISMATCH")
            target.parent.mkdir(parents=True, exist_ok=True)
            with tar.extractfile(member) as stream:
                create_file(target, stream.read(member.size + 1))
            if digest_file(target) != expected[relative][1]:
                raise RelayDenied("SOURCE_ARCHIVE_MEMBER_DIGEST_MISMATCH")
            remaining.remove(relative)
    if remaining:
        raise RelayDenied("SOURCE_ARCHIVE_INCOMPLETE")


def stage_public_inputs(binding_path, root, private_scratch, *, tools, rustup_home, cargo_home):
    """Stage only exact, bound public files inside empty trusted directories."""
    public = load_public_binding(binding_path)
    root, private_scratch = root.resolve(strict=True), private_scratch.resolve(strict=True)
    if root == private_scratch or any(root.iterdir()) or any(private_scratch.iterdir()):
        raise RelayDenied("PUBLIC_STAGING_DIRECTORIES_NOT_EMPTY")
    if set(tools) != {"python", "cargo", "git"} or any(not Path(path).is_absolute() for path in tools.values()):
        raise RelayDenied("PRODUCTION_TOOL_PATHS_UNBOUND")
    manifest = root / "source-manifest.tsv"
    archive = private_scratch / "bound-source.tar"
    _record_copy(public["source"], archive)
    manifest_record = _record_copy(public["source_manifest"], manifest)
    source_dir = root / "source"
    unpack_source(archive, manifest, source_dir)
    count = verify(manifest, source_dir)
    verifier = root / "verify_relay_source.py"
    create_file(verifier, Path(__file__).with_name("verify_relay_source_v02.py").read_bytes())
    tasks = []
    for panel in PRODUCTION_PANELS:
        task_id = panel.task_id
        origin = public["verified_bindings"][task_id]
        dest = root / "tasks" / task_id
        dest.mkdir(parents=True)
        _record_copy(origin["request"], private_scratch / f"{task_id}.md")
        tasks.append({
            "task_id": task_id,
            "action_ids_by_producer_ordinal": origin["ordered_action_ids"],
            "visible": _record_copy(origin["visible"], dest / "visible.rs"),
            "patches": {
                variant: _record_copy(origin["variant_bindings"][variant]["patch"], dest / f"{variant}.patch")
                for variant in VARIANTS
            },
        })
    return {
        "schema": "e012.pc.stage5-execution-input.v1",
        "source": str(source_dir), "source_manifest": manifest_record,
        "source_verifier": {"path": str(verifier), "sha256": digest_file(verifier)},
        "tools": tools, "rustup_home": str(rustup_home), "cargo_home": str(cargo_home),
        "command_timeout_seconds": 120, "tasks": tasks,
    }, count

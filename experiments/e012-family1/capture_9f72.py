"""Render the approved 9f72 patches through a common source window and capture v5 requests."""

import argparse
from difflib import unified_diff
from hashlib import file_digest, sha256
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from typing import Any


LEGACY = Path(__file__).resolve().parents[1] / "e012-pc-public-presentation-v01/capture_0853.py"
LEGACY_SHA = "700bdc1ab9d0ae5af7cbcdd33e710901873e23aefd1160b2900f74466cc35845"
MANIFEST_SHA = "c6fd51c5cfafa1f3159d310507b2ada394518820ee6ca72bd2d2c9a858123ba4"
TASK = "9f72f271cb25362d5ebd67f44d302638"
FILE = "src/fix/frame.rs"
START, END = 202, 215
GIT_HEADER = f"diff --git a/{FILE} b/{FILE}"


def digest(raw):
    return sha256(raw).hexdigest()


def shared():
    if digest(LEGACY.read_bytes()) != LEGACY_SHA:
        raise ValueError("shared capture identity drift")
    definition = importlib.util.spec_from_file_location("e012_public_capture", LEGACY)
    module = importlib.util.module_from_spec(definition)
    definition.loader.exec_module(module)
    return module


def project_diff(original, patch, git, workspace):
    lines = patch.decode("utf-8").splitlines()
    if lines[0] == GIT_HEADER:
        lines = lines[1:]
    if lines[:2] != [f"--- a/{FILE}", f"+++ b/{FILE}"] or sum(
        line.startswith("@@ ") for line in lines
    ) != 1 or any(line.startswith("diff --git ") for line in lines):
        raise ValueError("expected one qualified-file hunk")
    target = workspace / FILE
    target.write_bytes(original)
    subprocess.run([git, "apply", "-"], input=patch, cwd=workspace, check=True,
                   capture_output=True, timeout=10)
    old = original.decode("utf-8").splitlines()
    new = target.read_bytes().decode("utf-8").splitlines()
    end = END + len(new) - len(old)
    if new[:START] != old[:START] or new[end:] != old[END:]:
        raise ValueError("candidate changes cross the common source window")
    delta = list(unified_diff(old[START:END], new[START:end], n=END - START, lineterm=""))
    if len(delta) < 4 or sum(line.startswith("@@ ") for line in delta) != 1:
        raise ValueError("expected one rendered hunk")
    heading = f"@@ -{START + 1},{END - START} +{START + 1},{end - START} @@"
    return "\n".join([GIT_HEADER, heading, *delta[3:]])


def capture(output):
    if output.exists():
        raise FileExistsError(output)
    base = shared()
    review = base.BANK / "verification/chief-family1-successor-public-review-v1"
    manifest = json.loads(base.checked(review / "review-input-manifest.json", MANIFEST_SHA))
    entry = next(row for row in manifest["tasks"] if row["task_id"] == TASK)
    if entry["attempt"] != "attempt-10" or [row["action_id"] for row in entry["candidates"]] != [5741, 49274, 31802, 45603]:
        raise ValueError("attempt or producer order drift")
    original = base.checked(base.BANK / "verification/fresh-author-84c-distinct-input-v1/frame.rs",
                            "0acab5bd3dce2029814492233ed3189e0fcf2b865d4bb9d0a99c509ff400c545")
    git = shutil.which("git")
    if git is None:
        raise RuntimeError("Git is required for public patch rendering")
    options, legacy_headers, applied_hashes = [], [], []
    with tempfile.TemporaryDirectory(prefix="e012-9f72-render-") as scratch:
        work = Path(scratch)
        (work / FILE).parent.mkdir(parents=True)
        for ordinal, row in enumerate(entry["candidates"]):
            if row["producer_ordinal"] != ordinal or row["path"] != f"{TASK}/candidate-ordinal-{ordinal}.patch":
                raise ValueError("candidate path drift")
            patch = base.checked(review / row["path"], row["sha256"])
            legacy_headers.append(patch.decode("utf-8").splitlines()[0] == GIT_HEADER)
            shown = project_diff(original, patch, git, work)
            applied_hashes.append(digest((work / FILE).read_bytes()))
            options.append({
                "action": {"id": row["action_id"], "schema_id": 1},
                "summary": "Apply the candidate change shown in the code excerpt.",
                "diff_excerpt": shown, "patch_sha256": row["sha256"],
            })
    if len({row["diff_excerpt"] for row in options}) != 4:
        raise ValueError("duplicate rendered alternative")
    text = entry["task_request"]
    if text["path"] != f"{TASK}/task-request.md":
        raise ValueError("request path drift")
    request = base.checked(review / text["path"], text["sha256"]).decode("utf-8")

    archive = base.BANK / "source-snapshots/repo0-prepared.tar"
    with archive.open("rb") as stream:
        archive_sha = file_digest(stream, "sha256").hexdigest()
    if archive_sha != base.SOURCE["snapshot_sha256"]:
        raise ValueError("qualified source archive drift")
    base.SHA[str(archive)] = archive_sha
    presenter = base.TOOLS / "e011-presentation.exe"
    hasher = base.TOOLS / "e011-hash.exe"
    base.checked(presenter, "c16f11a37d93f844156f1a5f2cdbe82912843b0b4615b93cd2a746f814e541c2")
    base.checked(hasher, "27cb573a7d74eacef3f56d40391b08b24285668a313caf961c56ec79fe624f30")

    def blake3(data):
        response = subprocess.run([str(hasher), "--stdin"], input=data, capture_output=True,
                                  check=True, timeout=10)
        return response.stdout.decode("ascii").strip()

    def blake3_text(text, cache):
        if text not in cache:
            cache[text] = blake3(text.encode("utf-8"))
        return cache[text]

    projector = {"Any": Any, "json": json, "blake3_text": blake3_text}
    base.extract(base.HISTORICAL / "scripts/project_frames_e012_v1_2.py",
                 "04782c97ade1705a8715963355e12d95d146e330fe53c02cd3a6b6981f8ceaa1",
                 {"evidence", "make_authentic_options", "build_base_frame", "compact_json", "ordered_input"},
                 projector)
    serialize = {"json": json, "MAX_TOKENS": 1024}
    base.extract(base.HISTORICAL / "scripts/run_observer_e012.py",
                 "8b03cd91436c8cfc67c5b859a5b642c2b8eb218806b6db87abff9aaaa35b810d",
                 {"build_payload", "canonical"}, serialize)
    task = {
        "task_id": TASK, "task_family_code": "family_1", "repository_code": "repo_0",
        "task_variant": int(TASK[:8], 16) & 0x7fff_ffff,
        "repository_revision": base.SOURCE["repository_revision"], "snapshot_sha256": archive_sha,
        "request_text_authentic": request, "execution_text_authentic": base.NO_PRE_ACTION,
        "context_authentic": {"language": "Rust", "target": "x86_64-pc-windows-msvc", "toolchain": "1.98.1"},
        "candidate_options_hidden": options,
    }
    ids = [row["action"]["id"] for row in options]
    frame = projector["build_base_frame"](task, ids, {})
    data = projector["compact_json"](frame)
    frame_sha = digest(data)
    e011 = projector["ordered_input"](frame, frame_sha)
    files = {"frame.json": data, "e011-input.json": projector["compact_json"](e011),
             **dict(base.payloads(frame, serialize))}
    output.mkdir()
    for name, raw in files.items():
        with (output / name).open("xb") as stream:
            stream.write(raw)
    result = output / "e011-presentation.json"
    subprocess.run([str(presenter), str(output / "e011-input.json"), str(result)],
                   check=True, capture_output=True, timeout=10)
    receipt = json.loads(result.read_bytes())
    receipt_sha = blake3(bytes.fromhex(receipt["receipt_hex"]))
    request_id = blake3(b"RDC-E011-OBSERVER-REQUEST-V1\0" + bytes.fromhex(frame_sha) + bytes.fromhex(receipt_sha))
    if (receipt["schema_id"] != "rdc-candidate-presentation.v1" or receipt["task_digest_hex"] != frame_sha
            or receipt["ordered_options"] != e011["options"] or receipt["request_id_hex"] != request_id
            or receipt["receipt_digest_hex"] != receipt_sha):
        raise ValueError("E011 receipt mismatch")
    metadata = {
        "status": "PRETRANSPORT_CAPTURE_PENDING_INDEPENDENT_REVIEW", "task_id": TASK, "attempt": 10,
        "attempt_manifest_sha256": entry["attempt_manifest_sha256"], "applied_source_sha256": applied_hashes,
        "legacy_git_header_visible": legacy_headers, "display_source_window": [START + 1, END],
        "e011_request_id": request_id, "e011_receipt_digest": receipt_sha,
        "builder_sha256": digest(Path(__file__).read_bytes()), "shared_builder_sha256": LEGACY_SHA,
        "input_sha256": base.SHA,
        "output_sha256": {path.name: digest(path.read_bytes()) for path in sorted(output.iterdir())},
    }
    with (output / "capture-receipt.json").open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(metadata, stream, sort_keys=True, indent=2)
        stream.write("\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    capture(parser.parse_args().output)

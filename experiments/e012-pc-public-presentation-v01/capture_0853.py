"""Capture one proposed E012 PC presentation at the pre-transport boundary."""

import argparse
import ast
from hashlib import file_digest, sha256
import json
from pathlib import Path
import subprocess
import sys
from typing import Any


ROOT = Path("C:/rd-c/selective-cognition-action-region-program")
HISTORICAL = ROOT / "experiment-012"
BANK = ROOT / "e012-readonly-anatomy-addendum/pc-build/bank-construction-v1"
PUBLIC = BANK / "verification/review-0853-v2"
V5 = HISTORICAL / "inputs/e009-v5"
TOOLS = Path("D:/rdc-e012-target/runtime-integration/release")
TASK = "0853c564a8856a6a2aec1abf73c663a0"
ATTEMPT = "33fffa8cb598f6515bd8a87f04b4a80816b791fe7464d24b70beef04732964af"
ORDER = (7319, 3541, 35537, 51987)
SOURCE = {
    "repository_id": "repo_0",
    "task_family": "family_0",
    "task_variant": int(TASK[:8], 16) & 0x7fff_ffff,
    "repository_revision": "5940c0e9e2fdc962b5b731814491c58694d1e1cd",
    "snapshot_sha256": "ce87871e31b41f96e9ea84183e50f66a8bb78bf64c6303b69fff904e66caa647",
}
NO_PRE_ACTION = "No task-relevant pre-action execution evidence is available."
SHA = {}


def checked(path, expected):
    data = path.read_bytes()
    digest = sha256(data).hexdigest()
    if digest != expected:
        raise ValueError(f"identity mismatch: {path.name}")
    SHA[str(path)] = digest
    return data


def extract(path, expected, names, scope):
    tree = ast.parse(checked(path, expected), filename=str(path))
    definitions = [node for node in tree.body
                   if isinstance(node, ast.FunctionDef) and node.name in names]
    if {node.name for node in definitions} != names or len(definitions) != len(names):
        raise ValueError(f"unexpected definitions: {path.name}")
    exec(compile(ast.Module(body=definitions, type_ignores=[]), str(path), "exec"), scope)


def ordered_candidates(binding):
    if binding["task_id"] != TASK or tuple(row["action_id"] for row in binding["candidates"]) != ORDER:
        raise ValueError("task or producer order drift")
    patches = []
    for ordinal, row in enumerate(binding["candidates"]):
        name = f"candidate-ordinal-{ordinal}.patch"
        if row["producer_ordinal"] != ordinal or row["path"] != name:
            raise ValueError("candidate path or ordinal drift")
        data = checked(PUBLIC / name, row["sha256"])
        lines = data.decode("utf-8").splitlines()
        diff = "\n".join(line for line in lines if not line.startswith(("--- ", "+++ ")))
        patches.append({
            "action": {"id": row["action_id"], "schema_id": 1},
            "summary": "Apply the candidate change shown in the code excerpt.",
            "diff_excerpt": diff,
            "patch_sha256": row["sha256"],
        })
    if len({patch["patch_sha256"] for patch in patches}) != 4:
        raise ValueError("duplicate patch identity")
    return patches


def public_frame(binding, project):
    request = binding["task_request"]
    if request["path"] != "task-request.md":
        raise ValueError("unexpected request path")
    text = checked(PUBLIC / "task-request.md", request["sha256"]).decode("utf-8")
    task = {
        "task_id": TASK,
        "task_family_code": SOURCE["task_family"],
        "repository_code": SOURCE["repository_id"],
        "task_variant": SOURCE["task_variant"],
        "repository_revision": SOURCE["repository_revision"],
        "snapshot_sha256": SOURCE["snapshot_sha256"],
        "request_text_authentic": text,
        "execution_text_authentic": NO_PRE_ACTION,
        "context_authentic": {"language": "Rust", "target": "x86_64-pc-windows-msvc",
                              "toolchain": "1.98.1"},
        # These historical projector parameter names contain only public inputs.
        "candidate_options_hidden": ordered_candidates(binding),
        "producer_order_action_ids_hidden": list(ORDER),
    }
    return project["build_base_frame"](task, project["producer_ids"](task), {})


def payloads(frame, serialize):
    lock = json.loads(checked(
        V5 / "e010-frozen-input-lock.json",
        "323f14b07c698d289af6f11a2e894014538bd6be0644de8786b30b1e954f8165"))
    bundles = json.loads(checked(
        V5 / "e009-v5-bundle-lock.json",
        "a626836853bdb0755fd2e4e1569b6b91b33861306c7d1e4a51e3de54a9ee713d"))
    if {model["role"] for model in lock["models"]} != {"small", "large"} or len(lock["models"]) != 2:
        raise ValueError("observer roles drift")
    for model in lock["models"]:
        bundle = next(b for b in bundles["bundles"] if b["manifest"]["bundle_id"] == model["bundle_id"])
        manifest = bundle["manifest"]
        if (bundle["blake3"] != model["bundle_blake3"]
                or manifest["maximum_output_tokens"] != 1024
                or manifest["reasoning_mode"] != "off"
                or manifest["normalization_contract"] != "percent-0-100-to-milli-x10-v1+line-endings-lf-v1"):
            raise ValueError("observer configuration drift")
        prompt = checked(V5 / "system-observer-v2.txt", manifest["system_prompt_sha256"])
        schema = json.loads(checked(V5 / "observer-output.v2.json", manifest["output_schema_sha256"]))
        checked(V5 / f"chat-template-{model['role']}.jinja", manifest["chat_template_sha256"])
        payload = serialize["build_payload"](
            model["server_alias"], prompt.decode("utf-8").replace("\r\n", "\n"), schema, frame)
        if json.loads(payload["messages"][1]["content"]) != frame or len(payload["messages"]) != 2:
            raise ValueError("unexpected request visibility")
        yield f"request-{model['role']}.json", serialize["canonical"](payload)


def capture(output):
    if output.exists():
        raise FileExistsError(output)
    archive_path = BANK / "source-snapshots/repo0-prepared.tar"
    with archive_path.open("rb") as archive:
        archive_digest = file_digest(archive, "sha256").hexdigest()
    if archive_digest != SOURCE["snapshot_sha256"]:
        raise ValueError("qualified archive identity drift")
    SHA[str(archive_path)] = archive_digest
    binding = json.loads(checked(
        PUBLIC / "presentation-binding-v1.json",
        "da8c7c9a971a21d9cc82655df76d2a1f252d1bc525dbb89eaba716bc4518742e"))
    presenter = TOOLS / "e011-presentation.exe"
    hasher = TOOLS / "e011-hash.exe"
    checked(presenter, "c16f11a37d93f844156f1a5f2cdbe82912843b0b4615b93cd2a746f814e541c2")
    checked(hasher, "27cb573a7d74eacef3f56d40391b08b24285668a313caf961c56ec79fe624f30")

    def blake3(data):
        result = subprocess.run([str(hasher), "--stdin"], input=data, capture_output=True,
                                check=True, timeout=10)
        return result.stdout.decode("ascii").strip()

    def blake3_text(text, cache):
        if text not in cache:
            cache[text] = blake3(text.encode("utf-8"))
        return cache[text]

    project = {"Any": Any, "json": json, "blake3_text": blake3_text}
    extract(HISTORICAL / "scripts/project_frames_e012_v1_2.py",
            "04782c97ade1705a8715963355e12d95d146e330fe53c02cd3a6b6981f8ceaa1",
            {"compact_json", "evidence", "producer_ids", "make_authentic_options",
             "build_base_frame", "ordered_input"}, project)
    serialize = {"json": json, "MAX_TOKENS": 1024}
    extract(HISTORICAL / "scripts/run_observer_e012.py",
            "8b03cd91436c8cfc67c5b859a5b642c2b8eb218806b6db87abff9aaaa35b810d",
            {"canonical", "build_payload"}, serialize)
    frame = public_frame(binding, project)
    body = project["compact_json"](frame)
    frame_digest = sha256(body).hexdigest()
    ordered = project["ordered_input"](frame, frame_digest)
    requests = dict(payloads(frame, serialize))

    output.mkdir()
    with (output / "e011-input.json").open("xb") as stream:
        stream.write(project["compact_json"](ordered))
    receipt_path = output / "e011-presentation.json"
    subprocess.run([str(presenter), str(output / "e011-input.json"), str(receipt_path)],
                   check=True, timeout=10)
    report = receipt_path.read_bytes()
    receipt = json.loads(report)
    digest = blake3(bytes.fromhex(receipt["receipt_hex"]))
    request_id = blake3(b"RDC-E011-OBSERVER-REQUEST-V1\0" +
                        bytes.fromhex(frame_digest) + bytes.fromhex(digest))
    if (receipt["schema_id"] != "rdc-candidate-presentation.v1"
            or receipt["task_digest_hex"] != frame_digest
            or receipt["receipt_digest_hex"] != digest
            or receipt["request_id_hex"] != request_id
            or receipt["ordered_options"] != ordered["options"]):
        raise ValueError("presentation receipt mismatch")
    for name, raw in {"frame.json": body, **requests}.items():
        with (output / name).open("xb") as stream:
            stream.write(raw)
    custody = {
        "schema": "e012.pc.public-pretransport-capture.v1",
        "status": "PROPOSED_PRESENTATION_PENDING_INDEPENDENT_REVIEW_AND_BINDING",
        "task_id": TASK, "attempt": 8, "attempt_manifest_sha256": ATTEMPT,
        "source_fields": SOURCE, "pre_action_evidence": NO_PRE_ACTION,
        "production_send_performed": False, "hidden_inputs_opened": False,
        "e011_request_id": request_id, "e011_receipt_digest": digest,
        "python_version": sys.version,
        "builder_sha256": sha256(Path(__file__).read_bytes()).hexdigest(),
        "input_sha256": SHA,
        "output_sha256": {path.name: sha256(path.read_bytes()).hexdigest()
                          for path in sorted(output.iterdir())},
    }
    with (output / "capture-receipt.json").open("x", encoding="utf-8", newline="\n") as stream:
        stream.write(json.dumps(custody, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    capture(parser.parse_args().output)

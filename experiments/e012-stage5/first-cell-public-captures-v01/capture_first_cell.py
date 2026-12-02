"""Capture three selected E012 public packets with the reviewed offline renderer."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys
from typing import Any


OUTPUT_ROOT = Path(__file__).resolve().parent
REPO = OUTPUT_ROOT.parents[2]
APPROVED_BUILDER = REPO / "experiments/e012-pc-public-presentation-v01/capture_0853.py"
APPROVED_BUILDER_SHA = "700bdc1ab9d0ae5af7cbcdd33e710901873e23aefd1160b2900f74466cc35845"
CHIEF_BINDING = REPO / "docs/e012-first-cell-stage5-chief-binding-preparation-20261112.md"
PROJECTION = Path(
    "C:/rd-c/selective-cognition-action-region-program/"
    "e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/"
    "pc-cell-repo0-pc-family0/chief-blinded-leakage-review-input-v1"
)
MANIFEST_SHA = "a1cf11c66a3a2c9aacd88f4d1b7886c6991d771266a3c72c62223f0f53a3e3b7"
PACKETS = {
    "bea451c31f077e5d130a969af322d7cd": (
        2, "3cb7e03793f7e6029c6ef3939d729a90aba05af5dfdf336ec8e3c674a278a2b2",
        (19033, 47979, 60215, 32847),
    ),
    "945b957329a25fd9f17c88d0475f3ea1": (
        4, "d77ec2789b63b4e511944e3d18300a37635a5e2b64b0664de42cdb10ff9a79b4",
        (22416, 45912, 37608, 38565),
    ),
    "e746771b06dcc6b36232b3bcafd215a6": (
        3, "d24ed6813cd34743e19a913b7d14cd1825c4df0d4e8d0ba118f7c334041b31e7",
        (41149, 8502, 21801, 7409),
    ),
}
FILES = frozenset({
    "e011-input.json", "e011-presentation.json", "frame.json",
    "request-small.json", "request-large.json", "capture-receipt.json",
})


def write(path, data):
    with path.open("xb") as stream:
        stream.write(data)


def write_json(path, value):
    write(path, (json.dumps(value, indent=2, sort_keys=True) + "\n").encode("utf-8"))


def check_bindings(manifest):
    if manifest["scope"] != "E012 repo0 PC family0 public leakage review":
        raise ValueError("public projection scope drift")
    rows = {row["task_id"]: tuple(row["action_ids"]) for row in manifest["tasks"]}
    if len(rows) != len(manifest["tasks"]):
        raise ValueError("duplicate public projection task")
    binding_lines = CHIEF_BINDING.read_text(encoding="utf-8").splitlines()
    row_hashes = {}
    for task_id, (attempt, attempt_sha, order) in PACKETS.items():
        expected = (
            f"| `{task_id}` | {attempt} | "
            f"`{attempt_sha}` | {', '.join(map(str, order))} |"
        )
        if binding_lines.count(expected) != 1 or rows.get(task_id) != order:
            raise ValueError(f"missing or inconsistent Chief binding for {task_id}")
        row_hashes[task_id] = sha256(expected.encode("utf-8")).hexdigest()
    return rows, row_hashes


def packet_binding(manifest, task_id, order):
    def file_binding(name):
        return {"path": name, "sha256": manifest["sha256"][f"{task_id}/{name}"]}

    return {
        "task_id": task_id,
        "task_request": file_binding("task-request.md"),
        "candidates": [
            {
                "producer_ordinal": ordinal,
                "action_id": action_id,
                **file_binding(f"candidate-ordinal-{ordinal}.patch"),
            }
            for ordinal, action_id in enumerate(order)
        ],
    }


def capture_packet(output, approved, manifest, all_ids, row_hash, task_id):
    reviewed = {"__name__": "reviewed_offline_capture"}
    exec(approved, reviewed)
    attempt, attempt_sha, order = PACKETS[task_id]
    source = {**reviewed["SOURCE"], "task_variant": int(task_id[:8], 16) & 0x7fff_ffff}
    reviewed.update(PUBLIC=PROJECTION / task_id, TASK=task_id, ORDER=order, SOURCE=source)
    checked, extract = reviewed["checked"], reviewed["extract"]
    reviewed["SHA"][str(APPROVED_BUILDER)] = APPROVED_BUILDER_SHA
    reviewed["SHA"][str(PROJECTION / "review-input-manifest.json")] = MANIFEST_SHA
    presenter = reviewed["TOOLS"] / "e011-presentation.exe"
    hasher = reviewed["TOOLS"] / "e011-hash.exe"
    checked(presenter, "c16f11a37d93f844156f1a5f2cdbe82912843b0b4615b93cd2a746f814e541c2")
    checked(hasher, "27cb573a7d74eacef3f56d40391b08b24285668a313caf961c56ec79fe624f30")

    def blake3(data):
        result = subprocess.run(
            [str(hasher), "--stdin"], input=data, capture_output=True, check=True, timeout=10,
        )
        text = result.stdout.decode("ascii").strip()
        if re.fullmatch("[0-9a-f]{64}", text) is None:
            raise ValueError("unexpected E011 hash output")
        return text

    def blake3_text(text, cache):
        if text not in cache:
            cache[text] = blake3(text.encode("utf-8"))
        return cache[text]

    scripts = reviewed["HISTORICAL"] / "scripts"
    project = {"Any": Any, "json": json, "blake3_text": blake3_text}
    extract(
        scripts / "project_frames_e012_v1_2.py",
        "04782c97ade1705a8715963355e12d95d146e330fe53c02cd3a6b6981f8ceaa1",
        {"compact_json", "evidence", "producer_ids", "make_authentic_options",
         "build_base_frame", "ordered_input"},
        project,
    )
    serialize = {"json": json, "MAX_TOKENS": 1024}
    extract(
        scripts / "run_observer_e012.py",
        "8b03cd91436c8cfc67c5b859a5b642c2b8eb218806b6db87abff9aaaa35b810d",
        {"canonical", "build_payload"},
        serialize,
    )
    frame = reviewed["public_frame"](packet_binding(manifest, task_id, order), project)
    body = project["compact_json"](frame)
    frame_digest = sha256(body).hexdigest()
    ordered = project["ordered_input"](frame, frame_digest)
    if tuple(option["action"]["id"] for option in frame["action_options"]) != order:
        raise ValueError(f"frame producer order drift for {task_id}")
    if tuple(option["producer_ordinal"] for option in ordered["options"]) != tuple(range(4)):
        raise ValueError(f"presentation ordinal drift for {task_id}")

    requests = dict(reviewed["payloads"](frame, serialize))
    if set(requests) != {"request-small.json", "request-large.json"}:
        raise ValueError(f"unexpected request inventory for {task_id}")
    aliases = set()
    normalized = []
    for raw in requests.values():
        request = json.loads(raw)
        aliases.add(request.pop("model"))
        messages = request["messages"]
        if ([message["role"] for message in messages] != ["system", "user"]
                or messages[1]["content"].encode("utf-8") != body
                or frame["task_id"] != task_id
                or any(other.encode("ascii") in raw for other in all_ids if other != task_id)):
            raise ValueError(f"request task visibility drift for {task_id}")
        normalized.append(request)
    if len(aliases) != 2 or normalized[0] != normalized[1]:
        raise ValueError(f"observer request parity drift for {task_id}")

    output.mkdir()
    input_path = output / "e011-input.json"
    receipt_path = output / "e011-presentation.json"
    write(input_path, project["compact_json"](ordered))
    subprocess.run([str(presenter), str(input_path), str(receipt_path)], check=True, timeout=10)
    receipt = json.loads(receipt_path.read_bytes())
    digest = blake3(bytes.fromhex(receipt["receipt_hex"]))
    request_id = blake3(
        b"RDC-E011-OBSERVER-REQUEST-V1\0" + bytes.fromhex(frame_digest) + bytes.fromhex(digest),
    )
    if (receipt["schema_id"] != "rdc-candidate-presentation.v1"
            or receipt["task_digest_hex"] != frame_digest
            or receipt["receipt_digest_hex"] != digest
            or receipt["request_id_hex"] != request_id
            or receipt["ordered_options"] != ordered["options"]):
        raise ValueError(f"E011 presentation identity drift for {task_id}")
    for name, data in {"frame.json": body, **requests}.items():
        write(output / name, data)
    write_json(output / "capture-receipt.json", {
        "schema": "e012.pc.public-pretransport-capture.v1",
        "status": "PROPOSED_PRESENTATION_PENDING_INDEPENDENT_REVIEW_AND_BINDING",
        "task_id": task_id,
        "attempt": attempt,
        "attempt_manifest_sha256": attempt_sha,
        "producer_order_action_ids": order,
        "chief_public_binding_row_sha256_utf8_no_newline": row_hash,
        "source_fields": source,
        "source_snapshot_digest_binding": "reviewed_repo0_configuration",
        "pre_action_evidence": reviewed["NO_PRE_ACTION"],
        "production_send_performed": False,
        "hidden_inputs_opened": False,
        "e011_request_id": request_id,
        "e011_receipt_digest": digest,
        "python_version": sys.version,
        "builder_sha256": sha256(Path(__file__).read_bytes()).hexdigest(),
        "input_sha256": reviewed["SHA"],
        "output_sha256": {
            path.name: sha256(path.read_bytes()).hexdigest() for path in sorted(output.iterdir())
        },
    })


def capture(output):
    approved_data = APPROVED_BUILDER.read_bytes()
    if sha256(approved_data).hexdigest() != APPROVED_BUILDER_SHA:
        raise ValueError("reviewed capture builder identity drift")
    approved = compile(approved_data, str(APPROVED_BUILDER), "exec")
    manifest_data = (PROJECTION / "review-input-manifest.json").read_bytes()
    if sha256(manifest_data).hexdigest() != MANIFEST_SHA:
        raise ValueError("public projection manifest identity drift")
    manifest = json.loads(manifest_data)
    all_ids, row_hashes = check_bindings(manifest)
    output.mkdir()
    for task_id in PACKETS:
        capture_packet(output / task_id, approved, manifest, all_ids, row_hashes[task_id], task_id)


def verify_replay(primary, replay, destination):
    task_ids = set(PACKETS)
    if any({path.name for path in run.iterdir()} != task_ids for run in (primary, replay)):
        raise ValueError("replay task inventory drift")
    packet_hashes = {}
    for task_id in PACKETS:
        left, right = primary / task_id, replay / task_id
        if any({path.name for path in run.iterdir()} != FILES for run in (left, right)):
            raise ValueError(f"replay file inventory drift for {task_id}")
        hashes = {}
        for name in sorted(FILES):
            data = (left / name).read_bytes()
            if data != (right / name).read_bytes():
                raise ValueError(f"non-identical replay for {task_id}/{name}")
            hashes[name] = sha256(data).hexdigest()
        receipt = json.loads((left / "capture-receipt.json").read_bytes())
        if receipt["output_sha256"] != {key: value for key, value in hashes.items()
                                        if key != "capture-receipt.json"}:
            raise ValueError(f"capture file identity drift for {task_id}")
        packet_hashes[task_id] = {
            "e011_request_id": receipt["e011_request_id"],
            "e011_receipt_digest": receipt["e011_receipt_digest"],
            "sha256": hashes,
        }
    if len({packet["e011_request_id"] for packet in packet_hashes.values()}) != len(PACKETS):
        raise ValueError("E011 request ID collision")
    write_json(destination, {
        "schema": "e012.pc.public-pretransport-replay.v1",
        "status": "BYTE_IDENTICAL",
        "primary": primary.name,
        "replay": replay.name,
        "packets": packet_hashes,
    })


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("capture", "replay", "verify"))
    operation = parser.parse_args().operation
    primary = OUTPUT_ROOT / "capture-v01"
    replay = OUTPUT_ROOT / "replay-v01"
    if operation == "verify":
        verify_replay(primary, replay, OUTPUT_ROOT / "replay-receipt.json")
    else:
        capture(primary if operation == "capture" else replay)

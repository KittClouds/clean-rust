#!/usr/bin/env python3
"""Immutable-policy, ledger-qualified ATLAS launch gate (v3)."""
from __future__ import annotations

import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
SUPERVISOR_V3 = HERE / "atlas_supervisor_v3.py"
GATE_V2_PATH = HERE / "atlas_bound_run_v2.py"
SPEC = importlib.util.spec_from_file_location("atlas_bound_run_v2_base", GATE_V2_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError("cannot load the preserved V2 gate implementation")
base = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(base)

BASE_READ_MANIFEST = base.read_manifest
BASE_PRELIGHT = base.preflight
BASE_BUILD_SUPERVISOR_ARGS = base.build_supervisor_args
BASE_ASSERT_ROW_QUALIFIED = base.assert_row_qualified
base.SUPERVISOR = SUPERVISOR_V3


def verify_campaign_policy(manifest: dict) -> dict:
    path = Path(manifest.get("campaign_policy_path", "")).resolve()
    expected = manifest.get("campaign_policy_sha256", "")
    if not base.HEX64.fullmatch(expected) or not path.is_file():
        raise base.GateRefusal("campaign policy path or SHA-256 is invalid")
    observed = base.sha256_file(path)
    if observed != expected:
        raise base.GateRefusal("campaign policy digest differs from the frozen manifest")
    try:
        policy = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise base.GateRefusal(f"campaign policy cannot be read: {exc}") from exc
    if not isinstance(policy, dict) or policy.get("schema") != "genesis.atlas.campaign-policy/v1":
        raise base.GateRefusal("unsupported campaign policy schema")
    if policy.get("campaign_id") != manifest.get("campaign_id"):
        raise base.GateRefusal("campaign identity differs from the policy")
    if base.canonical(policy.get("ledger", "")) != base.canonical(manifest["ledger"]):
        raise base.GateRefusal("ledger path differs from the immutable policy")
    if base.canonical(policy.get("output_root", "")) != base.canonical(manifest["output_root"]):
        raise base.GateRefusal("output root differs from the immutable policy")
    policy_roots = base.root_set(policy.get("accounting_roots", []))
    manifest_roots = base.root_set([manifest["output_root"], *manifest["accounting_roots"]])
    if policy_roots != manifest_roots:
        raise base.GateRefusal("accounting roots differ from the immutable policy")
    if policy.get("limits") != manifest.get("limits"):
        raise base.GateRefusal("resource limits differ from the immutable policy")
    offsets = manifest.get("resource_offsets", {})
    if policy.get("resource_offsets") != offsets:
        raise base.GateRefusal("historical resource offsets differ from the immutable policy")
    # Policy is itself a bound artifact; metadata alone is not enough.
    bindings = {base.canonical(item["path"]): item["sha256"] for item in manifest["bindings"]}
    if bindings.get(base.canonical(path)) != observed:
        raise base.GateRefusal("campaign policy file is not included in the bound artifact set")
    return policy


def read_manifest_v3(path: Path, expected_sha256: str) -> dict:
    manifest = BASE_READ_MANIFEST(path, expected_sha256)
    verify_campaign_policy(manifest)
    return manifest


def preflight_v3(manifest: dict):
    next_index, header, rows = BASE_PRELIGHT(manifest)
    policy_sha = manifest["campaign_policy_sha256"]
    if header is not None:
        header_pin = header.get("campaign_policy_sha256")
        pins = [row for row in rows if row.get("record_type") == "campaign_policy_bind"]
        if header_pin is not None:
            if (header_pin != policy_sha or header.get("campaign_id") != manifest["campaign_id"]
                    or header.get("campaign_limits") != manifest["limits"]):
                raise base.GateRefusal("campaign header is pinned to a different immutable policy")
        elif pins and (len(pins) != 1 or pins[0].get("policy_sha256") != policy_sha
                       or pins[0].get("campaign_id") != manifest["campaign_id"]
                       or pins[0].get("limits") != manifest["limits"]):
            raise base.GateRefusal("append-only policy pin differs or is duplicated")
    return next_index, header, rows


def build_supervisor_args_v3(manifest: dict, manifest_path: Path, manifest_sha256: str) -> list[str]:
    command = BASE_BUILD_SUPERVISOR_ARGS(manifest, manifest_path, manifest_sha256)
    separator = command.index("--")
    command[separator:separator] = [
        "--campaign-id", manifest["campaign_id"],
        "--campaign-policy", manifest["campaign_policy_path"],
        "--policy-sha256", manifest["campaign_policy_sha256"],
    ]
    return command


def assert_row_qualified_v3(manifest: dict, rows: list[dict], expected_index: int, process_exit: int) -> dict:
    starts = [row for row in rows if row.get("record_type") == "invocation_start"
              and row.get("invocation_index") == expected_index]
    completions = [row for row in rows if row.get("record_type") == "invocation"
                   and row.get("invocation_index") == expected_index]
    if len(starts) != 1 or len(completions) != 1:
        raise base.GateRefusal("expected exactly one durable start and completion row")
    row = completions[0]
    if row.get("supervisor_version") != "atlas-supervisor/v3":
        raise base.GateRefusal("ledger does not identify Supervisor v3")
    if row.get("campaign_policy_sha256") not in (None, manifest["campaign_policy_sha256"]):
        raise base.GateRefusal("invocation campaign policy digest changed")
    if row.get("job_empty_confirmed") is not True or row.get("job_active_processes_final") != 0:
        raise base.GateRefusal("job completion or descendant termination is not confirmed")
    if row.get("write_measurement_complete") is not True:
        raise base.GateRefusal("job write/resource measurement is unknown")
    if row.get("postflight_violations") != []:
        raise base.GateRefusal("postflight detected resource or containment violation")
    if row.get("disk_growth_ceiling_crossed") is not False:
        raise base.GateRefusal("cumulative disk growth crossed or was not measured below the ceiling")
    if row.get("output_ceiling_crossed") is not False:
        raise base.GateRefusal("cumulative output crossed or was not measured below the ceiling")
    # Reuse V2's binding, identity, commit and inherited-offset checks. V3 version and new
    # containment fields above are checked independently before adapting its version predicate.
    shadow_rows = copy.deepcopy(rows)
    for shadow in shadow_rows:
        if shadow.get("record_type") == "invocation" and shadow.get("invocation_index") == expected_index:
            shadow["supervisor_version"] = "atlas-supervisor/v2"
    result = BASE_ASSERT_ROW_QUALIFIED(manifest, shadow_rows, expected_index, process_exit)
    result["supervisor_version"] = "atlas-supervisor/v3"
    result["campaign_id"] = manifest["campaign_id"]
    result["campaign_policy_sha256"] = manifest["campaign_policy_sha256"]
    result["job_empty_confirmed"] = True
    result["job_active_processes_final"] = 0
    result["postflight_violations"] = []
    return result


def main(argv: list[str] | None = None) -> int:
    base.read_manifest = read_manifest_v3
    base.preflight = preflight_v3
    base.build_supervisor_args = build_supervisor_args_v3
    base.assert_row_qualified = assert_row_qualified_v3
    return base.main(argv)


if __name__ == "__main__":
    raise SystemExit(main())

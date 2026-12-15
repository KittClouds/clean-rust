"""Validate E4's operational CPU fence and source-only replay interface.

No protected artifacts, scoring outputs, weights or model processes are read or
executed. The frozen replay receipt guard is exercised only with synthetic dicts.
"""
import ast
import ctypes
import json
import os
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

PREFIX = "chief-e4-cpu-replay-preflight-20261019-v1"
OUT = m.HERE / "inbox/20261019/e4-0-operational-handoff-v1"
RESOURCE = "cpu.library.local.e4-scoring.v1"
AUDITOR = m.old.LAB / "source/scripts/e4_independent_audit_v04/replay.py"
RUNNER = m.old.LAB / "source/scripts/e4_fresh_scorer_ledger_v01/run_scoring.py"
AUDITOR_HASH = "sha256:fc2d49b6efe7b300b425d8a69858f4256da7218a400872d2560798456a44b421"
RUNNER_HASH = "sha256:a5741b45e15df917105d94428d83925aa1ad6615c3b9cbad774da212223992e2"


def save(name, payload):
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(payload))
    return path


def replay_boundary_diagnostic():
    auditor = m.old.require_digest(AUDITOR, AUDITOR_HASH)
    runner = m.old.require_digest(RUNNER, RUNNER_HASH)
    producer_source, auditor_source = RUNNER.read_text(), AUDITOR.read_text()
    producer_ast, auditor_ast = ast.parse(producer_source), ast.parse(auditor_source)
    function = next(n for n in producer_ast.body if isinstance(n, ast.FunctionDef) and n.name == "execute_scoring")
    assignments = [n for n in ast.walk(function) if isinstance(n, ast.Assign)
                   and any(isinstance(t, ast.Name) and t.id == "terminal" for t in n.targets)]
    m.require(len(assignments) == 1 and isinstance(assignments[0].value, ast.Dict), "producer terminal shape changed")
    terminal_node = assignments[0].value
    keys = [ast.literal_eval(k) for k in terminal_node.keys]
    actual_constants = {}
    for key, value in zip(keys, terminal_node.values):
        if isinstance(value, ast.Constant):
            actual_constants[key] = value.value
    m.require("primary_label_file_open_count" not in keys, "legacy field is actually produced")
    m.require(actual_constants["scorer_materialized_file_open_count"] == 1
              and actual_constants["ledger_panel_open_event_count"] == 1
              and actual_constants["heldout_template_rows_inferred"] == 0, "actual producer boundary differs")
    audit_fn = next(n for n in auditor_ast.body if isinstance(n, ast.FunctionDef) and n.name == "audit_scoring_stage")
    guards = [n for n in audit_fn.body if isinstance(n, ast.If)
              and "primary_label_file_open_count" in ast.unparse(n.test)]
    m.require(len(guards) == 1, "ambiguous frozen receipt guard")
    guard = guards[0]
    namespace = {"AuditError": RuntimeError}
    module = ast.Module(body=[guard], type_ignores=[])
    compiled = compile(ast.fix_missing_locations(module), str(AUDITOR), "exec")

    def check(terminal):
        try:
            exec(compiled, {**namespace, "terminal": terminal})
            return {"accepted": True}
        except RuntimeError as exc:
            return {"accepted": False, "error": str(exc)}

    production = check(actual_constants)
    legacy_control = check({**actual_constants, "primary_label_file_open_count": 1})
    invalid_control = check({**actual_constants, "primary_label_file_open_count": 0})
    m.require(not production["accepted"] and legacy_control["accepted"] and not invalid_control["accepted"],
              "synthetic receipt disagreement not reproduced")
    return {"status": "DEMONSTRATED_PRECONTACT_REPLAY_RECEIPT_CONTRACT_MISMATCH",
            "scorer": runner, "auditor": auditor,
            "producer_terminal_line": assignments[0].lineno, "producer_terminal_fields": keys,
            "auditor_guard_line": guard.lineno,
            "auditor_guard_source": ast.get_source_segment(auditor_source, guard),
            "production_schema_synthetic_guard_result": production,
            "legacy_field_control": legacy_control, "invalid_count_control": invalid_control,
            "source_modified": False, "scientific_artifact_read": False,
            "models_executed": False, "full_replay_invoked": False,
            "diagnostic_limit": "Exact receipt guard reproduced in isolation; no claim of complete evaluator certification."}


def host_memory():
    class Memory(ctypes.Structure):
        _fields_ = [("length", ctypes.c_ulong), ("load", ctypes.c_ulong),
                    *[(name, ctypes.c_ulonglong) for name in
                      ("physical_total", "physical_available", "page_total", "page_available",
                       "virtual_total", "virtual_available", "extended_available")]]
    memory = Memory()
    memory.length = ctypes.sizeof(memory)
    m.require(bool(ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(memory))), "host memory query failed")
    return {"physical_total_bytes": memory.physical_total,
            "physical_available_bytes": memory.physical_available,
            "logical_processors": os.cpu_count()}


def main():
    m.require(not OUT.exists(), "create-only handoff inspection already exists")
    prior = m.strict_json((m.OUT / "LEDGER-RECEIPT-v3.json").read_bytes())
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    actor = m.KammiClient(client.base_url, (m.old.OP / (m.old.ACTOR + ".secret")).read_text().strip())
    status, snapshot = m.settled_status(client), m.follow_metadata()
    m.require(status["journal_head"] == snapshot["head"] and status["flight_gate"] == "OPEN"
              and status["acceptance_identity"] == m.ACCEPTANCE, "current Library preflight differs")
    m.require(datetime.fromisoformat(prior["authorization_expires_utc"]) > datetime.now(timezone.utc),
              "scoring-stage authority expired; no resource or grant issued")
    authorizations = [r for r in snapshot["records"] if r["event_id"] == prior["authorization_event"]]
    m.require(len(authorizations) == 1 and authorizations[0]["type"] == "AuthorizationIssued"
              and authorizations[0]["payload"]["spec_bindings"] == {"SCIENTIFIC": m.SCIENTIFIC, "EXECUTION": m.EXECUTION},
              "stage authority differs")
    policies = [r for r in snapshot["records"] if r["type"] == "PolicyRegistered"
                and r["payload"].get("stage_id") == m.old.STAGE]
    m.require(policies[-1]["payload"]["policy_hash"] == m.POLICY, "current policy differs")
    diagnostic = replay_boundary_diagnostic()
    diagnostic_path = save("REPLAY-BOUNDARY-DIAGNOSTIC-v1.json", diagnostic)
    memory = host_memory()
    m.require(memory["physical_total_bytes"] >= 25769803776, "host smaller than frozen working-set ceiling")
    body = {"resource_id": RESOURCE, "kind": "CPU_POOL", "host": "local",
            "constraints": {"role": "operational", "workload": "e4-0-frozen-primary-scoring",
                            "cuda": "not-used", "logical_processors": str(memory["logical_processors"]),
                            "max_concurrent_leases": "1", "working_set_ceiling_bytes": "25769803776",
                            "execution_spec": m.EXECUTION,
                            "memory_enforcement": "frozen runner checks measured peak; no OS memory reservation",
                            "fencing": "Ledger lease fence; unrelated host processes are not isolated"},
            "request_id": PREFIX + ":resource:register"}
    resource = client.call("POST", "/v1/resources", body)
    grant_body = {"grant_id": PREFIX + "-acquire-lease", "actor_id": m.old.ACTOR,
                  "action": "acquire_lease", "run_id": m.old.RUN, "stage_id": m.old.STAGE,
                  "policy_hash": m.POLICY, "expires_utc": prior["authorization_expires_utc"],
                  "request_id": PREFIX + ":grant:acquire-lease"}
    grant = client.call("POST", "/v1/grants", grant_body)
    lease = actor.acquire_lease({"resource_id": RESOURCE, "run_id": m.old.RUN, "stage_id": m.old.STAGE,
                                "actor_id": m.old.ACTOR, "purpose": "e4_scoring_cpu_fence_preflight",
                                "ttl_seconds": 300, "request_id": PREFIX + ":lease:probe"})
    m.require(lease["receipt"]["decision"] == "GRANTED", "CPU fence validation lease denied")
    identifier, fence = lease["receipt"]["lease_id"], lease["receipt"]["fencing_token"]
    validate = {"resource_id": RESOURCE, "actor_id": m.old.ACTOR, "run_id": m.old.RUN, "fencing_token": fence}
    try:
        valid = actor.call("POST", f"/v1/leases/{identifier}/validate", validate)
        wrong = actor.call("POST", f"/v1/leases/{identifier}/validate", {**validate, "fencing_token": fence + 1})
        m.require(valid["valid"] is True and wrong["valid"] is False, "live CPU fencing failed")
    finally:
        released = actor.call("POST", f"/v1/leases/{identifier}/release",
                              {"actor_id": m.old.ACTOR, "fencing_token": fence,
                               "request_id": PREFIX + ":lease:release-probe"})
    stale = actor.call("POST", f"/v1/leases/{identifier}/validate", validate)
    m.require(stale["valid"] is False, "released CPU fence remains valid")
    report = {"schema": "CHIEF_E4_0_OPERATIONAL_HANDOFF_PREFLIGHT_V1",
              "status": "CPU_RESOURCE_VALIDATED_SCORING_HELD_FOR_FROZEN_REPLAY_COMPATIBILITY",
              "recorded_utc": datetime.now(timezone.utc).isoformat(),
              "authorization_event": prior["authorization_event"],
              "authorization_expires_utc": prior["authorization_expires_utc"],
              "library_acceptance": m.ACCEPTANCE, "resource_registration": {"body": body, "response": resource},
              "host_observation": memory, "acquire_lease_grant": {"body": grant_body, "response": grant},
              "fencing_probe": {"lease": lease, "live": valid, "wrong_fence": wrong,
                                "release": released, "released_fence": stale},
              "replay_boundary_diagnostic_sha256": m.raw_id(diagnostic_path.read_bytes()),
              "panel_grant_issued": False, "execution_grant_issued": False,
              "protected_bytes_read": False, "panel_opened": False, "scoring_started": False,
              "gate_a_terminal": False, "e4_01_entry_open": False,
              "required_resolution": "Versioned frozen-auditor receipt compatibility ruling before protected contact; retain original scorer and all scientific bytes.",
              "tool_sha256": m.raw_id(Path(__file__).read_bytes())}
    report_path = save("CPU-AND-HANDOFF-PREFLIGHT-v1.json", report)
    registered = []
    for name, path in [("diagnostic", diagnostic_path), ("preflight", report_path), ("tool", Path(__file__))]:
        a = client.register_file(path, "chief-e4-operational-preflight", "chief-kammi", PREFIX + ":artifact:" + name)
        m.require(a["artifact_id"] == m.raw_id(path.read_bytes()), "registered diagnostic differs")
        registered.append(a)
    seal = client.create_seal([a["artifact_id"] for a in registered], [prior["decision_seal_root"]],
                              "chief-kammi", PREFIX + ":seal:preflight")
    final = m.settled_status(client)
    receipt = {"status": report["status"], "resource_id": RESOURCE, "resource_fencing": "PASS",
               "preflight_artifact_id": registered[1]["artifact_id"], "seal_root": seal["root"],
               "journal_head": final["journal_head"], "projection_head": final["projection_head"],
               "cpu_lease_released": True, "protected_bytes_read": False,
               "panel_opened": False, "scoring_started": False, "e4_01_entry_open": False}
    save("LEDGER-RECEIPT-v1.json", receipt)
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()

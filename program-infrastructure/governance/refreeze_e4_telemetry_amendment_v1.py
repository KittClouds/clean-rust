"""Register approved nonnumerical amendments and refresh exact stage bindings.

Create-only; no protected source access, panel grant, lease or execution.
"""
import copy
import json
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m
from qualify_e4_ledger_replay_v2 import BUNDLE, FREEZE_ROOT, RUNNER_ROOT, ident, verify_amendment

OUT = m.HERE / "inbox/20261019/e4-0-telemetry-refreeze-v1"
PREFIX = "chief-e4-telemetry-refreeze-20261019-v1"
OLD_STOP = "sha256:32a81befd204e3665cb9bcaf048d3da3096ca78d211e97a168652facb0ed6473"


def emit(name, value):
    path = OUT / name
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def register(client, path, suffix):
    receipt = client.register_file(path, "chief-e4-approved-compatibility", "chief-kammi", PREFIX + ":artifact:" + suffix)
    m.require(receipt["artifact_id"] == m.raw_id(path.read_bytes()), "artifact bytes differ")
    return receipt["artifact_id"]


def verify_sources(native):
    checked = []
    for source in native["source_files"]:
        path = Path(source["path"])
        if path.name == "primary-panel-e4-v01.jsonl":
            m.require(source["sha256"] == m.old.PANEL_SHA256 and source["bytes"] == m.old.PANEL_BYTES,
                      "reserved primary differs")
            m.require(not path.exists() and not path.is_symlink(), "primary already staged")
            checked.append({**source, "status": "RESERVED_NOT_OPENED"})
        else:
            m.require(ident(path) == source, "source mismatch: " + str(path))
            checked.append({**source, "status": "EXACT_MATCH"})
    m.require(len(checked) == 35, "source membership differs")
    for flag in ("--invocation", "--delivery"):
        m.require(not Path(native["command"][native["command"].index(flag) + 1]).exists(), "sidecar already exists")
    m.require(not Path(native["output_root"]).exists(), "output already exists")
    return checked


def main():
    m.require(not OUT.exists(), "create-only refreeze already exists")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    actor = m.KammiClient(client.base_url, (m.old.OP / (m.old.ACTOR + ".secret")).read_text().strip())
    try:
        verify_amendment()
        cert_path = FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json"
        cert = m.strict_json(cert_path.read_bytes())
        m.require(cert["status"] == "PASS" and cert["production_numerical_gates_unchanged"]
                  and cert["source_manifest"] == ident(BUNDLE), "synthetic certificate binding differs")
        frozen = m.strict_json(BUNDLE.read_bytes())
        for source in frozen["sources"] + frozen["scoring_sources"]:
            m.require(ident(Path(source["path"])) == source, "certified source changed")
        status = m.settled_status(client)
        m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE,
                  "live acceptance differs")
        snapshot = m.follow_metadata()
        m.require(not any(r["type"] == "ExposureOpened" and
                         (r["payload"].get("run_id") == m.old.RUN or r["payload"].get("panel_id") == m.old.PANEL)
                         for r in snapshot["records"]), "primary already exposed")
        m.require(not any(r["type"] == "AttemptStarted" and r["payload"].get("stage_id") == m.old.STAGE
                         for r in snapshot["records"]), "scoring already started")
        policies = [r for r in snapshot["records"] if r["type"] == "PolicyRegistered"
                    and r["payload"].get("stage_id") == m.old.STAGE]
        m.require(policies[-1]["payload"]["policy_hash"] == m.POLICY, "policy changed")
        for path, expected in m.old.EXPECTED.items():
            m.old.require_digest(path, expected)
        native = m.strict_json(m.old.NATIVE.read_bytes())
        sys.path.insert(0, str(RUNNER_ROOT))
        import ledger_adapter as adapter
        wrapper = m.strict_json(m.old.WRAPPER.read_bytes())
        m.require(wrapper["scope"] == adapter.EXPECTED_SCOPE, "handoff scope mismatch")
        population = wrapper["frozen_identity"]["population"]
        for key, constant in [("primary_artifact_id", "PRIMARY_LABEL_ARTIFACT_ID"),
                              ("population_root_sha256", "POPULATION_ROOT_SHA256"),
                              ("source_sha256", "PRIMARY_LABEL_SOURCE_SHA256"),
                              ("source_bytes", "PRIMARY_LABEL_SOURCE_BYTES"), ("rows", "PRIMARY_LABEL_ROWS")]:
            m.require(population[key] == getattr(adapter, constant), "handoff field mismatch: " + key)
        amended = copy.deepcopy(native)
        for source in amended["source_files"]:
            if Path(source["path"]).parent.name == "e4_fresh_scorer_ledger_v01":
                source.update(ident(RUNNER_ROOT / Path(source["path"]).name))
        amended["command"][1] = str(RUNNER_ROOT / "run_scoring.py")
        amended["cwd"] = str(RUNNER_ROOT)
        # Prove the execution amendment changes only the two source locations,
        # runner bytes, entrypoint location and working directory.
        restored = copy.deepcopy(amended)
        restored["command"] = native["command"]
        restored["cwd"] = native["cwd"]
        restored["source_files"] = [old if Path(old["path"]).parent.name == "e4_fresh_scorer_ledger_v01" else new
                                    for old, new in zip(native["source_files"], amended["source_files"])]
        m.require(restored == native, "unapproved native execution change")
        checked = verify_sources(amended)
        spec_path = emit("KAMMI-LOCAL-EXECUTION-telemetry-v02.json", amended)
        decision = emit("OWNER-AMENDMENTS-v1.json", {
            "schema": "CHIEF_E4_APPROVED_NONNUMERICAL_AMENDMENTS_V1",
            "owner_decisions": ["Approve receipt-only amendment and synthetic rehearsal",
                                "Approve telemetry-only version and fresh rehearsal"],
            "changes": ["Separate strict Ledger receipt auditor", "Windows GetProcessMemoryInfo ctypes signature only"],
            "original_execution": m.EXECUTION, "amended_execution": m.raw_id(spec_path.read_bytes()),
            "scientific_contract_unchanged": m.SCIENTIFIC, "original_files_and_failed_rehearsal_preserved": True,
            "no_numerical_change": True, "no_protected_panel_access": True,
            "live_acceptance": m.ACCEPTANCE, "synthetic_certification": ident(cert_path)})
        verification = emit("SOURCE-VERIFICATION-v1.json", {"sources": checked, "status": "PASS",
                            "journal_head_before": snapshot["head"], "acceptance": m.ACCEPTANCE})
        paths = [decision, verification, spec_path, cert_path, BUNDLE, Path(__file__),
                 Path(cert["fixture_generator"]["path"]), Path(cert["replay_receipt"]["path"]),
                 *[Path(s["path"]) for s in frozen["sources"] + frozen["scoring_sources"]]]
        ids = [register(client, path, str(i)) for i, path in enumerate(dict.fromkeys(paths))]
        amended_id = m.raw_id(spec_path.read_bytes())
        seal = client.create_seal(ids + [m.SCIENTIFIC], [m.SPEC_ROOT, OLD_STOP], "chief-kammi", PREFIX + ":seal:amendment")
        expiry = (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat()
        for action in ("bind_spec", "authorize_stage", "acquire_lease"):
            request = {"grant_id": PREFIX + "-" + action, "actor_id": m.old.ACTOR, "action": action,
                       "run_id": m.old.RUN, "stage_id": m.old.STAGE, "policy_hash": m.POLICY,
                       "expires_utc": expiry, "request_id": PREFIX + ":grant:" + action}
            emit("GRANT-" + action + ".json", {"request": request, "response": client.call("POST", "/v1/grants", request)})
        for kind, artifact_id in [("SCIENTIFIC", m.SCIENTIFIC), ("EXECUTION", amended_id)]:
            result = actor.call("POST", "/v1/specs/bind", {"run_id": m.old.RUN, "stage_id": m.old.STAGE,
                      "actor_id": m.old.ACTOR, "spec_kind": kind, "artifact_id": artifact_id,
                      "seal_root": seal["root"], "request_id": PREFIX + ":bind:" + kind})
            emit("BIND-" + kind + ".json", result)
        emit("VERIFY-FOR-RUN.json", actor.call("POST", f"/v1/seals/{seal['root']}/verify-for-run",
              {"run_id": m.old.RUN, "stage_id": m.old.STAGE, "actor_id": m.old.ACTOR,
               "request_id": PREFIX + ":verify"}))
        check = actor.call("POST", "/v1/policy/check", {"actor_id": m.old.ACTOR, "run_id": m.old.RUN,
                          "stage_id": m.old.STAGE, "request_id": PREFIX + ":policy-check"})
        emit("POLICY-CHECK.json", check)
        m.require(check["receipt"]["decision"] == "AUTHORIZED", "policy denied")
        verify_sources(amended)
        auth_expiry = (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat()
        auth = actor.authorization_request({"actor_id": m.old.ACTOR, "run_id": m.old.RUN, "stage_id": m.old.STAGE,
                     "expires_utc": auth_expiry, "request_id": PREFIX + ":authorize"})
        auth_path = emit("AUTHORIZATION.json", auth)
        m.require(auth["receipt"]["decision"] == "AUTHORIZED" and auth["library_acceptance"] == m.ACCEPTANCE
                  and auth["receipt"]["spec_bindings"] == {"SCIENTIFIC": m.SCIENTIFIC, "EXECUTION": amended_id},
                  "authorization differs")
        auth_id = register(client, auth_path, "authorization-receipt")
        decision_seal = client.create_seal([auth_id], [seal["root"]], "chief-kammi", PREFIX + ":seal:authority")
        result = {"status": "AMENDED_SCORING_STAGE_AUTHORIZED_NO_PANEL_ACCESS", "execution_spec": amended_id,
                  "execution_spec_path": str(spec_path), "amendment_seal": seal["root"],
                  "authorization_event": auth["event_id"], "authorization_expires_utc": auth_expiry,
                  "decision_seal_root": decision_seal["root"], "library_acceptance": m.ACCEPTANCE,
                  "synthetic_certification": ident(cert_path), "panel_opened": False, "e4_01_entry_open": False}
        emit("LEDGER-RECEIPT.json", result)
        print(json.dumps(result, indent=2), flush=True)
    except Exception as exc:
        emit("STOP-NO-RETRY.json", {"error": type(exc).__name__ + ": " + str(exc), "panel_opened": False})
        raise


if __name__ == "__main__":
    main()

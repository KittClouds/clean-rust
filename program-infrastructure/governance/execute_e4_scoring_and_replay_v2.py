"""Chief's one-shot E4 scoring and separately authorized amended replay handoff.

Uses the existing Library grants, leases, panel gateway and local executor. The
scientific scorer, populations, readouts and thresholds remain frozen. On any
failure preserve the stop; there is no scoring retry or postcontact repair.
"""
import base64
import hashlib
import json
import os
import subprocess
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m
from qualify_e4_ledger_replay_v2 import BUNDLE, FREEZE_ROOT, verify_amendment

PREFIX = "chief-e4-terminal-execution-20261019-v2"
OUT = m.HERE / "inbox/20261019/e4-0-terminal-execution-v2"
RUN_ROOT = Path(r"D:\codex-runs\fas-frozen-observer-bundle-engineering-v01")
CPU = "cpu.library.local.e4-scoring.v1"
GLOBAL_PYTHON = Path(r"C:\Users\shuga\AppData\Local\Programs\Python\Python313\python.exe")
SUPERVISOR_PYTHON = m.INFRA / "kammi-ledger/.venv/Scripts/python.exe"
REPLAY_STAGE = "E4_0_INDEPENDENT_SCORING_REPLAY_LEDGER_V1"
REPLAY_ROOT = RUN_ROOT / "e4-0-replay-output-v01"
REFREEZE = m.HERE / "inbox/20261019/e4-0-telemetry-refreeze-v1/LEDGER-RECEIPT.json"


def emit(name, value):
    path = OUT / name
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(m.canonical(value))
    return path


def identity(path):
    sha, count = m.old.digest(path)
    return {"path": str(path.resolve()), "sha256": sha, "bytes": count}


def artifact(client, path, name):
    result = client.register_file(path, "chief-e4-terminal-execution", "chief-kammi", PREFIX + ":artifact:" + name)
    m.require(result["artifact_id"] == m.raw_id(path.read_bytes()), "registered control artifact differs")
    return result["artifact_id"]


def grant(client, stage, policy, action, expiry, suffix):
    request = {"grant_id": PREFIX + "-" + suffix + "-" + action,
               "actor_id": m.old.ACTOR, "run_id": m.old.RUN, "stage_id": stage,
               "action": action, "policy_hash": policy, "expires_utc": expiry,
               "request_id": PREFIX + ":grant:" + suffix + ":" + action}
    response = client.call("POST", "/v1/grants", request)
    emit("GRANT-" + suffix + "-" + action + ".json", {"request": request, "response": response})
    return response


def scope(request):
    return {k: v for k, v in request.items() if k not in {"attempt_id", "request_id"}}


def acquire(actor, stage, suffix):
    result = actor.acquire_lease({"resource_id": CPU, "run_id": m.old.RUN, "stage_id": stage,
                                  "actor_id": m.old.ACTOR, "purpose": "e4_0_" + suffix,
                                  "ttl_seconds": 1800, "request_id": PREFIX + ":lease:" + suffix})
    emit("LEASE-" + suffix + ".json", result)
    m.require(result["receipt"]["decision"] == "GRANTED", "operational CPU lease denied")
    return result["receipt"]


def release_if_live(actor, lease, suffix):
    body = {"actor_id": m.old.ACTOR, "run_id": m.old.RUN, "resource_id": CPU,
            "fencing_token": lease["fencing_token"]}
    valid = actor.call("POST", f"/v1/leases/{lease['lease_id']}/validate", body)
    if valid["valid"]:
        actor.call("POST", f"/v1/leases/{lease['lease_id']}/release",
                   {"actor_id": m.old.ACTOR, "fencing_token": lease["fencing_token"],
                    "request_id": PREFIX + ":release-on-stop:" + suffix})


def execute_worker(actor, request, spec, suffix):
    request_path = emit("WORKER-REQUEST-" + suffix + ".json", request)
    receipt_root = RUN_ROOT / ("e4-0-" + suffix + "-ledger-receipts-v01")
    m.require(not receipt_root.exists(), "worker receipt root already exists")
    resolved = actor.call("POST", "/v1/local/resolve", scope(request), timeout_seconds=180)
    m.require(resolved["valid"] and resolved["execution_spec"] == spec, "live execution resolve differs")
    env = {**os.environ, "KAMMI_URL": actor.base_url, "PYTHONDONTWRITEBYTECODE": "1",
           "KAMMI_ACTOR_TOKEN_FILE": str(m.old.OP / (m.old.ACTOR + ".secret"))}
    with (OUT / (suffix + "-supervisor.stdout.log")).open("xb") as stdout, (OUT / (suffix + "-supervisor.stderr.log")).open("xb") as stderr:
        process = subprocess.Popen([str(SUPERVISOR_PYTHON), "-B", "-m", "ledgerd.local_client",
                                    "--request", str(request_path), "--receipt-root", str(receipt_root)],
                                   cwd=m.INFRA / "kammi-ledger", env=env, stdin=subprocess.DEVNULL,
                                   stdout=stdout, stderr=stderr, creationflags=subprocess.CREATE_NO_WINDOW)
        print(json.dumps({"phase": suffix + "-running", "supervisor_pid": process.pid,
                          "receipt_root": str(receipt_root)}), flush=True)
        code = process.wait()
    m.require(code == 0, suffix + " worker failed; preserve receipts; no retry")
    result = m.strict_json((receipt_root / "RESULT.json").read_bytes())
    finish = m.strict_json((receipt_root / "FINISH.json").read_bytes())
    release = m.strict_json((receipt_root / "RELEASE.json").read_bytes())
    m.require(result["status"] == "OUTPUTS_REGISTERED" and finish["outcome"] == "COMPLETE", "worker completion not coherent")
    m.require(set(result["outputs"]) == set(spec["expected_outputs"]), "worker output inventory differs")
    actual_files = {p.relative_to(Path(spec["output_root"])).as_posix()
                    for p in Path(spec["output_root"]).rglob("*") if p.is_file()}
    m.require(actual_files == set(spec["expected_outputs"]), "undeclared worker output")
    for name, record in result["outputs"].items():
        found = identity(Path(spec["output_root"]) / name)
        m.require(found["sha256"] == record["artifact_id"] and found["bytes"] == record["bytes"], "worker bytes differ from registered output")
    stale = actor.call("POST", f"/v1/leases/{request['lease_id']}/validate",
                        {"actor_id": m.old.ACTOR, "run_id": m.old.RUN, "resource_id": CPU,
                         "fencing_token": request["fencing_token"]})
    m.require(stale["valid"] is False, "released worker fence remains valid")
    custody = {"result": result, "finish": finish, "release": release,
               "released_fence": stale, "original_outputs_verified": True,
               "coarse_launch_telemetry": "Existing executor records a conservative MODEL launch marker; this job only performs frozen CPU readout arithmetic."}
    emit("CUSTODY-" + suffix + ".json", custody)
    return custody


def scientific_preflight(client, authorization):
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "current acceptance differs")
    remaining = (datetime.fromisoformat(authorization["authorization_expires_utc"]) - datetime.now(timezone.utc)).total_seconds()
    m.require(remaining > 7500, "stage authority does not cover the frozen 7200-second timeout plus handoff margin; renew before contact")
    snapshot = m.follow_metadata()
    m.require(snapshot["head"] == status["journal_head"], "journal moved during preflight")
    policies = [r for r in snapshot["records"] if r["type"] == "PolicyRegistered" and r["payload"].get("stage_id") == m.old.STAGE]
    m.require(policies[-1]["payload"]["policy_hash"] == m.POLICY, "scoring policy differs")
    m.require(not any(r["type"] == "ExposureOpened" and
                     (r["payload"].get("run_id") == m.old.RUN or r["payload"].get("panel_id") == m.old.PANEL)
                     for r in snapshot["records"]), "primary panel already spent")
    m.require(not any(r["type"] == "AttemptStarted" and r["payload"].get("stage_id") == m.old.STAGE
                     for r in snapshot["records"]), "scoring attempt already exists")
    binding = m.strict_json(REFREEZE.read_bytes())
    spec_path = Path(binding["execution_spec_path"])
    native = m.strict_json(spec_path.read_bytes())
    m.require(m.raw_id(spec_path.read_bytes()) == binding["execution_spec"], "scoring spec differs")
    m.old.require_digest(m.old.WRAPPER, m.old.EXPECTED[m.old.WRAPPER])
    for source in native["source_files"]:
        path = Path(source["path"])
        if path.name == "primary-panel-e4-v01.jsonl":
            m.require(not path.exists(), "staged panel is not fresh")
        else:
            m.require(identity(path) == source, "scoring source identity changed")
    m.require(not Path(native["output_root"]).exists(), "scoring output root already exists")
    for flag in ("--invocation", "--delivery"):
        m.require(not Path(native["command"][native["command"].index(flag) + 1]).exists(), "dynamic handoff already exists")
    closure = client.lineage(m.SPEC_ROOT)
    m.require(closure["entry_count"] == 69, "prepared source closure differs")
    return native


def score(client, actor, authorization, amendment_seal):
    native = scientific_preflight(client, authorization)
    expiry = authorization["authorization_expires_utc"]
    for action in ("open_panel", "execute_local"):
        grant(client, m.old.STAGE, m.POLICY, action, expiry, "scoring")
    lease = acquire(actor, m.old.STAGE, "scoring")
    request = {"actor_id": m.old.ACTOR, "run_id": m.old.RUN, "stage_id": m.old.STAGE,
               "authorization_id": authorization["authorization_event"], "lease_id": lease["lease_id"],
               "resource_id": CPU, "fencing_token": lease["fencing_token"],
               "attempt_id": "frozen-fabrique.e4-0.scoring.supervised.v1", "request_id": PREFIX + ":execute:scoring"}
    try:
        m.require(actor.call("POST", "/v1/local/validate", scope(request))["valid"], "current grants/CPU fence do not validate")
        wrapper = m.strict_json(m.old.WRAPPER.read_bytes())
        population = wrapper["frozen_identity"]["population"]
        source = Path(population["provenance_only_source_path"])
        m.require(source.is_file() and not source.is_symlink() and source.stat().st_size == m.old.PANEL_BYTES,
                  "sealed primary source missing or size differs")
        imported = client.import_local_file(source, expected_sha256=m.old.PANEL_SHA256,
                                             expected_bytes=m.old.PANEL_BYTES, kind="e4-protected-primary-terminal",
                                             actor="chief-kammi", request_id=PREFIX + ":artifact:primary-cas")
        m.require(imported["artifact_id"] == m.old.PANEL_SHA256, "CAS primary identity differs")
        panel_registered = client.call("POST", "/v1/panels", {"panel_id": m.old.PANEL,
                                      "artifact_id": imported["artifact_id"], "lab": "frozen-fabrique",
                                      "request_id": PREFIX + ":panel:register"})
        emit("PANEL-REGISTRATION.json", {"artifact": imported, "registration": panel_registered,
                                         "legacy_scientific_artifact_id": population["primary_artifact_id"],
                                         "cas_artifact_id": imported["artifact_id"]})
        # Last gate before the single irreversible gateway opening.
        m.require(actor.call("POST", "/v1/local/validate", scope(request))["valid"], "authority changed before primary exposure")
        remaining = (datetime.fromisoformat(expiry) - datetime.now(timezone.utc)).total_seconds()
        m.require(remaining > 7500, "stage authority window no longer covers frozen timeout")
        opened = actor.open_panel(m.old.PANEL, {"purpose": "terminal", "run_id": m.old.RUN,
                                  "stage_id": m.old.STAGE, "actor_id": m.old.ACTOR,
                                  "authorization_id": request["authorization_id"], "request_id": PREFIX + ":panel:open-once"})
        data = base64.b64decode(opened["bytes_base64"], validate=True)
        m.require(len(data) == m.old.PANEL_BYTES and m.raw_id(data) == m.old.PANEL_SHA256
                  and data.count(b"\n") == population["rows"], "gateway panel identity or row count differs")
        paths = wrapper["ledger_and_library_handoff"]["dynamic_handoff_paths"]
        staged = Path(paths["staged_panel"])
        staged.parent.mkdir(parents=True, exist_ok=True)
        with staged.open("xb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        del data, opened["bytes_base64"]
        invocation = {"schema": "FAS_E4_0_LEDGER_SCORING_HANDOFF_V01", "status": "AUTHORIZED",
                      "run_id": m.old.RUN, "stage_id": m.old.STAGE,
                      "contract_sha256": wrapper["frozen_identity"]["contract"]["sha256"],
                      "contract_seal_manifest_sha256": wrapper["frozen_identity"]["contract"]["seal_manifest_sha256"],
                      "contract_seal_root_sha256": wrapper["frozen_identity"]["contract"]["seal_root_sha256"],
                      "predecessor_roots": wrapper["frozen_identity"]["predecessor_roots"],
                      "authority": {"authorization_id": request["authorization_id"],
                                    "grant_verification": "LEDGER_VERIFIED_BY_WORKER", "scope": wrapper["scope"]},
                      "attempt_root": wrapper["ledger_and_library_handoff"]["attempt_root"],
                      "exposure_event_id": opened["exposure_event"], "library_acceptance": m.ACCEPTANCE}
        delivery = {"schema": "FAS_E4_0_LEDGER_PANEL_MATERIALIZATION_V01", "status": "MATERIALIZED",
                    "run_id": m.old.RUN, "stage_id": m.old.STAGE, "purpose": "terminal",
                    "artifact_id": population["primary_artifact_id"], "panel_id": m.old.PANEL,
                    "panel_id_resolves_to_artifact_id": population["primary_artifact_id"],
                    "ledger_cas_artifact_id": imported["artifact_id"],
                    "artifact_id_namespace": "frozen scientific manifest alias; ledger_cas_artifact_id is the CAS identity",
                    "source_population_root_sha256": population["population_root_sha256"],
                    "source_sha256": population["source_sha256"], "source_bytes": population["source_bytes"],
                    "source_rows": population["rows"], "open_panel_event_count": 1, "escrow_panel_open_count": 0,
                    "escrow_materialized": False, "materialized_relative_path": "ledger-inputs/primary-panel-e4-v01.jsonl",
                    "exposure_event_id": opened["exposure_event"]}
        ids = [imported["artifact_id"]]
        for name, value in [("invocation", invocation), ("delivery", delivery)]:
            path = Path(paths[name])
            with path.open("xb") as stream:
                stream.write(m.canonical(value))
            ids.append(artifact(client, path, "dynamic-" + name))
        handoff = emit("SCORING-HANDOFF.json", {"request": request, "dynamic_invocation": identity(Path(paths["invocation"])),
                        "dynamic_delivery": identity(Path(paths["delivery"])), "panel_cas_artifact": imported["artifact_id"],
                        "primary_exposure_event": opened["exposure_event"], "library_acceptance": m.ACCEPTANCE,
                        "replay_amendment_seal": amendment_seal, "execution_spec": authorization["execution_spec"]})
        ids.append(artifact(client, handoff, "scoring-handoff"))
        sealed = client.create_seal(ids, [authorization["decision_seal_root"], amendment_seal],
                                    "chief-kammi", PREFIX + ":seal:scoring-handoff")
        print(json.dumps({"phase": "primary-gateway-opened-exactly-once", "handoff_seal": sealed["root"]}), flush=True)
        result = execute_worker(actor, request, native, "scoring")
        output_ids = [r["artifact_id"] for r in result["result"]["outputs"].values()]
        result_seal = client.create_seal(output_ids, [sealed["root"]], "chief-kammi", PREFIX + ":seal:raw-score-outputs")
        return native, result, result_seal["root"]
    finally:
        release_if_live(actor, lease, "scoring")


def replay(client, actor, native, score_custody, score_root, amendment_seal):
    score_output = Path(native["output_root"])
    score_seal = score_output / "score/stage-seal-v01.json"
    sealed = m.strict_json(score_seal.read_bytes())
    heads = RUN_ROOT / "e3-v02/e3-v02-seal.json"
    hseal = m.strict_json(heads.read_bytes())
    inputs = [identity(score_seal), identity(heads)]
    inputs += [identity(score_output / entry["path"]) for entry in sealed["entries"]]
    request_data = {"schema": "CHIEF_E4_LEDGER_REPLAY_REQUEST_V1", "purpose": "independent-scoring-replay",
                    "run_root": str(score_output), "score_seal_path": str(score_seal),
                    "contract_sha256": sealed["contract_sha256"], "contract_root_sha256": sealed["contract_seal_root_sha256"],
                    "expected_predecessors": sealed["exact_predecessor_roots"],
                    "feature_cache_path": str(RUN_ROOT / "e4-0-ledger-run-v02/features/V1_FINAL_POSITION.f32le"),
                    "population_manifest_path": str(RUN_ROOT / "e4-0-ledger-run-v02/features/population-row-manifest-v01.jsonl"),
                    "e3_seal_path": str(heads), "expected_e3_root": hseal["root_sha256"], "expected_rows": 149336,
                    "inputs": [], "authority": {"authorization_id": "PENDING", "grant_verification": "LEDGER_VERIFIED_BY_WORKER"}}
    inputs += [identity(Path(request_data[k])) for k in ("feature_cache_path", "population_manifest_path")]
    wanted = {f"e3_v02_{task}_{kind}" for task in ("context_identity", "entity_identity", "relation", "observed_state", "exact_target")
              for kind in ("mean", "scale", "weight", "bias")}
    inputs += [identity(Path(entry["path"])) for entry in hseal["entries"] if entry["artifact_id"] in wanted]
    request_data["inputs"] = inputs
    # The separate replay authorization is issued before the dynamic request is finalized.
    expiry = (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat()
    policy = client.call("POST", "/v1/policies", {"policy": {"schema": "KAMMI_POLICY_V1", "stage_id": REPLAY_STAGE,
                          "version": "v1", "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                          "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"}, "forbids": {}},
                          "request_id": PREFIX + ":policy:replay"})["policy_hash"]
    for action in ("bind_spec", "authorize_stage", "acquire_lease", "execute_local"):
        grant(client, REPLAY_STAGE, policy, action, expiry, "replay")
    # Source request uses no authority self-reference: executor authority is carried
    # by the separately bound worker request and verified by Library before launch.
    request_data["authority"] = {"authorization_id": "EXTERNAL_LIBRARY_EXECUTOR_AUTHORITY",
                                  "grant_verification": "LEDGER_VERIFIED_BY_WORKER"}
    config = emit("REPLAY-INPUTS.json", request_data)
    source_paths = [config, BUNDLE, *[Path(s["path"]) for s in m.strict_json(BUNDLE.read_bytes())["sources"]],
                    *[Path(s["path"]) for s in inputs], GLOBAL_PYTHON,
                    GLOBAL_PYTHON.parent / "python3.dll", GLOBAL_PYTHON.parent / "python313.dll"]
    unique_paths = list(dict.fromkeys(p.resolve() for p in source_paths))
    spec = {"schema": "KAMMI_LOCAL_EXECUTION_V1", "run_id": m.old.RUN, "stage_id": REPLAY_STAGE, "actor_id": m.old.ACTOR,
            "command": [str(GLOBAL_PYTHON), "-B", str(m.HERE / "run_e4_ledger_replay_v1.py"),
                        "--request", str(config), "--bundle", str(BUNDLE),
                        "--output", str(REPLAY_ROOT / "replay/receipt-v01.json")],
            "cwd": str(m.HERE), "source_files": [identity(p) for p in unique_paths],
            "expected_outputs": ["replay/receipt-v01.json"], "output_root": str(REPLAY_ROOT),
            "max_output_bytes": 1024 * 1024, "timeout_seconds": 7200, "poll_seconds": 5}
    spec_path = emit("REPLAY-EXECUTION-SPEC.json", spec)
    spec_id = artifact(client, spec_path, "replay-execution-spec")
    config_id = artifact(client, config, "replay-inputs")
    spec_seal = client.create_seal([m.SCIENTIFIC, spec_id, config_id], [score_root, amendment_seal],
                                   "chief-kammi", PREFIX + ":seal:replay-spec")
    for kind, identity_id in [("SCIENTIFIC", m.SCIENTIFIC), ("EXECUTION", spec_id)]:
        actor.call("POST", "/v1/specs/bind", {"run_id": m.old.RUN, "stage_id": REPLAY_STAGE, "actor_id": m.old.ACTOR,
                    "spec_kind": kind, "artifact_id": identity_id, "seal_root": spec_seal["root"],
                    "request_id": PREFIX + ":bind:replay:" + kind})
    actor.call("POST", f"/v1/seals/{spec_seal['root']}/verify-for-run",
               {"run_id": m.old.RUN, "stage_id": REPLAY_STAGE, "actor_id": m.old.ACTOR,
                "request_id": PREFIX + ":verify:replay-spec"})
    lease = acquire(actor, REPLAY_STAGE, "replay")
    try:
        authorized = actor.authorization_request({"actor_id": m.old.ACTOR, "run_id": m.old.RUN,
                      "stage_id": REPLAY_STAGE, "expires_utc": (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat(),
                      "request_id": PREFIX + ":authorize:replay"})
        emit("REPLAY-AUTHORIZATION.json", authorized)
        m.require(authorized["receipt"]["decision"] == "AUTHORIZED", "separate output-only replay authority denied")
        request = {"actor_id": m.old.ACTOR, "run_id": m.old.RUN, "stage_id": REPLAY_STAGE,
                   "authorization_id": authorized["event_id"], "lease_id": lease["lease_id"],
                   "resource_id": CPU, "fencing_token": lease["fencing_token"],
                   "attempt_id": "frozen-fabrique.e4-0.replay.ledger.v1", "request_id": PREFIX + ":execute:replay"}
        custody = execute_worker(actor, request, spec, "replay")
        report = m.strict_json((REPLAY_ROOT / "replay/receipt-v01.json").read_bytes())
        m.require(report["result"]["status"] == "PASS_INDEPENDENT_REPLAY" and report["result"]["all_checks_passed"],
                  "independent replay did not pass")
        ids = [r["artifact_id"] for r in custody["result"]["outputs"].values()]
        seal = client.create_seal(ids, [score_root, spec_seal["root"]], "chief-kammi", PREFIX + ":seal:replay-result")
        return report, seal["root"]
    finally:
        release_if_live(actor, lease, "replay")


def main():
    m.require(not OUT.exists(), "one-shot operation already has receipts; do not rerun")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    actor = m.KammiClient(client.base_url, (m.old.OP / (m.old.ACTOR + ".secret")).read_text().strip())
    try:
        verify_amendment()
        certification = m.strict_json((FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json").read_bytes())
        m.require(certification["status"] == "PASS" and certification["production_numerical_gates_unchanged"]
                  and certification["source_manifest"]["sha256"] == identity(BUNDLE)["sha256"], "synthetic certification not bound")
        authorization = m.strict_json(REFREEZE.read_bytes())
        for source in m.strict_json(BUNDLE.read_bytes())["scoring_sources"]:
            m.require(identity(Path(source["path"])) == source, "certified scoring source changed")
        decision = emit("OWNER-AMENDMENT-DECISION.json", {"schema": "CHIEF_E4_REPLAY_RECEIPT_AMENDMENT_DECISION_V1",
                         "owner_responses": ["Approve receipt-only amendment and synthetic rehearsal", "Approve telemetry-only version and fresh rehearsal"],
                         "scope": "Separate receipt auditor and Windows telemetry runner versions; numerical scoring and original files unchanged",
                         "production_synthetic_certification": identity(FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json")})
        sources = [decision, BUNDLE, FREEZE_ROOT / "SYNTHETIC-CERTIFICATION-v1.json",
                   Path(__file__), *[Path(s["path"]) for s in m.strict_json(BUNDLE.read_bytes())["sources"]]]
        ids = [artifact(client, path, "amendment-" + str(i)) for i, path in enumerate(sources)]
        amendment = client.create_seal(ids, [authorization["decision_seal_root"]], "chief-kammi", PREFIX + ":seal:amendment")
        native, score_custody, score_root = score(client, actor, authorization, amendment["root"])
        print(json.dumps({"phase": "raw-scoring-outputs-registered-and-fence-released", "root": score_root}), flush=True)
        replay_report, replay_root = replay(client, actor, native, score_custody, score_root, amendment["root"])
        # Interpretation begins only after the independent prediction/bootstrap replay agrees.
        metrics = m.strict_json((Path(native["output_root"]) / "score/metrics-v01.json").read_bytes())
        terminal = {"schema": "CHIEF_E4_0_TERMINAL_DISPOSITION_V1", "status": "E4_0_TERMINAL",
                    "contract_identity": m.SCIENTIFIC, "scoring_authorization": authorization["authorization_event"],
                    "raw_result_root": score_root, "independent_replay_root": replay_root,
                    "independent_replay": "PASS", "terminal_disposition": metrics["terminal_disposition"],
                    "viable_machine": metrics["bundle_qualified"], "passed_endpoints": metrics["passed_endpoints"],
                    "failed_endpoints": metrics["failed_endpoints"], "endpoints": metrics["endpoints"],
                    "qualification_custody_reconciled": True, "e4_01_entry_open": False,
                    "supported_region": "Registered E4 fresh-population primary seen-template CPU cached-readout comparison only",
                    "limitations": ["Template and joint truth remain escrowed", "No refit, threshold change or new population",
                                    "Independent auditor uses the owner-approved, separately identified receipt compatibility amendment",
                                    "Runner v02 uses the approved Windows telemetry signature correction; numerical logic unchanged"],
                    "recorded_utc": datetime.now(timezone.utc).isoformat()}
        path = emit("E4-0-TERMINAL-DISPOSITION-v1.json", terminal)
        terminal_id = artifact(client, path, "terminal-disposition")
        seal = client.create_seal([terminal_id], [score_root, replay_root], "chief-kammi", PREFIX + ":seal:terminal")
        status = m.settled_status(client)
        receipt = {"status": "E4_0_TERMINAL_REPLAYED_AND_SEALED", "terminal_artifact_id": terminal_id,
                   "terminal_seal_root": seal["root"], "terminal_disposition": terminal["terminal_disposition"],
                   "viable_machine": terminal["viable_machine"], "journal_head": status["journal_head"],
                   "projection_head": status["projection_head"], "e4_01_entry_open": False}
        emit("LEDGER-TERMINAL-RECEIPT.json", receipt)
        print(json.dumps(receipt, indent=2), flush=True)
    except Exception as exc:
        emit("STOP-NO-RETRY.json", {"status": "STOPPED_AND_PRESERVED", "error": type(exc).__name__ + ": " + str(exc),
                                  "recorded_utc": datetime.now(timezone.utc).isoformat(), "e4_01_entry_open": False})
        raise


if __name__ == "__main__":
    main()

"""Refresh E4-0 metadata preflight and authorize its existing scoring stage.

The journal is followed with shared read handles; the daemon remains the only
writer. Only allowlisted policy/acceptance metadata are read from CAS. Protected
panel content is neither fetched nor materialized. All outputs are create-only.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import struct
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
INFRA = HERE.parent
sys.path.insert(0, str(INFRA / "kammi-ledger"))
from ledgerd.client import KammiClient
from ledgerd.identity import canonical, raw_id, strict_json

import create_e4_scoring_live_preflight_v1 as old

OPS = INFRA / "kammi-ledger-rs-operational"
STORE = OPS / "store"
OUT = HERE / "inbox/20261019/e4-0-scoring-authority-v2"
PREFIX = "chief-e4-score-authority-20261019-v2"
ACCEPTANCE = "sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7"
POLICY = "sha256:2478b6df065e1fbc65a34d326bc33f9b636c42342cc33ed4974a0798f93eb3d3"
SPEC_ROOT = "sha256:b78318974edf607d22136279f35164c6505c8bcf9e7ba4a160f5269083f28c18"
SCIENTIFIC = "sha256:21fc77d5a288b9adef995d88f089890235f8dcb2fbc3c9e452725bb67892a22f"
EXECUTION = "sha256:d3c38aabd7da770bc3d417d48e4aa03c8d784954cd7713725842cba40c7d2e1f"
OLD_PREFLIGHT_ROOT = "sha256:f1bb23871dc97718fd4de45cc91f2041604b6a6ceb5db3f355f465f729493594"
TEST_SOURCE = HERE / "test_reconcile_e4_scoring_authority_v2.py"
TEST_REPORT = HERE / "inbox/20261019/E4-0-SCORING-PREFLIGHT-v2-SYNTHETIC.json"
EXPECTED_POLICY = {
    "schema": "KAMMI_POLICY_V1", "stage_id": old.STAGE, "version": "v1",
    "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                 "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"},
    "forbids": {"eval_panel_opened": True},
}


def require(condition: bool, detail: str) -> None:
    if not condition:
        raise ValueError(detail)


def save(name: str, value: dict) -> Path:
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(canonical(value))
    return path


def follow_metadata() -> dict:
    """Audit committed frame bytes, retaining metadata, never artifact bodies."""
    seq, head, records = 0, "sha256:" + "0" * 64, []
    for path in sorted((STORE / "journal/main").glob("*.seg")):
        with path.open("rb") as stream:
            header = stream.read(16)
            require(len(header) == 16 and header[:8] == b"KMJSEG02", "segment header")
            require(struct.unpack_from("<Q", header, 8)[0] == seq + 1, "segment sequence")
            while True:
                length = stream.read(4)
                if len(length) < 4:
                    break
                size = struct.unpack("<I", length)[0]
                if size == 0:
                    break
                require(size <= 80 * 1024 * 1024 + 5, "frame length exceeds store limit")
                body, checksum = stream.read(size), stream.read(32)
                if len(body) != size or len(checksum) != 32:
                    break  # incomplete writer tail is not a committed frame
                require(hashlib.sha256(body).digest() == checksum, "frame checksum")
                require(body[0] == 1, "frame kind")
                event_len = struct.unpack_from("<I", body, 1)[0]
                require(5 + event_len <= len(body), "event length")
                event_bytes, payload_bytes = body[5:5 + event_len], body[5 + event_len:]
                event, payload = strict_json(event_bytes), strict_json(payload_bytes)
                require(canonical(event) == event_bytes, "noncanonical event")
                require(canonical(payload) == payload_bytes, "noncanonical payload")
                require(event["seq"] == seq + 1 and event["prev"] == head, "journal chain")
                require(event["payload_artifact"] == raw_id(payload_bytes), "payload identity")
                seq += 1
                head = raw_id(b"kammi-event-v1\0" + event_bytes)
                records.append({"seq": seq, "event_id": head, "type": event["type"],
                                "utc": event["utc"], "payload": payload})
    return {"seq": seq, "head": head, "records": records}


def metadata_object(identity: str) -> dict:
    """Read only the two specifically authorized small metadata objects."""
    require(identity in {POLICY, ACCEPTANCE}, "object is outside metadata allowlist")
    loose = STORE / "objects/sha256" / identity[7:9] / identity[9:]
    if loose.is_file():
        require(loose.stat().st_size <= 2 * 1024 * 1024, "metadata size")
        data = loose.read_bytes()
        require(raw_id(data) == identity, "metadata object hash")
        return strict_json(data)
    for path in sorted((STORE / "objects/packs").glob("pack-*.pack")):
        with path.open("rb") as stream:
            header = stream.read(16)
            require(header[:8] == b"KMPACK02", "pack header")
            while True:
                header = stream.read(36)
                if len(header) != 36:
                    break
                size = struct.unpack_from("<I", header)[0]
                if size == 0 and header[4:] == bytes(32):
                    break
                require(size <= 64 * 1024 * 1024, "pack record length")
                if "sha256:" + header[4:].hex() != identity:
                    stream.seek(size, 1)
                    continue
                require(size <= 2 * 1024 * 1024, "metadata size")
                data = stream.read(size)
                require(len(data) == size and raw_id(data) == identity, "packed metadata hash")
                return strict_json(data)
    raise ValueError("metadata artifact missing: " + identity)


def records_of(snapshot: dict, kind: str) -> list[dict]:
    return [r for r in snapshot["records"] if r["type"] == kind]


def check_native_state(snapshot: dict) -> dict:
    """Scope scientific contact to the run, and scoring authority to the stage."""
    stage_records = [r for r in snapshot["records"]
                     if r["payload"].get("stage_id") == old.STAGE]
    policies = [r for r in stage_records if r["type"] == "PolicyRegistered"]
    require(bool(policies) and policies[-1]["payload"]["policy_hash"] == POLICY,
            "current scoring policy differs")
    bindings = {}
    for record in stage_records:
        p = record["payload"]
        if record["type"] == "SpecBound" and p.get("run_id") == old.RUN:
            bindings[p["spec_kind"]] = record
    require(set(bindings) == {"SCIENTIFIC", "EXECUTION"}, "exact spec binding set")
    for kind, identity in [("SCIENTIFIC", SCIENTIFIC), ("EXECUTION", EXECUTION)]:
        require(bindings[kind]["payload"]["artifact_id"] == identity
                and bindings[kind]["payload"]["seal_root"] == SPEC_ROOT
                and bindings[kind]["payload"]["status"] == "SEALED", "prepared binding changed")
    verified = [r for r in stage_records if r["type"] == "SealVerified"
                and r["payload"].get("run_id") == old.RUN
                and r["payload"].get("root") == SPEC_ROOT]
    require(bool(verified), "prepared seal not verified for stage")
    exposures = [r for r in records_of(snapshot, "ExposureOpened")
                 if r["payload"].get("run_id") == old.RUN
                 or r["payload"].get("panel_id") == old.PANEL]
    truth_contacts = [r for r in records_of(snapshot, "ContactRecorded")
                      if r["payload"].get("run_id") == old.RUN
                      and r["payload"].get("contact_class") == "TRUTH_LABEL"]
    require(not exposures and not truth_contacts, "E4 truth contact or panel exposure exists")
    attempts = [r for r in stage_records if r["payload"].get("run_id") == old.RUN
                and r["type"] in {"AttemptStarted", "AttemptCompleted", "AttemptStopped"}]
    require(not attempts, "scoring attempt already exists")
    auths = [r for r in stage_records if r["type"] == "AuthorizationIssued"
             and r["payload"].get("run_id") == old.RUN]
    require(not auths, "scoring authority already exists; inspect rather than reissue")
    run = [r for r in records_of(snapshot, "RunCreated") if r["payload"].get("run_id") == old.RUN]
    actor = [r for r in records_of(snapshot, "ActorRegistered") if r["payload"].get("actor_id") == old.ACTOR]
    require(len(run) == 1 and len(actor) == 1
            and run[0]["payload"]["lab"] == actor[0]["payload"]["lab"] == "frozen-fabrique",
            "actor/run lab identity")
    credential = (old.OP / (old.ACTOR + ".secret")).read_text().strip()
    require(hashlib.sha256(credential.encode()).hexdigest() == actor[0]["payload"]["credential_sha256"],
            "actor credential differs from registration")
    completed = [r for r in records_of(snapshot, "AttemptCompleted")
                 if r["payload"].get("run_id") == old.RUN]
    require(any(r["payload"]["stage_id"] == "E4_0_FRESH_FEATURE_EXTRACTION_V1"
                and r["event_id"] == "sha256:233bc67d736b9b51ef8866ffd5e79e2f2179a640543488f7aafdbebc6e05426b"
                for r in completed), "sealed extraction completion missing")
    return {"policy_registration": policies[-1], "spec_bindings": bindings,
            "prepared_seal_verification": verified[-1], "run_lab": "frozen-fabrique",
            "e4_panel_exposures": 0, "e4_truth_contacts": 0, "scoring_attempts": 0,
            "prior_completed_native_attempts": completed,
            "prior_model_contacts": [r for r in records_of(snapshot, "ContactRecorded")
                                     if r["payload"].get("run_id") == old.RUN],
            "generic_fact_history_is_not_native_event_history": True}


def settled_status(client: KammiClient) -> dict:
    for _ in range(100):
        status = client.status()
        if status["journal_head"] == status["projection_head"]:
            return status
        time.sleep(0.1)
    raise ValueError("projection did not catch up")


def preflight(client: KammiClient) -> dict:
    test_report = strict_json(TEST_REPORT.read_bytes())
    require(test_report["passed"] is True and test_report["tests_run"] == 11
            and test_report["tool_sha256"] == raw_id(Path(__file__).read_bytes())
            and test_report["tests_sha256"] == raw_id(TEST_SOURCE.read_bytes()),
            "synthetic preflight checks do not bind current tooling")
    before = settled_status(client)
    require(before["flight_gate"] == "OPEN" and before["acceptance_identity"] == ACCEPTANCE,
            "live acceptance differs")
    require(not before["active_lease_resources"], "conflicting active resource lease")
    journal = follow_metadata()
    require(journal["seq"] == before["journal_events"] and journal["head"] == before["journal_head"],
            "journal moved during metadata audit")
    native_state = check_native_state(journal)
    policy = metadata_object(POLICY)
    require(policy == EXPECTED_POLICY, "policy contents changed")
    acceptance_event = records_of(journal, "LibraryAccepted")[-1]
    require(acceptance_event["payload"]["acceptance_artifact"] == ACCEPTANCE, "latest acceptance differs")
    accepted = metadata_object(ACCEPTANCE)
    require(accepted.get("schema") == "LibraryAcceptanceV2", "v4 acceptance schema")
    for key in ("source_root", "runtime_identity"):
        require(accepted[key] == acceptance_event["payload"][key], "acceptance binding " + key)
    release = strict_json((OPS / "release.json").read_bytes())
    require(release["acceptance_identity"] == ACCEPTANCE and release["acceptance_profile"] == "v4",
            "installed release pointer differs")
    binary = old.require_digest(OPS / "bin/kammi-ledgerd.exe", release["kammi_ledgerd_sha256"])
    candidate_files = [old.require_digest(path, identity) for path, identity in old.EXPECTED.items()]
    old.require_digest(old.REVIEW_PACKET, "sha256:306de3acb16cdca0e50432eb57b66ef4114a16d17c1a87f7356840f20c6b1006")
    native = strict_json(old.NATIVE.read_bytes())
    require((native["run_id"], native["stage_id"], native["actor_id"]) == (old.RUN, old.STAGE, old.ACTOR),
            "execution scope changed")
    require(native["expected_outputs"] == old.EXPECTED_OUTPUTS, "seven-output inventory differs")
    sources = native["source_files"]
    require(len(sources) == 35 and len({s["path"] for s in sources}) == 35, "source membership differs")
    checks = []
    for source in sources:
        path = Path(source["path"])
        if path.name == "primary-panel-e4-v01.jsonl":
            require(path.as_posix().endswith(old.PANEL_REL) and source["sha256"] == old.PANEL_SHA256
                    and source["bytes"] == old.PANEL_BYTES, "reserved panel identity differs")
            require(not path.exists() and not path.is_symlink(), "protected panel already staged")
            checks.append({**source, "status": "NOT_MATERIALIZED_EXPECTED", "body_read": False})
        else:
            found = old.require_digest(path, source["sha256"])
            require(found["bytes"] == source["bytes"], "source size differs: " + str(path))
            checks.append({**found, "status": "EXACT_MATCH"})
    require(sum(c["status"] == "EXACT_MATCH" for c in checks) == 34, "expected 34 extant sources")
    require(not Path(native["output_root"]).exists() and not Path(native["output_root"]).is_symlink(),
            "output root already exists or is linked")
    dynamic = {}
    for flag in ("--invocation", "--delivery"):
        path = Path(native["command"][native["command"].index(flag) + 1])
        require(not path.exists() and not path.is_symlink(), "handoff already exists")
        dynamic[flag] = str(path)
    try:
        client.call("GET", f"/v1/panels/{old.PANEL}/exposure")
    except RuntimeError as exc:
        require("HTTP 404" in str(exc) and "unknown panel" in str(exc), "panel report unexpected")
    else:
        raise ValueError("reserved panel already registered")
    closure = client.lineage(SPEC_ROOT)
    require(closure["entry_count"] == 69 and {SCIENTIFIC, EXECUTION}.issubset(closure["closure"]),
            "prepared closure differs")
    total, used, free = shutil.disk_usage("D:\\")
    require(free >= total // 10 + old.PROJECTED_OUTPUT_BYTES, "D: free-space reserve insufficient")
    after = settled_status(client)
    require(after["journal_head"] == before["journal_head"]
            and after["acceptance_identity"] == ACCEPTANCE and not after["active_lease_resources"],
            "live state moved during preflight")
    return {"schema": "CHIEF_E4_0_SCORING_LIVE_PREFLIGHT_V2", "status": "PASS_PREAUTHORIZATION",
            "recorded_utc": datetime.now(timezone.utc).isoformat(),
            "scope": {"run_id": old.RUN, "stage_id": old.STAGE, "actor_id": old.ACTOR},
            "library_acceptance": {"identity": ACCEPTANCE, "event": acceptance_event,
                                   "source_root": accepted["source_root"],
                                   "runtime_identity": accepted["runtime_identity"], "daemon": binary},
            "journal_seq": journal["seq"], "journal_head": journal["head"],
            "projection_head": after["projection_head"], "native_state": native_state,
            "policy": policy, "policy_hash": POLICY, "candidate_files": candidate_files,
            "source_manifest": {"declared": 35, "exact_match": 34, "panel_not_materialized": 1,
                                "checks": checks},
            "prepared_closure": {"root": SPEC_ROOT, "count": closure["entry_count"]},
            "execution_freshness": {"output_root": native["output_root"], "absent": True,
                                    "dynamic_handoffs": dynamic, "handoffs_absent": True,
                                    "expected_outputs": old.EXPECTED_OUTPUTS},
            "disk": {"total_bytes": total, "used_bytes": used, "free_bytes": free,
                     "reserve_bytes": total // 10, "projected_output_bytes": old.PROJECTED_OUTPUT_BYTES},
            "global_panel_exposures": before["panel_exposures"],
            "global_exposure_count_is_not_e4_exposure_count": True,
            "synthetic_preflight_checks": {"report_sha256": raw_id(TEST_REPORT.read_bytes()),
                                           "tests_run": test_report["tests_run"]},
            "protected_artifact_bodies_read": False, "e4_01_entry_open": False,
            "tool_sha256": raw_id(Path(__file__).read_bytes())}


def register(client: KammiClient, path: Path, suffix: str) -> dict:
    artifact = client.register_file(path, "chief-e4-scoring-authority", "chief-kammi", PREFIX + ":" + suffix)
    require(artifact["artifact_id"] == raw_id(path.read_bytes()), "registration byte identity differs")
    return artifact


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--complete", action="store_true", help="register grant and conditionally authorize stage")
    args = parser.parse_args()
    require(not OUT.exists(), "create-only operation already has an output directory; inspect it")
    client = KammiClient("http://127.0.0.1:8765", (old.OP / "admin.secret").read_text().strip())
    try:
        initial = preflight(client)
        inspected = save("BINDING-VERIFICATION-v2.json", initial)
        if not args.complete:
            print(json.dumps({"status": "PASS_READ_ONLY", "receipt": str(inspected)}, indent=2))
            return
        now = datetime.now(timezone.utc)
        grant_body = {"grant_id": PREFIX + "-authorize-stage", "actor_id": old.ACTOR,
                      "action": "authorize_stage", "run_id": old.RUN, "stage_id": old.STAGE,
                      "policy_hash": POLICY, "expires_utc": (now + timedelta(hours=4)).isoformat(),
                      "request_id": PREFIX + ":grant"}
        grant_path = save("SCOPED-GRANT-REQUEST-v2.json", grant_body)
        grant = client.call("POST", "/v1/grants", grant_body)
        grant_receipt = save("SCOPED-GRANT-RECEIPT-v2.json", {"request": grant_body, "response": grant,
                                                               "library_acceptance": ACCEPTANCE})
        # The grant confers one stage action; no panel, executor or lease grant is issued.
        refreshed = preflight(client)
        refreshed["scoped_grant"] = {"request": grant_body, "event_id": grant["event_id"]}
        preflight_path = save("E4-0-SCORING-LIVE-PREFLIGHT-v2.json", refreshed)
        inspected_reg = register(client, inspected, "binding-verification")
        grant_reg = register(client, grant_receipt, "grant-receipt")
        preflight_reg = register(client, preflight_path, "live-preflight")
        tool_reg = register(client, Path(__file__), "tool")
        test_reg = register(client, TEST_REPORT, "synthetic-tests")
        test_source_reg = register(client, TEST_SOURCE, "synthetic-tests-source")
        sealed = client.create_seal([r["artifact_id"] for r in
                                    [inspected_reg, grant_reg, preflight_reg, tool_reg, test_reg, test_source_reg]],
                                    [OLD_PREFLIGHT_ROOT], "chief-kammi", PREFIX + ":preflight-seal")
        actor = KammiClient(client.base_url, (old.OP / (old.ACTOR + ".secret")).read_text().strip())
        evaluation = actor.call("POST", "/v1/policy/check", {"actor_id": old.ACTOR, "run_id": old.RUN,
                                "stage_id": old.STAGE, "request_id": PREFIX + ":policy-check"})
        policy_path = save("POLICY-CHECK-v2.json", evaluation)
        require(evaluation["receipt"]["decision"] == "AUTHORIZED"
                and all(c["pass"] for c in evaluation["receipt"]["prerequisites"]), "policy preflight denied")
        current = settled_status(client)
        require(current["flight_gate"] == "OPEN" and current["acceptance_identity"] == ACCEPTANCE,
                "acceptance changed before authorization")
        request = {"actor_id": old.ACTOR, "run_id": old.RUN, "stage_id": old.STAGE,
                   "expires_utc": (now + timedelta(hours=3)).isoformat(), "request_id": PREFIX + ":authorize"}
        save("STAGE-AUTHORIZATION-REQUEST-v2.json", request)
        auth = actor.authorization_request(request)
        auth_path = save("STAGE-AUTHORIZATION-RECEIPT-v2.json", auth)
        require(auth["receipt"]["decision"] == "AUTHORIZED" and auth["library_acceptance"] == ACCEPTANCE,
                "stage authorization refused or acceptance changed")
        require(auth["receipt"]["spec_bindings"] == {"SCIENTIFIC": SCIENTIFIC, "EXECUTION": EXECUTION},
                "authorized bindings differ")
        final_snapshot = follow_metadata()
        auth_record = [r for r in final_snapshot["records"] if r["event_id"] == auth["event_id"]]
        require(len(auth_record) == 1 and auth_record[0]["type"] == "AuthorizationIssued"
                and auth_record[0]["payload"] == auth["receipt"], "authorization event does not match receipt")
        require(not any(r["type"] in {"ExposureOpened", "AttemptStarted"}
                        and r["payload"].get("stage_id") == old.STAGE for r in final_snapshot["records"]),
                "unexpected scoring exposure or launch")
        final = {"schema": "CHIEF_E4_0_SCORING_AUTHORITY_RECONCILIATION_V2",
                 "status": "SCORING_STAGE_AUTHORIZED_NO_PANEL_ACCESS_OR_EXECUTION",
                 "scope": refreshed["scope"], "library_acceptance": ACCEPTANCE,
                 "policy_hash": POLICY, "scoped_grant_id": grant_body["grant_id"],
                 "scoped_grant_event": grant["event_id"], "authorization_event": auth["event_id"],
                 "authorization_expires_utc": request["expires_utc"], "preflight_seal_root": sealed["root"],
                 "spec_bindings": auth["receipt"]["spec_bindings"],
                 "expected_outputs": old.EXPECTED_OUTPUTS, "panel_grant_issued": False,
                 "lease_issued": False, "execution_grant_issued": False, "panel_opened": False,
                 "scoring_started": False, "gate_a_terminal": False, "e4_01_entry_open": False,
                 "protected_artifact_bodies_read": False}
        final_path = save("AUTHORITY-RECONCILIATION-v2.json", final)
        registered = [register(client, p, suffix) for p, suffix in
                      [(policy_path, "policy-check"), (auth_path, "authorization"), (final_path, "decision")]]
        final_seal = client.create_seal([r["artifact_id"] for r in registered], [sealed["root"]],
                                       "chief-kammi", PREFIX + ":decision-seal")
        status = settled_status(client)
        receipt = {**final, "decision_artifact_id": registered[-1]["artifact_id"],
                   "decision_seal_root": final_seal["root"], "journal_head": status["journal_head"],
                   "projection_head": status["projection_head"]}
        save("LEDGER-RECEIPT-v2.json", receipt)
        print(json.dumps(receipt, indent=2))
    except Exception as exc:
        # No automatic retry, changed source, replacement grant or silent widening.
        failure = {"schema": "CHIEF_E4_0_SCORING_AUTHORITY_STOP_V2", "status": "STOPPED",
                   "recorded_utc": datetime.now(timezone.utc).isoformat(), "error": str(exc),
                   "protected_artifact_bodies_read": False, "e4_01_entry_open": False}
        if not (OUT / "STOP-v2.json").exists():
            save("STOP-v2.json", failure)
        raise


if __name__ == "__main__":
    main()

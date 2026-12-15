"""Register exact synthetic engineering stages using the existing live Library.

This is Chief control-plane code, never part of a collector/consumer closure.
It cannot grant historical access. The existing local executor owns launch,
attempt/output custody and lease release; stage payloads are create-only.
"""
from __future__ import annotations

import argparse
import getpass
import hashlib
import json
import os
import secrets
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
GOVERNANCE = HERE.parent
sys.path.insert(0, str(GOVERNANCE))
import reconcile_e4_scoring_authority_v2 as m

RUN = "chief.rp02.metadata-projection.synthetic.v1"
ACTOR = "chief-rp02-engineering-v1"
RESOURCE = "cpu.library.local.rp02-synthetic.v1"
CONTROL = Path.home() / ".codex/rp02-chief-control-20261020-v1"
TOKEN = CONTROL / "engineering.actor.secret"
PARENT = "sha256:89a0842905f5a845eca1ae4103651c7209761e4506803e14e7d2c93ae5ae7eb6"


def save(path: Path, value: dict) -> None:
    with path.open("xb") as f:
        f.write(m.canonical(value))


def file_id(path: Path) -> dict:
    path = path.resolve(strict=True)
    with path.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": "sha256:" + digest}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--operation", type=Path, required=True)
    args = parser.parse_args()
    operation = m.strict_json(args.operation.read_bytes())
    m.require(operation["synthetic_only"] is True and operation["historical_access"] is False,
              "operation scope is not synthetic-only")
    stage = operation["stage_id"]
    m.require(stage.startswith("RP02_SYNTHETIC_"), "stage is outside engineering namespace")
    prefix = operation["request_prefix"]
    out = Path(operation["registration_root"])
    m.require(not out.exists(), "registration identity already exists")
    command = operation["command"]
    m.require(isinstance(command, list) and command, "exact argv required")
    sources = [file_id(Path(p)) for p in operation["source_files"]]
    m.require(len({s["path"] for s in sources}) == len(sources), "duplicate source binding")
    admin = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(admin)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE
              and status["journal_head"] == status["projection_head"], "live acceptance mismatch")
    out.mkdir(parents=True, exist_ok=False)
    CONTROL.mkdir(parents=True, exist_ok=True)
    m.require(not CONTROL.is_symlink() and not TOKEN.is_symlink(), "control credential reparse refused")
    acl = subprocess.run([str(Path(os.environ["SystemRoot"]) / "System32/icacls.exe"),
                          str(CONTROL), "/inheritance:r", "/grant:r",
                          getpass.getuser() + ":(OI)(CI)F", "*S-1-5-18:(OI)(CI)F"],
                         capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW)
    m.require(acl.returncode == 0, "Chief control credential ACL failed")
    if not TOKEN.exists():
        with TOKEN.open("x", encoding="ascii") as f:
            f.write(secrets.token_urlsafe(48))
    token = TOKEN.read_text().strip()
    admin.create_run(RUN, "program-infrastructure", "chief-kammi", "chief-rp02-synthetic-v1:run")
    admin.call("POST", "/v1/actors", {
        "actor_id": ACTOR, "kind": "service", "lab": "program-infrastructure",
        "credential_sha256": hashlib.sha256(token.encode()).hexdigest(),
        "request_id": "chief-rp02-synthetic-v1:actor"})
    admin.call("POST", "/v1/resources", {
        "resource_id": RESOURCE, "kind": "CPU_POOL", "host": "local",
        "constraints": {"role": "synthetic-security-engineering", "max_concurrent_leases": "1",
                        "cuda": "forbidden", "historical_access": "forbidden",
                        "build_parallelism": "2", "test_principals": "distinct zero-capability AppContainers",
                        "execution": "exact stage manifest and local gateway only",
                        "resource_limits": "stage-bound; OS job hard limits required for isolated test roles"},
        "request_id": "chief-rp02-synthetic-v1:resource"})
    policy = {"schema": "KAMMI_POLICY_V1", "stage_id": stage, "version": "v1",
              "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                           "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"},
              "forbids": {"truth_label_contact": True, "eval_panel_opened": True}}
    ph = admin.call("POST", "/v1/policies", {"policy": policy, "request_id": prefix + ":policy"})["policy_hash"]
    expiry = (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat()
    grants = {}
    for action in ("bind_spec", "authorize_stage", "acquire_lease", "execute_local"):
        body = {"grant_id": prefix + "-" + action, "actor_id": ACTOR, "action": action,
                "run_id": RUN, "stage_id": stage, "policy_hash": ph,
                "expires_utc": expiry, "request_id": prefix + ":grant:" + action}
        grants[action] = {"request": body, "response": admin.call("POST", "/v1/grants", body)}
    spec = {"schema": "KAMMI_LOCAL_EXECUTION_V1", "run_id": RUN, "stage_id": stage,
            "actor_id": ACTOR, "command": command, "cwd": operation["cwd"],
            "output_root": operation["output_root"], "expected_outputs": operation["expected_outputs"],
            "max_output_bytes": operation["max_output_bytes"],
            "timeout_seconds": operation["timeout_seconds"], "poll_seconds": 2, "source_files": sources}
    save(out / "EXECUTION-SPEC.json", spec)
    save(out / "CHIEF-EXACT-SCOPE.json", operation)
    records = {}
    for name, path in (("owner", HERE / "owner_scope.json"), ("scope", out / "CHIEF-EXACT-SCOPE.json"),
                       ("execution", out / "EXECUTION-SPEC.json"), ("issuer", Path(__file__))):
        records[name] = admin.register_file(path, "rp02-synthetic-engineering-control", "chief-kammi", prefix + ":artifact:" + name)["artifact_id"]
    seal = admin.create_seal(list(records.values()), [PARENT], "chief-kammi", prefix + ":spec-seal")
    actor = m.KammiClient(admin.base_url, token)
    # SCIENTIFIC is the existing Library contract slot; its payload is engineering-only scope.
    for kind, identity in (("SCIENTIFIC", records["scope"]), ("EXECUTION", records["execution"])):
        actor.call("POST", "/v1/specs/bind", {"run_id": RUN, "stage_id": stage,
            "spec_kind": kind, "artifact_id": identity, "seal_root": seal["root"],
            "actor_id": ACTOR, "request_id": prefix + ":bind:" + kind})
    actor.call("POST", f"/v1/seals/{seal['root']}/verify-for-run", {
        "run_id": RUN, "stage_id": stage, "actor_id": ACTOR, "request_id": prefix + ":verify"})
    auth = actor.authorization_request({"run_id": RUN, "stage_id": stage, "actor_id": ACTOR,
                                       "expires_utc": expiry, "request_id": prefix + ":authorize"})
    m.require(auth["receipt"]["decision"] == "AUTHORIZED", "stage authorization denied")
    lease = actor.acquire_lease({"resource_id": RESOURCE, "run_id": RUN, "stage_id": stage,
        "actor_id": ACTOR, "purpose": "rp02_synthetic_engineering", "ttl_seconds": 1800,
        "request_id": prefix + ":lease"})
    m.require(lease["receipt"]["decision"] == "GRANTED", "lease denied")
    lr = lease["receipt"]
    request = {"actor_id": ACTOR, "run_id": RUN, "stage_id": stage,
               "authorization_id": auth["event_id"], "resource_id": RESOURCE,
               "lease_id": lr["lease_id"], "fencing_token": lr["fencing_token"],
               "attempt_id": operation["attempt_id"], "request_id": prefix + ":execute"}
    save(out / "WORKER-REQUEST.json", request)
    save(out / "GRANTS-AND-BINDINGS.json", {"grants": grants, "authorization": auth,
         "lease": lease, "spec_seal": seal, "artifacts": records,
         "library_acceptance": status["acceptance_identity"], "historical_access": False})
    print(json.dumps({"stage": stage, "status": "SYNTHETIC_STAGE_AUTHORIZED",
                      "execution_spec": records["execution"], "scope": records["scope"],
                      "authorization": auth["event_id"], "lease_id": lr["lease_id"],
                      "worker_request": str(out / "WORKER-REQUEST.json")}))


if __name__ == "__main__":
    main()

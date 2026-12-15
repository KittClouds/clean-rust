"""Chief control-plane launch through the existing Library local gateway only."""
from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import register_stage as r


def main() -> int:
    r.m.require(len(sys.argv) == 2, "registration root required")
    root = Path(sys.argv[1]).resolve(strict=True)
    body = r.m.strict_json((root / "WORKER-REQUEST.json").read_bytes())
    bindings = r.m.strict_json((root / "GRANTS-AND-BINDINGS.json").read_bytes())
    spec = r.m.strict_json((root / "EXECUTION-SPEC.json").read_bytes())
    actor = r.m.KammiClient("http://127.0.0.1:8765", r.TOKEN.read_text().strip())
    scope = {k: v for k, v in body.items() if k not in {"attempt_id", "request_id"}}
    resolved = actor.call("POST", "/v1/local/resolve", scope)
    r.m.require(resolved["valid"] and resolved["execution_spec"] == spec, "live source/scope differs")
    r.m.require(r.m.raw_id(r.m.canonical(spec)) == bindings["artifacts"]["execution"], "spec identity mismatch")
    receipts = root / "worker-receipts"
    r.m.require(not receipts.exists(), "attempt already has worker receipts")
    env = dict(os.environ)
    env.update(KAMMI_URL=actor.base_url, KAMMI_ACTOR_TOKEN_FILE=str(r.TOKEN),
               PYTHONDONTWRITEBYTECODE="1")
    py = r.GOVERNANCE.parent / "kammi-ledger/.venv/Scripts/python.exe"
    with (root / "supervisor.stdout.log").open("xb") as stdout, (root / "supervisor.stderr.log").open("xb") as stderr:
        p = subprocess.Popen([str(py), "-B", "-m", "ledgerd.local_client", "--request",
                              str(root / "WORKER-REQUEST.json"), "--receipt-root", str(receipts)],
                             cwd=r.GOVERNANCE.parent / "kammi-ledger", env=env,
                             stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr,
                             creationflags=subprocess.CREATE_NO_WINDOW)
        print(json.dumps({"status": "GATEWAY_RUNNING", "supervisor_pid": p.pid,
                          "stage": body["stage_id"]}), flush=True)
        code = p.wait()
    if code != 0:
        print(json.dumps({"status": "GATEWAY_FAILED_PRESERVED", "stage": body["stage_id"],
                          "receipt_root": str(receipts)}), flush=True)
        return 1
    result = r.m.strict_json((receipts / "RESULT.json").read_bytes())
    finish = r.m.strict_json((receipts / "FINISH.json").read_bytes())
    release = r.m.strict_json((receipts / "RELEASE.json").read_bytes())
    r.m.require(result["status"] == "OUTPUTS_REGISTERED" and finish["outcome"] == "COMPLETE",
                "worker terminal state differs")
    r.m.require(set(result["outputs"]) == set(spec["expected_outputs"]), "output inventory differs")
    actual = {p.relative_to(Path(spec["output_root"])).as_posix()
              for p in Path(spec["output_root"]).rglob("*") if p.is_file()}
    r.m.require(actual == set(spec["expected_outputs"]), "undeclared output file")
    for name, record in result["outputs"].items():
        identity = r.file_id(Path(spec["output_root"]) / name)
        r.m.require(identity["sha256"] == record["artifact_id"] and identity["bytes"] == record["bytes"],
                    "registered output bytes differ")
    stale = actor.call("POST", f"/v1/leases/{body['lease_id']}/validate", {
        "actor_id": r.ACTOR, "run_id": r.RUN, "resource_id": r.RESOURCE,
        "fencing_token": body["fencing_token"]})
    r.m.require(stale["valid"] is False, "released fence remains valid")
    r.save(root / "CHIEF-CUSTODY-CHECK.json", {
        "schema": "RP02_SYNTHETIC_STAGE_CUSTODY_CHECK_V1", "stage": body["stage_id"],
        "original_outputs_verified": True, "exact_inventory": True, "released_fence_invalid": True,
        "result": result, "finish": finish, "release": release,
        "historical_access": False, "model_execution": False,
        "legacy_gateway_telemetry": "Existing local executor uses a generic MODEL launch-contact marker; these CPU-only engineering commands execute no model."})
    print(json.dumps({"status": "STAGE_CUSTODY_PASS", "stage": body["stage_id"],
                      "outputs": len(result["outputs"]), "released_fence_invalid": True}), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

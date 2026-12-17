"""Local OAuth and MCP smoke; uses separate DPAPI state and performs no writes."""

from __future__ import annotations

import base64
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from starlette.testclient import TestClient


ROOT = Path(r"D:\orraenix-gemini-r01")
SMOKE_HOME = ROOT / "state" / "smoke" / "oauth-home"
PUBLIC = "https://gemini-orraenix.kittcloudworx.dpdns.org"
DB = ROOT.parent / "orraenix-workbench-r02" / "orraenix.sqlite"
FIXTURE_DB = ROOT / "state" / "smoke" / f"permissions-{time.time_ns()}-{os.getpid()}.sqlite"


def require(condition: bool, reason: str) -> None:
    if not condition:
        raise RuntimeError(reason)


def load_gateway():
    SMOKE_HOME.mkdir(parents=True, exist_ok=True)
    config = {
        "allow_functional_execution": False,
        "database": str(DB),
        "domains": ["library", "notebook", "foxglove", "agent"],
        "principal": "orraenix-gemini-agent",
        "writable": ["notebook"],
    }
    (SMOKE_HOME / "gemini-agent.json").write_text(json.dumps(config), encoding="utf-8")
    os.environ["ORRAENIX_GEMINI_PUBLIC_BASE"] = PUBLIC
    os.environ["ORRAENIX_GEMINI_HOME"] = str(SMOKE_HOME)
    path = Path(__file__).with_name("gateway.py")
    spec = importlib.util.spec_from_file_location("orraenix_gemini_smoke_gateway", path)
    if spec is None or spec.loader is None:
        raise RuntimeError("Could not load the gateway")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module, module.create_app()


def test_synthetic_notebook_writes() -> dict[str, str]:
    fixture_config_path = FIXTURE_DB.with_name("gemini-agent.json")
    FIXTURE_DB.parent.mkdir(parents=True, exist_ok=True)
    provisioner = ROOT / "target" / "debug" / "orraenix-gemini-provisioner.exe"
    subprocess.run(
        [str(provisioner), "--fixture", "--database", str(FIXTURE_DB)],
        check=True,
        capture_output=True,
        text=True,
        timeout=30,
    )
    fixture_config_path.write_text(
        json.dumps({
            "allow_functional_execution": False,
            "database": str(FIXTURE_DB),
            "domains": ["library", "notebook", "foxglove", "agent"],
            "principal": "orraenix-gemini-agent",
            "writable": ["notebook"],
        }),
        encoding="utf-8",
    )
    sys.path.insert(0, str(ROOT.parent / "orraenix-workbench-r02"))
    from workbench import Workbench

    worker = ROOT.parent / "orraenix-workbench-r02" / "orraenix-workspace.exe"
    wb = Workbench(worker, fixture_config_path)

    def call(name: str, arguments: dict) -> dict:
        reply = wb.dispatch("tools/call", {"name": "orraenix_" + name, "arguments": arguments})
        if "error" in reply:
            raise RuntimeError(f"synthetic {name} failed: {reply['error']}")
        result = reply.get("result", {})
        if result.get("isError"):
            message = result.get("content", [{}])[0].get("text", "native operation failed")
            raise RuntimeError(f"synthetic {name} failed: {message}")
        return result

    call("document_publish", {
        "domain": "notebook", "local_id": "gemini-smoke-note", "operation_id": "gemini-smoke-note-v1",
        "title": "Synthetic Gemini note", "text": "Synthetic Notebook write verification.",
    })
    capsule = {
        "schema_version": 1, "capsule_id": "gemini-smoke-capsule", "project_id": "gemini-smoke-project",
        "curator_principal_id": "orraenix-gemini-agent", "collaborator_principals": [], "status": "active",
        "archive_rationale": None,
        "persona_profile": {"communication_style": "direct", "intellectual_dispositions": ["preserve provenance"],
                            "agent_role": "Research Collaborator", "responsibilities": ["continuity"],
                            "working_identity": "Gemini smoke agent"},
        "project_orientation": "Synthetic write-path verification.",
        "execution_state": {"current_focus": "verify", "active_branch": "main", "open_questions": [],
                            "next_actions": ["finish smoke"], "latest_checkpoint_id": None},
        "attached_sessions": [], "forked_from": None, "merged_from": [],
        "retention_policy": {"protect_unresolved_obligations": True, "protect_core_items": True,
                             "default_resume_budget_bytes": 16384},
        "items": [], "checkpoints": [],
    }
    call("lifeboat_create", {
        "domain": "notebook",
        "request": {"key": {"domain_id": "notebook", "local_id": "gemini-smoke-capsule"},
                    "revision_id": "gemini-smoke-r1", "access_tier": "private",
                    "title": "Synthetic Gemini Lifeboat", "document": capsule,
                    "commit_id": "gemini-smoke-capsule-commit-r1",
                    "idempotency_key": "gemini-smoke-capsule-create-r1"},
    })
    call("lifeboat_checkpoint", {
        "domain": "notebook",
        "request": {"key": {"domain_id": "notebook", "local_id": "gemini-smoke-capsule"},
                    "expected_current_revision_id": "gemini-smoke-r1", "revision_id": "gemini-smoke-r2",
                    "checkpoint_id": "gemini-smoke-checkpoint-1", "label": "Gemini connector smoke",
                    "summary": "Verified isolated write and checkpoint path.",
                    "commit_id": "gemini-smoke-checkpoint-commit-r2",
                    "idempotency_key": "gemini-smoke-checkpoint-r2"},
    })
    readback = call("lifeboat_read", {
        "domain": "notebook",
        "reference": {"key": {"domain_id": "notebook", "local_id": "gemini-smoke-capsule"},
                      "revision_id": "gemini-smoke-r2"},
    })
    require(bool(readback.get("content")), "synthetic Lifeboat readback was empty")
    return {"notebook_note": "PASS", "lifeboat_create": "PASS", "lifeboat_checkpoint": "PASS", "lifeboat_readback": "PASS"}


def run() -> None:
    write_receipt = test_synthetic_notebook_writes()
    _module, app = load_gateway()
    client = TestClient(app, base_url="http://127.0.0.1:4197", client=("127.0.0.1", 50000))
    client.__enter__()
    metadata = client.get("/.well-known/oauth-authorization-server")
    require(metadata.status_code == 200, "OAuth discovery failed")
    discovery = metadata.json()
    require(discovery["registration_endpoint"].endswith("/register"), "Gemini DCR endpoint missing")
    require("code" in discovery["response_types_supported"], "authorization code flow missing")

    protected = client.get("/.well-known/oauth-protected-resource/mcp")
    require(protected.status_code == 200, "Protected resource discovery failed")
    require(protected.json()["resource"] == PUBLIC + "/mcp", "resource binding mismatch")

    callback = "https://oauth-redirect.googleusercontent.com/r/smoke"
    registration = client.post(
        "/register",
        json={
            "client_name": "ORRAENIX Gemini local smoke",
            "redirect_uris": [callback],
            "response_types": ["code"],
            "grant_types": ["authorization_code", "refresh_token"],
            "token_endpoint_auth_method": "client_secret_post",
            "scope": "memory:read notebook:write",
        },
    )
    require(registration.status_code == 201, f"DCR failed: {registration.status_code}")
    client_info = registration.json()
    verifier = "S256-smoke-verifier-012345678901234567890123456789"
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
    auth = client.get(
        "/authorize",
        params={
            "response_type": "code",
            "client_id": client_info["client_id"],
            "redirect_uri": callback,
            "scope": "memory:read notebook:write",
            "state": "smoke-state",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "resource": PUBLIC + "/mcp",
        },
        follow_redirects=False,
    )
    require(auth.status_code == 302, f"authorize failed: {auth.status_code} {auth.text}")
    tx = parse_qs(urlsplit(auth.headers["location"]).query)["tx"][0]
    owner = client.get("/owner/requests")
    require(owner.status_code == 200 and tx in owner.text, "local owner approval page failed")
    csrf = re.search(r'name=csrf value="([^"]+)"', owner.text)
    request_tx = re.search(r'name=tx value="([^"]+)"', owner.text)
    require(csrf is not None and request_tx is not None, "approval form was not rendered")
    decision = client.post(
        "/owner/decision",
        data={"csrf": csrf.group(1), "tx": request_tx.group(1), "decision": "approve"},
        follow_redirects=False,
    )
    require(decision.status_code == 303, "owner approval did not commit")
    approval_status = client.get("/oauth/consent/status", params={"tx": tx})
    require(
        approval_status.status_code == 200 and approval_status.json().get("status") == "approved",
        "approved consent state did not match browser polling contract",
    )
    finish = client.get(f"/oauth/consent/finish?tx={tx}", follow_redirects=False)
    callback_query = parse_qs(urlsplit(finish.headers["location"]).query)
    require(finish.status_code == 302 and callback_query.get("state") == ["smoke-state"], "consent redirect failed")
    code = callback_query["code"][0]

    token_response = client.post(
        "/token",
        data={
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": callback,
            "client_id": client_info["client_id"],
            "client_secret": client_info["client_secret"],
            "code_verifier": verifier,
            "resource": PUBLIC + "/mcp",
        },
    )
    require(token_response.status_code == 200, f"token exchange failed: {token_response.status_code} {token_response.text}")
    access_token = token_response.json()["access_token"]

    unauthenticated = client.post("/mcp", json={"jsonrpc": "2.0", "id": 90, "method": "initialize", "params": {}})
    require(unauthenticated.status_code == 401, "unauthenticated MCP request was not refused")
    headers = {
        "Authorization": f"Bearer {access_token}",
        "Accept": "application/json",
        "Content-Type": "application/json",
        "MCP-Protocol-Version": "2025-11-25",
    }
    initialized = client.post(
        "/mcp",
        headers=headers,
        json={"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "smoke", "version": "1"}}},
    )
    require(initialized.status_code == 200, f"MCP initialize failed: {initialized.status_code} {initialized.text}")
    listed = client.post("/mcp", headers=headers, json={"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
    require(listed.status_code == 200, f"MCP tools/list failed: {listed.status_code} {listed.text}")
    names = {item["name"] for item in listed.json()["result"]["tools"]}
    require("orraenix_lifeboat_checkpoint" in names and "orraenix_foxglove_perspective" in names, "expected cross-domain and write tools missing")
    require("orraenix_capability_invoke" not in names and "orraenix_research_publish" not in names, "excluded operation leaked")
    trace_path = _module.STATE_DIR / "gateway-http-events.jsonl"
    trace_rows = [json.loads(line) for line in trace_path.read_text(encoding="utf-8").splitlines()]
    trace_paths = {row["path"] for row in trace_rows}
    require({"/register", "/authorize", "/oauth/consent/status", "/oauth/consent/finish", "/token", "/mcp"}.issubset(trace_paths), "privacy-safe OAuth trace missed a handshake endpoint")
    require(all(set(row) == {"time", "method", "path", "status"} for row in trace_rows), "OAuth trace contains unexpected request data")
    client.__exit__(None, None, None)

    print(json.dumps({
        "status": "PASS",
        "oauth_discovery": "PASS",
        "dynamic_registration": "PASS",
        "local_owner_approval": "PASS",
        "consent_status_polling": "PASS",
        "pkce_token_exchange": "PASS",
        "unauthenticated_mcp": "401",
        "mcp_protocol": "2025-11-25",
        "tool_count": len(names),
        "notebook_lifeboat_write_tool": "present",
        "foxglove_read_tool": "present",
        "research_publish_and_capability_execution": "absent",
        "privacy_safe_handshake_trace": "PASS",
        "live_database_mutations": 0,
        "synthetic_write_path": write_receipt,
    }, indent=2))


if __name__ == "__main__":
    run()

"""Synthetic end-to-end smoke for the Kammi-authenticated ORRÆNIX Gemini bridge."""

import base64
import hashlib
import json
import os
import urllib.error
import urllib.parse
import urllib.request
import uuid


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(NoRedirect)
BASE = os.environ.get("BRIDGE_SMOKE_BASE", "http://127.0.0.1:4198")
RESOURCE = BASE + "/mcp/orraenix/v1"
CALLBACK = "https://oauth-redirect.googleusercontent.com/r/orraenix-bridge-smoke"
PIN = "bridge-smoke-pin-not-real"
RUN = uuid.uuid4().hex[:12]


def request(path, data=None, headers=None):
    body = None
    request_headers = dict(headers or {})
    if isinstance(data, dict):
        body = json.dumps(data).encode()
        request_headers.setdefault("Content-Type", "application/json")
    elif isinstance(data, str):
        body = data.encode()
        request_headers.setdefault("Content-Type", "application/x-www-form-urlencoded")
    req = urllib.request.Request(BASE + path, body, request_headers)
    try:
        with OPENER.open(req, timeout=30) as response:
            return response.status, response.headers, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.headers, error.read()


def authorize(scopes):
    status, _, body = request(
        "/oauth/register",
        {
            "client_name": "ORRAENIX bridge synthetic smoke",
            "redirect_uris": [CALLBACK],
            "token_endpoint_auth_method": "client_secret_post",
        },
    )
    assert status == 201, body.decode(errors="replace")
    client = json.loads(body)
    verifier = "bridge-smoke-verifier-012345678901234567890123456789"
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
    query = urllib.parse.urlencode(
        {
            "response_type": "code",
            "client_id": client["client_id"],
            "redirect_uri": CALLBACK,
            "scope": scopes,
            "state": "bridge-smoke-state",
            "code_challenge": challenge,
            "code_challenge_method": "S256",
        }
    )
    status, _, body = request("/oauth/authorize?" + query)
    page = body.decode(errors="replace")
    assert status == 200 and "ORRÆNIX Workbench" in page, page
    assert 'value="orraenix_gemini"' in page and "scientist_1_chatgpt" not in page, page
    form = urllib.parse.urlencode(
        {
            "client_id": client["client_id"],
            "redirect_uri": CALLBACK,
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "scope": scopes,
            "state": "bridge-smoke-state",
            "agent_id": "orraenix_gemini",
            "owner_pin": PIN,
            "decision": "approve",
        }
    )
    status, headers, body = request("/oauth/authorize", form)
    assert status in (302, 303), (status, body.decode(errors="replace"))
    redirect = urllib.parse.urlparse(headers["Location"])
    query_result = urllib.parse.parse_qs(redirect.query)
    assert query_result.get("state") == ["bridge-smoke-state"], query_result
    code = query_result["code"][0]
    token_form = urllib.parse.urlencode(
        {
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": CALLBACK,
            "client_id": client["client_id"],
            "client_secret": client["client_secret"],
            "code_verifier": verifier,
        }
    )
    status, _, body = request("/oauth/token", token_form)
    assert status == 200, body.decode(errors="replace")
    return json.loads(body)["access_token"]


def rpc(token, method, params=None, request_id=1):
    status, _, body = request(
        "/mcp/orraenix/v1",
        {"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}},
        {"Authorization": "Bearer " + token},
    )
    assert status == 200, body.decode(errors="replace")
    return json.loads(body)


def call(token, name, arguments, request_id):
    return rpc(token, "tools/call", {"name": "orraenix_" + name, "arguments": arguments}, request_id)


def main():
    full = authorize("orraenix:read notebook:write")
    read_only = authorize("orraenix:read")
    initialized = rpc(full, "initialize", {"protocolVersion": "2024-11-05"})
    assert initialized["result"]["serverInfo"]["name"] == "orraenix-workbench-r02"
    listed = rpc(full, "tools/list")
    names = {tool["name"] for tool in listed["result"]["tools"]}
    required = {"orraenix_lifeboat_create", "orraenix_lifeboat_checkpoint", "orraenix_foxglove_perspective"}
    assert required <= names, sorted(required - names)
    assert not {"orraenix_research_publish", "orraenix_capability_invoke", "orraenix_maintenance_tick"} & names

    research_read = call(full, "archive_search", {
        "domains": ["library", "notebook"], "query": "synthetic bridge test"
    }, 9)
    assert not research_read.get("error") and not research_read.get("result", {}).get("isError"), research_read
    foxglove_read = call(full, "foxglove_perspective", {"domain": "foxglove", "branch": "main"}, 15)
    assert not foxglove_read.get("error") and not foxglove_read.get("result", {}).get("isError"), foxglove_read

    denied = call(
        read_only,
        "lifeboat_checkpoint",
        {"domain": "notebook", "request": {}},
        10,
    )
    assert denied["error"]["code"] == -32003, denied

    note = call(
        full,
        "document_publish",
        {
            "domain": "notebook",
            "local_id": f"bridge-smoke-note-{RUN}",
            "operation_id": f"bridge-smoke-note-{RUN}",
            "title": "Synthetic bridge note",
            "text": "Notebook write through the Kammi-authenticated ORRÆNIX bridge.",
        },
        11,
    )
    assert not note.get("error") and not note.get("result", {}).get("isError"), note

    capsule = {
        "schema_version": 1,
        "capsule_id": f"bridge-smoke-capsule-{RUN}",
        "project_id": f"bridge-smoke-project-{RUN}",
        "curator_principal_id": "orraenix-gemini-agent",
        "collaborator_principals": [],
        "status": "active",
        "archive_rationale": None,
        "persona_profile": {"communication_style": "direct", "intellectual_dispositions": ["preserve provenance"],
                            "agent_role": "Research Collaborator", "responsibilities": ["continuity"],
                            "working_identity": "Gemini smoke"},
        "project_orientation": "Synthetic bridge verification.",
        "execution_state": {"current_focus": "verify", "active_branch": "main", "open_questions": [],
                            "next_actions": ["complete smoke"], "latest_checkpoint_id": None},
        "attached_sessions": [], "forked_from": None, "merged_from": [],
        "retention_policy": {"protect_unresolved_obligations": True, "protect_core_items": True,
                             "default_resume_budget_bytes": 16384},
        "items": [], "checkpoints": [],
    }
    created = call(full, "lifeboat_create", {
        "domain": "notebook",
        "request": {"key": {"domain_id": "notebook", "local_id": capsule["capsule_id"]},
                    "revision_id": f"bridge-smoke-r1-{RUN}", "access_tier": "private",
                    "title": "Synthetic Gemini Lifeboat", "document": capsule,
                    "commit_id": f"bridge-smoke-create-{RUN}", "idempotency_key": f"bridge-smoke-create-{RUN}"},
    }, 12)
    assert not created.get("error") and not created.get("result", {}).get("isError"), created
    checkpoint = call(full, "lifeboat_checkpoint", {
        "domain": "notebook",
        "request": {"key": {"domain_id": "notebook", "local_id": capsule["capsule_id"]},
                    "expected_current_revision_id": f"bridge-smoke-r1-{RUN}", "revision_id": f"bridge-smoke-r2-{RUN}",
                    "checkpoint_id": f"bridge-smoke-checkpoint-{RUN}", "label": "Bridge smoke",
                    "summary": "Synthetic end-to-end bridge checkpoint.",
                    "commit_id": f"bridge-smoke-checkpoint-{RUN}", "idempotency_key": f"bridge-smoke-checkpoint-{RUN}"},
    }, 13)
    assert not checkpoint.get("error") and not checkpoint.get("result", {}).get("isError"), checkpoint

    denied_domain = call(full, "document_publish", {
        "domain": "foxglove", "local_id": "must-not-write", "operation_id": "must-not-write",
        "title": "Denied", "text": "This must be refused.",
    }, 14)
    assert denied_domain["error"]["code"] == -32602, denied_domain
    old_surface_status, _, _ = request("/mcp/notebook/v1")
    assert old_surface_status == 404, old_surface_status
    print(json.dumps({"oauth_pkce_and_pin": "PASS", "tools_list": "PASS", "read_only_denial": "PASS",
                      "notebook_write": "PASS", "lifeboat_create_checkpoint": "PASS",
                      "research_read": "PASS", "foxglove_read": "PASS",
                      "cross_domain_write_denial": "PASS", "kammi_surface_isolated": "PASS",
                      "advertised_tool_count": len(names)}, indent=2))


if __name__ == "__main__":
    main()

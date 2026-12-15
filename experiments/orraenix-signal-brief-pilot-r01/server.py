"""Read one synthetic scientist briefing through the native ORRÆNIX MCP worker."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys


ROOT = Path("D:/orraenix-signal-brief-pilot-r01")
NAME = "orraenix-signal-brief-pilot-r01"
TOOL = "orraenix_signal_brief_pilot_read"
VERSIONS = {"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}
TOOL_DEFINITION = {
    "name": TOOL,
    "title": "Read the ORRAENIX Signal Brief pilot",
    "description": "Read synthetic Alignment project orientation, open obligation and exact evidence.",
    "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    "annotations": {"readOnlyHint": True, "destructiveHint": False, "openWorldHint": False},
}
RUN = {"key": {"domain_id": "library", "local_id": "alignment-run"}, "revision_id": "run-1"}
REQUESTS = (
    ("project_orientation", {"domain": "notebook", "local_id": "alignment-orientation"}),
    ("task_read", {"domain": "notebook", "local_id": "alignment-obligation"}),
    ("evidence_read", {"domain": "library", "reference": RUN, "binding_id": "alignment-evidence"}),
)


def packet(method, params=None, request_id=None):
    result = {"jsonrpc": "2.0", "method": method}
    if params is not None:
        result["params"] = params
    if request_id is not None:
        result["id"] = request_id
    return result


def native_reads():
    host = ROOT / "signal-brief-reader.json"
    expected = {
        "principal": "fixture-scientist", "domains": ["library", "notebook"], "writable": [],
        "allow_functional_execution": False, "numerical_pipe": None,
    }
    config = json.loads(host.read_bytes())
    db = Path(config.pop("database")).resolve(strict=True)
    if config != expected or not db.samefile(ROOT / "orraenix.sqlite"):
        raise ValueError("wrong pilot fixture host configuration")
    messages = [packet("initialize", {"protocolVersion": "2024-11-05",
                                      "capabilities": {}, "clientInfo": {"name": NAME, "version": "0.1.0"}}, 1),
                packet("notifications/initialized")]
    for request_id, (name, args) in enumerate(REQUESTS, 2):
        messages.append(packet("tools/call", {"name": name, "arguments": args}, request_id))
    completed = subprocess.run(
        [str(ROOT / "orraenix-workspace.exe"), "serve", str(host)], cwd=ROOT,
        input="".join(json.dumps(item) + "\n" for item in messages),
        capture_output=True, encoding="utf-8", timeout=15, check=True,
    )
    replies = [json.loads(line) for line in completed.stdout.splitlines()]
    if [reply.get("id") for reply in replies] != list(range(1, 2 + len(REQUESTS))):
        raise ValueError("incomplete or mismatched native responses")
    outputs = []
    for reply in replies[1:]:
        result = reply["result"]
        if result.get("isError"):
            raise ValueError("native read refused")
        outputs.append(json.loads(result["content"][0]["text"]))
    return outputs


def briefing():
    orientation, (task_ref, task), evidence = native_reads()
    binding = evidence["binding"]
    source = bytes(evidence["data"])
    start, end = binding["byte_start"], binding["byte_end"]
    if binding["coordinate_kind"] != "utf8_bytes" or not 0 <= start <= end or end - start != len(source):
        raise ValueError("invalid evidence coordinates")
    members = orientation["payload"]["items"] if orientation["current_ready"] else []
    result = {
        "pilot": NAME, "synthetic": True, "project": "Alignment",
        "orientation": {"reference": orientation["view_ref"], "current": orientation["current_ready"],
                        "maintenance_state": orientation["maintenance_state"], "members": members},
        "obligation": {"reference": task_ref, "title": task["title"], "objective": task["objective"],
                       "status": task["status"]},
        "evidence": {"binding": binding, "run": RUN, "text": source.decode("utf-8"),
                     "length": len(source), "sha256": hashlib.sha256(source).hexdigest()},
    }
    result["fingerprint"] = hashlib.sha256(json.dumps(result, sort_keys=True).encode()).hexdigest()
    return result


def error(code, message):
    return {"error": {"code": code, "message": message}}


def dispatch(method, params):
    if method == "initialize":
        version = params.get("protocolVersion")
        return {"result": {"protocolVersion": version if isinstance(version, str) and version in VERSIONS
                           else "2025-11-25", "serverInfo": {"name": NAME, "version": "0.1.0"},
                           "capabilities": {"tools": {}}}}
    if method == "ping":
        return {"result": {}}
    if method == "tools/list":
        return {"result": {"tools": [TOOL_DEFINITION]}}
    if method != "tools/call":
        return error(-32601, "Method not found")
    if params.get("name") != TOOL or params.get("arguments", {}) != {}:
        return error(-32602, "Only the argument-free synthetic briefing is available")
    try:
        data = briefing()
    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.SubprocessError):
        return {"result": {"isError": True, "content": [{"type": "text", "text": "Pilot data unavailable."}]}}
    return {"result": {"content": [{"type": "text", "text": json.dumps(data, ensure_ascii=False)}]}}


def serve():
    sys.stdout.reconfigure(encoding="utf-8")
    limit = 64 * 1024
    while line := sys.stdin.buffer.readline(limit + 1):
        if len(line) > limit:
            raise SystemExit("Pilot request exceeds frame limit")
        try:
            request = json.loads(line)
        except (ValueError, UnicodeError):
            request = None
        request_id = request.get("id") if isinstance(request, dict) else None
        if not isinstance(request, dict) or request.get("jsonrpc") != "2.0" or not isinstance(request.get("method"), str):
            response = error(-32600, "Invalid request")
        elif "id" not in request:
            continue
        elif not isinstance(request.get("params", {}), dict):
            response = error(-32602, "Invalid parameters")
        else:
            response = dispatch(request["method"], request.get("params", {}))
        print(json.dumps({"jsonrpc": "2.0", "id": request_id, **response}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    serve()

"""Exercise the real pilot MCP entry point and record the exact fixture result."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time


HERE = Path(__file__).resolve().parent
ROOT = Path("D:/orraenix-signal-brief-pilot-r01")
TOOL = "orraenix_signal_brief_pilot_read"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    db = ROOT / "orraenix.sqlite"
    before = digest(db)
    requests = [
        ("initialize", {"protocolVersion": "2025-11-25"}),
        ("tools/list", {}),
        ("tools/call", {"name": TOOL, "arguments": {}}),
        ("tools/call", {"name": TOOL, "arguments": {}}),
        ("tools/call", {"name": "working_observation", "arguments": {}}),
        ("tools/call", {"name": TOOL, "arguments": {"domain": "foxglove"}}),
    ]
    wire = "".join(json.dumps(dict(jsonrpc="2.0", id=id_, method=method, params=args)) + "\n"
                   for id_, (method, args) in enumerate(requests, 1))
    start = time.perf_counter()
    result = subprocess.run([sys.executable, str(HERE / "server.py")], input=wire,
                            capture_output=True, encoding="utf-8", timeout=35, check=True)
    replies = [json.loads(line) for line in result.stdout.splitlines()]
    assert [reply["id"] for reply in replies] == list(range(1, 7))
    assert replies[0]["result"]["protocolVersion"] == "2025-11-25"
    tools = replies[1]["result"]["tools"]
    assert len(tools) == 1 and tools[0]["name"] == TOOL and tools[0]["annotations"]["readOnlyHint"]
    briefs = []
    for reply in replies[2:4]:
        assert not reply["result"].get("isError"), reply
        briefs.append(json.loads(reply["result"]["content"][0]["text"]))
    brief, repeated = briefs
    assert brief["orientation"]["current"] and len(brief["orientation"]["members"]) == 4
    assert brief["obligation"]["status"] == "pending"
    assert brief["evidence"]["length"] == 61
    assert brief["evidence"]["sha256"] == "6b18312a62de73f500490fc92fe3af7b9f55e27fff81c83dc4f352410f0610cb"
    assert brief["fingerprint"] == repeated["fingerprint"]
    assert "Private sentinel" not in json.dumps(brief)
    assert replies[4]["error"]["code"] == replies[5]["error"]["code"] == -32602
    assert digest(db) == before
    receipt = {
        "status": "PASS", "scope": "local MCP stdio, isolated synthetic fixture",
        "server_sha256": digest(HERE / "server.py"), "worker_sha256": digest(ROOT / "orraenix-workspace.exe"),
        "total_elapsed_ms": round((time.perf_counter() - start) * 1000, 2),
        "controls": {"single_read_tool": True, "repeat_fingerprint": True, "mutation_refused": True,
                     "domain_override_refused": True, "database_bytes_unchanged": True},
        "brief": brief,
    }
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()

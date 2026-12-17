"""Minimal stdio MCP client for the ORRAENIX Workbench R02 agent adapter.

Usage: python -I -B wb.py calls.json out.json
calls.json: [{"name": "<tool>", "arguments": {...}}, ...]  ("tools/list" as name lists tools)
Uses the least-privileged agent identity (website-agent.json) only.
"""
import json
import subprocess
import sys

ROOT = "D:/orraenix-workbench-r02"
CMD = [sys.executable, "-I", "-B", f"{ROOT}/workbench.py",
       f"{ROOT}/orraenix-workspace.exe", f"{ROOT}/website-agent.json"]


def main():
    calls = json.load(open(sys.argv[1], encoding="utf-8"))
    proc = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, encoding="utf-8")

    def send(obj):
        proc.stdin.write(json.dumps(obj, ensure_ascii=False) + "\n")
        proc.stdin.flush()

    def recv(expect_id):
        while True:
            line = proc.stdout.readline()
            if not line:
                raise RuntimeError("adapter closed: " + proc.stderr.read()[:2000])
            msg = json.loads(line)
            if msg.get("id") == expect_id:
                return msg

    send({"jsonrpc": "2.0", "id": 0, "method": "initialize",
          "params": {"protocolVersion": "2025-11-25", "capabilities": {},
                     "clientInfo": {"name": "thist-gf01", "version": "1"}}})
    init = recv(0)
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    out = [{"initialize": init.get("result", init.get("error"))}]
    for i, call in enumerate(calls, start=1):
        if call["name"] == "tools/list":
            send({"jsonrpc": "2.0", "id": i, "method": "tools/list", "params": {}})
        else:
            send({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                  "params": {"name": call["name"], "arguments": call.get("arguments", {})}})
        out.append({"call": call, "reply": recv(i)})
    proc.stdin.close()
    proc.wait(timeout=30)
    json.dump(out, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()

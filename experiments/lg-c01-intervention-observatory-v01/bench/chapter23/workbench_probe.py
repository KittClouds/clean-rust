"""Wren · Workbench R02 custody attempt (newline-delimited JSON-RPC over stdio).

Read-only probe first: initialize + tools/list. Only if the orraenix_* tools
appear does the script proceed to a Notebook registration.
"""
import json
import os
import subprocess
import sys

WB = r"D:\orraenix-workbench-r02"
CMD = [sys.executable, "-I", "-B", os.path.join(WB, "workbench.py"),
       os.path.join(WB, "orraenix-workspace.exe"),
       os.path.join(WB, "website-agent.json")]


class Rpc:
    def __init__(self):
        self.p = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, text=True, encoding="utf-8",
                                  bufsize=1)
        self.n = 0

    def send(self, method, params=None, notify=False):
        self.n += 1
        msg = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        if not notify:
            msg["id"] = self.n
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()
        if notify:
            return None
        line = self.p.stdout.readline()
        if not line:
            err = self.p.stderr.read() if self.p.stderr else ""
            raise RuntimeError(f"no response to {method}; stderr={err[:800]}")
        return json.loads(line)


def main():
    r = Rpc()
    init = r.send("initialize", {"protocolVersion": "2024-11-05",
                                 "capabilities": {},
                                 "clientInfo": {"name": "wren-bench", "version": "1"}})
    print("initialize ->", json.dumps(init)[:400])
    r.send("notifications/initialized", {}, notify=True)
    tools = r.send("tools/list", {})
    names = [t.get("name") for t in tools.get("result", {}).get("tools", [])]
    print("tools ->", names)
    r.p.terminate()
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "workbench_tool_probe.json"), "w", encoding="utf-8") as f:
        json.dump({"initialize": init, "tools": names}, f, indent=2)


if __name__ == "__main__":
    main()

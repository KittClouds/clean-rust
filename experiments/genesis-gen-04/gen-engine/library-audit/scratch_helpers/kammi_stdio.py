"""Minimal stdio MCP driver for the Kammi Worker route (kammi-mcp-compat.exe).

The token is passed to the bridge by file path only; this script never reads, prints or logs it.
Usage: python -I kammi_stdio.py <requests.json>   (a JSON list of {"name": tool, "arguments": {...}})
       python -I kammi_stdio.py --schemas tool1 tool2 ...
Prints one JSON line per call result.
"""
import json
import subprocess
import sys

EXE = r"C:\Users\shuga\AppData\Local\KammiV3\bin\kammi-mcp-compat.exe"
ARGS = ["--addr", "127.0.0.1:4193", "--token-file", r"C:\Users\shuga\AppData\Local\KammiV3\worker.token"]


class Client:
    def __init__(self):
        self.p = subprocess.Popen([EXE, *ARGS], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, encoding="utf-8")
        self.n = 0
        init = self.call("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                        "clientInfo": {"name": "claude-code-stdio", "version": "1"}})
        self.version = init.get("result", {}).get("protocolVersion")
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def send(self, msg):
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()

    def call(self, method, params):
        self.n += 1
        self.send({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params})
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise RuntimeError("bridge closed")
            m = json.loads(line)
            if m.get("id") == self.n:
                return m

    def tool(self, name, arguments):
        return self.call("tools/call", {"name": name, "arguments": arguments})


def main():
    c = Client()
    print(json.dumps({"negotiated": c.version}))
    if sys.argv[1] == "--schemas":
        tools = c.call("tools/list", {})["result"]["tools"]
        for t in tools:
            if t["name"] in sys.argv[2:]:
                print(json.dumps({"name": t["name"], "description": t.get("description", "")[:300],
                                  "inputSchema": t.get("inputSchema")}))
        return
    reqs = json.load(open(sys.argv[1], encoding="utf-8"))
    for r in reqs:
        res = c.tool(r["name"], r["arguments"])
        out = res.get("result", res.get("error"))
        print(json.dumps({"call": r["name"], "key": r["arguments"].get("key") or r["arguments"].get("from"),
                          "result": out})[:1500])


if __name__ == "__main__":
    main()

"""Wren · dump the input schemas of the four custody tools, so the call is exact."""
import json
import os
import subprocess
import sys

WB = r"D:\orraenix-workbench-r02"
CMD = [sys.executable, "-I", "-B", os.path.join(WB, "workbench.py"),
       os.path.join(WB, "orraenix-workspace.exe"),
       os.path.join(WB, "website-agent.json")]

WANT = {"orraenix_record_current", "orraenix_document_publish",
        "orraenix_source_read", "orraenix_library_register",
        "orraenix_record_inspect"}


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
            raise RuntimeError("no response to " + method)
        return json.loads(line)


def main():
    r = Rpc()
    r.send("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                          "clientInfo": {"name": "wren-bench", "version": "1"}})
    r.send("notifications/initialized", {}, notify=True)
    tools = r.send("tools/list", {})["result"]["tools"]
    out = {t["name"]: t.get("inputSchema") for t in tools if t["name"] in WANT}
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "workbench_schemas.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    for name, sch in out.items():
        print("=", name)
        print(json.dumps(sch, indent=1)[:1800])
    r.p.terminate()


if __name__ == "__main__":
    main()

"""Wren · Workbench R02 custody, part two: read back, verify, register the attempt."""
import hashlib
import json
import os
import subprocess
import sys

WB = r"D:\orraenix-workbench-r02"
HERE = os.path.dirname(os.path.abspath(__file__))
CMD = [sys.executable, "-I", "-B", os.path.join(WB, "workbench.py"),
       os.path.join(WB, "orraenix-workspace.exe"),
       os.path.join(WB, "website-agent.json")]

LOCAL_ID = "looking-glass-c01-ch23-wren-bench-v01"
REGISTER_OP = "wren-ch23-bench-20261215-register-v1"
CAMPAIGN = "lg-c01"
ATTEMPT = "a048"


class Rpc:
    def __init__(self):
        self.p = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, text=True, encoding="utf-8",
                                  bufsize=1)
        self.n = 0

    def call(self, method, params=None):
        self.n += 1
        msg = {"jsonrpc": "2.0", "method": method, "id": self.n}
        if params is not None:
            msg["params"] = params
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("no response to " + method)
        return json.loads(line)

    def notify(self, method, params=None):
        msg = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        self.p.stdin.write(json.dumps(msg) + "\n")
        self.p.stdin.flush()

    def tool(self, name, args):
        r = self.call("tools/call", {"name": name, "arguments": args})
        if "error" in r:
            return {"_rpc_error": r["error"]}
        res = r.get("result", {})
        if isinstance(res, dict) and "content" in res:
            out = []
            for c in res["content"]:
                try:
                    out.append(json.loads(c.get("text", "{}")))
                except Exception:
                    out.append({"raw": c.get("text")})
            return out[0] if len(out) == 1 else out
        return res


def main():
    r = Rpc()
    r.call("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                          "clientInfo": {"name": "wren-bench", "version": "1"}})
    r.notify("notifications/initialized", {})

    cur = r.tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID})
    rev = cur["current_revision_id"]
    plen = cur["payload_length"]
    print("revision:", rev)
    print("payload_length:", plen, "payload_digest:", cur["payload_digest"])

    ref = {"key": {"domain_id": "notebook", "local_id": LOCAL_ID}, "revision_id": rev}
    src = r.tool("orraenix_source_read", {"domain": "notebook", "reference": ref,
                                          "length": plen})
    body = src.get("text") if isinstance(src, dict) else None
    if body is None:
        body = json.dumps(src)
    got = hashlib.sha256(body.encode("utf-8")).hexdigest()
    print("readback bytes:", len(body.encode("utf-8")))
    print("readback sha256:", got)
    print("digest match:", got == cur["payload_digest"])

    reg = r.tool("orraenix_library_register", {
        "operation_id": REGISTER_OP, "campaign": CAMPAIGN, "attempt": ATTEMPT,
        "status": "completed",
        "sources": [{"local_id": LOCAL_ID, "revision_id": rev}],
    })
    print("register:", json.dumps(reg)[:1200])

    with open(os.path.join(HERE, "workbench_registration_receipt_a048.json"), "w",
              encoding="utf-8") as f:
        json.dump({"record": cur, "readback_sha256": got,
                   "digest_match": got == cur["payload_digest"],
                   "source_read": src if isinstance(src, dict) else {"raw": src},
                   "library_register": reg}, f, indent=2)
    r.p.terminate()


if __name__ == "__main__":
    main()

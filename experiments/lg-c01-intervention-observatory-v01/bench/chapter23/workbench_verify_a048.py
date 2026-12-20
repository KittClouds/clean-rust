"""Wren · verify the a048 custody chain with byte-exact decoding.

The first readback hashed a transport-damaged string (the server writes UTF-8 bytes;
this client had decoded them as the Windows locale code page). Decode losslessly via
latin-1 -> utf-8 and compare to the server's own payload_digest.
"""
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
ENV = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUTF8="1")

LOCAL_ID = "looking-glass-c01-ch23-wren-bench-v01"
RUN_KEY = "research:run:lg-c01:a048:c7b3a8cc5ea879bfc536"
ART_KEY = "research:artifact:c7b3a8cc5ea879bfc53601b432d38b1003b7ce94c028221cec0a45018094bb2e-1"


class Rpc:
    def __init__(self):
        self.p = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env=ENV)

    def _send(self, msg):
        self.p.stdin.write((json.dumps(msg) + "\n").encode("utf-8"))
        self.p.stdin.flush()

    def _read(self):
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("no response")
        return json.loads(line.decode("latin-1"))

    def call(self, method, params=None, idn=1):
        msg = {"jsonrpc": "2.0", "method": method, "id": idn}
        if params is not None:
            msg["params"] = params
        self._send(msg)
        return self._read()

    def notify(self, method, params=None):
        msg = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        self._send(msg)

    def tool(self, name, args, idn=1):
        r = self.call("tools/call", {"name": name, "arguments": args}, idn)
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
                          "clientInfo": {"name": "wren-verify", "version": "1"}}, 1)
    r.notify("notifications/initialized", {})

    cur = r.tool("orraenix_record_current", {"domain": "notebook", "local_id": LOCAL_ID}, 2)
    rev = cur["current_revision_id"]
    plen = cur["payload_length"]
    ref = {"key": {"domain_id": "notebook", "local_id": LOCAL_ID}, "revision_id": rev}
    src = r.tool("orraenix_source_read", {"domain": "notebook", "reference": ref,
                                          "length": plen}, 3)
    raw = src["data"]
    text = raw.encode("latin-1").decode("utf-8")
    tb = text.encode("utf-8")
    digest = hashlib.sha256(tb).hexdigest()
    print("notebook revision      :", rev)
    print("payload_length         :", plen)
    print("readback utf-8 bytes   :", len(tb))
    print("readback sha256        :", digest)
    print("server payload_digest  :", cur["payload_digest"])
    print("DIGEST MATCH           :", digest == cur["payload_digest"] and len(tb) == plen)

    run = r.tool("orraenix_record_current", {"domain": "library", "local_id": RUN_KEY}, 4)
    art = r.tool("orraenix_record_current", {"domain": "library", "local_id": ART_KEY}, 5)
    for name, rec in (("library run", run), ("library artifact", art)):
        if "_rpc_error" in rec or "raw" in rec:
            print(name, "->", json.dumps(rec)[:300])
            continue
        print(f"{name:16s}: {rec.get('key',{}).get('local_id')} "
              f"rev={rec.get('current_revision_id')} len={rec.get('payload_length')} "
              f"digest={rec.get('payload_digest')} lifecycle={rec.get('lifecycle')}")

    with open(os.path.join(HERE, "workbench_verification_a048.json"), "w",
              encoding="utf-8") as f:
        json.dump({"notebook": cur, "readback_sha256": digest,
                   "readback_bytes": len(tb),
                   "digest_match": digest == cur["payload_digest"],
                   "library_run": run, "library_artifact": art}, f, indent=2)
    r.p.terminate()


if __name__ == "__main__":
    main()

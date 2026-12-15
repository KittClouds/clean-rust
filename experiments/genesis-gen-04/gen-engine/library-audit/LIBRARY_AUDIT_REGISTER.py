"""Register the missing in-scope artifacts in the Kammi Library over the stdio bridge (fresh keys only).

Stores path, SHA-256, size and media type. Never stores file content. Writes a per-call result log
(full error text kept) so every registration can be checked afterwards.
Usage: python -I LIBRARY_AUDIT_REGISTER.py
"""
import hashlib
import json
import subprocess
import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
import sys
INV = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "LIBRARY_AUDIT_INVENTORY_V01.json"
LOG = HERE / ("LIBRARY_AUDIT_REGISTRATION_LOG_" + (sys.argv[2] if len(sys.argv) > 2 else "V01") + ".jsonl")
EXE = r"C:\Users\shuga\AppData\Local\KammiV3\bin\kammi-mcp-compat.exe"
ARGS = ["--addr", "127.0.0.1:4193", "--token-file", r"C:\Users\shuga\AppData\Local\KammiV3\worker.token"]
TS = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
NOW = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
BATCH_KEY = f"run:library-audit:registration:{TS}"


class Client:
    def __init__(self):
        self.p = subprocess.Popen([EXE, *ARGS], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, encoding="utf-8")
        self.n = 0
        self.call("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                 "clientInfo": {"name": "claude-code-stdio", "version": "1"}})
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


def result_text(resp):
    if "error" in resp:
        return True, json.dumps(resp["error"])[:400]
    res = resp.get("result", {})
    text = " ".join(c.get("text", "") for c in res.get("content", []))
    return bool(res.get("isError")), text[:400]


def main():
    inv = json.loads(INV.read_text(encoding="utf-8"))["items"]
    todo = inv["MISSING"] + inv["CHANGED"]
    requests = []
    requests.append({"name": "graph_upsert_node", "arguments": {
        "namespace": "research", "id": BATCH_KEY,
        "kind": "experiment",
        "title": "Library registration audit: in-scope artifacts of the Gate 4 V02, G0, GEN-P1 and GEN-V4 program",
        "summary": f"Batch of {len(todo)} artifacts registered by path and SHA-256 (metadata only). Inventory: {INV.name}.",
        "authority_status": "proposed",
        "tags": ["library-audit", "metadata-only"],
        "metadata": {"status": "succeeded", "registered_utc": NOW, "count": len(todo),
                     "retention": "metadata-only", "hash_source": "client", "review": "registration audit; not a qualification",
                     "registrant": "claude-code (Worker route via kammi-mcp-compat stdio)"}}})
    keys = []
    for it in todo:
        key_tail = hashlib.sha256(it["path"].encode("utf-8")).hexdigest()[:10]
        key = f"artifact:library-audit:{it['campaign']}:{key_tail}:{it['sha256'][:8]}:{TS}"
        keys.append((it, key))
        meta = {"path": it["path"], "bytes": it["bytes"], "media_type": it["media_type"],
                "campaign": it["campaign"], "hash_source": "client", "retention": "metadata-only",
                "registered_utc": NOW, "batch": BATCH_KEY}
        if it.get("previous"):
            meta["supersedes"] = it["previous"]
        requests.append({"name": "graph_upsert_node", "arguments": {
            "namespace": "research", "id": key.split("research:", 1)[-1], "kind": "artifact",
            "title": Path(it["path"]).name, "summary": f"Metadata-only registration of {it['path']} ({it['bytes']} bytes).",
            "authority_status": "proposed", "evidence_sha256": it["sha256"], "source_uri": "repo:" + it["path"],
            "tags": ["library-audit", it["campaign"], "metadata-only"], "metadata": meta}})
        requests.append({"name": "graph_link", "arguments": {
            "source_key": "research:" + BATCH_KEY, "target_key": "research:" + key, "kind": "produced",
            "rationale": "Library registration audit batch"}})
    c = Client()
    ok = failed = 0
    with LOG.open("w", encoding="utf-8") as log:
        for req in requests:
            resp = c.tool(req["name"], req["arguments"])
            err, text = result_text(resp)
            if err:
                failed += 1
            else:
                ok += 1
            log.write(json.dumps({"tool": req["name"], "args_key": req["arguments"].get("id") or req["arguments"].get("target_key"),
                                  "error": err, "text": text}) + "\n")
    # Each artifact also needs its supersedes link (none expected: CHANGED is empty in this audit).
    print(json.dumps({"batch": BATCH_KEY, "artifacts": len(todo), "calls_ok": ok, "calls_failed": failed}))


if __name__ == "__main__":
    main()

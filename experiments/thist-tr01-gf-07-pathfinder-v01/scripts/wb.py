"""Minimal stdio MCP client for the ORRAENIX Workbench R02 agent adapter (least-privileged identity).

Usage as a module: from wb import call; results = call([("tool", {...}), ...])
Usage as a script:  python -I -B wb.py recover <out-dir> <local_id> ...   (read + digest-verify Notebook records)
"""
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = "D:/orraenix-workbench-r02"
CMD = [sys.executable, "-I", "-B", f"{ROOT}/workbench.py", f"{ROOT}/orraenix-workspace.exe", f"{ROOT}/website-agent.json"]


def call(calls):
    proc = subprocess.Popen(CMD, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, encoding="utf-8")

    def send(obj):
        proc.stdin.write(json.dumps(obj, ensure_ascii=False) + "\n")
        proc.stdin.flush()

    def recv(i):
        while True:
            line = proc.stdout.readline()
            if not line:
                raise RuntimeError("adapter closed: " + proc.stderr.read()[:2000])
            msg = json.loads(line)
            if msg.get("id") == i:
                return msg

    send({"jsonrpc": "2.0", "id": 0, "method": "initialize",
          "params": {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "thist-tr01-gf07", "version": "1"}}})
    recv(0)
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    out = []
    for i, (name, args) in enumerate(calls, start=1):
        send({"jsonrpc": "2.0", "id": i, "method": "tools/call", "params": {"name": name, "arguments": args}})
        m = recv(i)
        if "error" in m:
            out.append({"error": m["error"]})
            continue
        r = m["result"]
        sc = r.get("structuredContent")
        if sc is None:
            try:
                sc = json.loads(r["content"][0]["text"])
            except Exception:
                sc = {"text": r["content"][0]["text"]}
        out.append({"error": sc} if r.get("isError") else sc)
    proc.stdin.close()
    proc.wait(timeout=60)
    return out


def recover(out_dir, ids):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    cur = call([("orraenix_record_current", {"domain": "notebook", "local_id": i}) for i in ids])
    pins = []
    for lid, c in zip(ids, cur):
        if "current_revision_id" not in c:
            pins.append({"local_id": lid, "unavailable": True})
            continue
        rev, n = c["current_revision_id"], c["payload_length"]
        parts, off = [], 0
        while off < n:
            r = call([("orraenix_source_read", {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": lid},
                      "revision_id": rev}, "offset": off, "length": min(16384, n - off)})])[0]
            if "data" not in r:
                break
            parts.append(r["data"])
            off += len(r["data"].encode("utf-8"))
        text = "".join(parts)
        (out / f"{lid}.md").write_text(text, encoding="utf-8", newline="\n")
        pins.append({"local_id": lid, "revision_id": rev, "bytes": n, "payload_digest": c.get("payload_digest"),
                     "title": c.get("title"), "digest_verified": hashlib.sha256(text.encode("utf-8")).hexdigest() == c.get("payload_digest")})
    (out / "pins.json").write_text(json.dumps(pins, indent=1, ensure_ascii=False), encoding="utf-8")
    for p in pins:
        print(p["local_id"], p.get("bytes"), p.get("digest_verified"), p.get("unavailable", ""))


if __name__ == "__main__":
    if sys.argv[1] == "recover":
        recover(sys.argv[2], sys.argv[3:])

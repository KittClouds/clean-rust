"""Run the real R02 adapter and R01 worker against the native synthetic fixture."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from statistics import median


def verify(worker, adapter, key_count=1, populate=False):
    with tempfile.TemporaryDirectory(prefix="orraenix-chrysalis-") as scratch:
        root = Path(scratch) / "fixture"
        subprocess.run([worker, "fixture", root], check=True)
        config = root / "scientist-host.json"
        host = json.loads(config.read_bytes())
        baseline = {
            "jsonrpc": "2.0", "id": 73, "method": "tools/call",
            "params": {"name": "orraenix_archive_search", "arguments": {
                "domains": ["library"], "query": "alignment", "numerical": False,
            }},
        }
        baseline_run = subprocess.run(
            [sys.executable, adapter, worker, config],
            input=json.dumps(baseline).encode() + b"\n", capture_output=True,
            check=True, timeout=20,
        )
        baseline_result = json.loads(baseline_run.stdout)["result"]
        assert not baseline_result["isError"], baseline_result

        def ref(local_id, revision_id):
            return {"key": {"domain_id": "library", "local_id": local_id}, "revision_id": revision_id}

        snapshot = root / "lexicon.json"
        filler = [ref("alignment-artifact", "artifact-1")] if populate else []
        keys = {f"control-{index:06d}": filler for index in range(key_count - 1)}
        keys["align"] = [
            ref("alignment-artifact", "artifact-1"),
            ref("private-fixture", "private-1"),
            ref("alignment-artifact", "wrong-revision"),
        ]
        snapshot.write_bytes(json.dumps({
            "schema": "orraenix.chrysalis/v1",
            "domains": {"library": keys},
        }).encode())
        digest = hashlib.sha256(snapshot.read_bytes()).hexdigest()
        host["chrysalis"] = {"path": str(snapshot), "sha256": digest}
        config.write_text(json.dumps(host), encoding="utf-8")
        with subprocess.Popen(
            [sys.executable, adapter, worker, config],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        ) as process:
            def call(rid, method, params):
                process.stdin.write((json.dumps({
                    "jsonrpc": "2.0", "id": rid, "method": method, "params": params,
                }) + "\n").encode())
                process.stdin.flush()
                response = json.loads(process.stdout.readline())
                assert response["id"] == rid, response
                return response["result"]

            tools = call(1, "tools/list", {})["tools"]
            names = {tool["name"] for tool in tools}
            assert "orraenix_lexical_lookup" in names
            assert "orraenix_archive_search" in names
            assert "orraenix_capability_invoke" not in names

            def lookup(rid, **overrides):
                return call(rid, "tools/call", {
                    "name": "orraenix_lexical_lookup", "arguments": {
                        "domain": "library", "snapshot_sha256": digest, "key": "align",
                        **overrides,
                    },
                })

            started = time.perf_counter_ns()
            first = lookup(2)
            cold_ms = (time.perf_counter_ns() - started) / 1e6
            assert not first["isError"], first
            refs = json.loads(first["content"][0]["text"])["references"]
            assert refs == [ref("alignment-artifact", "artifact-1")], refs
            assert lookup(3) == first
            assert lookup(4, snapshot_sha256="0" * 64)["isError"]
            assert lookup(5, domain="outside")["isError"]
            assert lookup(6, key="x" * 257)["isError"]
            empty = lookup(7, key="missing")
            assert not empty["isError"] and json.loads(empty["content"][0]["text"])["references"] == []
            warm_ms = []
            for rid in range(8, 72):
                started = time.perf_counter_ns()
                assert lookup(rid) == first
                warm_ms.append((time.perf_counter_ns() - started) / 1e6)
            assert call(73, "tools/call", baseline["params"]) == baseline_result
            process.stdin.close()
            assert process.wait(timeout=20) == 0
    print(json.dumps({
        "status": "pass", "keys": key_count, "populated_keys": key_count if populate else 1,
        "checks": ["discovery", "permission", "stale revision", "replay",
                   "wrong digest/domain", "oversized key", "miss", "archive search parity"],
        "cold_ms": cold_ms, "warm_queries": len(warm_ms),
        "warm_p50_ms": median(warm_ms), "warm_max_ms": max(warm_ms),
    }))


if __name__ == "__main__":
    verify(Path(sys.argv[1]), Path(sys.argv[2]),
           int(sys.argv[3]) if len(sys.argv) > 3 else 1, "--populated" in sys.argv[4:])

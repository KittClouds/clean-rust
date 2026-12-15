"""Run the ORRÆNIX Workbench through its actual stdio MCP protocol."""
import argparse
import hashlib
import json
import statistics
import subprocess
import time
from pathlib import Path


class Session:
    def __init__(self, exe, config):
        self.proc = subprocess.Popen(
            [str(exe), "serve", str(config)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, encoding="utf-8",
        )
        self.seq = 0
        self.ask("initialize", {"protocolVersion": "2024-11-05",
                                "capabilities": {}, "clientInfo": {"name": "scientist-fixture", "version": "1"}})
        self.proc.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
        self.proc.stdin.flush()
        self.calls = []

    def ask(self, method, params):
        self.seq += 1
        self.proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.seq,
                                          "method": method, "params": params}) + "\n")
        self.proc.stdin.flush()
        response = json.loads(self.proc.stdout.readline())
        assert response["id"] == self.seq and "error" not in response, response
        return response["result"]

    def tool(self, name, **args):
        start = time.perf_counter_ns()
        result = self.ask("tools/call", {"name": name, "arguments": args})
        self.calls.append({"tool": name, "elapsed_ms": (time.perf_counter_ns() - start) / 1e6})
        assert not result.get("isError"), result
        return json.loads(result["content"][0]["text"])

    def close(self):
        self.proc.stdin.close()
        assert self.proc.wait(timeout=10) == 0


def ref(domain, local_id, revision):
    return {"key": {"domain_id": domain, "local_id": local_id}, "revision_id": revision}


def execute(exe, root):
    assert not root.exists(), "Choose a fresh synthetic fixture directory"
    subprocess.run([str(exe), "fixture", str(root)], check=True)
    worker = Session(exe, root / "scientist-host.json")
    try:
        advertised_count = len(worker.ask("tools/list", {})["tools"])
        domains = worker.tool("workspace_discover")["domains"]
        project = worker.tool("record_current", domain="library", local_id="alignment-project")
        assert project["revision_id"] == "project-1"
        lifeboat = worker.tool("lifeboat_list", domain="notebook", project_id="alignment")[0]
        continued = worker.tool("lifeboat_resume", domain="notebook", request={
            "capsule": {"key": lifeboat["key"], "revision_id": lifeboat["revision_id"]},
            "max_bytes": 12000, "expand_item_ids": [], "expand_references": False,
            "reference_excerpt_bytes": 0,
        })
        assert "Preserve independent disagreements" in json.dumps(continued)
        orientation = worker.tool("project_orientation", domain="notebook", local_id="alignment-orientation")
        assert orientation["current_ready"]
        search = worker.tool("archive_search", domains=["library", "notebook"],
                             query="alignment", include_context=True, include_trace=True)
        assert len(search["domains"]) == 2
        assert "Private sentinel" not in json.dumps(search)
        graph = worker.tool("research_graph", domain="notebook",
                            roots=[ref("notebook", "alignment-note", "note-1")], hops=3)
        relations = sorted({e["relation"]["relation_kind"] for e in graph["edges"] if e["origin"] == "recorded"})
        assert {"extends", "inspired_by", "tested_by", "produced"} <= set(relations)
        evidence = worker.tool("evidence_read", domain="library", reference=ref("library", "alignment-run", "run-1"),
                               binding_id="alignment-evidence")
        source = bytes(evidence["data"])
        assert b"Caf\xc3\xa9" in source
        procedure = worker.tool("procedure_read", domain="library", local_id="alignment-integrity-procedure")
        assert procedure["steps"]
        task = worker.tool("task_read", domain="notebook", local_id="alignment-obligation")
        observation = worker.tool("working_observation", domain="notebook", title="Scientist's fixture observation",
                                  local_id="scientist-observation", operation_id="workbench-demo-1",
                                  text="Working only: the alignment source was acquired.", shared=True,
                                  target=ref("notebook", "alignment-note", "note-1"))
        checkpoint = worker.tool("lifeboat_checkpoint", domain="notebook", request={
            "key": lifeboat["key"], "expected_current_revision_id": lifeboat["revision_id"],
            "revision_id": "capsule-2", "checkpoint_id": "science-demo-checkpoint",
            "label": "Evidence acquired", "summary": "Reviewed exact evidence and preserved a working observation.",
            "session": None, "execution_state": None, "unsaved_state_note": None,
            "commit_id": "science-demo-commit", "idempotency_key": "science-demo-operation",
        })
    finally:
        worker.close()
    owner = Session(exe, root / "phoenix-host.json")
    try:
        shared = owner.tool("record_inspect", domain="notebook", reference=observation["reference"])
        saved = owner.tool("lifeboat_read", domain="notebook",
                           reference=ref("notebook", "alignment-lifeboat", checkpoint["revision_id"]))
        assert shared["owner_principal_id"] == "fixture-scientist"
        assert saved["revision_id"] == checkpoint["revision_id"]
    finally:
        owner.close()
    return {
        "contract": "orraenix.scientist-fixture/v1", "fixture_only": True,
        "protocol": "MCP stdio using two trusted launcher identities",
        "advertised_tools": advertised_count, "domains": domains,
        "project": project["key"], "orientation_revision": orientation["view_ref"]["revision_id"],
        "archive_hits": {d["domain"]: len(d["records"]) for d in search["domains"]},
        "acquisition": {
            d["domain"]: {"organs": d["organs"], "completeness": d["completeness"],
                          "numerical_configured": d["numerical_configured"]}
            for d in search["domains"]
        },
        "recorded_relations": relations, "source_bytes": len(source),
        "source_sha256": hashlib.sha256(source).hexdigest(),
        "procedure": procedure["procedure_id"], "obligation": task[1]["task_id"],
        "observation": observation["reference"], "checkpoint": checkpoint["revision_id"],
        "shared_revision_readback": True, "external_model_calls": 0,
        "latency_boundary": "individual MCP tool round trips on one preopened synthetic workspace session",
        "median_tool_ms": statistics.median(x["elapsed_ms"] for x in worker.calls),
        "calls": worker.calls,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("worker", type=Path)
    parser.add_argument("new_fixture_root", type=Path)
    args = parser.parse_args()
    print(json.dumps(execute(args.worker.resolve(), args.new_fixture_root.resolve()), indent=2))

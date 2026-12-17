"""Exercise the R03 instruments on a fresh, disposable native fixture."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

from workbench import PREFIX, Workbench, request


def call(worker, operation, *, accepted=True, **args):
    response = worker.dispatch("tools/call", {"name": PREFIX + operation, "arguments": args})
    result = response.get("result", {})
    refused = "error" in response or result.get("isError", False)
    if refused == accepted:
        raise AssertionError((operation, response))
    if not accepted:
        return response
    return json.loads(result["content"][0]["text"])


def direct_call(binary, config, operation, arguments):
    messages = [
        request("initialize", 1, {"protocolVersion": "2024-11-05"}),
        request("tools/call", 2, {"name": operation, "arguments": arguments}),
    ]
    completed = subprocess.run(
        [str(binary), "serve", str(config)],
        input="".join(json.dumps(message) + "\n" for message in messages),
        capture_output=True,
        encoding="utf-8",
        check=True,
        timeout=15,
    )
    replies = [json.loads(line) for line in completed.stdout.splitlines()]
    assert [reply.get("id") for reply in replies] == [1, 2]
    return json.loads(replies[1]["result"]["content"][0]["text"])


def write_config(path, database, *, r03, chrysalis=None, first_breath=None, numerical_pipe=None):
    config = {
        "database": str(database),
        "principal": "fixture-scientist",
        "domains": ["library", "notebook", "foxglove", "agent"],
        "writable": ["notebook"],
    }
    if r03:
        config["r03_enabled"] = True
    if chrysalis is not None:
        config["chrysalis"] = chrysalis
    if first_breath is not None:
        config["first_breath"] = first_breath
    if numerical_pipe is not None:
        config["numerical_pipe"] = numerical_pipe
    path.write_text(json.dumps(config), encoding="utf-8")


def database_fingerprint(database):
    digest = hashlib.sha256()
    for suffix in ("", "-wal"):
        path = Path(str(database) + suffix)
        digest.update(suffix.encode("ascii"))
        digest.update(path.read_bytes() if path.exists() else b"<absent>")
    return digest.hexdigest()


def run(root):
    assert root.name.startswith("orraenix-workbench-r02-qualification-r03-")
    binary = root / "orraenix-workspace.exe"
    legacy_binary = root / "orraenix-workspace-r02.exe"
    fixture = root / "fixture"
    subprocess.run([str(binary), "fixture", str(fixture)], check=True, timeout=30)
    database = fixture / "orraenix.sqlite"
    r02_config = root / "r02-host.json"
    r03_config = root / "r03-host.json"
    write_config(r02_config, database, r03=False)
    write_config(r03_config, database, r03=True)

    assert legacy_binary.is_file()
    r02 = Workbench(legacy_binary, r02_config)
    assert len(r02.tools) == 36, len(r02.tools)
    r02_pid = r02._legacy_client.process.pid
    archive_args = {"domains": ["library"], "query": "alignment"}
    r02_archive = call(r02, "archive_search", **archive_args)
    assert r02._legacy_client.process.pid == r02_pid, "R02 worker was relaunched between calls"
    call(r02, "lifeboat_resume", domain="notebook", request={
        "capsule": {"key": {"domain_id": "notebook", "local_id": "alignment-lifeboat"}, "revision_id": "capsule-1"},
        "max_bytes": 4000,
        "expand_item_ids": [],
        "expand_references": False,
        "reference_excerpt_bytes": 0,
    })
    call(r02, "recall", accepted=False, domains=["library"], query="alignment", lanes=["lexical"])

    worker = Workbench(binary, r03_config, legacy_worker=legacy_binary, legacy_config=r02_config)
    assert len(worker.tools) == 43, len(worker.tools)
    worker_legacy_pid = worker._legacy_client.process.pid
    r03_archive = call(worker, "archive_search", **archive_args)
    assert r03_archive == r02_archive, "R03 changed legacy archive-search output"
    assert worker._legacy_client.process.pid == worker_legacy_pid, "R02 inheritance worker was relaunched"
    names = set(worker.tools)
    for name in ("lexical_lookup", "numerical_search", "ner_extract", "recall", "graph_explore",
                 "evidence_collect", "connection_propose"):
        assert PREFIX + name in names
    assert worker.tools[PREFIX + "connection_propose"]["annotations"]["readOnlyHint"] is False
    for operation in ("lexical_lookup", "numerical_search", "ner_extract", "recall",
                      "graph_explore", "evidence_collect", "connection_propose"):
        schema = worker.tools[PREFIX + operation]["inputSchema"]
        assert schema["additionalProperties"] is False, operation
        assert schema["type"] == "object", operation
    resume_schema = worker.tools[PREFIX + "lifeboat_resume"]["inputSchema"]["properties"]["request"]
    assert resume_schema["additionalProperties"] is False
    assert set(resume_schema["required"]) == {
        "capsule", "expand_item_ids", "expand_references", "reference_excerpt_bytes"
    }
    assert all(tool["inputSchema"].get("additionalProperties") is False for tool in worker.tools.values())
    assert all("properties" in tool["inputSchema"] for tool in worker.tools.values())

    before = database_fingerprint(database)
    recall_args = {"domains": ["library"], "query": "alignment", "lanes": ["lexical", "graph"],
                   "limit": 8, "max_bytes": 4096, "max_graph_hops": 2, "include_trace": True}
    recalled = call(worker, "recall", **recall_args)
    r03_pid = worker._r03_client.process.pid
    assert recalled["domains"] and recalled["domains"][0]["requested_lanes"] == ["lexical", "graph"]
    first_breath_recall = call(worker, "recall", domains=["library"], query="alignment",
                              lanes=["first_breath"], limit=4)
    fb_report = first_breath_recall["domains"][0]
    assert fb_report["first_breath"]["status"] == "unavailable"
    assert fb_report["first_breath"]["complete"] is False
    assert fb_report["completeness"] == "partial_organ_unavailable"

    root_ref = {"key": {"domain_id": "library", "local_id": "alignment-project"}, "revision_id": "project-1"}
    graph_args = {"domain": "library", "roots": [root_ref], "direction": "both", "hops": 1,
                  "max_nodes": 8, "max_edges": 8}
    graph = call(worker, "graph_explore", **graph_args)
    assert worker._r03_client.process.pid == r03_pid, "R03 worker was relaunched between operations"
    assert graph["completeness"] == "complete" and graph["edges_examined"] > 0
    assert graph == direct_call(binary, r03_config, "graph_explore", graph_args)

    cutoff = call(worker, "graph_explore", **dict(graph_args, max_edges=1))
    assert cutoff["completeness"] == "partial_budget_exhausted" and cutoff["truncated"]
    assert cutoff["edges_examined"] == 1

    binding_ref = {"key": {"domain_id": "library", "local_id": "alignment-run"}, "revision_id": "run-1"}
    evidence_args = {"domain": "library", "items": [{"reference": binding_ref, "binding_id": "alignment-evidence"}],
                     "max_bytes": 4096}
    evidence = call(worker, "evidence_collect", **evidence_args)
    assert evidence["completeness"] == "complete" and evidence["items"][0]["status"] == "resolved"
    # JSON preserves the exact source binding as a byte array; decode only in the
    # qualification oracle, not in the tool's machine-readable payload.
    source_bytes = bytes(evidence["items"][0]["data"])
    assert "Café 🦊" in source_bytes.decode("utf-8")
    assert evidence["bytes_used"] <= evidence["max_bytes"]
    after_read_only = database_fingerprint(database)
    assert after_read_only == before, "read-only R03 operations changed the fixture database"

    proposal = call(worker, "connection_propose", domain="notebook", request={
        "local_id": "r03-proposal-control",
        "title": "Synthetic proposal control",
        "operation_id": "r03-proposal-control-v1",
        "relation_kind": "shares_mechanism_with",
        "rationale": "Qualification only; no scientific conclusion.",
        "from": {"key": {"domain_id": "notebook", "local_id": "alignment-note"}, "revision_id": "note-1"},
        "to": root_ref,
        "evidence": [{"reference": binding_ref, "binding_id": "alignment-evidence"}],
        "shared": False,
    })
    assert proposal["status"] == "proposed" and proposal["canonical_promotion"] is False
    assert proposal["evidence_count"] == 1
    binding_map = proposal["source_binding_mappings"][0]
    assert binding_map["originating_binding_id"] == "alignment-evidence"
    assert binding_map["proposal_binding_id"] != "alignment-evidence"

    unavailable_lexical = call(worker, "lexical_lookup", domain="library",
        generation={"generation_id":"missing","revision_id":"r1"}, snapshot_sha256="0" * 64, key="alignment")
    assert unavailable_lexical["status"] == "unavailable" and unavailable_lexical["complete"] is False
    unavailable_numeric = call(worker, "numerical_search", domain="library",
        generation={"resource_id": "synthetic-generation", "revision_id": "r1", "generation_id": "g1"},
        query="alignment", top_k=4, mode="approximate")
    assert unavailable_numeric["status"] == "unavailable" and unavailable_numeric["complete"] is False
    first_breath_config = root / "first-breath-host.json"
    numeric_generation = {"resource_id":"library::synthetic-generation","revision_id":"r1",
                          "generation_id":"synthetic-g1","space_id":"0" * 64,"profile":"compact"}
    write_config(first_breath_config, database, r03=True,
        first_breath={"store_path":str(root / "missing-first-breath.sqlite"),
                      "generations":{"library":numeric_generation}},
        numerical_pipe="missing-test-encoder")
    numeric_worker = Workbench(binary, first_breath_config,
        legacy_worker=legacy_binary, legacy_config=r02_config)
    admitted_but_unavailable = call(numeric_worker, "numerical_search", domain="library",
        generation={"resource_id":numeric_generation["resource_id"],
                    "revision_id":numeric_generation["revision_id"],
                    "generation_id":numeric_generation["generation_id"]},
        query="alignment", top_k=4, mode="approximate")
    assert admitted_but_unavailable["status"] == "unavailable"
    assert admitted_but_unavailable["stage"] == "activation_preflight"
    stale_numeric = call(numeric_worker, "numerical_search", domain="library",
        generation={"resource_id":"wrong-resource","revision_id":"r1","generation_id":"wrong-g1"},
        query="alignment", top_k=4, mode="approximate")
    assert stale_numeric["status"] == "stale" and stale_numeric["stage"] == "generation_binding"
    direct_numeric = direct_call(binary, first_breath_config, "numerical_search", {
        "domain":"library","generation":{"resource_id":numeric_generation["resource_id"],
            "revision_id":numeric_generation["revision_id"],"generation_id":numeric_generation["generation_id"]},
        "query":"alignment","top_k":4,"mode":"approximate"})
    assert direct_numeric == admitted_but_unavailable, "First Breath wrapper changed the native result"
    numeric_worker_first_breath = call(numeric_worker, "recall", domains=["library"],
        query="alignment", lanes=["first_breath"], limit=4)
    assert numeric_worker_first_breath["domains"][0]["first_breath"]["status"] == "unavailable"
    assert numeric_worker_first_breath["domains"][0]["first_breath"]["stage"] == "activation_preflight"
    direct_recall = direct_call(binary, first_breath_config, "recall", {
        "domains":["library"],"query":"alignment","lanes":["first_breath"],"limit":4})
    assert direct_recall == numeric_worker_first_breath, "Recall wrapper changed the native First Breath lane result"
    unavailable_ner = call(worker, "ner_extract", domain="library",
        reference=binding_ref, start_byte=0, end_byte=8, content_digest="0" * 64,
        schema_id="phoenix-story-boundary-shadow-v1")
    assert unavailable_ner["status"] == "unavailable" and unavailable_ner["complete"] is False
    unsupported_ner_schema = call(worker, "ner_extract", accepted=False, domain="library",
        reference=binding_ref, start_byte=0, end_byte=8, content_digest="0" * 64,
        schema_id="custom-science-schema-v1")
    assert "schema_id is not currently supported" in unsupported_ner_schema["error"]["message"]

    source_manifest_sha256 = "1" * 64
    snapshot = {
        "schema": "orraenix.chrysalis/v1",
        "generation_id": "synthetic-chrysalis-g1",
        "revision_id": "snapshot-r1",
        "source_manifest_sha256": source_manifest_sha256,
        "producer": "incremental-fst/0.1.0",
        "permitted_domains": ["library"],
        "domains": {"library": {
            "alignment": [
                {"key":{"domain_id":"library","local_id":"alignment-project"},"revision_id":"project-1"},
                {"key":{"domain_id":"library","local_id":"alignment-run"},"revision_id":"stale-run-revision"},
            ],
            "private": [
                {"key":{"domain_id":"library","local_id":"private-fixture"},"revision_id":"private-1"},
            ],
        }},
    }
    snapshot_path = root / "chrysalis-synthetic.json"
    snapshot_bytes = json.dumps(snapshot, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    snapshot_path.write_bytes(snapshot_bytes)
    snapshot_sha256 = hashlib.sha256(snapshot_bytes).hexdigest()
    lexical_config = root / "lexical-host.json"
    write_config(lexical_config, database, r03=True, chrysalis={
        "path": str(snapshot_path),
        "sha256": snapshot_sha256,
        "generation_id": "synthetic-chrysalis-g1",
        "revision_id": "snapshot-r1",
        "source_manifest_sha256": source_manifest_sha256,
    })
    lexical = Workbench(binary, lexical_config, legacy_worker=legacy_binary, legacy_config=r02_config)
    exact = call(lexical, "lexical_lookup", domain="library",
        generation={"generation_id":"synthetic-chrysalis-g1","revision_id":"snapshot-r1"},
        snapshot_sha256=snapshot_sha256, key="alignment")
    assert exact["generation"] == {"generation_id":"synthetic-chrysalis-g1","revision_id":"snapshot-r1"}
    assert exact["source_manifest_sha256"] == source_manifest_sha256
    assert exact["references"] == [{"key":{"domain_id":"library","local_id":"alignment-project"},"revision_id":"project-1"}]
    assert hashlib.sha256(snapshot_path.read_bytes()).hexdigest() == snapshot_sha256
    private_lookup = call(lexical, "lexical_lookup", domain="library",
        generation={"generation_id":"synthetic-chrysalis-g1","revision_id":"snapshot-r1"},
        snapshot_sha256=snapshot_sha256, key="private")
    assert private_lookup["references"] == [], "lexical snapshot exposed a private record"
    call(lexical, "lexical_lookup", accepted=False, domain="library",
        generation={"generation_id":"wrong-generation","revision_id":"snapshot-r1"},
        snapshot_sha256=snapshot_sha256, key="alignment")
    call(lexical, "lexical_lookup", accepted=False, domain="notebook",
        generation={"generation_id":"synthetic-chrysalis-g1","revision_id":"snapshot-r1"},
        snapshot_sha256=snapshot_sha256, key="alignment")
    lexical.close_r03_worker()
    private = call(worker, "evidence_collect", domain="library", items=[{
        "reference": {"key": {"domain_id": "library", "local_id": "private-fixture"},
                      "revision_id": "private-1"},
        "binding_id": "private-evidence"}], max_bytes=4096)
    assert private["completeness"] == "partial"
    assert private["items"][0]["status"] == "unavailable"
    call(worker, "evidence_collect", accepted=False, domain="secret", items=[
        {"reference": binding_ref, "binding_id": "alignment-evidence"}], max_bytes=4096)
    invalid_domain = call(worker, "lexical_lookup", accepted=False, domain="secret", snapshot_sha256="0" * 64,
                          key="alignment")
    assert "Domain is not available" in invalid_domain["error"]["message"]

    after = database_fingerprint(database)
    # The allowed proposal is the only intentional mutation after the snapshot.
    assert after != after_read_only
    readback_worker = Workbench(binary, r03_config)
    readback = call(readback_worker, "record_current", domain="notebook", local_id="r03-proposal-control")
    assert readback["lifecycle"] == "working"
    proposal_reference = proposal["reference"]
    bound = call(readback_worker, "evidence_list", domain="notebook", reference=proposal_reference)
    assert len(bound) == 1
    assert bound[0]["binding_id"] == binding_map["proposal_binding_id"]
    resolved_copy = call(readback_worker, "evidence_collect", domain="notebook", items=[{
        "reference": proposal_reference, "binding_id": binding_map["proposal_binding_id"]}], max_bytes=4096)
    assert resolved_copy["completeness"] == "complete"
    assert bytes(resolved_copy["items"][0]["data"]) == source_bytes

    cli_messages = [
        request("initialize", 1, {"protocolVersion": "2024-11-05"}),
        request("tools/list", 2, {}),
        request("tools/call", 3, {"name": PREFIX + "archive_search", "arguments": archive_args}),
        request("tools/call", 4, {"name": PREFIX + "graph_explore", "arguments": graph_args}),
    ]
    cli = subprocess.run(
        [sys.executable, str(Path(__file__).with_name("workbench.py")), str(binary), str(r03_config),
         "--legacy-worker", str(legacy_binary), "--legacy-config", str(r02_config)],
        input="".join(json.dumps(message) + "\n" for message in cli_messages),
        capture_output=True, encoding="utf-8", check=True, timeout=60,
    )
    cli_replies = [json.loads(line) for line in cli.stdout.splitlines()]
    assert [reply.get("id") for reply in cli_replies] == [1, 2, 3, 4]
    assert len(cli.stdout.splitlines()[1].encode("utf-8")) < 262_144, "tool inventory exceeds the MCP frame budget"
    assert len(cli_replies[1]["result"]["tools"]) == 43
    cli_archive = json.loads(cli_replies[2]["result"]["content"][0]["text"])
    cli_graph = json.loads(cli_replies[3]["result"]["content"][0]["text"])
    assert cli_archive == r02_archive, "stdio archive_search changed the inherited output"
    assert cli_graph == graph, "stdio graph result differs from the direct API result"

    for instance in (r02, worker, numeric_worker, lexical, readback_worker):
        instance.close()

    return {
        "schema": "orraenix.r03.synthetic-qualification/v1",
        "status": "PASS_WITH_DEFERRED_ORGANS",
        "r02_tool_count": len(r02.tools),
        "r02_archive_search": "preserved",
        "r02_lifeboat_resume_schema": "exact request fields and reference expansion refusal exercised",
        "r03_tool_count": len(worker.tools),
        "r03_tools_added": 7,
        "actual_stdio_list_search_and_graph_parity": "PASS",
        "native_worker_reuse": "PASS (one persistent process per pinned host worker)",
        "lexical_snapshot_generation_provenance_and_access_controls": "PASS",
        "recall_lane_selection": "PASS",
        "first_breath_recall_lane_explicit_unavailability": "PASS",
        "first_breath_direct_api_status_parity": "PASS",
        "first_breath_stale_generation_refusal": "PASS",
        "graph_complete_and_budget_cutoff": "PASS",
        "graph_direct_api_parity": "PASS",
        "evidence_exact_source_binding": "PASS",
        "notebook_proposal_without_canonical_promotion": "PASS",
        "proposal_independent_readback_and_source_binding_replay": "PASS",
        "lexical": "synthetic snapshot lookup and provenance/access controls PASS; live activation awaits an admitted snapshot",
        "first_breath": "unavailable and stale-generation preflights PASS; approved store, encoder, successful activation/search/resolve/release remain unqualified",
        "ner": "fixed schema and fail-closed response PASS; extraction-only host route remains unavailable",
        "invalid_domain_refused": True,
        "read_only_database_hash_preserved": True,
        "authorized_proposal_changed_database": True,
    }


if __name__ == "__main__":
    print(json.dumps(run(Path(sys.argv[1]).resolve()), indent=2))

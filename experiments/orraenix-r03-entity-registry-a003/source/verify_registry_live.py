"""Verify R03's live source permissions and domain-scoped registry admission."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys


def request(i, name, **arguments):
    return {"jsonrpc": "2.0", "id": i, "method": "tools/call",
            "params": {"name": "orraenix_" + name, "arguments": arguments}}


def decode(reply, request_id):
    if reply.get("id") != request_id or "error" in reply or reply["result"].get("isError"):
        raise RuntimeError(f"request {request_id} failed")
    blocks = reply["result"].get("content", [])
    return json.loads(blocks[0]["text"]) if blocks else {}


def main():
    root = Path(__file__).resolve().parent
    parent = Path(r"D:\orraenix-workbench-r03-live-20261211-a002")
    manifest = json.loads((parent / "source-manifest.json").read_bytes())
    sources = {(r[0], r[1]): r for r in manifest["sources"]}
    foxglove = next(r for r in manifest["sources"] if r[0] == "foxglove")
    notebook = next(r for r in manifest["sources"] if r[0] == "notebook")

    def ref(row):
        return {"key": {"domain_id": row[0], "local_id": row[1]}, "revision_id": row[2]}

    fx = ref(foxglove)
    nb = ref(notebook)
    fx_ner = dict(domain="foxglove", reference=fx, start_byte=0, end_byte=foxglove[4],
                  content_digest=foxglove[3], schema_id="phoenix-story-boundary-shadow-v1")
    nb_ner = dict(domain="notebook", reference=nb, start_byte=0, end_byte=notebook[4],
                  content_digest=notebook[3], schema_id="phoenix-story-boundary-shadow-v1")
    calls = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize",
         "params": {"protocolVersion": "2024-11-05"}},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
         "params": {"name": "orraenix_workspace_discover", "arguments": {}}},
        request(4, "source_read", domain="foxglove", reference=fx,
                offset=0, length=foxglove[4]),
        request(5, "ner_extract", **fx_ner),
        request(6, "ner_extract", **{**fx_ner, "content_digest": "0" * 64}),
        request(7, "ner_extract", **nb_ner),
        request(8, "ner_extract", **{**fx_ner,
                "reference": {**fx, "revision_id": "stale-registry-control"}}),
    ]
    proc = subprocess.run(
        [sys.executable, "-B", str(root / "serve-workbench-tunnel-r03.py")],
        input="".join(json.dumps(c, ensure_ascii=False) + "\n" for c in calls),
        capture_output=True, text=True, encoding="utf-8", timeout=180, check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError("R03 worker failed: " + proc.stderr[-2500:])
    replies = {r["id"]: r for r in map(json.loads, proc.stdout.splitlines())}
    if len(replies) != len(calls):
        raise SystemExit("R03 worker did not answer every verification request")
    listed = replies[2]["result"]["tools"]
    names = {t["name"] for t in listed}
    if len(names) != 43 or not any(name.endswith("ner_extract") for name in names):
        raise SystemExit("R03 tool surface was not fully activated")
    discovery = decode(replies[3], 3)
    admitted = discovery["instruments"]["ner_extract"]
    if (admitted["foxglove"]["registry_revision"] != 2
            or admitted["foxglove"]["registry_sha256"] != EXPECTED_REGISTRY_SHA256
            or admitted["foxglove"]["registry_entries"] != 86
            or "registry_revision" in admitted["notebook"]):
        raise SystemExit("R03 workspace discovery does not preserve registry domain scope")
    source = decode(replies[4], 4)["data"].encode("utf-8")
    if len(source) != foxglove[4] or hashlib.sha256(source).hexdigest() != foxglove[3]:
        raise SystemExit("authorized Foxglove source read did not match its pinned revision")
    result = decode(replies[5], 5)
    stale_digest = decode(replies[6], 6)
    notebook_result = decode(replies[7], 7)
    stale_revision = decode(replies[8], 8)
    if (result.get("status") != "complete" or result.get("registry_scope") != "foxglove"
            or result.get("registry_revision") != 2 or result.get("registry_entries") != 86
            or result.get("registry_surfaces") != 56 or result.get("deterministic_rescued") != 0
            or result.get("source_slice_sha256") != foxglove[3]):
        raise SystemExit("authorized Foxglove source request did not use the pinned registry")
    if any(not 0 <= m["start_byte"] < m["end_byte"] <= len(source)
           for m in result.get("mentions", [])):
        raise SystemExit("R03 returned an invalid source-coordinate interval")
    if stale_digest.get("status") != "stale" or stale_revision.get("status") != "unavailable":
        raise SystemExit("stale source controls were not refused")
    if (notebook_result.get("status") != "complete" or notebook_result.get("registry_entries") != 0
            or notebook_result.get("registry_surfaces") != 0
            or any(m.get("entity_id") is not None for m in notebook_result.get("mentions", []))):
        raise SystemExit("registry identity escaped the Foxglove domain")

    receipt = {
        "schema": "orraenix.r03.entity_registry_live_check/v1",
        "status": "pass",
        "tool_count": len(names),
        "ner_extract_exposed": True,
        "registry_revision": result["registry_revision"],
        "registry_sha256": result["registry_sha256"],
        "registry_entities": result["registry_entries"],
        "registry_surfaces": result["registry_surfaces"],
        "authorized_foxglove_source": {
            "local_id": foxglove[1], "revision_id": foxglove[2],
            "sha256": foxglove[3], "bytes": len(source),
            "extracted_mentions": result["total_mentions"],
            "exact_registry_label_ids": sum(m.get("entity_id") is not None for m in result.get("mentions", [])),
            "neural_mentions_resolved_to_registry_ids": sum(
                m.get("entity_id") is not None and m.get("provenance", "").startswith("neural_")
                for m in result.get("mentions", [])),
            "deterministic_rescued": result["deterministic_rescued"],
        },
        "non_registry_notebook_domain": {
            "status": notebook_result["status"],
            "registry_entries": notebook_result["registry_entries"],
            "entity_ids_returned": sum(m.get("entity_id") is not None
                                         for m in notebook_result.get("mentions", [])),
        },
        "stale_digest_refused": stale_digest["status"],
        "stale_revision_refused": stale_revision["status"],
        "source_text_retained": False,
        "limitation": "the pinned Foxglove source is permission-checked live; positive deterministic rescue is verified with ephemeral input because the source contains no registry-eligible alias surface",
    }
    (root.parent / "ENTITY-REGISTRY-R03-LIVE-CHECK-V01.json").write_text(
        json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


EXPECTED_REGISTRY_SHA256 = "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7"


if __name__ == "__main__":
    main()

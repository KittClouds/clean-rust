"""Exercise enabled R03 instruments through the staged live worker."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys


def call(i, name, **arguments):
    return {"jsonrpc": "2.0", "id": i, "method": "tools/call",
            "params": {"name": "orraenix_" + name, "arguments": arguments}}


def response(r, expected_id):
    assert r["id"] == expected_id
    assert "error" not in r, (expected_id, r.get("error"))
    assert not r["result"].get("isError"), expected_id
    return json.loads(r["result"]["content"][0]["text"])


def run(root):
    def load(name):
        return json.loads((root / name).read_bytes())

    admissions = load("instrument-admissions.json")
    selection = load("vector-selection.json")["domains"]
    metadata = {(d, k, r): (h, n) for d, k, r, h, n in load("source-manifest.json")["sources"]}
    requests = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize",
         "params": {"protocolVersion": "2024-11-05"}},
        call(2, "workspace_discover"),
        call(3, "archive_search", domains=["library"], query="Alignment", limit=3),
    ]
    index = {}
    for domain, candidate_refs in sorted(selection.items()):
        if not candidate_refs:
            continue
        ref = candidate_refs[0]
        l = admissions["lexical_lookup"][domain]
        v = admissions["numerical_search"][domain]
        generation = {k: v[k] for k in ("generation_id", "resource_id", "revision_id")}
        i = len(requests) + 1
        index[domain] = (i, ref, generation)
        requests += [
            call(i, "lexical_lookup", domain=domain, key=ref["key"]["local_id"],
                 generation={k: l[k] for k in ("generation_id", "revision_id")},
                 snapshot_sha256=l["snapshot_sha256"]),
            call(i + 1, "numerical_search", domain=domain, generation=generation,
                 mode="approximate", query="architecture and scientific evidence", top_k=1,
                 include_source=True),
            call(i + 2, "numerical_search", domain=domain, mode="approximate", query="test", top_k=1,
                 generation={**generation, "generation_id": "stale-control"}),
        ]
    domain = "notebook"
    for ref in selection[domain]:
        sha, size = metadata[domain, ref["key"]["local_id"], ref["revision_id"]]
        if 200 <= size <= 1800:
            break
    else:
        raise AssertionError("missing bounded NER test case")
    ner = dict(domain=domain, reference=ref, start_byte=0, end_byte=size, content_digest=sha,
               schema_id="phoenix-story-boundary-shadow-v1")
    i = len(requests) + 1
    requests += [
        call(i, "ner_extract", **ner),
        call(i + 1, "ner_extract", **{**ner, "content_digest": "0" * 64}),
        call(i + 2, "ner_extract", **{**ner, "reference": {**ref, "revision_id": "unknown-control"}}),
        call(i + 3, "source_read", domain=domain, reference=ref, length=size, offset=0),
    ]
    p = subprocess.run([sys.executable, "-B", str(root / "serve-workbench-tunnel-r03.py")],
                       input="".join(json.dumps(r) + "\n" for r in requests), capture_output=True,
                       text=True, encoding="utf-8", timeout=100, check=True)
    replies = {r["id"]: r for r in map(json.loads, p.stdout.splitlines())}
    assert len(requests) == len(replies)
    assert response(replies[2], 2)["instruments"] == admissions
    archive = response(replies[3], 3)
    output = {}
    for domain, (j, ref, generation) in index.items():
        lexical = response(replies[j], j)
        numerical = response(replies[j + 1], j + 1)
        stale = response(replies[j + 2], j + 2)
        assert ref in lexical["references"], (domain, "missing exact source")
        assert stale["status"] == "stale", domain
        assert numerical["status"] == "complete" and len(numerical["hits"]) == 1, (
            domain, numerical["status"], numerical.get("stage"), numerical.get("reason"),
        )
        assert numerical["generation"] == generation
        assert numerical["release"]["released"] and not numerical["release"]["database_changed"]
        assert "hits" not in numerical["acquisition"]
        for item in numerical["hits"]:
            assert item["source"]["key"]["domain_id"] == domain
            assert hashlib.sha256(item["source_text"].encode()).hexdigest() == item["evidence_sha256"]
        output[domain] = {"lexical": "exact_hit", "numerical": "resolved_and_released",
                          "stale_generation": "refused", "numerical_work_ms": numerical["work_ms"]}
    ner_result = response(replies[i], i)
    assert ner_result["complete"] and ner_result["windows"] == ner_result["neural_windows"] > 0, (
        ner_result["status"], ner_result["stage"],
    )
    assert response(replies[i + 1], i + 1)["status"] == "stale"
    assert response(replies[i + 2], i + 2)["status"] == "unavailable"
    source = response(replies[i + 3], i + 3)["data"].encode()
    assert hashlib.sha256(source).hexdigest() == ner_result["source_slice_sha256"]
    assert all(source[m["start_byte"]:m["end_byte"]].decode() for m in ner_result["mentions"])
    return {"status": "pass", "domains": output, "ner_mentions": len(ner_result["mentions"]),
            "ner_stale_and_missing_refused": True, "ner_neural_windows": ner_result["neural_windows"],
            "archive_response_sha256": hashlib.sha256(json.dumps(archive, sort_keys=True,
                                                                 ensure_ascii=False).encode()).hexdigest()}


if __name__ == "__main__":
    root = Path(sys.argv[1])
    result = run(root)
    out = json.dumps(result, indent=2) + "\n"
    (root / "full-preflight.json").write_text(out, encoding="utf-8")
    print(out)

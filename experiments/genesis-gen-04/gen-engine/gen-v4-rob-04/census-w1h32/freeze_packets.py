"""Freeze the development-only runtime and evaluator packets for the RG01 native census.

Development partition only. Audit roots, audit needs, audit query rows and audit text are never
written to any output. Input files are checked against the hashes recorded in the B1 manifests
before use. Run with: python -I freeze_packets.py
"""
import hashlib
import json
import os
import re

B1 = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-rob-04/b1"
OUT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-rob-04/census-w1h32/packets"
CHUNK_RULE = "paragraph split on blank lines (regex \\n\\s*\\n); whitespace-trimmed; empty dropped; no further split"


def sha_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def sha_text(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def load(rel):
    return json.load(open(os.path.join(B1, rel), encoding="utf-8"))


def main():
    os.makedirs(OUT, exist_ok=True)
    problems = []

    # 1. Inputs and their recorded hashes.
    query_manifest = load("manifests/B1_QUERY_MANIFEST_V01.json")
    for rel, expected in query_manifest["needs_file_sha256"].items():
        p = os.path.join(B1, rel.replace("\\", "/"))
        got = sha_file(p)
        if got != expected:
            problems.append(f"needs hash mismatch {rel}: {got} != {expected}")
    source_manifest = load("manifests/B1_SOURCE_MANIFEST_V01.json")

    # 2. Development roots and their text, checked against the source manifest.
    dev_roots = [r for r in source_manifest["roots"] if r["partition"] == "development"]
    if len(dev_roots) != 12:
        problems.append(f"development root count {len(dev_roots)} != 12")
    runtime_roots = []
    for r in dev_roots:
        p = os.path.join(B1, r["text_file"])
        text = open(p, encoding="utf-8").read()
        got = sha_text(text)
        if got != r["text_sha256"]:
            problems.append(f"text hash mismatch {r['root_id']}: {got} != {r['text_sha256']}")
        paras = [re.sub(r"^\s+|\s+$", "", x) for x in re.split(r"\n\s*\n", text)]
        paras = [x for x in paras if x]
        runtime_roots.append({
            "root_id": r["root_id"],
            "territory": r["territory"],
            "text_sha256": r["text_sha256"],
            "text_bytes": r["text_bytes"],
            "passages": [{"id": f"{r['root_id']}#p{i:04d}", "text": x} for i, x in enumerate(paras)],
        })

    # 3. Development needs (no expected outcomes in the runtime packet).
    needs_by_id = {}
    evaluator_needs = []
    for t in ["T1", "T2", "T3", "T4"]:
        f = load(f"needs/needs_{t}_v01.json")
        for n in f["needs"]:
            if n["partition"] != "development":
                continue
            needs_by_id[n["need_id"]] = n
            evaluator_needs.append({
                "need_id": n["need_id"],
                "root": n["root"],
                "category": n["category"],
                "need": n["need"],
                "evidence_quotes": n.get("evidence_quotes", []),
                "obligation": n["obligation"],
                "expected": n["expected"],
            })
    if len(evaluator_needs) != 48:
        problems.append(f"development need count {len(evaluator_needs)} != 48")

    # 4. Development formulations (96), from the query manifest, partition development only.
    dev_queries = [q for q in query_manifest["queries"] if q["partition"] == "development"]
    if len(dev_queries) != 96:
        problems.append(f"development formulation count {len(dev_queries)} != 96")
    for q in dev_queries:
        if q["need_id"] not in needs_by_id:
            problems.append(f"formulation {q['need_id']} has no development need")

    runtime_packet = {
        "packet": "CENSUS_RUNTIME_DEV_V01",
        "scope": "development partition only",
        "chunk_rule": CHUNK_RULE,
        "roots": runtime_roots,
        "formulations": [{"need_id": q["need_id"], "root": q["root"], "formulation": q["formulation"], "text": q["text"]} for q in dev_queries],
        "needs_text_only": [{"need_id": n["need_id"], "need": n["need"]} for n in evaluator_needs],
    }
    evaluator_packet = {
        "packet": "CENSUS_EVALUATOR_DEV_V01",
        "scope": "development partition only; evaluator-only; never in runtime inputs",
        "needs": evaluator_needs,
    }

    out_runtime = os.path.join(OUT, "runtime_packet_dev_v01.json")
    out_eval = os.path.join(OUT, "evaluator_packet_dev_v01.json")
    with open(out_runtime, "w", encoding="utf-8") as fh:
        json.dump(runtime_packet, fh, ensure_ascii=False, indent=1)
    with open(out_eval, "w", encoding="utf-8") as fh:
        json.dump(evaluator_packet, fh, ensure_ascii=False, indent=1)

    passage_counts = {r["root_id"]: len(r["passages"]) for r in runtime_roots}
    manifest = {
        "packet_manifest": "CENSUS_PACKET_MANIFEST_DEV_V01",
        "scope": "development partition only; audit material excluded by construction",
        "chunk_rule": CHUNK_RULE,
        "inputs": {
            "source_manifest_sha256": sha_file(os.path.join(B1, "manifests/B1_SOURCE_MANIFEST_V01.json")),
            "query_manifest_sha256": sha_file(os.path.join(B1, "manifests/B1_QUERY_MANIFEST_V01.json")),
            "needs_sha256": query_manifest["needs_file_sha256"],
            "dev_text_sha256": {r["root_id"]: r["text_sha256"] for r in runtime_roots},
        },
        "outputs": {
            "runtime_packet_dev_v01.json": sha_file(out_runtime),
            "evaluator_packet_dev_v01.json": sha_file(out_eval),
        },
        "counts": {
            "dev_roots": len(runtime_roots),
            "dev_needs": len(evaluator_needs),
            "dev_formulations": len(dev_queries),
            "passages_per_root": passage_counts,
            "passages_total": sum(passage_counts.values()),
        },
        "runtime_packet_contains_expected_outcomes": False,
        "problems": problems,
        "status": "FROZEN" if not problems else "FAILED",
    }
    with open(os.path.join(OUT, "packet_manifest_dev_v01.json"), "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=1)
    print(json.dumps({k: manifest[k] for k in ["counts", "status", "problems"]}, indent=1))
    print("outputs", manifest["outputs"])


if __name__ == "__main__":
    main()

"""Export admitted real hierarchies (markdown heading trees of the frozen H0 / H0-SCALE corpora).

usage: python -I -B r01_export_real.py <repo-root> <out-dir>
Authority: document -> section nesting from ATX heading levels in byte order, and span membership in the
exporter's own section_id. The single ROOT joining documents is synthetic and flagged as such.
No similarity-derived edges. No text is written, only identifiers and structure.
"""
import collections
import hashlib
import json
import sys
from pathlib import Path

repo, out = Path(sys.argv[1]), Path(sys.argv[2])
exp = repo / "experiments/phoenix-hybrid-01"
out.mkdir(parents=True, exist_ok=True)
for tag, cfile in (("h0", "corpus/authorized_corpus.json"), ("h0scale", "corpus/h0_scale_corpus.json")):
    c = json.loads((exp / cfile).read_text(encoding="utf-8"))
    nodes, edges, checks = ["ROOT"], [], collections.Counter()
    by_doc = collections.defaultdict(list)
    for s in c["sections"]:
        by_doc[s["doc_id"]].append(s)
    known_docs = [d["doc_id"] for d in c["documents"]]
    for s in c["spans"]:
        if s["doc_id"] not in known_docs and s["doc_id"] not in nodes:
            known_docs.append(s["doc_id"])
    node_set = {"ROOT"}

    def add(child, parent):
        nodes.append(child)
        node_set.add(child)
        edges.append([parent, child, 1.0])

    for doc in dict.fromkeys(known_docs):
        add(doc, "ROOT")
        stack = []
        for s in sorted(by_doc.get(doc, []), key=lambda s: (int(s["start_byte"]), int(s["heading_level"]))):
            while stack and stack[-1][0] >= int(s["heading_level"]):
                stack.pop()
            if s["section_id"] in node_set:
                checks["duplicate_section_id"] += 1
                continue
            add(s["section_id"], stack[-1][1] if stack else doc)
            stack.append((int(s["heading_level"]), s["section_id"]))
    membership = []
    for s in sorted(c["spans"], key=lambda s: int(s["numeric_id"])):
        parent = s.get("section_id")
        if parent not in node_set:
            parent = s["doc_id"]
            checks["span_without_section_attached_to_document"] += 1
        if s["span_id"] in node_set:
            checks["duplicate_span_id"] += 1
            continue
        add(s["span_id"], parent)
        membership.append({"numeric_id": int(s["numeric_id"]), "node": s["span_id"], "doc": s["doc_id"], "content_sha256": s.get("content_sha256")})
    # parent-child agreement with the exporter's own span-level AST parent, where it exists
    sec_of = {s["span_id"]: s.get("section_id") for s in c["spans"]}
    par = {e[1]: e[0] for e in edges}

    def ancestors(n):
        while n in par:
            n = par[n]
            yield n

    for s in c["spans"]:
        p = s.get("parent_span_id")
        if p and p in sec_of:
            checks["ast_parent_span_edges"] += 1
            target = sec_of[p]
            mine = sec_of[s["span_id"]]
            if target == mine or target in set(ancestors(mine)):
                checks["ast_parent_span_edges_consistent_with_section_tree"] += 1
    deg = collections.Counter(e[0] for e in edges)
    depth = {}
    for n in nodes:
        depth[n] = sum(1 for _ in ancestors(n))
    doc = {
        "tag": tag, "source": cfile, "source_sha256": hashlib.sha256((exp / cfile).read_bytes()).hexdigest(),
        "synthetic_join_node": "ROOT", "nodes": nodes, "edges": edges, "membership": membership, "checks": dict(checks),
        "topology": {"nodes": len(nodes), "documents": len(dict.fromkeys(known_docs)), "sections": len(c["sections"]), "spans": len(membership),
                     "max_depth": max(depth.values()), "root_degree": deg["ROOT"], "max_degree_below_root": max(v for k, v in deg.items() if k != "ROOT"),
                     "degree_histogram": dict(sorted(collections.Counter(min(v, 64) for v in deg.values()).items())),
                     "depth_histogram": dict(sorted(collections.Counter(depth.values()).items()))},
    }
    (out / f"{tag}-tree.json").write_text(json.dumps(doc), encoding="utf-8")
    print(tag, doc["topology"], doc["checks"])

# Multiple-parent check of the only explicit typed graph in the corpus folder.
for f in ("corpus/kammi_v3_authorized_graph.json", "corpus/h0_scale_v3_graph.json"):
    g = json.loads((exp / f).read_text(encoding="utf-8"))
    edges = g.get("edges", [])
    keys = list(edges[0].keys()) if edges else []
    tgt = next((k for k in ("to", "target", "target_id", "to_id", "dst") if k in keys), None)
    multi = sum(v > 1 for v in collections.Counter(str(e[tgt]) for e in edges).values()) if tgt else None
    print(f, "nodes", len(g.get("nodes", [])), "edges", len(edges), "edge_keys", keys, "nodes_with_multiple_parents", multi)

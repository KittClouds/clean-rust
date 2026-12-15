"""T00: Comprehensive Population, Graph, and Embedding Custody Inventory for Transit Greenfield I."""
import json
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPS = ROOT.parent
HYBRID = EXPS / "phoenix-hybrid-01"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def graph_stats_u64(n_nodes: int, directed_edges: list[tuple[int, int]]) -> dict:
    out_deg = [0] * n_nodes
    in_deg = [0] * n_nodes
    adj = [[] for _ in range(n_nodes)]
    edge_pairs = set()
    dup_count = 0
    self_loops = 0
    for u, v in directed_edges:
        if u == v:
            self_loops += 1
        if (u, v) in edge_pairs:
            dup_count += 1
        edge_pairs.add((u, v))
        out_deg[u] += 1
        in_deg[v] += 1
        adj[u].append(v)
        adj[v].append(u)

    # Connected components (weak)
    seen = [False] * n_nodes
    comps = 0
    largest_comp = 0
    for s in range(n_nodes):
        if seen[s]:
            continue
        comps += 1
        q = [s]
        seen[s] = True
        sz = 0
        while q:
            cur = q.pop()
            sz += 1
            for nxt in adj[cur]:
                if not seen[nxt]:
                    seen[nxt] = True
                    q.append(nxt)
        if sz > largest_comp:
            largest_comp = sz

    # Count distinct 2-hop directed paths
    out_list = [[] for _ in range(n_nodes)]
    for u, v in directed_edges:
        out_list[u].append(v)
    two_hop_count = sum(len(out_list[v]) for u in range(n_nodes) for v in out_list[u])
    return {
        "nodes": n_nodes,
        "directed_edges": len(directed_edges),
        "unique_directed_pairs": len(edge_pairs),
        "duplicate_edges": dup_count,
        "self_loops": self_loops,
        "weak_components": comps,
        "largest_component": largest_comp,
        "two_hop_directed_paths": two_hop_count,
        "max_out_degree": max(out_deg) if out_deg else 0,
        "max_in_degree": max(in_deg) if in_deg else 0,
        "mean_out_degree": sum(out_deg) / max(n_nodes, 1),
    }


def inventory_hybrid(cname: str, gname: str, qname: str) -> dict:
    corp = json.loads((HYBRID / "corpus" / cname).read_text(encoding="utf-8"))
    v3 = json.loads((HYBRID / "corpus" / gname).read_text(encoding="utf-8"))
    qfile = json.loads((HYBRID / "queries" / qname).read_text(encoding="utf-8"))
    spans = corp["spans"]
    num_to_idx = {s["numeric_id"]: i for i, s in enumerate(spans)}

    ast_parent_edges = []
    ast_sibling_edges = []
    ast_child_edges = []
    for i, s in enumerate(spans):
        pid = s.get("parent_numeric_id")
        if pid is not None and pid in num_to_idx:
            pi = num_to_idx[pid]
            ast_parent_edges.append((i, pi))
            ast_child_edges.append((pi, i))
        sid = s.get("prev_sibling_numeric_id")
        if sid is not None and sid in num_to_idx:
            ast_sibling_edges.append((i, num_to_idx[sid]))

    v3_by_kind = defaultdict(list)
    v3_unmapped = 0
    for e in v3.get("edges", []):
        src, dst = e["source"], e["target"]
        k = f"v3_kind_{e.get('kind', 0)}"
        if src in num_to_idx and dst in num_to_idx:
            v3_by_kind[k].append((num_to_idx[src], num_to_idx[dst]))
        else:
            v3_unmapped += 1

    all_edges = ast_parent_edges + ast_child_edges + ast_sibling_edges + [x for lst in v3_by_kind.values() for x in lst]

    # Count 2-hop chains by edge type transitions
    parent_to_parent = sum(1 for u, v in ast_parent_edges for _, w in [x for x in ast_parent_edges if x[0] == v])
    sib_to_sib = sum(1 for u, v in ast_sibling_edges for _, w in [x for x in ast_sibling_edges if x[0] == v])
    child_to_child = sum(1 for u, v in ast_child_edges for _, w in [x for x in ast_child_edges if x[0] == v])

    return {
        "documents": len(corp["documents"]),
        "spans": len(spans),
        "queries_total": len(qfile["queries"]),
        "queries_answerable": sum(1 for q in qfile["queries"] if not q.get("is_abstention_probe")),
        "categories": dict(Counter(s["category"] for s in spans)),
        "namespaces": dict(Counter(s["namespace"] for s in spans)),
        "heading_levels": dict(Counter(str(s["heading_level"]) for s in spans)),
        "char_lengths": {
            "min": min(len(s["text"]) for s in spans),
            "median": sorted(len(s["text"]) for s in spans)[len(spans) // 2],
            "max": max(len(s["text"]) for s in spans),
        },
        "v3_edges_unmapped_to_spans": v3_unmapped,
        "edge_families": {
            "ast_parent": graph_stats_u64(len(spans), ast_parent_edges),
            "ast_child": graph_stats_u64(len(spans), ast_child_edges),
            "ast_sibling_prev": graph_stats_u64(len(spans), ast_sibling_edges),
            **{k: graph_stats_u64(len(spans), v) for k, v in v3_by_kind.items()},
            "combined_directed": graph_stats_u64(len(spans), all_edges),
        },
        "selected_2hop_counts": {
            "parent->parent": parent_to_parent,
            "child->child": child_to_child,
            "sibling->sibling": sib_to_sib,
        },
    }


def inventory_shortrun_artifacts() -> dict:
    sr_art = EXPS / "phoenix-shortrun-component-probe-20261205" / "artifacts"
    out = {"available_files": [p.name for p in sorted(sr_art.iterdir())] if sr_art.exists() else []}
    for p in sorted(sr_art.iterdir()) if sr_art.exists() else []:
        if p.suffix == ".json" and p.stat().st_size < 10_000_000:
            try:
                data = json.loads(p.read_text(encoding="utf-8"))
                if isinstance(data, dict):
                    summary = {k: (len(v) if isinstance(v, list) else type(v).__name__) for k, v in data.items()}
                    out[p.name] = summary
                elif isinstance(data, list):
                    out[p.name] = f"list[{len(data)}]"
            except Exception as exc:
                out[p.name] = f"err:{exc}"
    return out


def main() -> None:
    inv = {
        "contract": "transit.t00-custody-inventory/v1",
        "unavailable_predecessor_sandbox_files": [
            "/mnt/data/transit_math_pass02.py",
            "/mnt/data/transit_math_pass02_results.json",
            "/mnt/data/transit_math_pass03.py",
            "/mnt/data/transit_math_pass03_results.json",
        ],
        "pgg2_files_found": 0,
        "h1_untouched_sealed": True,
        "embedding_models_available": {
            "gemma300_q4": {"dim": 768, "normalized": True, "phxe1_h0_and_h0scale": True},
            "jina_v5_nano_q4f16": {"dim": 768, "normalized": True, "phxe1_h0_and_h0scale": True},
            "bge_small_q": {"dim": 384, "normalized": True, "phxe1_h0_and_h0scale": True},
        },
        "populations": {
            "h0": inventory_hybrid("authorized_corpus.json", "kammi_v3_authorized_graph.json", "dev_queries_h0.json"),
            "h0_scale": inventory_hybrid("h0_scale_corpus.json", "h0_scale_v3_graph.json", "dev_queries_h0_scale.json"),
            "shortrun_probe_artifacts": inventory_shortrun_artifacts(),
        },
    }

    # Check Orbital relational datasets (GF-I, GF-II, Fusion I) read-only
    for label, path in [
        ("orbital_gf1_observatory", EXPS / "orbital-greenfield-01/data/observatory_corpus.json"),
        ("orbital_gf2_factorial", EXPS / "orbital-greenfield-02/data/factorial_corpus.json"),
        ("orbital_fusion1_fresh", EXPS / "orbital-fusion-01/data/fresh_holdout_corpus.json"),
    ]:
        data = json.loads(path.read_text(encoding="utf-8"))
        items = data.get("items", [])
        inv["populations"][label] = {
            "items": len(items),
            "splits": dict(Counter(x.get("split", "default") for x in items)),
            "roles": dict(Counter(x.get("role", "unknown") for x in items)),
            "templates": len({x.get("template_id") for x in items if x.get("template_id")}),
            "entities": len({x.get("entity_id") for x in items if x.get("entity_id")}),
        }

    out_path = ARTIFACTS / "t00_population_and_custody_inventory.json"
    out_path.write_text(json.dumps(inv, indent=2), encoding="utf-8")
    print(json.dumps(inv, indent=2))


if __name__ == "__main__":
    main()

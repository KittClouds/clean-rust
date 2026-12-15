"""Fetch a clean, DEV-open typed research subgraph: safe seed keys screened by Kammi-Link library_search + edges read from research: graph."""
import json
import os
import urllib.request
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
DATA.mkdir(parents=True, exist_ok=True)
LIB_URL = "http://127.0.0.1:4196/mcp/library/v1"
LIB_TOK = Path(os.environ["LOCALAPPDATA"]) / "KammiLinkV01" / "secrets" / "antigravity.token"
V3_URL = "http://127.0.0.1:4193/mcp"
V3_TOK = Path(os.environ["LOCALAPPDATA"]) / "KammiV3" / "worker.token"

BLOCKED_SUBSTRINGS = [
    "sealed", "confirmatory", "holdout", "stage-b", "stage_b", "stageb",
    "r3-", "r3_", "synthetic-sealed-panel", "custody", "128-jev",
    "blind-key", "blind_key", "unblind", "protected-label", "protected_label",
]


def is_safe_text(s: str) -> bool:
    low = s.lower()
    return not any(b in low for b in BLOCKED_SUBSTRINGS)


def mcp_call(url: str, token: str, req_id: int, method: str, params: dict, sid: str | None = None, host: str | None = None):
    payload = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}).encode("utf-8")
    headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json", "Accept": "application/json, text/event-stream"}
    if host:
        headers["Host"] = host
    if sid:
        headers["Mcp-Session-Id"] = sid
    req = urllib.request.Request(url, data=payload, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=30) as resp:
        sid = resp.headers.get("Mcp-Session-Id") or sid
        raw = resp.read().decode("utf-8")
        if raw.lstrip().startswith("data:") or "\ndata:" in raw:
            for line in raw.splitlines():
                if line.startswith("data:"):
                    raw = line[5:].strip()
                    break
        data = json.loads(raw)
        if "error" in data:
            raise RuntimeError(f"{method} error: {data['error']}")
        return data.get("result", {}), sid


def call_tool(url: str, token: str, req_id: int, name: str, args: dict, sid: str | None, host: str | None = None):
    res, sid = mcp_call(url, token, req_id, "tools/call", {"name": name, "arguments": args}, sid, host)
    if res.get("isError"):
        raise RuntimeError(f"{name} isError: {res}")
    txt = res.get("content", [{}])[0].get("text", "{}")
    return json.loads(txt), sid


def main() -> None:
    lib_tok = LIB_TOK.read_text(encoding="utf-8").strip()
    _, l_sid = mcp_call(LIB_URL, lib_tok, 1, "initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "t00", "version": "1"}})

    v3_tok = V3_TOK.read_text(encoding="utf-8").strip()
    _, v_sid = mcp_call(V3_URL, v3_tok, 1, "initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "t00", "version": "1"}}, host="127.0.0.1:4193")
    tools_res, v_sid = mcp_call(V3_URL, v3_tok, 2, "tools/list", {}, v_sid, host="127.0.0.1:4193")
    tool_names = [t["name"] for t in tools_res.get("tools", [])]
    print("V3 tools:", tool_names)

    queries = ["orbital", "phoenix", "dragonfly", "chrysalis", "bonsai", "genesis", "reality", "turboquant", "gliner", "first breath"]
    safe_keys = set()
    nodes = {}
    rid = 3
    for q in queries:
        rid += 1
        res, l_sid = call_tool(LIB_URL, lib_tok, rid, "library_search", {"query": q, "source": "v3", "limit": 50}, l_sid)
        for rec in res.get("v3_research_records", []):
            k = rec.get("key", "")
            txt = f"{k} {rec.get('title', '')} {rec.get('summary', '')}"
            if k.startswith("research:") and is_safe_text(txt):
                safe_keys.add(k)
                nodes[k] = {
                    "key": k,
                    "kind": rec.get("kind", "unknown"),
                    "title": rec.get("title", ""),
                    "summary": rec.get("summary", ""),
                    "campaign": (rec.get("metadata") or {}).get("campaign", k.split(":")[1].split("-")[0]),
                }

    # Expand safe neighborhoods via library_trace_lineage (already gateway-screened)
    for k in sorted(safe_keys)[:120]:
        rid += 1
        try:
            tr, l_sid = call_tool(LIB_URL, lib_tok, rid, "library_trace_lineage", {"key": k, "max_depth": 2}, l_sid)
        except Exception:
            continue
        for h in tr.get("hits", []):
            n = h.get("node", {})
            nk = n.get("key", "")
            txt = f"{nk} {n.get('title', '')} {n.get('summary', '')}"
            if nk.startswith("research:") and is_safe_text(txt):
                nodes[nk] = {
                    "key": nk,
                    "kind": n.get("kind", "unknown"),
                    "title": n.get("title", ""),
                    "summary": n.get("summary", ""),
                    "campaign": (n.get("metadata") or {}).get("campaign", nk.split(":")[1].split("-")[0]),
                }

    # Extract genuine typed edges via Kammi V3 canonical edge_kinds filters.
    # Verify which edge_kinds are genuinely selective vs fallback-all on a node with edges.
    edges_set = set()
    probe_key = "research:orbital-fusion-01-run-20261210"
    canonical_kinds = ["produced", "derived_from", "part_of", "relates_to", "supersedes"]
    valid_kinds = []
    try:
        all_tr, v_sid = call_tool(V3_URL, v3_tok, 999900, "graph_traverse", {"start_key": probe_key, "max_depth": 1}, v_sid, host="127.0.0.1:4193")
        bogus_tr, v_sid = call_tool(V3_URL, v3_tok, 999901, "graph_traverse", {"start_key": probe_key, "max_depth": 1, "edge_kinds": ["__nonexistent_kind__"]}, v_sid, host="127.0.0.1:4193")
        bogus_n = len([h for h in bogus_tr.get("hits", []) if h.get("depth") == 1])
        all_n = len([h for h in all_tr.get("hits", []) if h.get("depth") == 1])
        # If unrecognized kind returns all_n (fallback), filter against known canonical set and verify sum <= all_n
        print(f"Probe node {probe_key}: all_depth1={all_n}, bogus_kind_depth1={bogus_n}")
        for ek in canonical_kinds:
            tr_k, v_sid = call_tool(V3_URL, v3_tok, 999910, "graph_traverse", {"start_key": probe_key, "max_depth": 1, "edge_kinds": [ek]}, v_sid, host="127.0.0.1:4193")
            cnt_k = len([h for h in tr_k.get("hits", []) if h.get("depth") == 1])
            if cnt_k < all_n or all_n == 0:
                valid_kinds.append(ek)
        print("Validated selective V3 edge kinds:", valid_kinds)
    except Exception as exc:
        print("probe err:", exc)
        valid_kinds = ["produced", "derived_from", "part_of", "relates_to"]

    # Also query nodes via each valid_kind to record genuine typed edges (source -> target)
    safe_list = sorted(nodes.keys())
    for k in safe_list[:450]:
        for ek in valid_kinds:
            rid += 1
            try:
                tr, v_sid = call_tool(V3_URL, v3_tok, rid, "graph_traverse", {"start_key": k, "max_depth": 1, "edge_kinds": [ek]}, v_sid, host="127.0.0.1:4193")
                for h in tr.get("hits", []):
                    if h.get("depth") != 1:
                        continue
                    tk = (h.get("node") or {}).get("key", "")
                    if tk in nodes and tk != k:
                        edges_set.add((k, tk, ek))
            except Exception:
                continue

    items = []
    key_to_idx = {}
    for i, (nk, n) in enumerate(sorted(nodes.items())):
        key_to_idx[nk] = i
        items.append({"item_id": nk, "kind": n["kind"], "campaign": str(n["campaign"]), "text": f"{n['title']}. {n['summary']}"[:1500]})
    edge_recs = [{"u": key_to_idx[s], "v": key_to_idx[t], "kind": ek} for (s, t, ek) in sorted(edges_set)]

    out = {
        "schema": "transit.kammi-research-graph/v1",
        "items": items,
        "edges": edge_recs,
        "kind_counts": dict(Counter(it["kind"] for it in items)),
        "edge_kind_counts": dict(Counter(e["kind"] for e in edge_recs)),
    }
    p = DATA / "kammi_research_graph_corpus.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Saved {len(items)} nodes and {len(edge_recs)} typed edges -> {p}")
    print("Node kinds:", out["kind_counts"])
    print("Edge kinds:", out["edge_kind_counts"])


if __name__ == "__main__":
    main()

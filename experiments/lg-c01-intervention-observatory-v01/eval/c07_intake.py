"""Commission 07 Intake: Resolve Ch. XVI Notebook records & preflight host."""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import AGENT_PROFILE, StdioMcpClient, WORKBENCH_EXE, WORKBENCH_PY, sha256_file
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes


def main() -> None:
    targets = [
        "looking-glass-c01-ch16-pylara-vinculum-verdict-v01",
        "looking-glass-c01-ch16-luz-witness-partitions-v01",
        "looking-glass-c01-ch16-prep-pragmatic-signaling-v01",
    ]
    signaling_candidates = []
    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved = {}
    search_hits = []
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c07", "version": "1.0"}})
        client.notify("notifications/initialized")
        # List available search tool if any, or test known candidates
        tools_resp = client.request("tools/list", {})
        tool_names = [t["name"] for t in tools_resp.get("result", {}).get("tools", [])]

        # Probe search if available
        if "orraenix_search" in tool_names:
            sr = client.call_tool("orraenix_search", {"domain": "notebook", "query": "signaling"})
            search_hits.append({"query": "signaling", "res": sr})
            sr2 = client.call_tool("orraenix_search", {"domain": "notebook", "query": "ch16"})
            search_hits.append({"query": "ch16", "res": sr2})

        for lid in targets + signaling_candidates:
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            if cur.get("isError"):
                if lid in targets:
                    resolved[lid] = {"error": cur}
                continue
            cd = cur["data"]
            rev_id = cd["current_revision_id"]
            plen = int(cd["payload_length"])
            pdig = cd["payload_digest"]
            rd = client.call_tool(
                "orraenix_source_read",
                {
                    "domain": "notebook",
                    "reference": {"key": {"domain_id": "notebook", "local_id": lid}, "revision_id": rev_id},
                    "offset": 0,
                    "length": plen,
                },
            )
            txt = rd.get("data", {}).get("data", "")
            sha_rb = hashlib.sha256(txt.encode("utf-8")).hexdigest()
            resolved[lid] = {
                "revision_id": rev_id,
                "payload_length": plen,
                "payload_digest": pdig,
                "readback_sha256": sha_rb,
                "digest_match": sha_rb == pdig,
                "text": txt,
            }
    finally:
        client.close()

    # Hash lg_ch16 bundle files cleanly (read-only)
    ch16_dir = Path(r"d:\1Download\looking_glass_ch16\lg_ch16")
    ch16_hashes = {}
    if ch16_dir.exists():
        for fp in sorted(ch16_dir.iterdir()):
            if fp.is_file():
                sz, dg = sha256_file(fp)
                ch16_hashes[fp.name] = {"bytes": sz, "sha256": dg}

    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    out = {
        "campaign": "LG-C01",
        "commission": "Commission-07",
        "available_workbench_tools": tool_names,
        "workbench_search_hits": search_hits,
        "inherited_ch16_notebook_records": resolved,
        "ch16_bundle_hashes": ch16_hashes,
        "preflight_host": {
            "python_version": sys.version.split()[0],
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
            "host_total_ram_gib": round(hm["total_phys_bytes"] / (1024**3), 4),
            "process_rss_gib": round(pm["rss_bytes"] / (1024**3), 4),
            "prior_cumulative_cpu_core_hours": 2.265183,
            "remaining_reserve_before_c07_hours": 1.734817,
        },
    }
    p = ROOT / "manifests" / "c07_inherited_records.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print("Tools:", tool_names)
    for k, v in resolved.items():
        print(f"Notebook {k}: digest_match={v.get('digest_match')}, len={v.get('payload_length')}, rev={v.get('revision_id')}")
    print(f"Host RAM: {out['preflight_host']['host_avail_ram_gib']} / {out['preflight_host']['host_total_ram_gib']} GiB free")


if __name__ == "__main__":
    main()

"""Commission 08 Intake: Resolve Ch. XVII & XVIII Notebook records, hash lg_ch18, & preflight host."""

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
        "looking-glass-c01-ch17-pylara-three-mountains-verdict-v01",
        "looking-glass-c01-ch17-luz-representation-frontier-v01",
        "looking-glass-c01-ch17-pylara-developmental-closing-v01",
        "looking-glass-c01-ch18-luz-developmental-gates-v01",
    ]
    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved = {}
    tool_names = []
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c08", "version": "1.0"}})
        client.notify("notifications/initialized")
        tools_resp = client.request("tools/list", {})
        tool_names = [t["name"] for t in tools_resp.get("result", {}).get("tools", [])]

        for lid in targets:
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            if cur.get("isError"):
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

    ch18_dir = Path(r"d:\1Download\looking_glass_ch18\lg_ch18")
    ch18_hashes = {}
    if ch18_dir.exists():
        for fp in sorted(ch18_dir.iterdir()):
            if fp.is_file():
                sz, dg = sha256_file(fp)
                ch18_hashes[fp.name] = {"bytes": sz, "sha256": dg}

    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    out = {
        "campaign": "LG-C01",
        "commission": "Commission-08",
        "available_workbench_tools": tool_names,
        "inherited_ch17_ch18_notebook_records": resolved,
        "ch18_bundle_hashes": ch18_hashes,
        "preflight_host": {
            "python_version": sys.version.split()[0],
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
            "host_total_ram_gib": round(hm["total_phys_bytes"] / (1024**3), 4),
            "process_rss_gib": round(pm["rss_bytes"] / (1024**3), 4),
            "prior_cumulative_cpu_core_hours": 2.266919,
            "remaining_reserve_before_c08_hours": 1.733081,
        },
    }
    p = ROOT / "manifests" / "c08_inherited_records.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for k, v in resolved.items():
        print(f"Notebook {k}: digest_match={v.get('digest_match')}, len={v.get('payload_length')}, rev={v.get('revision_id')}")
    print(f"Bundle files hashed: {len(ch18_hashes)}")
    print(f"Host RAM: {out['preflight_host']['host_avail_ram_gib']} / {out['preflight_host']['host_total_ram_gib']} GiB free")


if __name__ == "__main__":
    main()

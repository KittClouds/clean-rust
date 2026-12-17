"""Commission 09 Intake: Resolve Ch. XIX-XX Notebook records, hash fossil_bed.py, & preflight host."""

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
        "looking-glass-c01-ch19-pylara-volume3-frontier-v01",
        "looking-glass-c01-ch19-luz-strange-mathematics-v01",
        "looking-glass-c01-ch19-luz-bridge-obligations-v01",
        "looking-glass-c01-ch20-pylara-bridge-geometry-c09-push-v01",
        "looking-glass-c01-ch20-luz-bridge-observatory-v01",
    ]
    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved = {}
    tool_names = []
    a034_check = {}
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c09", "version": "1.0"}})
        client.notify("notifications/initialized")
        tools_resp = client.request("tools/list", {})
        tool_names = [t["name"] for t in tools_resp.get("result", {}).get("tools", [])]

        for lid in targets:
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            if cur.get("isError"):
                resolved[lid] = {"available": False, "error": cur}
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
                "available": True,
                "revision_id": rev_id,
                "payload_length": plen,
                "payload_digest": pdig,
                "readback_sha256": sha_rb,
                "digest_match": sha_rb == pdig,
                "text": txt,
            }

        # Verify next attempt ID a034 is free
        chk34 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": "research-run-lg-c01-c09-00-fossil-audit-a034"})
        a034_check = {"a034_free": bool(chk34.get("isError")), "raw": chk34}
    finally:
        client.close()

    # Record mandatory local inspection digests of Commission 08 Fossil Bed & receipts
    fossil_files = [
        ROOT / "substrates" / "vesper" / "fossil_bed.py",
        ROOT / "eval" / "run_c08_track_b2_fossil_bed.py",
        ROOT / "results" / "commission08" / "c08_track_b2_fossil_bed_receipt.json",
        ROOT / "manifests" / "workbench_registration_receipt_a031_c08-track-b2-fossil-bed.json",
    ]
    fossil_hashes = {}
    for fp in fossil_files:
        if fp.exists():
            sz, dg = sha256_file(fp)
            fossil_hashes[str(fp.relative_to(ROOT)).replace("\\", "/")] = {"bytes": sz, "sha256": dg}

    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    avail_gib = hm["avail_phys_bytes"] / (1024**3)
    out = {
        "campaign": "LG-C01",
        "commission": "Commission-09",
        "available_workbench_tools": tool_names,
        "inherited_ch19_ch20_notebook_records": resolved,
        "a034_availability_check": a034_check,
        "fossil_bed_local_inspection": fossil_hashes,
        "preflight_host": {
            "python_version": sys.version.split()[0],
            "host_avail_ram_gib": round(avail_gib, 4),
            "host_total_ram_gib": round(hm["total_phys_bytes"] / (1024**3), 4),
            "host_guard_4gib_ok": avail_gib >= 4.0,
            "process_rss_gib": round(pm["rss_bytes"] / (1024**3), 4),
            "prior_cumulative_cpu_core_hours": 2.270647,
            "remaining_reserve_before_c09_hours": 1.729353,
        },
    }
    man_dir = ROOT / "manifests" / "commission09"
    man_dir.mkdir(parents=True, exist_ok=True)
    p = man_dir / "c09_inherited_records.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for k, v in resolved.items():
        print(f"Notebook {k}: avail={v.get('available')} | digest_match={v.get('digest_match')} | rev={v.get('revision_id')}")
    print("a034_free:", a034_check.get("a034_free"))
    print("fossil_bed.py:", fossil_hashes.get("substrates/vesper/fossil_bed.py"))
    print(f"Host RAM: {out['preflight_host']['host_avail_ram_gib']} / {out['preflight_host']['host_total_ram_gib']} GiB free (guard>=4GiB: {out['preflight_host']['host_guard_4gib_ok']})")


if __name__ == "__main__":
    main()

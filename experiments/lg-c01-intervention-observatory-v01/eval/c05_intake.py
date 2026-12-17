"""Commission 05 Intake: Resolve Ch. XIV Workbench records, verify C03-03 manifest/receipts, and preflight host."""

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
        "looking-glass-c01-ch14-pylara-duel-verdict-amphora-v01",
        "looking-glass-c01-ch14-luz-amphora-eligibility-v01",
    ]
    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved = {}
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c05", "version": "1.0"}})
        client.notify("notifications/initialized")
        for lid in targets:
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            if cur.get("isError"):
                resolved[lid] = {"error": cur}
                continue
            cdata = cur["data"]
            rev_id = cdata["current_revision_id"]
            plen = int(cdata["payload_length"])
            pdig = cdata["payload_digest"]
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

    # Check frozen C03-00 manifest and original C03-03 summary receipt
    m_path = ROOT / "results" / "commission04" / "c03_00_frozen_manifest.json"
    m_bytes = m_path.read_bytes()
    m_sha = hashlib.sha256(m_bytes).hexdigest()
    m_canon_sha = hashlib.sha256(json.dumps(json.loads(m_bytes.decode("utf-8")), sort_keys=True).encode("utf-8")).hexdigest()

    duel_summary_path = ROOT / "results" / "commission04" / "c03_03_duel_summary.json"
    duel_bytes, duel_sha = sha256_file(duel_summary_path)

    duel_script_path = ROOT / "eval" / "run_c03_duel.py"
    duel_script_bytes, duel_script_sha = sha256_file(duel_script_path)

    r_a013_path = ROOT / "manifests" / "workbench_registration_receipt_a013_c03-03-duel.json"
    r_a013 = json.loads(r_a013_path.read_text(encoding="utf-8"))

    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    avail_ram = hm["avail_phys_bytes"]
    total_ram = hm["total_phys_bytes"]
    rss_cur = pm["rss_bytes"]

    intake_record = {
        "campaign": "LG-C01",
        "commission": "Commission-05",
        "inherited_ch14_notebook_records": resolved,
        "c03_00_frozen_manifest": {
            "path": str(m_path),
            "bytes": len(m_bytes),
            "file_bytes_sha256": m_sha,
            "canonical_json_sha256": m_canon_sha,
            "matches_expected_a0e354fc": (
                m_canon_sha == "a0e354fcba859c318084712f0a9a55d550a32c4e9a3383cb60439e030cc260c8"
                or m_sha == "a0e354fcba859c318084712f0a9a55d550a32c4e9a3383cb60439e030cc260c8"
            ),
        },
        "c03_03_original_terminal_configuration": {
            "manifest_frozen_before_duel": True,
            "manifest_sha256": m_sha,
            "arena_3_sample_count_amendment": {
                "original_run2_n_ep": 24,
                "repaired_a013_n_ep": 40,
                "reason": "K=15 Hoeffding radius 0.817 + min_moment 0.25 > 1.0 at n=24; preserved failure as LG-C01-C04-FAIL-004 before terminal a013 run at n=40.",
            },
            "duel_summary_path": str(duel_summary_path),
            "duel_summary_bytes": duel_bytes,
            "duel_summary_sha256": duel_sha,
            "duel_script_sha256": duel_script_sha,
            "a013_workbench_run_key": r_a013["library_register"]["data"]["reference"]["key"]["local_id"],
            "a013_workbench_commit": r_a013["library_register"]["data"]["commit_id"],
        },
        "preflight_host": {
            "python_version": sys.version.split()[0],
            "host_avail_ram_gib": round(avail_ram / (1024**3), 4),
            "host_total_ram_gib": round(total_ram / (1024**3), 4),
            "process_rss_gib": round(rss_cur / (1024**3), 4),
            "prior_cumulative_cpu_core_hours": 2.200109,
            "remaining_reserve_before_c05_hours": 1.799891,
        },
    }
    out_p = ROOT / "manifests" / "c05_inherited_records.json"
    out_p.write_text(json.dumps(intake_record, indent=2), encoding="utf-8")
    for k, v in resolved.items():
        print(f"Notebook {k}: digest_match={v.get('digest_match')}, len={v.get('payload_length')}, rev={v.get('revision_id')}")
    print(f"Manifest canonical matches a0e354fc...: {intake_record['c03_00_frozen_manifest']['matches_expected_a0e354fc']} (canon={m_canon_sha}, file={m_sha})")
    print(f"Host RAM: {intake_record['preflight_host']['host_avail_ram_gib']} / {intake_record['preflight_host']['host_total_ram_gib']} GiB free")


if __name__ == "__main__":
    main()

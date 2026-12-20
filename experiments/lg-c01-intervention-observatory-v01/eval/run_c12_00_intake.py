"""Commission 12 C12-00 (attempt a056): Intake, Custody, Digest Pinning & Pre-Probes."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import AGENT_PROFILE, StdioMcpClient, WORKBENCH_EXE, WORKBENCH_PY, sha256_file
from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.vesper_lg import FROZEN_VESPER_LG_VERSION, VesperLGRuntime
from substrates.vesper.vesper_lg_v2 import EXPERIMENT_VERSION_V2, VesperLGV2Runtime
from substrates.vesper.v3_experimental.workshop_00 import EXPERIMENT_VERSION_V3, Workshop00Coordinator


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Resolve all 4 pinned Ch24-25 revisions + Owner GO record, check a048-a055 verified, check a056-a064 free
    nb_targets = {
        "looking-glass-c01-c12-owner-go-long-night-v01": "r-orraenix-d7f3850e8d49425745646d407ed47280e0ba7dca1f73c10fc5354b38896daa99",
        "looking-glass-c01-ch24-pylara-c11-verdict-phantasma-v01": "r-orraenix-6ab244ec1bc8ed50207d5399b4168efb596c214f931ef3280ee4565a3d2b5f96",
        "looking-glass-c01-ch24-luz-palimpsest-v01": "r-orraenix-9247cf98a4bc1df6b270df9cc885f7f1dce9a35b541cf5537ef02c12bc424e5a",
        "looking-glass-c01-ch24-pylara-long-night-locks-v01": "r-orraenix-20621b2a4c2aa08742d5e87cba8b632f114e35e40af80c00dd3ae90168b511a1",
        "looking-glass-c01-ch25-pylara-semaphora-antonym-v01": "r-orraenix-a26fa954bbf00b9cdaeeee69f0e467d76dac637e49b83e9f14a5e772527c7ea3",
    }

    c11_receipt_paths = sorted((ROOT / "manifests").glob("workbench_registration_receipt_a04[89]*.json")) + sorted(
        (ROOT / "manifests").glob("workbench_registration_receipt_a05[0-5]*.json")
    )
    c11_verified = {}
    for rp in c11_receipt_paths:
        rd = json.loads(rp.read_text(encoding="utf-8"))
        c11_verified[rp.name] = {
            "workbench_status": rd.get("workbench_status"),
            "verified": bool(rd.get("library_register", {}).get("data", {}).get("verified", False)) and (rd.get("workbench_status") == "VERIFIED"),
            "bytes": rp.stat().st_size,
        }

    c12_slots = [
        ("a056", "c12-00-intake"),
        ("a057", "c12-01-phantasma"),
        ("a058", "c12-02-uint4-resonator"),
        ("a059", "c12-03-melting-dict"),
        ("a060", "c12-04-somnium"),
        ("a061", "c12-05-long-night"),
        ("a062", "c12-06-unwritten-dict"),
        ("a063", "c12-07-foreign-palimpsest"),
        ("a064", "c12-08-semaphora-prebridge"),
    ]

    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved_nb: Dict[str, Any] = {}
    free_slots: Dict[str, bool] = {}
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c12", "version": "1.0"}})
        client.notify("notifications/initialized")
        for lid, expected_rev in nb_targets.items():
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            if cur.get("isError"):
                resolved_nb[lid] = {"available": False, "error": cur}
                continue
            cd = cur["data"]
            rev_id = cd["current_revision_id"]
            plen = int(cd["payload_length"])
            pdig = cd["payload_digest"]
            rd = client.call_tool(
                "orraenix_source_read",
                {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": lid}, "revision_id": rev_id}, "offset": 0, "length": plen},
            )
            txt = rd.get("data", {}).get("data", "")
            sha_rb = hashlib.sha256(txt.encode("utf-8")).hexdigest()
            resolved_nb[lid] = {
                "available": True,
                "pinned_match": rev_id == expected_rev,
                "revision_id": rev_id,
                "payload_length": plen,
                "digest_match": sha_rb == pdig,
            }
        for att, slug in c12_slots:
            chk = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": f"research-run-lg-c01-{slug}-{att}"})
            free_slots[att] = bool(chk.get("isError"))
    finally:
        client.close()

    # 2. Verify all 17 inherited frozen digests + pin v2 + v3 baselines
    c11_dig_path = ROOT / "manifests" / "commission11" / "C11-FROZEN-DIGESTS.json"
    c11_dig = json.loads(c11_dig_path.read_text(encoding="utf-8"))
    current_17 = {rel: {"bytes": s, "sha256": h} for rel in c11_dig["frozen_17_before_c11"] for s, h in [sha256_file(ROOT / rel)]}
    digests_17_unchanged = current_17 == c11_dig["frozen_17_before_c11"]

    v2_sz, v2_sha = sha256_file(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")
    v2_unchanged = (v2_sz == c11_dig["vesper_lg_v2_pinned"]["bytes"]) and (v2_sha == c11_dig["vesper_lg_v2_pinned"]["sha256"])

    v3_files = {}
    for p in sorted((ROOT / "substrates" / "vesper" / "v3_experimental").glob("*.py")):
        sz, sh = sha256_file(p)
        v3_files[str(p.relative_to(ROOT)).replace("\\", "/")] = {"bytes": sz, "sha256": sh}

    # 3. Verify runtime v1/v2/v3 load cleanly
    rt1 = VesperLGRuntime(obs_dim=8, seed=1)
    rt2 = VesperLGV2Runtime(obs_dim=8, seed=1)
    rt3 = Workshop00Coordinator(seed=1)
    smoke_ok = (rt1.version == FROZEN_VESPER_LG_VERSION) and (rt2.version == EXPERIMENT_VERSION_V2) and (rt3.version == EXPERIMENT_VERSION_V3)

    # 4. Run Ch25 unexecuted probe unchanged; log Ch24 missing script honestly
    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    ch25_script = c12_res / "exp_ch25_vial_rabbit_and_semaphora_repro.py"
    proc = subprocess.run([sys.executable, str(ch25_script)], capture_output=True, text=True, check=True)
    ch25_stdout_path = c12_res / "exp_ch25_vial_rabbit_and_semaphora_stdout.txt"
    ch25_stdout_path.write_text(proc.stdout, encoding="utf-8")
    ch25_sz, ch25_sha = sha256_file(ch25_script)
    ch25_out_sz, ch25_out_sha = sha256_file(ch25_stdout_path)

    ch24_probe_status = {
        "script_name": "exp_ch24_palimpsest_honing.py",
        "status": "UNAVAILABLE_LOCALLY_NOT_TRANSFERRED",
        "detail": (
            "Searched local workspace, Downloads, Temp, and verified Notebook records; standalone script "
            "exp_ch24_palimpsest_honing.py was not attached in the fetched Ch24 Notebook payloads or local filesystem. "
            "Recorded as missing per custody contract; NOT fabricated or substituted."
        ),
    }

    # 5. Pre-registration & resource ledger checks
    c11_ledger = json.loads((ROOT / "results" / "commission11" / "C11-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    starting_cumul = float(c11_ledger["cumulative_lg_c01_core_hours"])
    starting_reserve = round(4.0 - starting_cumul, 6)

    c12_man = ROOT / "manifests" / "commission12"
    c12_man.mkdir(parents=True, exist_ok=True)

    frozen_doc = {
        "frozen_17_before_c12": current_17,
        "frozen_17_unchanged_from_c11": digests_17_unchanged,
        "vesper_lg_v2_pinned": {"path": "substrates/vesper/vesper_lg_v2.py", "bytes": v2_sz, "sha256": v2_sha, "unchanged": v2_unchanged},
        "vesper_lg_v3_pinned": v3_files,
        "inherited_c11_receipts_count": len(c11_verified),
        "inherited_c11_all_verified": (len(c11_verified) == 8) and all(v["verified"] for v in c11_verified.values()),
        "inherited_ch24_ch25_notebook_revisions": resolved_nb,
    }
    (c12_man / "C12-FROZEN-DIGESTS.json").write_text(json.dumps(frozen_doc, indent=2), encoding="utf-8")

    prereg = {
        "campaign": "LG-C01",
        "commission": "Commission 12 · The Long Night & First Contact Pre-Bridge",
        "candidate": "VESPER-LG-v4-experimental",
        "coordinator": "PALIMPSEST-00",
        "qualification": "HOLD",
        "owner_go_record": "looking-glass-c01-c12-owner-go-long-night-v01",
        "starting_cumulative_core_hours": starting_cumul,
        "starting_remaining_reserve": starting_reserve,
        "commission_12_cap_core_hours": 0.620,
        "min_expected_closing_reserve": round(starting_reserve - 0.620, 6),
        "protected_reserve_floor": 1.079353,
        "archive_ceiling_bytes": 65536,
        "seed_bases": {
            "C12-01": 24100,
            "C12-02": 24200,
            "C12-03": 24300,
            "C12-04": 24400,
            "C12-05": 24500,
            "C12-06": 24600,
            "C12-07": 24700,
            "C12-08": 25800,
        },
        "allocated_attempts": dict(c12_slots),
        "slots_free_before_execution": free_slots,
    }
    (c12_man / "C12-PRE-REGISTRATION.json").write_text(json.dumps(prereg, indent=2), encoding="utf-8")

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    all_nb_ok = all(v.get("available") and v.get("pinned_match") and v.get("digest_match") for v in resolved_nb.values())
    all_slots_free = all(free_slots.values())
    passed = (
        all_nb_ok
        and digests_17_unchanged
        and v2_unchanged
        and frozen_doc["inherited_c11_all_verified"]
        and smoke_ok
        and all_slots_free
        and (avail_gib >= 4.0)
        and (peak_rss_gib <= 2.0)
    )

    receipt = {
        "attempt": "a056",
        "track": "Commission-12 C12-00: Intake, Custody & Pre-Probes",
        "status": "PASS" if passed else "FAIL",
        "scientific_qualification": "HOLD",
        "notebook_revisions_all_ok": all_nb_ok,
        "frozen_17_unchanged": digests_17_unchanged,
        "vesper_lg_v2_unchanged": v2_unchanged,
        "vesper_lg_v3_pinned_files": len(v3_files),
        "c11_receipts_all_verified": frozen_doc["inherited_c11_all_verified"],
        "a056_to_a064_slots_free": all_slots_free,
        "exp_ch25_repro": {
            "script": "results/commission12/exp_ch25_vial_rabbit_and_semaphora_repro.py",
            "bytes": ch25_sz,
            "sha256": ch25_sha,
            "stdout_file": "results/commission12/exp_ch25_vial_rabbit_and_semaphora_stdout.txt",
            "stdout_bytes": ch25_out_sz,
            "stdout_sha256": ch25_out_sha,
            "stdout_text": proc.stdout,
        },
        "exp_ch24_palimpsest_honing": ch24_probe_status,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.015,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_00_intake_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-00 {receipt['status']} | NB={all_nb_ok} | frozen17={digests_17_unchanged} | "
        f"v2={v2_unchanged} | C11_8={frozen_doc['inherited_c11_all_verified']} | "
        f"FreeGiB={avail_gib} | HeapPeak={heap_peak} B | CPU={cpu_s}s"
    )
    print(proc.stdout)


if __name__ == "__main__":
    main()

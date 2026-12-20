"""Commission 10 C10-00 (attempt a039): Inheritance, Metrology, Preflight & Frozen Smoke."""

from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import AGENT_PROFILE, StdioMcpClient, WORKBENCH_EXE, WORKBENCH_PY, sha256_file
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.vesper_lg import FROZEN_VESPER_LG_VERSION, VesperLGRuntime
from substrates.vesper.spectrometer import VesperArchiveEntry
import numpy as np


def main() -> None:
    t0 = time.process_time()

    records_to_resolve = [
        "looking-glass-c01-ch19-luz-bridge-obligations-v01",
        "looking-glass-c01-ch20-pylara-bridge-geometry-c09-push-v01",
        "looking-glass-c01-ch21-luz-witness-compass-v01",
        "looking-glass-c01-ch21-pylara-seam-rescues-v01",
        "looking-glass-c01-ch22-luz-prisma-c10-v01",
        "looking-glass-c01-ch22-pylara-team-seams-c10-v02",
        "looking-glass-c01-commission-10-final-kitt-go-v01",
    ]

    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved_nb: Dict[str, Any] = {}
    next_id_check: Dict[str, Any] = {}
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c10", "version": "1.0"}})
        client.notify("notifications/initialized")
        for lid in records_to_resolve:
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
                {
                    "domain": "notebook",
                    "reference": {"key": {"domain_id": "notebook", "local_id": lid}, "revision_id": rev_id},
                    "offset": 0,
                    "length": plen,
                },
            )
            txt = rd.get("data", {}).get("data", "")
            sha_rb = hashlib.sha256(txt.encode("utf-8")).hexdigest()
            resolved_nb[lid] = {
                "available": True,
                "revision_id": rev_id,
                "payload_length": plen,
                "payload_digest": pdig,
                "readback_sha256": sha_rb,
                "digest_match": sha_rb == pdig,
                "text": txt,
            }
        # Verify a039..a047 are free
        for aid, slug in [("a039", "c10-00-preflight"), ("a040", "c10-01-witness-compass")]:
            c = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": f"research-run-lg-c01-{slug}-{aid}"})
            next_id_check[aid] = bool(c.get("isError"))
    finally:
        client.close()

    # Hash frozen organs & reference environments
    frozen_paths = [
        "substrates/vesper/vesper01.py",
        "substrates/vesper/spectrometer.py",
        "substrates/vesper/vesper_lg.py",
        "substrates/vesper/fossil_bed.py",
        "substrates/vesper/symmetry_compass.py",
        "substrates/vesper/developmental_concepts.py",
        "substrates/vesper/experimental_bridges/obstruction_observatory.py",
        "substrates/vesper/experimental_bridges/vesper_rec.py",
        "substrates/vesper/experimental_bridges/cultural_ratchet.py",
        "substrates/vesper/experimental_bridges/epistemic_bridge.py",
        "substrates/chladni/chladni02.py",
        "substrates/amphora/amphora00.py",
        "sim/terra01.py",
        "sim/forward_world.py",
        "learners/possibility_sets.py",
        "velari/coherent_liar.py",
        "velari/vinculum_r1.py",
    ]
    frozen_digests = {}
    for rel in frozen_paths:
        fp = ROOT / rel
        sz, dg = sha256_file(fp)
        frozen_digests[rel] = {"bytes": sz, "sha256": dg}

    # Bounded frozen VESPER-LG-v1.0-frozen reference smoke replay
    rng = np.random.Generator(np.random.PCG64(201000))
    sigs = rng.integers(0, 2, size=(32, 16), dtype=np.uint8)
    entries = [VesperArchiveEntry(f"smk_{i}", "vesper_policy", (f"t_{i}",), sigs[i], int(sigs[i, 15])) for i in range(32)]
    rt = VesperLGRuntime(obs_dim=8, spectrometer_entries=entries, seed=1)
    q_smk = rt.query_and_refresh_spectrometer(0, sigs[0], None, int(sigs[0, 15]), ("t_0",))
    smoke_ok = (rt.version == FROZEN_VESPER_LG_VERSION) and (q_smk["initial_query"]["matched_indices"] == [0])

    # Pre-registration ledger
    c10_dir = ROOT / "results" / "commission10"
    man_dir = ROOT / "manifests" / "commission10"
    c10_dir.mkdir(parents=True, exist_ok=True)
    man_dir.mkdir(parents=True, exist_ok=True)

    prereg = {
        "campaign": "LG-C01",
        "commission": "Commission-10: The Architecture of Doubt",
        "candidate": "VESPER-LG-v2-experimental",
        "baseline": FROZEN_VESPER_LG_VERSION,
        "reserved_attempt_ids": {
            "C10-00": "a039",
            "C10-01": "a040",
            "C10-02": "a041",
            "C10-03": "a042",
            "C10-04": "a043",
            "C10-05": "a044",
            "C10-06": "a045",
            "C10-07": "a046",
            "C10-08": "a047",
        },
        "confirmation_seed_bases": {
            "C10-01": 2101900,
            "C10-02": 2102900,
            "C10-03": 2103900,
            "C10-04": 2104900,
            "C10-05": 2105900,
            "C10-06": 2106900,
            "C10-07": 2107900,
            "C10-08": 2108900,
        },
        "caps_core_hours": {
            "C10-00": 0.015,
            "C10-01": 0.065,
            "C10-02": 0.065,
            "C10-03": 0.060,
            "C10-04": 0.060,
            "C10-05": 0.075,
            "C10-06": 0.050,
            "Camp_I_Total": 0.390,
            "Camp_II_C10-07": 0.160,
            "Camp_III_C10-08": 0.090,
            "Commission_10_Total": 0.640,
            "Protected_Reserve_Floor": 1.079353,
        },
    }
    (man_dir / "C10-PRE-REGISTRATION.json").write_text(json.dumps(prereg, indent=2), encoding="utf-8")

    dig_doc = {
        "before_commission10": frozen_digests,
        "inherited_notebook_revisions": {
            k: {"available": v.get("available"), "digest_match": v.get("digest_match"), "revision_id": v.get("revision_id"), "len": v.get("payload_length")}
            for k, v in resolved_nb.items()
        },
        "inherited_notebook_full": resolved_nb,
        "vesper_lg_frozen_fingerprint": rt.freeze_fingerprint(),
    }
    (man_dir / "C10-FROZEN-DIGESTS.json").write_text(json.dumps(dig_doc, indent=2), encoding="utf-8")

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    avail_gib = hm["avail_phys_bytes"] / (1024**3)

    all_nb_ok = all(v.get("available") and v.get("digest_match") for v in resolved_nb.values())
    gate_pass = all_nb_ok and smoke_ok and (avail_gib >= 4.0) and next_id_check.get("a039", False)

    receipt = {
        "attempt": "a039",
        "track": "Commission-10 C10-00: Inheritance, Metrology & Preflight",
        "status": "PASS" if gate_pass else "BLOCKED_BY_INHERITANCE",
        "all_7_notebook_revisions_verified": all_nb_ok,
        "frozen_smoke_passed": smoke_ok,
        "a039_free": next_id_check.get("a039"),
        "frozen_files_hashed": len(frozen_digests),
        "prior_cumulative_core_hours": 2.275916,
        "remaining_reserve_before_c10": 1.724084,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.015,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(avail_gib, 4),
        },
        "qualification": "HOLD",
    }
    (c10_dir / "c10_00_preflight_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C10-00 status={receipt['status']} | nb_7={all_nb_ok} | smoke={smoke_ok} | CPU={cpu_s:.4f}s | FreeRAM={avail_gib:.4f}GiB")
    for k, v in resolved_nb.items():
        print(f"  {k}: avail={v.get('available')} match={v.get('digest_match')} rev={v.get('revision_id')}")


if __name__ == "__main__":
    main()

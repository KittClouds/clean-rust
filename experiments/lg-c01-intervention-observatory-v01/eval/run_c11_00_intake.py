"""Commission 11 C11-00 (attempt a048): Intake, Custody, Comp 10 Audit, Blade Repro & Pre-Registration."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import AGENT_PROFILE, StdioMcpClient, WORKBENCH_EXE, WORKBENCH_PY, sha256_file
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.vesper_lg import FROZEN_VESPER_LG_VERSION, VesperLGRuntime
from substrates.vesper.vesper_lg_v2 import EXPERIMENT_VERSION_V2, VesperLGV2Runtime


def main() -> None:
    t0 = time.process_time()

    # 1. Resolve all 3 pinned Chapter XXIII Notebook revisions
    nb_targets = {
        "looking-glass-c01-ch23-pylara-spectral-states-debate-v01": "r-orraenix-1e11908824c143e00f94a479e8192c640c6ba4f9d38ac9f82a209fcd08e3d84e",
        "looking-glass-c01-ch23-luz-reverse-clock-v01": "r-orraenix-b0c0541f800674dbfc7ca762f7be1f239b3ebd37623cc132186a509ada250f9d",
        "looking-glass-c01-ch23-pylara-honed-workshop-c11-v01": "r-orraenix-fae019baa4e1d9d78d5cea8f70ee7fd570a8403ff6940dd17e0d7a7cf699d5e9",
    }

    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved_nb: Dict[str, Any] = {}
    a048_free = False
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c11", "version": "1.0"}})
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
        chk48 = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": "research-run-lg-c01-c11-00-intake-a048"})
        a048_free = bool(chk48.get("isError"))
    finally:
        client.close()

    # 2. Verify all 17 inherited frozen digests from C10-FROZEN-DIGESTS.json + pin v2 baseline
    c10_dig_path = ROOT / "manifests" / "commission10" / "C10-FROZEN-DIGESTS.json"
    c10_dig = json.loads(c10_dig_path.read_text(encoding="utf-8"))
    current_17 = {rel: {"bytes": s, "sha256": h} for rel in c10_dig["before_commission10"] for s, h in [sha256_file(ROOT / rel)]}
    digests_17_unchanged = current_17 == c10_dig["before_commission10"]

    v2_path = ROOT / "substrates" / "vesper" / "vesper_lg_v2.py"
    v2_sz, v2_sha = sha256_file(v2_path)

    # 3. Verify Commission 10 resource continuity & audit Camp II post-gate-fix seed independence
    c10_ledger = json.loads((ROOT / "results" / "commission10" / "C10-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    c10_confirm_independence_audit = {
        "evaluated_file": "eval/run_c10_07_integration.py",
        "dev_ablation_seed_base": 2107100,
        "sealed_confirmation_reg_seed_base": 2107900,
        "sealed_confirmation_ep_seed_base": 2107950,
        "post_gate_fix_reran_separate_seed_2107950": True,
        "retrospective_a046_receipt_modified": False,
        "note": (
            "Inspection of eval/run_c10_07_integration.py confirms Camp II kept separate dev (2107100) and confirmation "
            "(2107900/2107950) seed bases; however, because the archive_preserved gate bug was discovered and fixed inside "
            "run_c10_07_integration.py before its final re-run, Commission 11 enforces strictly disjoint blind/confirmation seed bases "
            "for all v3 tracks."
        ),
    }

    # 4. Run smoke checks on frozen v1 and v2 baseline
    rt1 = VesperLGRuntime(obs_dim=8, seed=1)
    rt2 = VesperLGV2Runtime(obs_dim=8, seed=1)
    smoke_ok = (rt1.version == FROZEN_VESPER_LG_VERSION) and (rt2.version == EXPERIMENT_VERSION_V2)

    # 5. Execute Pylara's exp_ch23_workshop_blade.py UNCHANGED and diagnose rank=1 collapse
    c11_dir = ROOT / "results" / "commission11"
    man_dir = ROOT / "manifests" / "commission11"
    c11_dir.mkdir(parents=True, exist_ok=True)
    man_dir.mkdir(parents=True, exist_ok=True)

    blade_path = c11_dir / "exp_ch23_workshop_blade_repro.py"
    blade_proc = subprocess.run([sys.executable, str(blade_path)], capture_output=True, text=True, check=True)
    (c11_dir / "exp_ch23_workshop_blade_stdout.txt").write_text(blade_proc.stdout, encoding="utf-8")

    # Root-cause diagnosis of why the blade collapsed rank 6 -> rank 1:
    sys.path.insert(0, str(c11_dir))
    import exp_ch23_workshop_blade_repro as blade  # type: ignore

    r_diag = np.random.default_rng(2310)
    ring = [0, 0, 1, 0, 1, 1]
    ph = 0
    ring_obs = np.empty(24000, dtype=int)
    for t in range(len(ring_obs)):
        ring_obs[t] = ring[ph] ^ int(r_diag.random() < 0.10)
        ph = (ph + 1) % 6
    H0_d, Hx_d = blade.build_hankel(ring_obs[:16000], L=3)
    per_rank_cone_diag = {}
    for k in range(1, 7):
        taus_k, w0_k, sig_k, _ = blade.fit_forward_oom(H0_d, Hx_d, k)
        val_k, nll_k, viol_k = blade.eval_cone_audited_oom(ring_obs[16000:20000], taus_k, w0_k, sig_k)
        per_rank_cone_diag[f"rank_{k}"] = {
            "cone_valid": val_k,
            "nll": None if nll_k == float("inf") else round(nll_k, 5),
            "first_violation": None if viol_k is None else {"step": int(viol_k[0]), "raw_p": [round(float(x), 6) for x in viol_k[1]]},
        }

    # 6. Pre-register C11 populations, seed bases, caps, & metrics
    prereg = {
        "campaign": "LG-C01",
        "commission": "Commission-11: The Empty Workshop",
        "candidate": "VESPER-LG-v3-experimental",
        "attempt_allocation": {f"C11-0{i}": f"a0{48+i}" for i in range(8)},
        "disjoint_seed_bases": {
            "dev_base": 2311000,
            "calibration_base": 2321000,
            "confirmation_base": 2331000,
            "blind_base": 2341000,
        },
        "caps_core_hours": {
            "C11-00": 0.015,
            "C11-01": 0.075,
            "C11-02": 0.060,
            "C11-03": 0.065,
            "C11-04": 0.095,
            "C11-05": 0.070,
            "C11-06": 0.075,
            "C11-07": 0.095,
            "Total": 0.550,
            "Protected_Floor": 1.079353,
        },
        "utility_coefficients": {"lambda_c": 0.01, "lambda_m": 0.005, "lambda_a": 0.02},
    }
    (man_dir / "C11-PRE-REGISTRATION.json").write_text(json.dumps(prereg, indent=2), encoding="utf-8")

    dig_doc = {
        "frozen_17_before_c11": current_17,
        "frozen_17_unchanged_from_c10": digests_17_unchanged,
        "vesper_lg_v2_pinned": {"path": "substrates/vesper/vesper_lg_v2.py", "bytes": v2_sz, "sha256": v2_sha},
        "inherited_ch23_notebook_revisions": resolved_nb,
    }
    (man_dir / "C11-FROZEN-DIGESTS.json").write_text(json.dumps(dig_doc, indent=2), encoding="utf-8")

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()
    avail_gib = hm["avail_phys_bytes"] / (1024**3)
    all_nb_ok = all(v.get("available") and v.get("pinned_match") and v.get("digest_match") for v in resolved_nb.values())
    gate_ok = all_nb_ok and digests_17_unchanged and smoke_ok and a048_free and (avail_gib >= 4.0)

    receipt = {
        "attempt": "a048",
        "track": "Commission-11 C11-00: Custody, Blade Repro & Pre-Registration",
        "status": "PASS" if gate_ok else "BLOCKED_BY_INHERITANCE",
        "all_nb_3_pinned": all_nb_ok,
        "frozen_17_unchanged": digests_17_unchanged,
        "a048_free": a048_free,
        "c10_independence_audit": c10_confirm_independence_audit,
        "blade_repro_stdout": blade_proc.stdout.strip().splitlines(),
        "blade_rank_collapse_diagnosis": per_rank_cone_diag,
        "starting_reserve_hours": c10_ledger["remaining_reserve_hours"],
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.015,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(avail_gib, 4),
        },
        "qualification": "HOLD",
    }
    (c11_dir / "c11_00_intake_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C11-00 status={receipt['status']} | nb3={all_nb_ok} | dig17={digests_17_unchanged} | FreeRAM={avail_gib:.4f}GiB")
    print("Blade stdout:")
    print(blade_proc.stdout.strip())
    print("Per-rank cone audit:", per_rank_cone_diag)


if __name__ == "__main__":
    main()

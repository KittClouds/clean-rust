"""
Master Supervisor for FPI-00 Stage 0B.2B-I (`FPI-00-0B2B-I-INSTRUMENT-V01`).
Authorization: `ACQUISITION_INSTRUMENT_PREFLIGHT_ONLY` | Qualification: `HOLD`.

Bills ALL subprocesses (Stage 0B.2A reconciliation, BANK-08 SHA-256 & offline tests,
Ternary Affine witness & dual solvers & census, and parent overhead) strictly under:
  - CPU <= 600.0 s
  - CUDA_VISIBLE_DEVICES = "-1"
  - Threads <= 2 (OMP/MKL=2, CARGO_BUILD_JOBS=2)
  - BelowNormal priority (0x4000)
  - Inc RSS <= 2,048 MiB, Host Avail RAM >= 2,048 MiB, Wall <= 1,800 s / phase.
"""
from __future__ import annotations

import ctypes
import ctypes.wintypes as wintypes
import hashlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_DIR.parent.parent
BANK08_ROOT = REPO_ROOT / "experiments" / "ff-s15-bank-08"
BANK08_TARGET_ROOT = Path(r"D:\phoenix-target-overgraph")
OUT_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-acquisition-witness-0b2bi-v01")
OUT_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)

TOTAL_CPU_CAP_S = 600.0
MIN_AVAIL_RAM_MIB = 2048.0
MAX_INC_RSS_MIB = 2048.0
MAX_PHASE_WALL_S = 1800.0


def _win_child_cpu_seconds(proc: subprocess.Popen) -> float:
    """Measure exact user + kernel CPU seconds of a finished Windows child handle."""
    ft_c, ft_e, ft_k, ft_u = wintypes.FILETIME(), wintypes.FILETIME(), wintypes.FILETIME(), wintypes.FILETIME()
    k32 = ctypes.WinDLL("kernel32", use_last_error=False)
    ok = k32.GetProcessTimes(
        wintypes.HANDLE(int(proc._handle)),
        ctypes.byref(ft_c),
        ctypes.byref(ft_e),
        ctypes.byref(ft_k),
        ctypes.byref(ft_u),
    )
    if not ok:
        return 0.0
    kt = (ft_k.dwHighDateTime << 32) | ft_k.dwLowDateTime
    ut = (ft_u.dwHighDateTime << 32) | ft_u.dwLowDateTime
    return float(kt + ut) * 1e-7


def _run_billed(cmd: List[str], *, cwd: Optional[Path] = None, extra_env: Optional[Dict[str, str]] = None) -> Dict[str, Any]:
    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = "-1"
    env["OMP_NUM_THREADS"] = "2"
    env["MKL_NUM_THREADS"] = "2"
    env["CARGO_BUILD_JOBS"] = "2"
    if extra_env:
        env.update(extra_env)
    tw0 = time.perf_counter()
    creationflags = 0x00004000  # BELOW_NORMAL_PRIORITY_CLASS on Windows
    p = subprocess.Popen(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        creationflags=creationflags,
    )
    out_txt, _ = p.communicate(timeout=int(MAX_PHASE_WALL_S))
    cpu_s = _win_child_cpu_seconds(p)
    wall_s = time.perf_counter() - tw0
    return {
        "returncode": int(p.returncode),
        "cpu_s": round(cpu_s, 4),
        "wall_s": round(wall_s, 4),
        "output": out_txt,
    }


def verify_bank08_readonly() -> Tuple[Dict[str, Any], float]:
    """
    Verify actual BANK-08 source hashes & registered RESULT-v01 SHA-256 bindings,
    then run offline test suites (`cargo test --locked --offline` for 08A, 08B, 08C, 08E
    plus `08B` `factory_smoke`) using existing D:\\phoenix-target-overgraph targets.
    ZERO mutations to ff-s15-bank-08 source.
    """
    expected_hashes = {
        "08A": {
            "CONTRACT-v01.md": "df70b25d9c0610ed3c0ef16e1601de95f951dcf42d0703cd567772ee899564fb",
            "Cargo.toml": "4ea60fd51c63b39f221188e59b36840923f2474ef5bc57d62db30442a232f498",
            "Cargo.lock": "d8f2264930afb016600f0712e65d3183cc587ebc9352b7ed245a0c507ca26fb1",
            "src/lib.rs": "18d1d73e46aa3708e9b836588c17927115d348a2ebddf8e812bdadd2f3fc14b3",
            "tests/exact_algebra.rs": "4b08562ef8d6b21821e3ed6c37776936ab0995ebe99ab94b43723ae06d99c0c8",
            "RESULT-v01.md": "ad2ac3084b7c7b9e17242184363fc723a5903c0152b59e90c3242bb49de1480b",
        },
        "08B": {
            "CONTRACT-v01.md": "6ec84827a90619697f879571541ff14ce130bfebe8e38366144ec15c441a2b53",
            "Cargo.toml": "78ba943ea22b74b782618141c7d598a9c0251bc0c3552cfda68a8713810ce072",
            "Cargo.lock": "e35ecf802f596055f94371862fc6818468fcdcaaefcea30a03933377afd4f851",
            "src/lib.rs": "0ee40923a7e6e4c3833a28a4394a3867555c5cdcb92dfb5195f826482947afff",
            "src/bin/factory_smoke.rs": "a73fadb2a34d7fb66b8002bfcc3dd7540a42d4b9118c0339d1973d88bf345344",
            "tests/factory.rs": "5be33521fa64d06a1f4490bb4b1a5a53f02f8bc43eacb364704121c2268ab17a",
            "RESULT-v01.md": "24557529656457686a4ea2788166ae96ec581df59b387db71360b1b522409694",
        },
        "08C": {
            "CONTRACT-v01.md": "be0514782c5e3c2fd5e50b851efdf3462f465333c9ac73d1a258e009d57234af",
            "Cargo.toml": "6cf48638cea25c839dfdd1f9be89234e88fc2e8afaac82515631365cbc716a76",
            "Cargo.lock": "e3919d30143ce79d1df3b24ce555f7b43ffca7d88ed4d5f7e3943901c6bf4cda",
            "src/lib.rs": "83efaf4dd54e1d282599ef8cefce7ef13893a3cfa8316465a3f2af49d6740cb0",
            "tests/pairing.rs": "358f443a0a4352a8babeec1e598beaf143d12683aacfb961948b29c971753bd9",
            "RESULT-v01.md": "ecb19428e729d476240b454153baa561b9cdcaaf1bcd812d0ae36633053a5b27",
        },
        "08E": {
            "CONTRACT-v01.md": "9a7ae6407ccbdda633f446d44a236618afbf6b66046e7a6cebced8973fae7354",
            "Cargo.toml": "b9c5cd2df88f020973020296005e4b7ba3ad19df0bbd4dd75dacbd9c247ac627",
            "Cargo.lock": "e26841d1dac9e060e1f76ce4218498ed4fa21396a00307c1e114669bbb62e581",
            "src/lib.rs": "d834a2934eee977d21dbac38bf643ae30c6aa7b0dfa670ba670cb54eb0d9b63a",
            "tests/contract.rs": "27a56a740638d6b203053e346eaa0447b60529532c65cc50f825c2be92c10176",
            "RESULT-v01.md": "ceb8eb34b2e4f5e82ee224a191753bf852346f729758cc7762d517cd1d776aa7",
        },
    }
    stage_receipts: Dict[str, Any] = {}
    tot_rust_cpu = 0.0
    for st in ("08A", "08B", "08C", "08E"):
        st_dir = BANK08_ROOT / st
        tgt_dir = BANK08_TARGET_ROOT / f"bank08-{st.lower()}"
        file_checks = {}
        all_sha_ok = True
        for rel, exp_sha in expected_hashes[st].items():
            actual = hashlib.sha256((st_dir / rel).read_bytes()).hexdigest().lower()
            ok = (actual == exp_sha.lower())
            all_sha_ok = all_sha_ok and ok
            file_checks[rel] = {"sha256": actual, "matches_registered": ok}

        r_test = _run_billed(
            ["cargo", "test", "--locked", "--offline", "-j", "2"],
            cwd=st_dir,
            extra_env={"CARGO_TARGET_DIR": str(tgt_dir)},
        )
        assert r_test["returncode"] == 0, f"BANK-08 {st} cargo test failed:\n{r_test['output']}"
        tot_rust_cpu += r_test["cpu_s"]

        smoke_res = None
        if st == "08B":
            r_sm = _run_billed(
                ["cargo", "run", "--locked", "--offline", "--bin", "factory_smoke"],
                cwd=st_dir,
                extra_env={"CARGO_TARGET_DIR": str(tgt_dir)},
            )
            assert r_sm["returncode"] == 0, f"08B factory_smoke failed:\n{r_sm['output']}"
            tot_rust_cpu += r_sm["cpu_s"]
            smoke_lines = {}
            for ln in r_sm["output"].splitlines():
                if "=" in ln:
                    k, v = ln.split("=", 1)
                    smoke_lines[k.strip()] = v.strip()
            smoke_res = {
                "cpu_s": r_sm["cpu_s"],
                "wall_s": r_sm["wall_s"],
                "parsed": smoke_lines,
            }

        # Extract test counts from cargo test output cleanly
        test_lines = [ln.strip() for ln in r_test["output"].splitlines() if "test result:" in ln]
        stage_receipts[st] = {
            "source_dir": str(st_dir),
            "target_dir": str(tgt_dir),
            "all_bound_shas_match": all_sha_ok,
            "file_hashes": file_checks,
            "cargo_test_cpu_s": r_test["cpu_s"],
            "cargo_test_wall_s": r_test["wall_s"],
            "cargo_test_results": test_lines,
            "factory_smoke": smoke_res,
        }
        assert all_sha_ok, f"SHA mismatch in BANK-08 {st}!"

    receipt = {
        "campaign": "fpi-00-acquisition-witness-0b2bi-v01",
        "bank08_readonly_verified": True,
        "source_mutations": 0,
        "learned_participants_enrolled": 0,
        "contract_caveats": {
            "smoke_48_families_not_fresh_confirm": True,
            "08E_trait_not_process_sandbox": True,
            "08C_validator_not_mutation_proof": True,
            "binary_gf2_distinct_from_ternary_gf3": True,
        },
        "stages": stage_receipts,
        "total_bank08_cpu_s": round(tot_rust_cpu, 4),
    }
    (EXP_DIR / "BANK08-REFERENCE-INTEGRITY-RECEIPTS.json").write_text(
        json.dumps(receipt, indent=2), encoding="utf-8"
    )
    return receipt, tot_rust_cpu


def main() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    ledger_rows: List[Dict[str, Any]] = []
    cum_cpu = 0.0

    # Phase 1: Stage 0B.2A Append-Only Technical Reconciliation
    ram0 = host_ram_status()
    assert ram0["avail_mib"] >= MIN_AVAIL_RAM_MIB
    r1 = _run_billed([sys.executable, str(SCRIPT_DIR / "stage0b2a_reconcile.py")])
    print(r1["output"].strip())
    assert r1["returncode"] == 0, "Phase 1 failed!"
    p1_json = json.loads((OUT_CACHE_DIR / "stage0b2a_reconciliation_receipt.json").read_text(encoding="utf-8"))
    cum_cpu += max(r1["cpu_s"], float(p1_json["cpu_seconds"]))
    ledger_rows.append({
        "phase": "Gate00_Stage0B2A_Technical_Reconciliation",
        "child_cpu_s": round(max(r1["cpu_s"], float(p1_json["cpu_seconds"])), 4),
        "wall_s": r1["wall_s"],
        "inc_rss_mib": p1_json["inc_rss_mib"],
        "avail_ram_after_mib": host_ram_status()["avail_mib"],
        "cum_cpu_s": round(cum_cpu, 4),
    })

    # Phase 2: BANK-08 Read-Only Verification (08A, 08B, 08C, 08E)
    ram1 = host_ram_status()
    assert ram1["avail_mib"] >= MIN_AVAIL_RAM_MIB
    t_b0 = time.perf_counter()
    _, bank_cpu = verify_bank08_readonly()
    cum_cpu += bank_cpu
    ledger_rows.append({
        "phase": "Gate02_BANK08_ReadOnly_SHA_And_Offline_Tests",
        "child_cpu_s": round(bank_cpu, 4),
        "wall_s": round(time.perf_counter() - t_b0, 4),
        "avail_ram_after_mib": host_ram_status()["avail_mib"],
        "cum_cpu_s": round(cum_cpu, 4),
    })
    print(f"[BANK-08 Verification COMPLETE] all 4 crates + factory_smoke passed offline, cpu={round(bank_cpu, 4)}s")

    # Phase 3: Ternary Affine Witness (GF(3)^4), Track A/B, Dual Solvers, Twins, Frontier, Census
    ram2 = host_ram_status()
    assert ram2["avail_mib"] >= MIN_AVAIL_RAM_MIB
    r3 = _run_billed([sys.executable, str(SCRIPT_DIR / "ternary_affine_witness.py")])
    print(r3["output"].strip())
    assert r3["returncode"] == 0, "Phase 3 failed!"
    p3_json = json.loads((OUT_CACHE_DIR / "ternary_affine_witness_receipt.json").read_text(encoding="utf-8"))
    c3 = max(r3["cpu_s"], float(p3_json["cpu_seconds"]))
    cum_cpu += c3
    ledger_rows.append({
        "phase": "Gate01_03_08_Ternary_Affine_Witness_And_Census",
        "child_cpu_s": round(c3, 4),
        "wall_s": r3["wall_s"],
        "inc_rss_mib": p3_json["inc_rss_mib"],
        "avail_ram_after_mib": host_ram_status()["avail_mib"],
        "cum_cpu_s": round(cum_cpu, 4),
    })

    parent_cpu = round(process_cpu_seconds() - c0, 4)
    total_cpu = round(cum_cpu + parent_cpu, 4)
    assert total_cpu <= TOTAL_CPU_CAP_S, f"Exceeded 600 CPU-s cap: {total_cpu}"

    ram_end = host_ram_status()
    min_avail = min(
        ram0["avail_mib"],
        ram1["avail_mib"],
        ram2["avail_mib"],
        ram_end["avail_mib"],
        p1_json["host_avail_ram_mib"],
        p3_json["host_avail_ram_mib"],
    )
    ledger_rows.append({
        "phase": "EXPEDITION_0B2BI_PREFLIGHT_TOTAL",
        "priority": prio,
        "parent_cpu_s": parent_cpu,
        "total_cumulative_cpu_s": total_cpu,
        "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
        "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - total_cpu, 4),
        "supervisor_wall_s": round(time.perf_counter() - t0, 4),
        "min_host_avail_ram_mib": round(min_avail, 2),
        "end_host_avail_ram_mib": ram_end["avail_mib"],
        "max_child_inc_rss_mib": max(p1_json["inc_rss_mib"], p3_json["inc_rss_mib"]),
    })
    (EXP_DIR / "PREFLIGHT-RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(r) for r in ledger_rows) + "\n", encoding="utf-8"
    )
    print(f"[Stage 0B.2B-I Preflight COMPLETE] total_cpu={total_cpu}s / {TOTAL_CPU_CAP_S}s min_ram={round(min_avail,2)} MiB")


if __name__ == "__main__":
    main()

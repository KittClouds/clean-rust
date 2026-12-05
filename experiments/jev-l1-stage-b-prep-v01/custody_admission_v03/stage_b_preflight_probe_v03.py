"""Phase 3 non-admin Compute preflight & Go/No-Go gate probe (no held-out data or Phase 4 outputs touched)."""

from __future__ import annotations

import ctypes
from ctypes import wintypes
import json
from pathlib import Path
import sys
import tempfile
import winreg

DRIVER_DIR = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package3_executable_instrument")
PKG1_PATH = Path(r"C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\package1_checkpoint_identity\stage-b-checkpoint-and-backbone-binding-v01.json")
sys.path.insert(0, str(DRIVER_DIR))

import run_stage_b_native_v01 as v1
import run_stage_b_native_v02 as v2
import run_stage_b_native_v03 as v3
from stage_b_controls_v03 import (
    PHASES,
    REGISTRY_KEY,
    approved_policy,
    current_process_sid,
    require,
    require_custody_denial,
    require_free_gpu,
    sha_file,
    strict_json,
)
from stage_b_job_v03 import child_environment, read_platform_helper, run_job


def probe_hklm_write_denied() -> dict[str, str]:
    outcomes: dict[str, str] = {}
    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, REGISTRY_KEY, 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as ro:
        _ = winreg.QueryValueEx(ro, "Binding")[0]
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, REGISTRY_KEY, 0, winreg.KEY_SET_VALUE | winreg.KEY_WOW64_64KEY) as rw:
            winreg.SetValueEx(rw, "Binding", 0, winreg.REG_SZ, "{}")
        raise RuntimeError("SECURITY_FAILURE: non-admin Compute could write HKLM Binding")
    except PermissionError as exc:
        outcomes["modify_binding_value"] = f"ACCESS_DENIED (WinError {exc.winerror})"

    try:
        with winreg.CreateKeyEx(winreg.HKEY_LOCAL_MACHINE, REGISTRY_KEY + r"\NegativeProbe", 0, winreg.KEY_WRITE | winreg.KEY_WOW64_64KEY):
            pass
        raise RuntimeError("SECURITY_FAILURE: non-admin Compute could create HKLM subkey")
    except PermissionError as exc:
        outcomes["create_subkey"] = f"ACCESS_DENIED (WinError {exc.winerror})"
    return outcomes


def probe_file_write_denied(path: Path) -> str:
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    open_file = kernel32.CreateFileW
    open_file.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
        wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE,
    ]
    open_file.restype = wintypes.HANDLE
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    generic_write = 0x40000000
    handle = open_file(str(path), generic_write, 0x7, None, 3, 0x02000000, None)
    if handle == ctypes.c_void_p(-1).value:
        err = ctypes.get_last_error()
        require(err == 5, f"Expected Win32 error 5 writing protected file {path}, got {err}")
        return "OS_ACL_WRITE_DENIED"
    kernel32.CloseHandle(handle)
    raise RuntimeError(f"SECURITY_FAILURE: non-admin Compute opened {path} for write")


def main() -> None:
    require(not ctypes.windll.shell32.IsUserAnAdmin(), "Preflight probe must run non-admin")
    sid = current_process_sid()
    python = Path(sys.executable).resolve()

    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, REGISTRY_KEY, 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as key:
        raw_binding = winreg.QueryValueEx(key, "Binding")[0]
    binding = strict_json(raw_binding)
    policy_path = Path(binding["policy_path"])
    policy = approved_policy()
    require(policy.get("schema") == "jev-l1-stage-b-custody-policy-v03", "Bad policy schema")

    roles = policy["actor_sids"]
    require(set(roles) == set(PHASES), "Incomplete actor_sids")
    require(sid == roles["ExtractFeatures"] == roles["PredictOnly"], f"SID {sid} != Compute SID")
    require(roles["BuildDevPanel"] not in {sid} and roles["ScoreAndReplay"] not in {sid}, "Principal overlap")

    root = Path(policy["flight_root"])
    require(root.is_absolute() and root == root.resolve(strict=True), "Noncanonical flight_root")

    # 1. Negative probes from non-admin Compute account
    hklm_denials = probe_hklm_write_denied()
    custody_dir_denial = require_custody_denial(root / "custody")
    canary_denial = require_custody_denial(root / "custody/compute-denial-canary.bin")
    policy_write_denial = probe_file_write_denied(policy_path)
    blind_path = root / "inputs/blind-comparison-receipt-v01.json"
    blind_write_denial = probe_file_write_denied(blind_path)
    excl_path = root / "inputs/l1-field-exclusion-domain-hashes-v01.json"
    excl_write_denial = probe_file_write_denied(excl_path)
    python_write_denial = probe_file_write_denied(python)

    # 2. Verify pinned code digests + BuildDevPanel grant + exclusion projection + clean dirs
    expected_code = v3.code_files(python)
    code_shas = {name: sha_file(p) for name, p in expected_code.items()}
    build_entry = policy["grants"]["BuildDevPanel"]
    require(bool(build_entry.get("library_event", "").startswith("sha256:")), "Missing BuildDevPanel library_event")
    build_grant_path = Path(build_entry["path"])
    require(sha_file(build_grant_path) == build_entry["sha256"], "BuildDevPanel grant hash drift")
    build_grant = strict_json(build_grant_path.read_bytes())
    require(build_grant.get("admitted_code_sha256s") == code_shas, "Code digest set mismatch vs grant")

    require(sha_file(excl_path) == build_grant["exclusion_projection_sha256"], "Exclusion projection drift")
    excl_doc = strict_json(excl_path.read_bytes())
    require(
        excl_doc.get("schema") == "jev-l1-field-exclusion-domain-hash-sets-v01"
        and len(excl_doc.get("e1_neighborhood_hashes", [])) == 2000,
        "Exclusion payload structure mismatch",
    )
    require(not (root / "public/dev").exists() and not (root / "custody/panel").exists(), "Unexpected pre-flight dev/panel output")

    # 3. Verify VRAM floor + run v02 --mode preflight INSIDE Stage B Job Object + child_environment
    require_free_gpu()
    helper = read_platform_helper(v3.JOB_HELPER)
    with tempfile.TemporaryDirectory(dir=str(root / "receipts"), ignore_cleanup_errors=True) as tmp:
        scratch = Path(tmp) / "scratch"
        scratch.mkdir()
        run_dir = Path(tmp) / "v02-preflight"
        run_dir.mkdir()
        env = child_environment(python, scratch, gpu=True)
        driver_code = (
            f"import sys; sys.path.insert(0, {str(DRIVER_DIR)!r}); "
            "import run_stage_b_native_v02 as m; "
            f"sys.argv = ['run_stage_b_native_v02.py', '--mode', 'preflight', '--run-dir', {str(run_dir)!r}, '--blind-comparison-receipt', {str(blind_path)!r}]; "
            "m.main()"
        )
        cmd = [python, "-I", "-B", "-c", driver_code]
        job_report = run_job(helper, cmd, run_dir, env, cpu_budget_ms=120_000, wall_budget_ms=120_000)
        child_log = (run_dir / "child.log").read_bytes()
        require(
            job_report["exit_code"] == 0 and job_report["stop"] is None,
            f"Preflight job failed: {job_report}; child.log={child_log.decode('utf-8', errors='replace')}",
        )
        preflight_out = strict_json(child_log)
        require(preflight_out.get("status") == "STAGE_B_NATIVE_V02_PREFLIGHT_PASS", f"Unexpected preflight status: {preflight_out}")

    # 4. Dry-load 1 R3 dev checkpoint & confirm 64 dev / 128 held-out isolation
    pkg1 = strict_json(PKG1_PATH.read_bytes())
    require(pkg1["development_checkpoints"]["history_count"] == 64, "Dev history count != 64")
    require(
        pkg1["split_rule"]["held_out_count"] == 128
        and pkg1["split_rule"]["held_out_checkpoints_opened_or_bound"] is False
        and pkg1["split_rule"]["r3_evaluation_panel_opened"] is False,
        "Held-out invariant violated in Package 1 binding",
    )
    h0 = pkg1["development_checkpoints"]["histories"][0]
    m0 = h0["checkpoints_step120"]["ONE_X"]
    head_state = v1.load_verified_r3_step120_checkpoint(
        path=Path(m0["absolute_path"]),
        expected_file_sha256=m0["sha256"],
        expected_seed=int(h0["seed"]),
        expected_branch="ONE_X",
    )
    dry_ckpt = {
        "seed": int(h0["seed"]),
        "branch": "ONE_X",
        "path": m0["absolute_path"],
        "sha256": m0["sha256"],
        "tensor_keys": sorted(head_state.keys()),
        "total_params": sum(t.numel() for t in head_state.values()),
    }

    receipt = {
        "schema": "jev-l1-stage-b-phase3-preflight-gate-v03",
        "status": "PHASE_3_GO_PREFLIGHT_PASS",
        "compute_sid": sid,
        "custody_sid_distinct": True,
        "hklm_binding": binding,
        "hklm_negative_write_probes": hklm_denials,
        "custody_dir_denial": custody_dir_denial,
        "custody_canary_denial": canary_denial,
        "policy_write_denial": policy_write_denial,
        "blind_receipt_write_denial": blind_write_denial,
        "exclusion_write_denial": excl_write_denial,
        "python_write_denial": python_write_denial,
        "code_digests_count": len(code_shas),
        "exclusion_projection_sha256": build_grant["exclusion_projection_sha256"],
        "build_dev_panel_library_event": build_entry["library_event"],
        "confined_preflight_job": job_report,
        "v02_preflight_output": preflight_out,
        "dry_loaded_single_dev_checkpoint": dry_ckpt,
        "held_out_count": 128,
        "held_out_opened_or_bound": False,
    }
    out_path = root / "receipts/phase3-compute-preflight-v03.json"
    out_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()

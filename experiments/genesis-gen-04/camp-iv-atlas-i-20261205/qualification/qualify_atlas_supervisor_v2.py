"""ATLAS-00 V03 synthetic qualification of scripts/atlas_supervisor.py (v2).

Requalifies the original twelve controls (T1-T10, with T8 split into T8a, T8b, T8c) and adds targeted
controls for the three v2 defects and their interactions:
  T11  overlapping accounting roots (nested refused, identical deduplicated)
  T12  write-then-delete between samples (job write counter sees it; retained ceiling does not)
  T13  crash without a completion row (real supervisor kill; child dies with it; reconciliation)
  T14  ledger lock present
  T15  ledger inside an accounting root
  T16  torn ledger line
  T17  start receipt precedes launch; binding refusal leaves no start row; supervisor hash recorded

Every child writes only synthetic bytes under qualification/work. Pass criteria read the ledger rows the
supervisor itself wrote. Writes receipts/ATLAS-00-SUPERVISOR-QUALIFICATION-V02.json. The v1 harness and its
V01 receipt are left unchanged.
"""
from __future__ import annotations

import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SUPERVISOR = ROOT / "scripts" / "atlas_supervisor.py"
CHILD = HERE / "synthetic_child.py"
WORK = HERE / "work" / ("v2-" + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ"))
RECEIPT = ROOT / "receipts" / "ATLAS-00-SUPERVISOR-QUALIFICATION-V02.json"

MIB = 1024 ** 2
GIB = 1024 ** 3
results: list[dict] = []


def read_rows(ledger: Path) -> list[dict]:
    if not ledger.exists():
        return []
    return [json.loads(line) for line in ledger.read_text(encoding="utf-8").splitlines() if line.strip()]


def supervise(name: str, ledger: Path, out: Path, child_args: list[str], *, ceiling: int = MIB,
              expect: list[str] | None = None, seconds: int = 120, extra: list[str] | None = None,
              accounting: list[Path] | None = None) -> subprocess.CompletedProcess:
    cmd = [sys.executable, str(SUPERVISOR), "--ledger", str(ledger), "--output-root", str(out),
           "--output-ceiling", str(ceiling), "--commit-limit", str(1 * GIB),
           "--disk-growth-limit", str(256 * MIB), "--cumulative-seconds", str(seconds)]
    for path in accounting or []:
        cmd += ["--accounting-root", str(path)]
    for item in expect or []:
        cmd += ["--expect-sha256", item]
    cmd += extra or []
    cmd += ["--", sys.executable, str(CHILD), *child_args]
    env = os.environ.copy()
    env["ATLAS_SYNTHETIC_OUT"] = str(out)
    return subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=300)


def check(name: str, passed: bool, observed: dict) -> None:
    results.append({"test": name, "passed": bool(passed), "observed": observed})
    print(f"{'PASS' if passed else 'FAIL'}  {name}")


def tree_bytes(root: Path) -> int:
    total = 0
    if root.exists():
        for dirpath, _d, files in os.walk(root):
            for f in files:
                total += os.path.getsize(os.path.join(dirpath, f))
    return total


def process_alive(pid: int) -> bool:
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    kernel32.WaitForSingleObject.restype = wintypes.DWORD
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    handle = kernel32.OpenProcess(0x00100000 | 0x1000, False, pid)  # SYNCHRONIZE | QUERY_LIMITED_INFORMATION
    if not handle:
        return False
    try:
        return kernel32.WaitForSingleObject(handle, 0) == 0x102  # WAIT_TIMEOUT: still running
    finally:
        kernel32.CloseHandle(handle)


def main() -> int:
    if os.name != "nt":
        raise SystemExit("Windows required")
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)

    # ---- original twelve controls -------------------------------------------------------------------

    # T1 fresh campaign: one successful child, header with zero baseline, start receipt before finish
    led = WORK / "A" / "ledger.jsonl"; out = WORK / "A" / "out"
    p = supervise("T1", led, out, ["write", str(300_000)])
    rows = read_rows(led)
    inv = [r for r in rows if r["record_type"] == "invocation"]
    check("T1 fresh ledger, successful child charged",
          p.returncode == 0 and rows[0]["record_type"] == "campaign_header" and rows[0]["output_baseline_bytes"] == 0
          and len(inv) == 1 and 290_000 <= inv[0]["output_high_water_bytes"] <= 310_000 and inv[0]["refused"] is False,
          {"rc": p.returncode, "output_high_water": inv[0]["output_high_water_bytes"] if inv else None})

    # T2 failed child still charged
    p = supervise("T2", led, out, ["write", str(300_000), "--fail"])
    inv = [r for r in read_rows(led) if r["record_type"] == "invocation"]
    check("T2 failed invocation (exit 1) retained and charged",
          p.returncode == 1 and len(inv) == 2 and inv[1]["exit_code"] == 1
          and inv[1]["output_high_water_bytes"] >= 590_000,
          {"rc": p.returncode, "cumulative_high_water": inv[1]["output_high_water_bytes"]})

    # T3 child crossing the 1 MiB ceiling is recorded as crossed
    p = supervise("T3", led, out, ["write", str(700_000)])
    inv = [r for r in read_rows(led) if r["record_type"] == "invocation"]
    check("T3 crossing recorded, overshoot measured",
          inv[2]["output_ceiling_crossed"] is True and inv[2]["output_overshoot_bytes"] >= 0,
          {"rc": p.returncode, "stop_reason": inv[2]["stop_reason"], "high_water": inv[2]["output_high_water_bytes"],
           "overshoot": inv[2]["output_overshoot_bytes"]})

    # T4 admission refused after crossing, in a new process (restarted runner)
    before_rows = len(read_rows(led))
    p = supervise("T4", led, out, ["noop"])
    rows = read_rows(led)
    refusal = rows[-1]
    check("T4 post-crossing admission refused (exit 3), no child launched, refusal charged in ledger",
          p.returncode == 3 and len(rows) == before_rows + 1 and refusal["refused"] is True
          and refusal["child_launched"] is False and rows[0]["output_baseline_bytes"] == 0,
          {"rc": p.returncode, "stop_reason": refusal["stop_reason"]})

    # T5 relocated output root with the same ledger is refused without a row
    alt = WORK / "A" / "out-relocated"
    p = supervise("T5", led, alt, ["noop"])
    check("T5 relocated output root refused (exit 4), ledger unchanged",
          p.returncode == 4 and len(read_rows(led)) == before_rows + 1,
          {"rc": p.returncode, "stderr_tail": p.stderr.strip()[-160:]})

    # T6 deleting output does not reset accounting (high-water mark)
    shutil.rmtree(out)
    out.mkdir()
    p = supervise("T6", led, out, ["noop"])
    check("T6 deleted output still charged (high-water), admission still refused",
          p.returncode == 3, {"rc": p.returncode})

    # T7 nonzero output baseline refused at ledger creation, no ledger created
    led7 = WORK / "B" / "ledger.jsonl"; out7 = WORK / "B" / "out"
    out7.mkdir(parents=True)
    (out7 / "preexisting.bin").write_bytes(b"x" * 10)
    p = supervise("T7", led7, out7, ["noop"])
    check("T7 nonempty output root at creation refused (exit 4), no ledger created",
          p.returncode == 4 and not led7.exists(), {"rc": p.returncode})

    # T8 digest binding: 63-character expectation refused and recorded
    led8 = WORK / "C" / "ledger.jsonl"; out8 = WORK / "C" / "out"
    p = supervise("T8a", led8, out8, ["noop"], expect=[f"{CHILD}={'a' * 63}"])
    rows8 = read_rows(led8)
    check("T8a malformed 63-character digest refused (exit 4) and recorded",
          p.returncode == 4 and rows8[-1]["refused"] is True and rows8[-1]["child_launched"] is False,
          {"rc": p.returncode, "stop_reason": rows8[-1]["stop_reason"]})

    p = supervise("T8b", led8, out8, ["noop"], expect=[f"{CHILD}={'0' * 64}"])
    rows8 = read_rows(led8)
    check("T8b wrong 64-hex digest refused (exit 4)",
          p.returncode == 4 and rows8[-1]["child_launched"] is False, {"rc": p.returncode})

    good = hashlib.sha256(CHILD.read_bytes()).hexdigest()
    p = supervise("T8c", led8, out8, ["noop"], expect=[f"{CHILD}={good}"])
    rows8 = read_rows(led8)
    inv8 = [r for r in rows8 if r["record_type"] == "invocation"]
    check("T8c correct digest recomputed from bytes, child runs and binding is recorded",
          p.returncode == 0 and inv8[-1]["child_launched"] is True and inv8[-1]["binding_checks"][0]["match"] is True,
          {"rc": p.returncode})

    # T9 sampled ceiling stop of a streaming child (2 MiB ceiling, ~1.3 MB/s)
    led9 = WORK / "D" / "ledger.jsonl"; out9 = WORK / "D" / "out"
    p = supervise("T9", led9, out9, ["stream", "400", "0.05"], ceiling=2 * MIB)
    inv9 = [r for r in read_rows(led9) if r["record_type"] == "invocation"]
    r9 = inv9[-1]
    check("T9 streaming child stopped by sampled cumulative output ceiling; overshoot bounded",
          r9["exit_code"] == 124 and r9["stop_reason"] == "cumulative_output_ceiling"
          and r9["output_high_water_bytes"] < 2 * MIB + 4 * MIB,
          {"rc": p.returncode, "stop_reason": r9["stop_reason"], "high_water": r9["output_high_water_bytes"],
           "overshoot": r9["output_overshoot_bytes"], "wall_seconds": round(r9["wall_seconds"], 2)})

    # T10 supervisor fault (missing executable) still appends a charged ledger row
    led10 = WORK / "E" / "ledger.jsonl"; out10 = WORK / "E" / "out"
    cmd = [sys.executable, str(SUPERVISOR), "--ledger", str(led10), "--output-root", str(out10),
           "--output-ceiling", str(MIB), "--commit-limit", str(GIB), "--disk-growth-limit", str(256 * MIB),
           "--cumulative-seconds", "60", "--", str(WORK / "does-not-exist.exe")]
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    rows10 = read_rows(led10)
    check("T10 supervisor fault exits 1 and appends a charged ledger row",
          p.returncode == 1 and rows10[-1]["record_type"] == "invocation"
          and str(rows10[-1]["stop_reason"]).startswith("supervisor_error"),
          {"rc": p.returncode, "stop_reason": rows10[-1].get("stop_reason")})

    # ---- T11 overlapping accounting roots ----------------------------------------------------------------

    led11 = WORK / "G" / "ledger.jsonl"; out11 = WORK / "G" / "out"
    p = supervise("T11a", led11, out11, ["noop"], accounting=[out11.parent])
    check("T11a accounting root containing the output root is refused (exit 4), no ledger created",
          p.returncode == 4 and not led11.exists(), {"rc": p.returncode, "stderr_tail": p.stderr.strip()[-200:]})

    p = supervise("T11b", led11, out11, ["noop"], accounting=[out11 / "sub"])
    check("T11b accounting root nested inside the output root is refused (exit 4)",
          p.returncode == 4 and not led11.exists(), {"rc": p.returncode, "stderr_tail": p.stderr.strip()[-200:]})

    led11c = WORK / "G2" / "ledger.jsonl"; out11c = WORK / "G2" / "out"
    p = supervise("T11c", led11c, out11c, ["noop"], accounting=[out11c])
    header11c = read_rows(led11c)[0] if led11c.exists() else {}
    check("T11c identical accounting root is deduplicated (one root in header, run succeeds)",
          p.returncode == 0 and len(header11c.get("accounting_roots", [])) == 1,
          {"rc": p.returncode, "header_roots": header11c.get("accounting_roots")})

    # ---- T12 write-then-delete between samples -----------------------------------------------------------

    led12a = WORK / "H1" / "ledger.jsonl"; out12a = WORK / "H1" / "out"
    p = supervise("T12a", led12a, out12a, ["writedelete", str(20 * MIB), "0.5", "0.5"], ceiling=GIB)
    r12a = [r for r in read_rows(led12a) if r["record_type"] == "invocation"][-1]
    check("T12a job write counter sees 20 MiB written then deleted; retained growth stays small; exposure recorded",
          p.returncode == 0 and r12a["write_transfer_bytes"] >= 20 * MIB
          and r12a["output_high_water_bytes"] < 10 * MIB and r12a["write_delete_exposure_bytes"] >= 10 * MIB,
          {"rc": p.returncode, "write_transfer_bytes": r12a["write_transfer_bytes"],
           "retained_high_water": r12a["output_high_water_bytes"],
           "exposure": r12a["write_delete_exposure_bytes"]})

    led12b = WORK / "H2" / "ledger.jsonl"; out12b = WORK / "H2" / "out"
    p = supervise("T12b", led12b, out12b, ["writedelete", str(20 * MIB), "3", "0.5"], ceiling=GIB,
                  extra=["--write-transfer-limit", str(8 * MIB)])
    r12b = [r for r in read_rows(led12b) if r["record_type"] == "invocation"][-1]
    # The retained size is not asserted here: the job was stopped while the 20 MiB file still existed (the
    # write finished before the monitor's next poll, before the child's delete), so the final sample is legitimate.
    check("T12b write-transfer limit stops the child on the monotonic write counter",
          p.returncode == 124 and r12b["stop_reason"] == "write_transfer_limit"
          and r12b["write_transfer_high_water_bytes"] >= 8 * MIB,
          {"rc": p.returncode, "stop_reason": r12b["stop_reason"],
           "write_transfer_high_water": r12b["write_transfer_high_water_bytes"],
           "retained_high_water": r12b["output_high_water_bytes"]})

    led12c = WORK / "H3" / "ledger.jsonl"; out12c = WORK / "H3" / "out"
    p = supervise("T12c", led12c, out12c, ["writedelete", str(20 * MIB), "2", "0.5"], ceiling=MIB)
    r12c = [r for r in read_rows(led12c) if r["record_type"] == "invocation"][-1]
    check("T12c documented limitation: the retained-output ceiling does not stop write-then-delete (sampled safeguard)",
          p.returncode == 0 and r12c["stop_reason"] is None and r12c["output_high_water_bytes"] < MIB
          and r12c["write_delete_exposure_bytes"] >= 19 * MIB,
          {"rc": p.returncode, "stop_reason": r12c["stop_reason"], "retained_high_water": r12c["output_high_water_bytes"],
           "exposure": r12c["write_delete_exposure_bytes"]})

    # ---- T13 crash without a completion row --------------------------------------------------------------

    led13 = WORK / "I" / "ledger.jsonl"; out13 = WORK / "I" / "out"
    supervise("T13-init", led13, out13, ["noop"])
    env = os.environ.copy()
    env["ATLAS_SYNTHETIC_OUT"] = str(out13)
    cmd13 = [sys.executable, str(SUPERVISOR), "--ledger", str(led13), "--output-root", str(out13),
             "--output-ceiling", str(GIB), "--commit-limit", str(GIB), "--disk-growth-limit", str(GIB),
             "--cumulative-seconds", "600", "--", sys.executable, str(CHILD), "pidstream", "400", "0.05"]
    sup = subprocess.Popen(cmd13, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    pid_file = out13 / "child.pid"
    deadline = time.time() + 15
    while not pid_file.exists() and time.time() < deadline:
        time.sleep(0.1)
    time.sleep(2.0)
    child_pid = int(pid_file.read_text(encoding="utf-8")) if pid_file.exists() else None
    sup.kill()
    sup.wait(timeout=30)
    child_alive_after = True
    deadline = time.time() + 15
    while child_alive_after and time.time() < deadline:
        child_alive_after = process_alive(child_pid) if child_pid else False
        if child_alive_after:
            time.sleep(0.2)

    rows13 = read_rows(led13)
    starts13 = [r for r in rows13 if r["record_type"] == "invocation_start"]
    finished13 = {r["invocation_index"] for r in rows13 if r["record_type"] == "invocation"}
    orphans = [r for r in starts13 if r["invocation_index"] not in finished13]
    check("T13a supervisor killed mid-child: the child dies with it (kill-on-close) and an orphan start row remains",
          child_pid is not None and not child_alive_after and len(orphans) == 1,
          {"child_pid": child_pid, "child_alive_after_supervisor_kill": child_alive_after,
           "orphan_start_rows": len(orphans)})

    # Ceiling raised to 1 GiB for the post-crash runs: the killed child left about 2.6 MB retained, which the
    # reconciled charge correctly counts. A 1 MiB ceiling would refuse admission on the output ceiling instead.
    p = supervise("T13b", led13, out13, ["noop"], ceiling=GIB)
    check("T13b stale lock from the killed supervisor blocks admission (exit 4), ledger unchanged",
          p.returncode == 4 and len(read_rows(led13)) == len(rows13), {"rc": p.returncode,
          "stderr_tail": p.stderr.strip()[-200:]})

    lock13 = Path(str(led13) + ".lock")
    if lock13.exists():
        lock13.unlink()  # operator step after confirming no supervisor is running
    p = supervise("T13c", led13, out13, ["noop"], ceiling=GIB)
    rows13b = read_rows(led13)
    reconciled = [r for r in rows13b if r.get("reconciled") is True]
    orphan_index = orphans[0]["invocation_index"] if orphans else None
    check("T13c restart reconciles the orphaned invocation as charged (wall >= elapsed since start, write unknown)",
          p.returncode == 0 and len(reconciled) == 1 and reconciled[0]["invocation_index"] == orphan_index
          and reconciled[0]["wall_seconds"] >= 1.5 and reconciled[0]["write_transfer_bytes"] is None
          and str(reconciled[0]["stop_reason"]).startswith("reconciled_incomplete_invocation"),
          {"rc": p.returncode, "reconciled_wall_seconds": reconciled[0]["wall_seconds"] if reconciled else None,
           "orphan_index": orphan_index})

    # ---- T14 lock present, no prior ledger ---------------------------------------------------------------

    led14 = WORK / "J" / "ledger.jsonl"; out14 = WORK / "J" / "out"
    led14.parent.mkdir(parents=True)
    Path(str(led14) + ".lock").write_text("pid=0\n", encoding="utf-8")
    p = supervise("T14", led14, out14, ["noop"])
    check("T14 present ledger lock refuses admission (exit 4) and creates no ledger",
          p.returncode == 4 and not led14.exists(), {"rc": p.returncode})

    # ---- T15 ledger inside an accounting root ------------------------------------------------------------

    out15 = WORK / "K" / "out"; led15 = out15 / "ledger.jsonl"
    p = supervise("T15", led15, out15, ["noop"])
    check("T15 ledger placed inside the output root is refused (exit 4), no ledger created",
          p.returncode == 4 and not led15.exists(), {"rc": p.returncode, "stderr_tail": p.stderr.strip()[-200:]})

    # ---- T16 torn ledger line ----------------------------------------------------------------------------

    led16 = WORK / "L" / "ledger.jsonl"; out16 = WORK / "L" / "out"
    supervise("T16-init", led16, out16, ["noop"])
    with led16.open("a", encoding="utf-8") as handle:
        handle.write('{"record_type":"invocation_st')
    before_bytes = led16.read_bytes()
    p = supervise("T16", led16, out16, ["noop"])
    check("T16 torn ledger line is refused (exit 4) and the file is left byte-for-byte unchanged",
          p.returncode == 4 and led16.read_bytes() == before_bytes, {"rc": p.returncode,
          "stderr_tail": p.stderr.strip()[-200:]})

    # ---- T17 start receipt before launch; binding refusal leaves no start row ----------------------------

    led17 = WORK / "M" / "ledger.jsonl"; out17 = WORK / "M" / "out"
    supervise("T17a", led17, out17, ["noop"])
    rows17 = read_rows(led17)
    start17 = [i for i, r in enumerate(rows17) if r["record_type"] == "invocation_start"]
    finish17 = [i for i, r in enumerate(rows17) if r["record_type"] == "invocation"]
    sup_sha = hashlib.sha256(SUPERVISOR.read_bytes()).hexdigest()
    ordered = bool(start17) and bool(finish17) and start17[0] < finish17[0] \
        and rows17[start17[0]]["invocation_index"] == rows17[finish17[0]]["invocation_index"]
    p = supervise("T17b", led17, out17, ["noop"], expect=[f"{CHILD}={'0' * 64}"])
    rows17b = read_rows(led17)
    no_new_start = len([r for r in rows17b if r["record_type"] == "invocation_start"]) == len(start17)
    check("T17 start receipt precedes finish with same index; binding refusal writes no start row; supervisor hash recorded",
          ordered and no_new_start and p.returncode == 4 and rows17[finish17[0]]["supervisor_sha256"] == sup_sha,
          {"start_before_finish": ordered, "no_start_for_refused_binding": no_new_start, "rc_refused": p.returncode,
           "supervisor_sha_recorded": rows17[finish17[0]].get("supervisor_sha256") == sup_sha})

    passed = sum(1 for r in results if r["passed"])
    receipt = {
        "schema": "genesis.atlas.qualification-receipt/v2",
        "campaign": "MONOLITH-IV-ATLAS-I-V01",
        "stage": "ATLAS-00",
        "supervisor_path": "scripts/atlas_supervisor.py",
        "supervisor_version": "atlas-supervisor/v2",
        "supervisor_sha256": hashlib.sha256(SUPERVISOR.read_bytes()).hexdigest(),
        "child_sha256": hashlib.sha256(CHILD.read_bytes()).hexdigest(),
        "harness_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "synthetic_only": True,
        "independent_review": "pending - not yet performed; this receipt does not establish it",
        "work_root": str(WORK),
        "tests_total": len(results),
        "tests_passed": passed,
        "all_passed": passed == len(results),
        "results": results,
        "generated_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "synthetic_output_bytes_on_disk": tree_bytes(WORK),
    }
    RECEIPT.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"\n{passed}/{len(results)} passed; receipt: {RECEIPT}")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())

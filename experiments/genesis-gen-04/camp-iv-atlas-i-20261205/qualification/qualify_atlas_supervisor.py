"""ATLAS-00 synthetic qualification of scripts/atlas_supervisor.py.

Every child writes only synthetic bytes into a qualification work root under this folder.
Pass criteria are checked against the ledger rows the supervisor itself writes.
Writes receipts/ATLAS-00-SUPERVISOR-QUALIFICATION-V01.json.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
SUPERVISOR = ROOT / "scripts" / "atlas_supervisor.py"
CHILD = HERE / "synthetic_child.py"
WORK = HERE / "work" / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
RECEIPT = ROOT / "receipts" / "ATLAS-00-SUPERVISOR-QUALIFICATION-V01.json"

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
    proc = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=300)
    return proc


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


def main() -> int:
    if os.name != "nt":
        raise SystemExit("Windows required")
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)

    # T1 fresh campaign: one successful child, ledger header created with zero baseline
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

    # T3 child crossing the ceiling (1 MiB) is recorded as crossed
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

    # T7 nonzero output baseline refused at ledger creation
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

    # T10 supervisor fault (missing executable) still appends a ledger row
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

    passed = sum(1 for r in results if r["passed"])
    receipt = {
        "schema": "genesis.atlas.qualification-receipt/v1",
        "campaign": "MONOLITH-IV-ATLAS-I-V01",
        "stage": "ATLAS-00",
        "supervisor_path": "scripts/atlas_supervisor.py",
        "supervisor_sha256": hashlib.sha256(SUPERVISOR.read_bytes()).hexdigest(),
        "child_sha256": hashlib.sha256(CHILD.read_bytes()).hexdigest(),
        "synthetic_only": True,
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

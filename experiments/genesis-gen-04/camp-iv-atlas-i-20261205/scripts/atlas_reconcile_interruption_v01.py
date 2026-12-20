"""Charge the verified stale ATLAS supervisor lock without launching a child."""
import importlib.util
import os
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_sup_recovery", HERE / "atlas_supervisor_v3_4.py")
sup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sup)
base = sup.base
ledger = Path(r"D:\atlas-i-ledger-atlas-i-v01.jsonl")
lock = Path(str(ledger) + ".lock")
archive = HERE.parent / "receipts" / "ATLAS-INTERRUPTED-VERIFY-A001-LOCK.txt"
if not archive.read_text(encoding="utf-8").startswith("pid=15448 utc=2026-12-15T05:21:04"):
    raise SystemExit("unexpected recovery evidence")
fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
try:
    os.close(fd)
    base.SUPERVISOR_VERSION = sup.SUPERVISOR_VERSION
    base.SUPERVISOR_SHA256 = sup.SUPERVISOR_SHA256
    base.dir_bytes = sup.strict_dir_bytes
    base.roots_bytes = sup.strict_roots_bytes
    header, rows = base.load_ledger(ledger)
    roots = [Path(header["output_root"]), *map(Path, header["accounting_roots"])]
    starts = {r["invocation_index"] for r in rows if r.get("record_type") == "invocation_start"}
    done = {r["invocation_index"] for r in rows if r.get("record_type") == "invocation"}
    if starts - done != {31}:
        raise RuntimeError("unexpected incomplete invocation set")
    recovered = base.reconcile_incomplete(ledger, rows, header, roots[0], roots)
    print("reconciled", [(r["invocation_index"], r["wall_seconds"], r["write_transfer_bytes"]) for r in recovered])
finally:
    lock.unlink()

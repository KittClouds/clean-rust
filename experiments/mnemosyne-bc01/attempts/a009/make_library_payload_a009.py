"""Generate the metadata-only Workbench Notebook payload for a009."""
import hashlib
from pathlib import Path

BASE = Path(__file__).resolve().parents[4]
ATT = BASE / "experiments" / "mnemosyne-bc01" / "attempts" / "a009"
LIB = BASE / "experiments" / "mnemosyne-bc01" / "library-payloads" / "a009.txt"
ARTIFACTS = [
    ATT / "MNEM-BC01-B-A009-RESULTS.md",
    ATT / "MNEM-BC01-B-A009-CLOSEOUT-RECEIPT.json",
    ATT / "MNEM-BC01-B-A009-RECEIPT.json",
    ATT / "MNEM-BC01-B-A009-INDEPENDENT-ORACLE.json",
    ATT / "MNEM-BC01-B-A009-TIMING-SIDECAR.json",
    ATT / "MNEM-BC01-B-A009-ODIN-BLUEPRINT.md",
    ATT / "model_a009.py",
    ATT / "cold_h_a009.py",
    ATT / "independent_oracle_a009.py",
    ATT / "run_a009.py",
    ATT / "formal-run-01" / "cold-H" / "layout-64B" / "cold_H.bin",
    ATT / "formal-run-01" / "cold-H" / "layout-256B" / "cold_H.bin",
    ATT / "formal-run-01" / "cold-H" / "layout-1024B" / "cold_H.bin",
    ATT / "formal-run-01" / "cold-H" / "layout-4096B" / "cold_H.bin",
    ATT / "DETERMINISM-CHECK.txt",
    ATT / "ORACLE-TAMPER-CONTROL-FAILURE.txt",
]

lines = [
    "Campaign: mnemosyne-bc01-space-exploration-v01",
    "Attempt: mnemosyne-bc01-a009",
    "Status: completed",
    "Authority: proposed",
    "Scientific qualification: HOLD",
    "Retention: metadata-only",
    "Review: independent exact/raw-file implementation within this research run; no external reviewer",
    "Produced by: Codex",
    "Summary: Three a009 falsification probes passed independent exact checks. Per-root counts failed to identify coupled continuation (5/14 vs 9/14 latent posterior; 13/28 vs 15/28 next-root prediction); retraction replay matched exactly. Viability quotient preserved survival but failed asymmetric directed-cost parity (14 vs 5; unreachable vs 6); cost/window refinement restored parity. Four sealed cold-H layouts each matched 1,000 decisions with 50 append-only retractions; 1 KiB returned the fewest router read bytes (4,151,952). File bytes are unbuffered API counts, not physical-device I/O. No Odin or production qualification.",
    "Artifacts (client-computed SHA-256):",
]
for path in ARTIFACTS:
    raw = path.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    rel = path.relative_to(BASE).as_posix()
    lines.append(f"- {rel}; {len(raw)} bytes; sha256={digest}")
LIB.parent.mkdir(parents=True, exist_ok=True)
LIB.write_bytes(("\r\n".join(lines) + "\r\n\r\n").encode("utf-8"))
print(f"{LIB}\t{LIB.stat().st_size}\t{hashlib.sha256(LIB.read_bytes()).hexdigest()}")

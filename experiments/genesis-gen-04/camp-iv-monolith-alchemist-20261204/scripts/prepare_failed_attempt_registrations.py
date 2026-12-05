#!/usr/bin/env python3
"""Create append-only metadata manifests for failed supervised attempts."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / "receipts" / "resource-ledger.jsonl"
INDEX = ROOT / "ALCHEMIST-ARTIFACT-INDEX-V01.json"
SOURCE = ROOT / "ALCHEMIST-SOURCE-MANIFEST-V01.json"
OUT = ROOT / "receipts" / "failed-attempts"
DATE = "20261204"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    ledger_bytes = LEDGER.read_bytes()
    ledger_hash = hashlib.sha256(ledger_bytes).hexdigest()
    records = [json.loads(line) for line in ledger_bytes.decode("utf-8").splitlines()]
    failures = [(line_no, record) for line_no, record in enumerate(records, 1)
                if int(record.get("exit_code", 0)) != 0]
    if not failures:
        raise SystemExit("No failed supervised attempts found; refusing empty registration set")

    OUT.mkdir(parents=True, exist_ok=True)
    index_hash = sha256(INDEX)
    source_manifest_hash = sha256(SOURCE)
    source_tree_hash = "3a770b7f969bd1fe3d95eb91b1abdb67d856f94a905bf7cd8c7fea927984cb79"

    for ledger_line, record in failures:
        slug = f"alchemist-supervised-failed-l{ledger_line:04d}-{DATE}"
        receipt_name = f"FAILED-SUPERVISED-ATTEMPT-L{ledger_line:04d}-V01.json"
        manifest_name = f"LIBRARY-REGISTRATION-FAILED-ATTEMPT-L{ledger_line:04d}-V01.json"
        receipt_path = OUT / receipt_name
        manifest_path = ROOT / manifest_name

        receipt = {
            "schema": "genesis.alchemist.failed-supervised-attempt/v1",
            "campaign": "genesis-camp-iv-monolith-alchemist",
            "classification": "developmental",
            "attempt_status": "failed",
            "resource_ledger_line_1_based": ledger_line,
            "resource_ledger_sha256": ledger_hash,
            "exit_code": record["exit_code"],
            "command": record.get("command"),
            "wall_seconds": record.get("wall_seconds"),
            "cumulative_seconds_before": record.get("cumulative_seconds_before"),
            "cumulative_seconds_after": record.get("cumulative_seconds_after"),
            "stdout_stderr_retained": False,
            "interpretation_limit": "This receipt preserves the failed attempt and recorded process metadata only; no unretained diagnostic output or failure cause is inferred.",
            "resource_ledger_record": record,
        }
        receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

        manifest = {
            "campaign": "genesis-camp-iv",
            "run_slug": slug,
            "title": f"MONOLITH Alchemist · Failed supervised attempt · ledger line {ledger_line}",
            "summary": (
                f"A supervised developmental command ended with exit code {record['exit_code']} "
                f"at resource-ledger line {ledger_line}. Exact command and recorded resource "
                "metadata are retained in the linked receipt. stdout/stderr was not retained; "
                "no failure cause is inferred."
            ),
            "status": "failed",
            "config_sha256": {
                "artifact_index": index_hash,
                "resource_ledger": ledger_hash,
            },
            "source_sha256": {
                "source_manifest": source_manifest_hash,
                "source_tree": source_tree_hash,
            },
            "provenance": {
                "produced_by": {"label": "Codex Phae", "basis": "manifest_declared"},
                "retention": "metadata_only",
            },
            "review": {"kind": "ai_only", "reviewers": ["Codex Phae"]},
            "tags": [
                "genesis", "camp-iv", "alchemist", "failed-attempt",
                "supervised-execution", "metadata-only",
            ],
            "artifacts": [{
                "path": f"receipts/failed-attempts/{receipt_name}",
                "artifact_class": "receipt",
                "media_type": "application/json",
                "label": f"Failed supervised attempt at resource-ledger line {ledger_line}",
            }],
        }
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({
        "failed_attempts": len(failures),
        "ledger_sha256": ledger_hash,
        "registration_manifests": [
            str(ROOT / f"LIBRARY-REGISTRATION-FAILED-ATTEMPT-L{line_no:04d}-V01.json")
            for line_no, _ in failures
        ],
    }, indent=2))


if __name__ == "__main__":
    main()

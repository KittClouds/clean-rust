"""Source and generation freeze, then the metadata-only registration manifest for AE-04R.

Freeze: SHA-256 and byte length of every file in the campaign folder, except __pycache__, the freeze itself, and the
registration manifest and its readback (written after the freeze). Predecessor custody is re-checked.
Manifest: same shape as the AE-04 registration manifest (campaign, run slug, status, hashes, provenance, review, artifacts).
Retention is metadata_only: no source text, payload, or credential is stored in the manifest.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib  # noqa: E402
import json  # noqa: E402
from datetime import datetime, timezone  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
CAMPAIGN = "alpine-ettin-ae-04r-geometry-of-transfer"
PREDECESSOR = "research:run:alpine-ettin-ae-04-geometry-of-foresight:ae04-20261208t023316z:a001"
EXCLUDE_NAMES = {"SOURCE-AND-GENERATION-FREEZE.json", "REGISTRATION-MANIFEST.json", "REGISTRATION-READBACK.json"}
RUN_SLUG = "ae04r-20261208t035033z"  # identity of attempt a001 (interrupted); the retry keeps the slug


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def included(p: Path) -> bool:
    if "__pycache__" in p.parts or p.suffix == ".pyc":
        return False
    if p.name in EXCLUDE_NAMES or p.name.startswith(("register_", "readback_", "recheck_", "search_", "doctor_")):
        return False  # registration logs are written after the freeze
    if "receipts" in p.parts and "R09" in p.parts and not (p.name.startswith("episode_") and "_" not in p.name[8:]):
        return False  # only the 15 signed episode bundles are registered; derived tamper and stale files are not
    return p.is_file()


def main():
    files = sorted(p for p in ROOT.rglob("*") if included(p))
    repo = {}
    for p in files:
        rel = p.relative_to(ROOT).as_posix()
        repo[rel] = {"sha256": sha(p), "bytes": p.stat().st_size}
    pred_fz = json.loads((PRED / "manifests/SOURCE-AND-GENERATION-FREEZE.json").read_text(encoding="utf-8"))
    pred_ok = sum(1 for rel, m in pred_fz["repo_files"].items() if (PRED / rel).exists() and sha(PRED / rel) == m["sha256"])
    freeze = {"schema": "ae04r.source_and_generation_freeze/1", "campaign": CAMPAIGN,
              "frozen_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
              "excluded": sorted(EXCLUDE_NAMES) + ["__pycache__", "*.pyc"],
              "repo_files": repo,
              "predecessor_custody": {"predecessor": PREDECESSOR, "freeze_files": len(pred_fz["repo_files"]),
                                      "unchanged": pred_ok, "changed_or_missing": len(pred_fz["repo_files"]) - pred_ok}}
    (MAN / "SOURCE-AND-GENERATION-FREEZE.json").write_text(json.dumps(freeze, indent=1), encoding="utf-8")
    print("freeze files", len(repo), "predecessor unchanged", pred_ok, "/", len(pred_fz["repo_files"]))

    slug = RUN_SLUG

    # Library artifact_class variants accepted by the V03 CLI: receipt, log, design, summary, artifact.
    def cls(rel: str) -> str:
        if rel.startswith("contracts/"):
            return "design"
        if rel.startswith("docs/"):
            return "summary"
        if rel.startswith("manifests/") or rel.startswith("receipts/"):
            return "receipt"
        if rel.endswith(".py"):
            return "artifact"
        return "summary"

    def media(rel: str) -> str:
        if rel.endswith(".py"):
            return "text/x-python"
        if rel.endswith(".json"):
            return "application/json"
        if rel.endswith(".md"):
            return "text/markdown"
        return "text/plain"

    artifacts = [{"path": rel, "artifact_class": cls(rel), "media_type": media(rel),
                  "label": Path(rel).name} for rel in repo]
    manifest = {
        "campaign": CAMPAIGN,
        "run_slug": slug,
        "title": "AE-04R The Geometry of Transfer (partial execution; obligations recorded as not executed)",
        "summary": ("Predecessor-linked AE-04R run. R00 adjudication, R01 transport and economics kill test (not killed), "
                    "W1-W5 witnesses (W2 not reproduced in searched family), R02 ARO sufficiency, R03 composition, "
                    "R04 Lagrangian bound, R05 architectural null (no asymmetry admitted), R09 provenance and continuation, "
                    "and an independent verifier with 8 injected defects detected. Conditional stages not executed. "
                    "Reconciliation 01: literal W1 and W2 Supported in a new constructive engine (ae04.exact cannot express "
                    "them); first-run C0 reclassified as a C1xC2 hybrid, literal C0 Supported 264/264; CR arms remapped "
                    "to the brief, literal CR1 run (log identical 15/15, +1 charged query each). "
                    "Single AI agent; proposed; HOLD."),
        "status": "succeeded",
        "config_sha256": {rel: repo[rel]["sha256"] for rel in repo if rel.startswith("contracts/")},
        "source_sha256": {rel: repo[rel]["sha256"] for rel in repo if rel.endswith(".py")},
        "provenance": {
            "produced_by": {"label": "Claude single AI agent (Haiku 5.5 session)", "basis": "session attribution, not process evidence"},
            "retention": "metadata_only",
            "qualification": "HOLD",
            "authority": "proposed",
            "predecessors": [PREDECESSOR],
            "notebook_notes": ["note_8f38ef67b78b4405", "note_a3455160b6834939", "note_5609c0afc4864f54", "note_507a6a10221d414d"],
        },
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["alpine-ettin", "ae-04r"],
        "artifacts": artifacts,
    }
    (ROOT / "REGISTRATION-MANIFEST.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    print("manifest", ROOT / "REGISTRATION-MANIFEST.json", "slug", slug, "artifacts", len(artifacts))


if __name__ == "__main__":
    main()

"""Source/generation freeze and metadata-only Library registration manifest (AE-04).

Freeze covers the AE-04 repository tree (contracts, ae04, runs, verifier, docs, manifests,
receipts) plus the predecessor hashes already in PREDECESSOR-ADMISSION-RECEIPT.json. The
registration and readback files themselves are excluded from the freeze (as in AE-03).
"""
from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"
STAMP = time.strftime("%Y%m%dt%H%M%Sz", time.gmtime())
CAMPAIGN = "alpine-ettin-ae-04-geometry-of-foresight"
NOTES = ["note_c2b90ce242e24054", "note_8a74235a040443f4", "note_b6739569cabd485f", "note_388a888afd9445a4",
         "note_3b8faab4432548d3", "note_72c9768ecdfd4538", "note_adc5cdc611dc4664", "note_76a6a208c2ad4abe"]
EXCLUDE = ("REGISTRATION-MANIFEST.json", "REGISTRATION-READBACK.json", "SOURCE-AND-GENERATION-FREEZE.json")
SKIP_DIRS = {"__pycache__", "superseded"}


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def tree():
    out = {}
    for p in sorted(ROOT.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(ROOT)
        if any(part in SKIP_DIRS for part in rel.parts) or p.name in EXCLUDE or p.suffix in (".pyc", ".key"):
            continue
        out[str(rel).replace("\\", "/")] = {"sha256": sha(p), "bytes": p.stat().st_size}
    return out


def freeze():
    files = tree()
    (MAN / "SOURCE-AND-GENERATION-FREEZE.json").write_text(json.dumps({
        "schema": "ae04.freeze/1", "generation": "ae04-v1", "python": sys.version.split()[0],
        "numpy": "2.5.3", "repo_files": files, "file_count": len(files),
        "excluded": list(EXCLUDE) + ["superseded/ (kept, not frozen as current)"],
        "note": "repo files only; the D: bank holds no further raw data in this run",
        "stamp": STAMP}, indent=1), encoding="utf-8")
    return files


def artifacts(files):
    kinds = {".md": ("summary", "text/markdown"), ".json": ("receipt", "application/json"), ".py": ("artifact", "text/x-python"),
             ".log": ("log", "text/plain")}
    out = []
    for rel, meta in files.items():
        p = ROOT / rel
        if p.suffix not in kinds:
            continue
        cls, media = kinds[p.suffix]
        if rel.startswith("contracts/"):
            cls = "design"
        out.append({"path": ".\\" + rel.replace("/", "\\"), "artifact_class": cls, "media_type": media, "label": rel})
    return out


def registration(files):
    m = {
        "campaign": CAMPAIGN,
        "run_slug": f"ae04-{STAMP}",
        "title": "AE-04 The Geometry of Foresight (partial execution)",
        "summary": ("Partial AE-04 run, not a complete campaign. Exact witnesses A2, A3, A4, A5, A6, E2, F1 verified (47/47 checks, enumerator agrees). "
                    "Feedback and greedy regret are real and separable on random exact worlds; zero feedback gap on complete noiseless position code; "
                    "one-step stopping loses value under a cost contract. Belief-state compilation exact on reachable states (72 instances, 0 mismatches); "
                    "posterior-blind compression loses in 52/72. Provenance: identity, dependence and authority each necessary under the declared model. "
                    "Receding-horizon depth-2 nearly recovers the optimum (superseded run kept). Not executed: metareasoning certificates, novel-target "
                    "compilation economics, approximate planners from the literature, recipient economics, acquisition debt, continuity re-run. "
                    "Independent verifier PASS with 10/10 injected defects detected. Synthetic worlds only; AI-only, metadata-only, HOLD."),
        "status": "succeeded",
        "config_sha256": {"AE04-EXECUTION-CONTRACT.md": sha(ROOT / "contracts/AE04-EXECUTION-CONTRACT.md"),
                          "AE04-INFORMATION-AUTHORITY-CONTRACT.md": sha(ROOT / "contracts/AE04-INFORMATION-AUTHORITY-CONTRACT.md"),
                          "AE04-STATISTICAL-PRECOMMITMENT.json": sha(ROOT / "contracts/AE04-STATISTICAL-PRECOMMITMENT.json")},
        "source_sha256": {k: v["sha256"] for k, v in files.items() if k.startswith(("ae04/", "runs/", "verifier/"))},
        "provenance": {
            "produced_by": {"label": "claude-code-sonnet-5-5", "basis": "manifest_declared"},
            "retention": "metadata_only",
            "qualification": "HOLD",
            "authority": "proposed",
            "predecessors": ["research:run:alpine-ettin-ae-02r-reconciliation:ae02r-20261208t003640z:a001",
                             "research:run:alpine-ettin-ae-03-geometry-of-experience:ae03-20261208t003653z:a001"],
            "notebook_notes": NOTES,
        },
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["alpine-ettin", "ae-04", "foresight", "partial", "hold"],
        "artifacts": artifacts(files),
    }
    (ROOT / "REGISTRATION-MANIFEST.json").write_text(json.dumps(m, indent=1), encoding="utf-8")
    return m


if __name__ == "__main__":
    f = freeze()
    m = registration(f)
    print("frozen", len(f), "files; artifacts", len(m["artifacts"]), "slug", m["run_slug"])

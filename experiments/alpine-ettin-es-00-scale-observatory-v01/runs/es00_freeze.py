"""Close-out: copy raw evidence to the D: bank, write RAW-INDEX, SOURCE-AND-GENERATION-FREEZE and the registration manifest.

The registration manifest is kept below 35 artifacts (the predecessor 39-artifact manifest registered; 51 timed out), so raw
per-cell data is registered through RAW-INDEX.json (one artifact listing every raw file with SHA-256 and byte length).
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib  # noqa: E402
import json  # noqa: E402
import shutil  # noqa: E402
from datetime import datetime, timezone  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

CAMPAIGN = "alpine-ettin-es-00-scale-observatory"
RUN_SLUG = "es00-20261208"
EXCL = {"SOURCE-AND-GENERATION-FREEZE.json", "REGISTRATION-MANIFEST.json", "REGISTRATION-READBACK.json"}


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    bank_raw = paths.BANK / "raw"
    bank_raw.mkdir(parents=True, exist_ok=True)
    index = {}
    for p in sorted(paths.RAW.rglob("*")):
        if p.is_file():
            rel = p.relative_to(ROOT).as_posix()
            dst = bank_raw / p.relative_to(paths.RAW)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, dst)
            index[rel] = {"sha256": sha(p), "bytes": p.stat().st_size, "bank_copy": str(dst), "bank_sha256_match": sha(dst) == sha(p)}
    (paths.MAN / "RAW-INDEX.json").write_text(json.dumps({"schema": "es00.raw_index/1", "files": index}, indent=1), encoding="utf-8")
    files = {}
    for p in sorted(ROOT.rglob("*")):
        if not p.is_file() or "__pycache__" in p.parts or p.suffix == ".pyc" or p.name in EXCL:
            continue
        if "raw" in p.relative_to(ROOT).parts:
            continue  # indexed in RAW-INDEX.json
        if p.name.startswith(("register_", "readback_", "doctor_", "search_")):
            continue
        rel = p.relative_to(ROOT).as_posix()
        files[rel] = {"sha256": sha(p), "bytes": p.stat().st_size}
    bank_bytes = sum(f.stat().st_size for f in paths.BANK.rglob("*") if f.is_file())
    fz = {"schema": "es00.source_and_generation_freeze/1", "campaign": CAMPAIGN,
          "frozen_at_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"), "repo_files": files,
          "raw_index": "manifests/RAW-INDEX.json", "raw_files": len(index), "bank": str(paths.BANK), "bank_bytes": bank_bytes}
    (paths.MAN / "SOURCE-AND-GENERATION-FREEZE.json").write_text(json.dumps(fz, indent=1), encoding="utf-8")

    def cls(rel):
        if rel.startswith("contracts/"):
            return "design"
        if rel.startswith("docs/"):
            return "summary"
        if rel.endswith(".py"):
            return "artifact"
        return "receipt"

    def media(rel):
        return {"py": "text/x-python", "json": "application/json", "md": "text/markdown"}.get(rel.rsplit(".", 1)[-1], "text/plain")

    picks = [r for r in files if r.startswith(("contracts/", "manifests/")) or (r.startswith("docs/") and r.endswith(".md") and r.count("/") == 1)]
    code = [r for r in files if r.endswith(".py")]
    # code is bundled by hash in the freeze; register the instrument-bearing modules only
    keep_code = [r for r in code if r.startswith("es00/") and r.split("/")[-1] in ("supervisor.py",)]
    keep_code += [r for r in code if r.startswith("verifier/")]
    arts = picks + ["manifests/SOURCE-AND-GENERATION-FREEZE.json"] + keep_code
    arts = sorted(set(arts))
    manifest = {
        "campaign": CAMPAIGN, "run_slug": RUN_SLUG,
        "title": "ES-00 The Scale Observatory (frozen-mechanism scale study; phase diagram)",
        "summary": open(ROOT / "docs" / "REGISTRATION-SUMMARY.txt", encoding="utf-8").read().strip()
        if (ROOT / "docs" / "REGISTRATION-SUMMARY.txt").exists() else "ES-00 scale observatory.",
        "status": "succeeded",
        "config_sha256": {r: files[r]["sha256"] for r in files if r.startswith("contracts/")},
        "source_sha256": {r: files[r]["sha256"] for r in code},
        "provenance": {"produced_by": {"label": "Claude single AI agent (Opus 5.5 session)", "basis": "session attribution, not process evidence"},
                       "retention": "metadata_only", "qualification": "HOLD", "authority": "proposed",
                       "predecessors_read_only": ["AE-03 local workspace", "AE-04 local workspace", "AE-04R local workspace (registration unresolved, untouched)"]},
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["alpine-ettin", "es-00", "scale-observatory"],
        "artifacts": [{"path": r, "artifact_class": cls(r), "media_type": media(r), "label": Path(r).name} for r in arts],
    }
    (ROOT / "REGISTRATION-MANIFEST.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    print("raw files", len(index), "repo files", len(files), "manifest artifacts", len(arts), "bank bytes", bank_bytes)


if __name__ == "__main__":
    main()

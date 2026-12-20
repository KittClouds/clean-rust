"""Write metadata-only Library registration manifests for AE-02R and AE-03."""
from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AE02R = ROOT.parent / "alpine-ettin-ae-02r-reconciliation-v01"
STAMP = time.strftime("%Y%m%dt%H%M%Sz", time.gmtime())
NOTES = ["note_3221c6352eee4069", "note_c35e26347da14547", "note_320aad0b0b8a4873", "note_4d1f286754bc43f6", "note_fb61480fd6a945d5",
         "note_76a6a208c2ad4abe", "note_e0b088ba63f747b8", "note_0a3864812e6e48a1"]


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def artifacts(base, patterns):
    kinds = {".md": "text/markdown", ".json": "application/json", ".py": "text/x-python", ".rs": "text/x-rust", ".toml": "text/x-toml"}
    out = []
    for pattern, cls in patterns:
        for p in sorted(base.glob(pattern)):
            if p.name.startswith("REGISTRATION") or p.suffix not in kinds:
                continue
            rel = ".\\" + str(p.relative_to(base))
            out.append({"path": rel, "artifact_class": cls, "media_type": kinds[p.suffix], "label": str(p.relative_to(base)).replace("\\", "/")})
    return out


def manifest(base, campaign, slug, title, summary, lineage, patterns, tags):
    return {"campaign": campaign, "run_slug": f"{slug}-{STAMP}", "title": title, "summary": summary, "status": "succeeded",
            "config_sha256": lineage["config"], "source_sha256": lineage["source"],
            "provenance": {"produced_by": {"label": "claude-code-sonnet-5-5", "basis": "manifest_declared"}, "retention": "metadata_only",
                           "qualification": "HOLD", "authority": "proposed", "predecessors": lineage["predecessors"], "notebook_notes": NOTES},
            "review": {"kind": "ai_only", "reviewers": []}, "tags": tags, "artifacts": artifacts(base, patterns)}


def main(which, predecessor=None):
    if which == "ae02r":
        m = manifest(AE02R, "alpine-ettin-ae-02r-reconciliation", "ae02r", "AE-02R targeted scientific reconciliation of AE-02",
                     "AE-02 predecessor hashes intact. Exact posterior independently reproduced on 5,460 episodes. AE-02 continuity arms were mislabelled; "
                     "re-run shows only the complete bundle is equivalent. FX0 L2 failures are a missing exclusivity prior. H3 host treats replay as "
                     "confirmation. Economics provisional. AE02-CONFIRM not accessed. AI-only, metadata-only, HOLD.",
                     {"config": {"r0_receipt": sha(AE02R / "receipts" / "R0-INTEGRITY-RECEIPT.json")},
                      "source": {p.name: sha(p) for p in sorted((AE02R / "src").glob("*.py"))},
                      "predecessors": ["research:ae02_geometry_of_meaning_v01_run_20261207"]},
                     [("reports/*", "summary"), ("receipts/*.json", "receipt"), ("src/*.py", "artifact"), ("s0probe/src/*.rs", "artifact"),
                      ("s0probe/Cargo.toml", "artifact")], ["alpine-ettin", "ae-02r", "reconciliation", "hold"])
        (AE02R / "reports" / "REGISTRATION-MANIFEST.json").unlink(missing_ok=True)
        for a in m["artifacts"]:
            a["path"] = a["path"]
        (AE02R / "REGISTRATION-MANIFEST.json").write_text(json.dumps(m, indent=1), encoding="utf-8")
    else:
        m = manifest(ROOT, "alpine-ettin-ae-03-geometry-of-experience", "ae03", "AE-03 The Geometry of Experience",
                     "Exact active selection saves 26-53% of observations against random lawful inputs and 0-49% against a fixed design (zero when "
                     "observations are exact and complete). Learned acquisition did not earn its cost. Learned developmental trust was first a schedule "
                     "shortcut (withdrawn); after repair a hand two-strike rule matches it. Complete authenticated bundle restores exactly. Gates G5 and "
                     "G7 falsified; others supported within restricted scope. Synthetic worlds only. AI-only, metadata-only, HOLD.",
                     {"config": {p.name: sha(p) for p in sorted((ROOT / "contracts").glob("*"))},
                      "source": {str(p.relative_to(ROOT)).replace("\\", "/"): sha(p) for d in ("ae03", "runs", "verifier") for p in sorted((ROOT / d).glob("*.py"))},
                      "predecessors": ["research:ae02_geometry_of_meaning_v01_run_20261207"] + ([predecessor] if predecessor else [])},
                     [("contracts/*", "design"), ("docs/*.md", "summary"), ("manifests/*.json", "receipt"), ("lacey/*.json", "artifact"),
                      ("ae03/*.py", "artifact"), ("runs/*.py", "artifact"), ("verifier/*.py", "artifact")], ["alpine-ettin", "ae-03", "active-acquisition", "hold"])
        (ROOT / "REGISTRATION-MANIFEST.json").write_text(json.dumps(m, indent=1), encoding="utf-8")
    print(which, len(m["artifacts"]), m["run_slug"])


if __name__ == "__main__":
    main(*sys.argv[1:])

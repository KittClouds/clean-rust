"""Builds dependency/source/data manifests with client-computed SHA-256 digests.

Usage: python -I -B t99_manifest.py
"""
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from common import CAMPAIGN, DATA  # noqa: E402


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def entries(root, pats, base):
    out = []
    for pat in pats:
        for p in sorted(root.glob(pat)):
            if p.is_file():
                out.append({"path": str(p.relative_to(base)).replace("\\", "/"), "bytes": p.stat().st_size, "sha256": sha(p)})
    return out


def main():
    (CAMPAIGN / "manifests").mkdir(exist_ok=True)
    campaign = entries(CAMPAIGN, ["reports/*.md", "results/*.json", "scripts/*.py", "crates/thist-atlas/Cargo.toml",
                                  "crates/thist-atlas/Cargo.lock", "crates/thist-atlas/src/**/*.rs", "REPRODUCE.md"], CAMPAIGN)
    (CAMPAIGN / "manifests" / "THIST-GF01-CAMPAIGN-MANIFEST-V01.json").write_text(json.dumps(
        {"schema": "thist-manifest/v1", "digest": "sha256 (client-computed)", "root": "experiments/thist-living-atlas-gf-01-v01",
         "files": campaign}, indent=1))
    data = entries(DATA, ["*.npy", "*.identity.json", "partitions.json", "queries.json", "queries.*.f32", "embed-receipt.json"], DATA)
    (CAMPAIGN / "manifests" / "THIST-GF01-DATA-MANIFEST-V01.json").write_text(json.dumps(
        {"schema": "thist-manifest/v1", "retention": "local working data outside the repository; metadata-only in the Library",
         "root": str(DATA), "files": data}, indent=1))
    inh = json.loads((CAMPAIGN / "scratch" / "inheritance-pins.json").read_text(encoding="cp1252"))
    deps = {
        "inheritance_notebook_revisions": inh,
        "lifeboat": "notebook/thist@r-thist-v1 (named by the GO; capsule not opened: the eleven records were read directly by pinned revision)",
        "source_dependencies": [
            {"crate": "phoenix-turboquant-owned", "path": "experiments/memory-ascent-ii-02d-native-vector-organ-v01/workspace/crates/phoenix-turboquant-owned", "use": "B1 live payload search; B3/B5 codec on reduced coordinates; unmodified"},
            {"crate": "phoenix-embed-wire", "path": "../orraea-grand-foundation-v01/experiments/memory-ascent-ii-07-the-plug-v01/workspace/crates/phoenix-embed-wire", "use": "query embedding through the live pipe; unmodified"},
            {"python": "numpy (BLAS capped at 4 threads); no scipy; no downloads"},
        ],
        "first_breath_stores_read_only": json.loads((CAMPAIGN / "results" / "T00-CENSUS-RAW-V01.json").read_text()),
    }
    for d in deps["first_breath_stores_read_only"]:
        d.pop("exact_page", None)
    (CAMPAIGN / "manifests" / "THIST-GF01-DEPENDENCY-MANIFEST-V01.json").write_text(json.dumps(deps, indent=1, ensure_ascii=False))
    print("campaign files", len(campaign), "data files", len(data))


if __name__ == "__main__":
    main()

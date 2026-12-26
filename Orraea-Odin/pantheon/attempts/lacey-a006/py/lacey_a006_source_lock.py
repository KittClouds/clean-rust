"""
REALITY Σ · PANTHEON-LACEY-a006 · MORPHOSIS · Source Lock & Custody Snapshot
Locks immutable predecessor manifests (a002..a005, zeta-a001) + all 18 live frozen Odin
donor source trees + read-only inspected refs (dendrite_axon, reality_sigma_tile, azoth erratum).
Zero bright-eye imports; ACULEUS & CRYOSTASIS recorded UNAVAILABLE_ON_DISK.
"""

import hashlib
import json
from pathlib import Path

ORRAEA = Path(r"C:\code land\clean-rust\Orraea-Odin")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006")

DONOR_DIRS = [
    ("prismatic", ORRAEA / "prismatic" / "src"),
    ("echomantia", ORRAEA / "echomantia" / "src"),
    ("noesis", ORRAEA / "noesis" / "src"),
    ("ferryman", ORRAEA / "ferryman" / "src"),
    ("syzygy_tile", ORRAEA / "syzygy_tile" / "src"),
    ("glasswing-tempest-a002", ORRAEA / "glasswing-tempest-a002" / "src"),
    ("credit", ORRAEA / "credit" / "src"),
    ("palindromia", ORRAEA / "palindromia" / "src"),
    ("yggdrasil", ORRAEA / "yggdrasil" / "src"),
    ("aether_mnemosyne", ORRAEA / "aether_mnemosyne" / "src"),
    ("homeostasis", ORRAEA / "homeostasis" / "src"),
    ("zeta-a001-zeta_tile", ORRAEA / "pantheon" / "attempts" / "zeta-a001" / "zeta_tile" / "src"),
    ("forage", ORRAEA / "forage" / "src"),
    ("chronocyte", ORRAEA / "chronocyte" / "src"),
    ("chronospindle", ORRAEA / "chronospindle" / "src"),
    ("spectre", ORRAEA / "spectre" / "src"),
    ("phantomwing", ORRAEA / "phantomwing" / "src"),
    ("axon_tile", ORRAEA / "axon_tile" / "src"),
]

SINGLE_REFS = [
    ("lacey-a005", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a005\ARTIFACT-MANIFEST.json")),
    ("lacey-a005", Path(r"C:\orraea-odin-target\pantheon\receipts\pantheon-lacey-a005-r02-receipt.json")),
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\ARTIFACT-MANIFEST.json")),
    ("azoth-a004", ORRAEA / "pantheon" / "reactions" / "alkahest-azoth-a004" / "src" / "main.odin"),
    ("azoth-erratum", ORRAEA / "pantheon" / "reactions" / "alkahest-quintessence-a005" / "AZOTH-ERRATUM.md"),
    ("grimoire-trace-ad", ORRAEA / "grimoire-trace-ad" / "receipts" / "f3b-anamnesis.json"),
    ("dendrite_axon", ORRAEA / "dendrite_axon" / "src" / "da_dendrite.odin"),
    ("reality_sigma_tile", ORRAEA / "reality_sigma_tile" / "src" / "rsig_tile_kernels.odin"),
    ("lacey-a002", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a002\ARTIFACT-MANIFEST.json")),
    ("lacey-a003", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a003\ARTIFACT-MANIFEST.json")),
    ("lacey-a004", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a004\ARTIFACT-MANIFEST.json")),
]


def sha256_file(p: Path):
    data = p.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def main():
    RUN.mkdir(parents=True, exist_ok=True)
    files = []
    tree_counts = {}
    for name, d in DONOR_DIRS:
        if d.exists():
            c = 0
            for p in sorted(d.glob("*.odin")):
                sz, dg = sha256_file(p)
                files.append({"tree": name, "kind": "live_imported_donor", "path": str(p), "bytes": sz, "sha256": dg})
                c += 1
            tree_counts[name] = c
        else:
            tree_counts[name] = 0

    for name, p in SINGLE_REFS:
        if p.exists():
            sz, dg = sha256_file(p)
            files.append({"tree": name, "kind": "readonly_ref", "path": str(p), "bytes": sz, "sha256": dg})
        else:
            files.append({"tree": name, "kind": "missing_ref", "path": str(p), "bytes": 0, "sha256": ""})

    doc = {
        "schema": "PANTHEON-LACEY-A006-SOURCE-LOCK-V01",
        "campaign": "pantheon-lacey",
        "attempt": "a006",
        "codename": "MORPHOSIS",
        "authority": "proposed",
        "qualification": "HOLD",
        "live_donor_tree_counts": tree_counts,
        "live_donor_count": sum(1 for k, v in tree_counts.items() if v > 0),
        "total_locked_files": len(files),
        "unavailable_or_bundled": {
            "ACULEUS": "UNAVAILABLE_ON_DISK",
            "CRYOSTASIS": "UNAVAILABLE_ON_DISK",
            "ANAMNESIS": "NO_STANDALONE_DIR_BUNDLED (ref: grimoire-trace-ad/receipts/f3b-anamnesis.json)",
            "KODIKOMORPHIA": "NO_STANDALONE_DIR_BUNDLED",
            "AZOTH-a004": "STANDALONE_PACKAGE_MAIN_EXE (Boolean derivative kernel logged as MATHEMATICAL_REIMPLEMENTATION)",
            "quantum_mind_ocellus": "EXCLUDED_FROM_RUNTIME_IMPORTS (zero bright-eye dependencies)",
            "dendrite_axon": "READONLY_TAXONOMY_ONLY (da_gs_reduce_row uses /=; not imported into zero-div src)",
            "zeta-a002": "EXCLUDED_BY_CHARTER (uses sealed zeta-a001/zeta_tile instead)",
        },
        "files": files,
    }
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    print(f"SOURCE-LOCK written: {doc['live_donor_count']}/18 live donor trees, {len(files)} locked files -> {out}")


if __name__ == "__main__":
    main()

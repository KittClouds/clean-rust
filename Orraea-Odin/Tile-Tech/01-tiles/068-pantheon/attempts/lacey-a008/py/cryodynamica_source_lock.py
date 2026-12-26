"""
REALITY Σ · PANTHEON-LACEY-a008 · CRYODYNAMICA · Source Lock & Custody Snapshot
Locks all 23 live frozen Odin donor source trees (19 a007 + liquid_transducer-a003 +
walshveil + paladin + hepar) plus immutable predecessor manifests a001..a007, zeta-a001/a002,
and LST-a001/a002/a003 receipts/manifests. Zero bright-eye imports.
"""

import hashlib
import json
from pathlib import Path

ORRAEA = Path(r"C:\code land\clean-rust\Orraea-Odin")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a008")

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
    ("zeta-a002-zeta_tile", ORRAEA / "pantheon" / "attempts" / "zeta-a002" / "zeta_tile_a002" / "src"),
    ("forage", ORRAEA / "forage" / "src"),
    ("chronocyte", ORRAEA / "chronocyte" / "src"),
    ("chronospindle", ORRAEA / "chronospindle" / "src"),
    ("spectre", ORRAEA / "spectre" / "src"),
    ("phantomwing", ORRAEA / "phantomwing" / "src"),
    ("axon_tile", ORRAEA / "axon_tile" / "src"),
    ("liquid_transducer-a003", ORRAEA / "liquid_transducer-a003" / "src"),
    ("walshveil", ORRAEA / "walshveil" / "src"),
    ("paladin", ORRAEA / "paladin" / "src"),
    ("hepar", ORRAEA / "hepar" / "src"),
]

MANIFEST_REFS = [
    ("lacey-a001", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a001\ARTIFACT-MANIFEST.json")),
    ("lacey-a002", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a002\ARTIFACT-MANIFEST.json")),
    ("lacey-a003", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a003\ARTIFACT-MANIFEST.json")),
    ("lacey-a004", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a004\ARTIFACT-MANIFEST.json")),
    ("lacey-a005", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a005\ARTIFACT-MANIFEST.json")),
    ("lacey-a006", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006\ARTIFACT-MANIFEST.json")),
    ("lacey-a006-add01", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006-add01\ARTIFACT-MANIFEST.json")),
    ("lacey-a007", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a007\ARTIFACT-MANIFEST.json")),
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\ARTIFACT-MANIFEST.json")),
    ("zeta-a002", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002\ARTIFACT-MANIFEST.json")),
    ("lst-a001-manifest", ORRAEA / "liquid_transducer" / "LST-A001-MANIFEST.sha256"),
    ("lst-a002-manifest", ORRAEA / "liquid_transducer-a002" / "LST-A002-MANIFEST.sha256"),
    ("lst-a003-manifest", ORRAEA / "liquid_transducer-a003" / "LST-A003-MANIFEST.sha256"),
    ("lst-a003-receipt", ORRAEA / "liquid_transducer-a003" / "LST-A003-RECEIPT.json"),
    ("cbwa-coldh", ORRAEA / "orraea-eyes" / "wave2_bedrock" / "cbwa-v2" / "src" / "continuation_envelope.odin"),
]


def sha256_file(p: Path):
    data = p.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def main():
    RUN.mkdir(parents=True, exist_ok=True)
    files = []
    tree_counts = {}
    for name, d in DONOR_DIRS:
        c = 0
        if d.exists():
            for p in sorted(d.glob("*.odin")):
                sz, dg = sha256_file(p)
                files.append({"tree": name, "kind": "live_imported_donor", "path": str(p), "bytes": sz, "sha256": dg})
                c += 1
        tree_counts[name] = c

    for name, p in MANIFEST_REFS:
        if p.exists():
            sz, dg = sha256_file(p)
            files.append({"tree": name, "kind": "readonly_manifest_or_ref", "path": str(p), "bytes": sz, "sha256": dg})
        else:
            files.append({"tree": name, "kind": "unavailable", "path": str(p), "bytes": 0, "sha256": ""})

    doc = {
        "schema": "LACEY-A008-CRYODYNAMICA-SOURCE-LOCK-V01",
        "campaign": "pantheon-lacey",
        "attempt": "a008",
        "codename": "CRYODYNAMICA",
        "authority": "proposed",
        "qualification": "HOLD",
        "live_donor_tree_counts": tree_counts,
        "live_donor_count": sum(1 for v in tree_counts.values() if v > 0),
        "total_locked_files": len(files),
        "lst_lineage_selected": "liquid_transducer-a003 (Lst_Cell_640, 64B-aligned Lst_Receipt_64, zero-float/zero-div/zero-heap)",
        "excluded_or_unavailable": {
            "ACULEUS": "UNAVAILABLE_ON_DISK",
            "CRYOSTASIS_STANDALONE": "UNAVAILABLE_ON_DISK (LST-a003 implements selective plasticity / cryostasis semantics)",
            "quantum_mind_ocellus": "EXCLUDED_BRIGHT_EYE",
            "dendrite_axon": "READONLY_TAXONOMY_ONLY (uses /=)",
            "AZOTH-a004": "STANDALONE_EXE_REIMPLEMENTED",
        },
        "files": files,
    }
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    sz, dg = sha256_file(out)
    print(f"SOURCE_LOCK_A008_OK donors={doc['live_donor_count']}/23 files={len(files)} bytes={sz} sha256={dg}")


if __name__ == "__main__":
    main()

"""
REALITY Σ · PANTHEON-LACEY-a007 · KINETICA · Source Lock & Custody Snapshot
Locks immutable evidence from LACEY-a001..a006, MORPHOSIS ADDENDUM 01, ZETA-a001, ZETA-a002,
and all 19 live frozen Odin donor source trees. Zero bright-eye imports.
"""

import hashlib
import json
from pathlib import Path

ORRAEA = Path(r"C:\code land\clean-rust\Orraea-Odin")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a007")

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
]

MANIFEST_REFS = [
    ("lacey-a001", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a001\ARTIFACT-MANIFEST.json")),
    ("lacey-a002", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a002\ARTIFACT-MANIFEST.json")),
    ("lacey-a003", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a003\ARTIFACT-MANIFEST.json")),
    ("lacey-a004", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a004\ARTIFACT-MANIFEST.json")),
    ("lacey-a005", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a005\ARTIFACT-MANIFEST.json")),
    ("lacey-a006", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006\ARTIFACT-MANIFEST.json")),
    ("lacey-a006-add01", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006-add01\ARTIFACT-MANIFEST.json")),
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\ARTIFACT-MANIFEST.json")),
    ("zeta-a002", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002\ARTIFACT-MANIFEST.json")),
    ("azoth-erratum", ORRAEA / "pantheon" / "reactions" / "alkahest-quintessence-a005" / "AZOTH-ERRATUM.md"),
    ("grimoire-f3b", ORRAEA / "grimoire-trace-ad" / "receipts" / "f3b-anamnesis.json"),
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
        if d.exists():
            c = 0
            for p in sorted(d.glob("*.odin")):
                sz, dg = sha256_file(p)
                files.append({"tree": name, "kind": "live_imported_donor", "path": str(p), "bytes": sz, "sha256": dg})
                c += 1
            tree_counts[name] = c
        else:
            tree_counts[name] = 0

    for name, p in MANIFEST_REFS:
        if p.exists():
            sz, dg = sha256_file(p)
            files.append({"tree": name, "kind": "readonly_manifest_or_ref", "path": str(p), "bytes": sz, "sha256": dg})
        else:
            files.append({"tree": name, "kind": "unavailable", "path": str(p), "bytes": 0, "sha256": ""})

    doc = {
        "schema": "LACEY-A007-KINETICA-SOURCE-LOCK-V01",
        "campaign": "pantheon-lacey",
        "attempt": "a007",
        "codename": "KINETICA",
        "authority": "proposed",
        "qualification": "HOLD",
        "live_donor_tree_counts": tree_counts,
        "live_donor_count": sum(1 for v in tree_counts.values() if v > 0),
        "total_locked_files": len(files),
        "excluded_or_unavailable": {
            "ACULEUS": "UNAVAILABLE_ON_DISK",
            "CRYOSTASIS": "UNAVAILABLE_ON_DISK",
            "ANAMNESIS": "NO_STANDALONE_DIR_BUNDLED",
            "KODIKOMORPHIA": "NO_STANDALONE_DIR_BUNDLED",
            "AZOTH-a004": "STANDALONE_EXE_REIMPLEMENTED (erratum 2,796,417 preserved)",
            "quantum_mind_ocellus": "EXCLUDED_BRIGHT_EYE",
            "dendrite_axon": "READONLY_TAXONOMY_ONLY (uses /=)",
        },
        "zeta_kernel_contracts_preserved": ["zeta_arith_core", "zeta_observer", "zeta_exterior"],
        "files": files,
    }
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    print(f"KINETICA SOURCE-LOCK: {doc['live_donor_count']}/19 live trees, {len(files)} locked files -> {out}")


if __name__ == "__main__":
    main()

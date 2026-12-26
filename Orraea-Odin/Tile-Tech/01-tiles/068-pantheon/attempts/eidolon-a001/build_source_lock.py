import hashlib
import json
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\eidolon-a001")
ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin")

DONOR_TREES = {
    "palindromia": ROOT / "palindromia",
    "spectre": ROOT / "spectre",
    "phantomwing": ROOT / "phantomwing",
    "quantum_mind_ocellus": ROOT / "orraea-eyes" / "quantum_mind_ocellus",
    "eye_10_quantum_mind": ROOT / "eye-tiles" / "eye_10_quantum_mind",
    "reality_sigma": ROOT / "reality-sigma",
    "reality_sigma_tile": ROOT / "reality_sigma_tile",
    "praxis_anamnesis_ref": ROOT / "praxis" / "src",
}

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def main():
    locks = {}
    tot_files = 0
    for name, d in DONOR_TREES.items():
        if not d.exists():
            locks[name] = {"src_dir": str(d), "available": False, "files": []}
            continue
        files = []
        exts = (".odin", ".py", ".ps1", ".json", ".md", ".sha256")
        if name == "praxis_anamnesis_ref":
            cands = [p for p in sorted(d.glob("*anamnesis*.odin"))]
        else:
            cands = [p for p in sorted(d.rglob("*")) if p.is_file() and p.suffix in exts]
        for p in cands:
            b = p.read_bytes()
            files.append({"rel": str(p.relative_to(d)), "bytes": len(b), "sha256": sha256_bytes(b)})
            tot_files += 1
        locks[name] = {"src_dir": str(d), "available": True, "files": files}

    # Check exact PAL-A001-MANIFEST.sha256 internal integrity!
    pal_man = ROOT / "palindromia" / "PAL-A001-MANIFEST.sha256"
    pal_mism = []
    pal_checked = 0
    for line in pal_man.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        hx, rel = line.split(" *", 1)
        fp = ROOT / "palindromia" / rel
        pal_checked += 1
        if not fp.exists() or sha256_bytes(fp.read_bytes()) != hx:
            pal_mism.append(rel)

    obj = {
        "schema": "EIDOLON-A001-SOURCE-LOCK-V01",
        "total_trees": len(locks),
        "total_files": tot_files,
        "standalone_missing_names": {
            "REVERSIA": "NO_STANDALONE_DIR (implemented inside palindromia/src/pal_engine.odin)",
            "ANAMNESIS": "NO_STANDALONE_DIR (implemented inside palindromia/src/pal_retrodict.odin + quantum_mind_ocellus/src/cbwa_anamnesis.odin + praxis/src/praxis_anamnesis_govern.odin)",
            "KODIKOMORPHIA": "NO_STANDALONE_DIR (implemented inside palindromia/src/pal_codec.odin)",
        },
        "pal_a001_manifest_check": {"checked": pal_checked, "mismatches": pal_mism, "ok": len(pal_mism) == 0},
        "locks": locks,
    }
    RUN.mkdir(parents=True, exist_ok=True)
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"trees": len(locks), "files": tot_files, "pal_ok": len(pal_mism) == 0, "pal_checked": pal_checked}, indent=2))

if __name__ == "__main__":
    main()

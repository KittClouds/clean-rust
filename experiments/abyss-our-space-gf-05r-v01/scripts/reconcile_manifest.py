import hashlib
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "gf05r-populations"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


old_path = DATA / "POPULATION-MANIFEST-GF05R-V01.json"
old = json.loads(old_path.read_text(encoding="utf-8"))
new = dict(old)
new["schema"] = "gf05r.population-manifest.v2"
new["freeze_id"] = "gf05r-fresh-populations-v01-metadata-correction"
new["supersedes_manifest_sha256"] = sha(old_path)
new["revision_note"] = "Corrected action-count metadata only; all input population bytes match the prior frozen hashes."
for entry in new["populations"]:
    path = ROOT / entry["file"]
    if sha(path) != entry["sha256"]:
        raise SystemExit(f"frozen input hash changed: {path}")
    data = json.loads(path.read_text(encoding="utf-8"))
    entry["actions"] = len(data["actions"])
    entry["actual_action_count"] = len(data["actions"])
    entry["sha256"] = sha(path)
    entry["bytes"] = path.stat().st_size
new_path = DATA / "POPULATION-MANIFEST-GF05R-V02.json"
new_path.write_text(json.dumps(new, indent=2) + "\n", encoding="utf-8", newline="")

source_paths = [
    ROOT / "Cargo.toml",
    ROOT / "Cargo.lock",
    ROOT / "reports" / "GF05R-CHARTER-V01.md",
    ROOT / "reports" / "GF05R-CHARTER-V02.md",
    ROOT / "results" / "GF05R-ATTEMPT-LOG-V01.md",
    ROOT / "contracts" / "GF05R-RANKING-CONTRACT-V01.md",
    ROOT / "sources" / "orraenix-agora" / "SOURCE-PINS-V01.json",
    ROOT / "scripts" / "freeze_populations.py",
    ROOT / "scripts" / "verify_independent.py",
    ROOT / "scripts" / "run_gf05r_with_resources.ps1",
    ROOT / "scripts" / "build_closeout.py",
    ROOT / "data" / "gf05r-populations" / "POPULATION-MANIFEST-GF05R-V01.json",
    ROOT / "POPULATION-MANIFEST-GF05-V03.json",
    ROOT / "SOURCE-MANIFEST-GF05-V01.json",
    pathlib.Path(__file__).resolve(),
    new_path,
]
source_paths += sorted((ROOT / "crates").rglob("Cargo.toml"))
source_paths += sorted((ROOT / "crates" / "abyss-gf05r-lab").rglob("*.rs"))
source_paths += sorted((ROOT / "crates" / "abyss-gf05-lab").rglob("*.rs"))
source_paths += sorted((ROOT / "crates" / "abyss-contract").rglob("*.rs"))
source_paths += sorted((ROOT / "crates" / "abyss-reference").rglob("*.rs"))
source_paths += sorted((ROOT / "data" / "gf05r-populations").glob("ranking-*.json"))
source_paths += sorted((ROOT / "data" / "gf05-v03-ranking").glob("ranking-*.json"))
source_paths += sorted((ROOT / "data" / "gf05-frozen").glob("*"))
source_paths += sorted((ROOT / "sources" / "gf05-v01").glob("*"))

manifest = {
    "schema": "gf05r.source-manifest.v2",
    "run_id": "gf05r-continuity-reckoning-v01-a002",
    "supersedes_run_id": "gf05r-continuity-reckoning-v01-a001",
    "freeze_binding": {
        "file": new_path.relative_to(ROOT).as_posix(),
        "sha256": sha(new_path),
    },
    "correction_lineage": "a001 used the same frozen input bytes but declared 64 actions when the files contain 62. V02 corrects only metadata; V01 files and a001 receipt remain preserved.",
    "sources": [
        {"file": path.relative_to(ROOT).as_posix(), "sha256": sha(path), "bytes": path.stat().st_size}
        for path in source_paths
    ],
    "fault_injection": "Six exit points are gated by feature gf05r-fault-injection in the copied GF-05 generation module only. Original GF-05 workspace is unchanged.",
}
source_path = ROOT / "SOURCE-MANIFEST-GF05R-V02.json"
source_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="")
print(json.dumps({
    "population_manifest": new_path.relative_to(ROOT).as_posix(),
    "population_manifest_sha256": sha(new_path),
    "source_manifest": source_path.relative_to(ROOT).as_posix(),
    "source_manifest_sha256": sha(source_path),
    "actual_action_counts": {e["role"]: e["actions"] for e in new["populations"]},
}, indent=2))

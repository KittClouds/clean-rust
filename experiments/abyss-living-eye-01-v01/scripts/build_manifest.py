import hashlib
import json
import pathlib

BASE = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-v01")
RESULTS = BASE / "results"


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while True:
            b = f.read(1024 * 1024)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def main():
    entries = []
    targets = []
    for sub in ["Cargo.toml", "Cargo.lock", ".cargo/config.toml"]:
        p = BASE / sub
        if p.exists():
            targets.append(p)
    for folder in ["src", "tests", "scripts", "results", "reports"]:
        d = BASE / folder
        if d.exists():
            for p in sorted(d.rglob("*")):
                if p.is_file() and p.name != "LE06-ARTIFACT-SHA256-MANIFEST-V01.json":
                    targets.append(p)

    for p in sorted(targets):
        rel = p.relative_to(BASE).as_posix()
        data = p.read_bytes()
        entries.append({
            "path": rel,
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })

    canonical = json.dumps(entries, sort_keys=True, separators=(",", ":")).encode("utf-8")
    manifest_digest = hashlib.sha256(canonical).hexdigest()

    out = {
        "schema": "abyss.living_eye.le06.artifact_manifest.v1",
        "campaign": "abyss-living-eye-01-v01",
        "artifact_count": len(entries),
        "manifest_digest_sha256": manifest_digest,
        "artifacts": entries,
    }
    out_path = RESULTS / "LE06-ARTIFACT-SHA256-MANIFEST-V01.json"
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Manifest written: {len(entries)} files, digest={manifest_digest}")


if __name__ == "__main__":
    main()

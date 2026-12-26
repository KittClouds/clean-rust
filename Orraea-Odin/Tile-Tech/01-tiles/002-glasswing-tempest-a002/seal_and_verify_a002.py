import hashlib, json, os, sys

PKG = r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest-a002"
ATT = os.path.join(PKG, "attempts", "a002")
SRC_MAN = os.path.join(ATT, "GLASSWING-TEMPEST-A002-SOURCE-MANIFEST.json")
ART_MAN = os.path.join(ATT, "GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json")

FROZEN_CHECKS = [
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json", "1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json", "3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d"),
    (r"C:\code land\clean-rust\Orraea-Odin\mallabor-a002\attempts\a002\MALLABOR-A002-ARTIFACT-MANIFEST.json", "5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110"),
    (r"C:\code land\clean-rust\Orraea-Odin\orraea-eyes\ocellus_abi_v2\ocellus_abi_v2.odin", "fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89"),
    (r"C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\src\wal_frontier.odin", "afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d"),
    (r"C:\code land\clean-rust\Orraea-Odin\cbwa-v2\src\types.odin", "64523cd143916d1648606c6a9898e909566f3b7d35fe4a1264b41139568d7c08"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_types.odin", "3d426f3a4f3df022aea8bc41ce3024fe5166af46ba9884267e1eb2058d81efd9"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_learners.odin", "52f966295cac05e2983a463336d68c5f139c600ab6c7dbc88723d59688a8eaee"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_cold_h.odin", "6804b271ab9a41773ed61a04438f109915932c08f3144015930603af4473fe21"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_cocrystal_v2.odin", "ca255e16f0a3a4e3b4b1c91b23a9f130020f612074bbefe6a436e8f853c0fbb8"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_tensors.odin", "9572e0c33808ac423eaf50d3f7d64d1b472b57d6b6a05980ac7b4b8aa1086a36"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\src\gw_ocellus.odin", "6bc094554d1053ee2837b257d105cc29242a9ce020148e652140799855106551"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\ocellus_bridge\glasswing_ocellus_bridge.odin", "e554b6c1fb0efea452c6da4e364cfdf8dabc6de309e7835bfc469406505400e7"),
    (r"C:\code land\clean-rust\Orraea-Odin\glasswing-tempest\ocellus_bridge\bridge_test.odin", "d80b20d080247a2c1b9b55f7734d1888b2d1865830d0a103733eb2249857aea6"),
]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def verify_frozen():
    for path, exp in FROZEN_CHECKS:
        if not os.path.exists(path):
            raise RuntimeError(f"MISSING frozen path: {path}")
        got = sha256_file(path)
        if got != exp:
            raise RuntimeError(f"FROZEN MISMATCH {path}: {got} != {exp}")
    print(f"FROZEN_CUSTODY_OK count={len(FROZEN_CHECKS)}")

def collect_sources():
    entries = []
    for root, dirs, files in os.walk(PKG):
        dirs[:] = sorted(d for d in dirs if d != "attempts")
        for fn in sorted(files):
            if fn.endswith((".odin", ".ps1", ".py")):
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, PKG).replace("\\", "/")
                entries.append({
                    "path": rel,
                    "bytes": os.path.getsize(full),
                    "sha256": sha256_file(full),
                })
    entries.sort(key=lambda x: x["path"])
    return entries

def collect_artifacts():
    entries = []
    exclude = {
        "GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json",
    }
    for fn in sorted(os.listdir(ATT)):
        full = os.path.join(ATT, fn)
        if not os.path.isfile(full) or fn in exclude:
            continue
        entries.append({
            "path": fn,
            "bytes": os.path.getsize(full),
            "sha256": sha256_file(full),
        })
    entries.sort(key=lambda x: x["path"])
    return entries

def write_json(path, obj):
    text = json.dumps(obj, indent=2) + "\n"
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)

def main():
    verify_frozen()

    src_entries = collect_sources()
    src_obj = {
        "schema": "glasswing-tempest-a002-source-manifest-v1",
        "tag": "Tempest",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run_slug": "glasswing-tempest-a002",
        "attempt": "a002",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "count": len(src_entries),
        "files": src_entries,
    }
    write_json(SRC_MAN, src_obj)

    art_entries = collect_artifacts()
    art_obj = {
        "schema": "glasswing-tempest-a002-artifact-manifest-v1",
        "tag": "Tempest",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run_slug": "glasswing-tempest-a002",
        "attempt": "a002",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "disposition": "GLASSWING_TEMPEST_A002_PARTIAL__EXPLICIT_BLOCKER",
        "count": len(art_entries),
        "files": art_entries,
    }
    write_json(ART_MAN, art_obj)

    # Re-verify both manifests strictly from disk
    with open(ART_MAN, "r", encoding="utf-8") as f:
        loaded = json.load(f)
    listed = {e["path"]: e for e in loaded["files"]}
    disk = {fn for fn in os.listdir(ATT) if os.path.isfile(os.path.join(ATT, fn)) and fn != "GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json"}
    unlisted = sorted(disk - set(listed))
    missing = sorted(set(listed) - disk)
    mismatches = []
    for p, e in sorted(listed.items()):
        full = os.path.join(ATT, p)
        if not os.path.exists(full):
            continue
        if os.path.getsize(full) != e["bytes"] or sha256_file(full) != e["sha256"]:
            mismatches.append(p)
    assert not unlisted and not missing and not mismatches, f"unlisted={unlisted} missing={missing} mismatches={mismatches}"

    with open(SRC_MAN, "r", encoding="utf-8") as f:
        sloaded = json.load(f)
    for e in sloaded["files"]:
        full = os.path.join(PKG, e["path"].replace("/", "\\"))
        assert os.path.getsize(full) == e["bytes"] and sha256_file(full) == e["sha256"], f"src mismatch {e['path']}"

    print(f"SOURCE_MANIFEST count={len(src_entries)} bytes={os.path.getsize(SRC_MAN)} sha256={sha256_file(SRC_MAN)}")
    print(f"ARTIFACT_MANIFEST count={len(art_entries)} bytes={os.path.getsize(ART_MAN)} sha256={sha256_file(ART_MAN)} mismatches=0 unlisted=0 missing=0")

if __name__ == "__main__":
    main()

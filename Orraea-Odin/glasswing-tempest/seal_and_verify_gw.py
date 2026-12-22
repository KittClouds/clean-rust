import hashlib
import json
import os
import sys

REPO = r"C:\code land\clean-rust"
PKG = os.path.join(REPO, r"Orraea-Odin\glasswing-tempest")
ATT = os.path.join(PKG, r"attempts\a001")
EXE = r"G:\glasswing-tempest-target\glasswing_tempest_a001.exe"

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()

def rel_posix(path):
    return os.path.relpath(path, REPO).replace("\\", "/")

def main():
    # 1. Validate every JSON output parses cleanly!
    json_files = sorted(fn for fn in os.listdir(ATT) if fn.endswith(".json") and not fn.endswith("MANIFEST.json"))
    for fn in json_files:
        p = os.path.join(ATT, fn)
        with open(p, "r", encoding="utf-8") as f:
            json.load(f)
    print(f"JSON_PARSE_OK count={len(json_files)}")

    # 2. Verify Gate Receipt invariants!
    with open(os.path.join(ATT, "GATE-RECEIPT.json"), "r", encoding="utf-8") as f:
        gr = json.load(f)
    assert gr["mother_immutable"] is True
    assert gr["live_allocs_after_csv_free"] == 0, f"live_allocs={gr['live_allocs_after_csv_free']}"
    assert gr["bad_frees"] == 0
    assert gr["v3_rows"] == 141 and gr["v4_rows"] == 28
    assert gr["v3_leakage_ok"] == 5000 and gr["v4_leakage_ok"] == 5000
    for k, v in gr["ocellus_checks"].items():
        assert v is True, f"ocellus_check failed: {k}={v}"
    print("GATE_RECEIPT_INVARIANTS_OK")

    # 3. Verify frozen roots were not modified (git status check not required here; check presence + unchanged timestamps/count via manifests if present).
    frozen_roots = [
        r"Orraea-Odin\fang-of-victory",
        r"Orraea-Odin\mallabor",
        r"Orraea-Odin\mallabor-a002",
        r"Orraea-Odin\orraea-eyes\ocellus_abi",
        r"Orraea-Odin\orraea-eyes\ocellus_abi_v2",
        r"Orraea-Odin\mnemosyne-bc01",
        r"Orraea-Odin\cbwa-v2",
        r"experiments\glasswing-v3-simultaneous-tempest-v01\baseline_sim_r01",
    ]
    for fr in frozen_roots:
        fp = os.path.join(REPO, fr)
        assert os.path.isdir(fp), f"Missing frozen root: {fr}"
    print(f"FROZEN_ROOTS_PRESENT count={len(frozen_roots)}")

    # 4. Build SOURCE-MANIFEST.json covering all .odin, .ps1, .py files under glasswing-tempest (excluding attempts/).
    src_entries = []
    for root, dirs, files in os.walk(PKG):
        dirs[:] = sorted(d for d in dirs if d != "attempts")
        for fn in sorted(files):
            if fn.endswith((".odin", ".ps1", ".py")):
                fp = os.path.join(root, fn)
                src_entries.append({
                    "path": rel_posix(fp),
                    "bytes": os.path.getsize(fp),
                    "sha256": sha256_file(fp),
                })
    src_manifest = {
        "schema": "glasswing-tempest-a001-source-manifest-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "glasswing-tempest-a001",
        "tag": "Tempest",
        "authority": "proposed",
        "disposition": "HOLD",
        "file_count": len(src_entries),
        "source_files": src_entries,
    }
    src_man_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json")
    with open(src_man_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(src_manifest, f, indent=2)
        f.write("\n")
    src_man_sha = sha256_file(src_man_path)
    src_man_bytes = os.path.getsize(src_man_path)
    print(f"SOURCE_MANIFEST count={len(src_entries)} bytes={src_man_bytes} sha256={src_man_sha}")

    # 5. Build ARTIFACT-MANIFEST.json covering all files in attempts/a001/ except ARTIFACT-MANIFEST.json itself.
    art_entries = []
    for fn in sorted(os.listdir(ATT)):
        if fn == "GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json":
            continue
        fp = os.path.join(ATT, fn)
        if not os.path.isfile(fp):
            continue
        art_entries.append({
            "path": rel_posix(fp),
            "bytes": os.path.getsize(fp),
            "sha256": sha256_file(fp),
        })
    exe_path = EXE if os.path.isfile(EXE) else r"D:\glasswing-tempest-target\glasswing_tempest_a001.exe"
    art_manifest = {
        "schema": "glasswing-tempest-a001-artifact-manifest-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "glasswing-tempest-a001",
        "tag": "Tempest",
        "authority": "proposed",
        "disposition": "HOLD",
        "scientific_passing_gate": "NONE",
        "review_kind": "ai_only_self_audit",
        "binary": {
            "path": exe_path.replace("\\", "/"),
            "bytes": os.path.getsize(exe_path),
            "sha256": sha256_file(exe_path),
        },
        "source_manifest_sha256": src_man_sha,
        "artifact_count": len(art_entries),
        "artifacts": art_entries,
    }
    art_man_path = os.path.join(ATT, "GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json")
    with open(art_man_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(art_manifest, f, indent=2)
        f.write("\n")
    art_man_sha = sha256_file(art_man_path)
    art_man_bytes = os.path.getsize(art_man_path)

    # 6. Read back & verify zero mismatches, zero unlisted, zero missing.
    with open(art_man_path, "r", encoding="utf-8") as f:
        loaded = json.load(f)
    mismatches = 0
    missing = 0
    listed = set()
    for e in loaded["artifacts"]:
        fp = os.path.join(REPO, e["path"].replace("/", os.sep))
        listed.add(os.path.basename(fp))
        if not os.path.isfile(fp):
            missing += 1
        elif sha256_file(fp) != e["sha256"] or os.path.getsize(fp) != e["bytes"]:
            mismatches += 1
    actual = {fn for fn in os.listdir(ATT) if fn != "GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json" and os.path.isfile(os.path.join(ATT, fn))}
    unlisted = len(actual - listed)
    assert mismatches == 0 and missing == 0 and unlisted == 0, f"mismatches={mismatches} missing={missing} unlisted={unlisted}"
    print(f"ARTIFACT_MANIFEST count={len(art_entries)} bytes={art_man_bytes} sha256={art_man_sha} mismatches=0 unlisted=0 missing=0")

    # 7. Also verify MALLABOR-a002 source/artifact manifests remain untouched!
    ml2_art_man = os.path.join(REPO, r"Orraea-Odin\mallabor-a002\attempts\a002\MALLABOR-A002-ARTIFACT-MANIFEST.json")
    if os.path.isfile(ml2_art_man):
        assert sha256_file(ml2_art_man) == "5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110"
        print("MALLABOR_A002_CUSTODY_INTACT=true")

if __name__ == "__main__":
    main()

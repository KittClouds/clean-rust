"""Seal and self-verify CHRONOSPINDLE-A001 source and artifact manifests.

Checks:
  1. All 8 pinned frozen predecessor anchors unchanged.
  2. Builds CHRONOSPINDLE-A001-SOURCE-MANIFEST.json (src/, ocellus_bridge/, cli_a001/, oracles/, v2/, build-a001.ps1).
  3. Builds CHRONOSPINDLE-A001-ARTIFACT-MANIFEST.json (all files in attempts/a001/ and attempts/v2/ except itself).
  4. Immediately re-verifies every file on disk: mismatches=0, unlisted=0, missing=0.
"""

import hashlib
import json
import os

REPO = r"C:\code land\clean-rust"
PKG = os.path.join(REPO, "Orraea-Odin", "chronospindle")
ATT = os.path.join(PKG, "attempts", "a001")
ATT_V2 = os.path.join(PKG, "attempts", "v2")

FROZEN = {
    "gw_a001_src": (r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json", "1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819"),
    "gw_a001_art": (r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json", "3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d"),
    "gw_a002_src": (r"Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-SOURCE-MANIFEST.json", "213e8635476c988874a3bd3c21f7bc037ec2a0d70fad48c419bf2b00608189f5"),
    "gw_a002_art": (r"Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json", "09218705140b37bda667cbe97aa852ba6e044fc662b33f6eab94d868f201c16d"),
    "ml2_art":     (r"Orraea-Odin\mallabor-a002\attempts\a002\MALLABOR-A002-ARTIFACT-MANIFEST.json", "5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110"),
    "fov_man":     (r"Orraea-Odin\fang-of-victory\FANG-OF-VICTORY-MANIFEST.json", "5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a"),
    "ocv2":        (r"Orraea-Odin\orraea-eyes\ocellus_abi_v2\ocellus_abi_v2.odin", "fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89"),
    "wal_front":   (r"Orraea-Odin\mnemosyne-bc01\src\wal_frontier.odin", "afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d"),
}


def sha256_file(path: str) -> tuple[int, str]:
    h = hashlib.sha256()
    total = 0
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            total += len(chunk)
            h.update(chunk)
    return total, h.hexdigest()


def collect_files(paths: list[str], exclude: set[str]) -> list[dict]:
    entries = []
    for full in sorted(paths):
        rel = os.path.relpath(full, PKG).replace("\\", "/")
        if rel in exclude:
            continue
        sz, dg = sha256_file(full)
        entries.append({"path": rel, "bytes": sz, "sha256": dg})
    entries.sort(key=lambda e: e["path"])
    return entries


def main() -> int:
    # 1. Verify all 8 frozen anchors
    for name, (rel, exp) in FROZEN.items():
        full = os.path.join(REPO, rel)
        _, got = sha256_file(full)
        if got != exp:
            raise SystemExit(f"CUSTODY_MISMATCH {name}: got={got} exp={exp}")
    print(f"FROZEN_ANCHORS_OK={len(FROZEN)}/{len(FROZEN)}")

    # 2. Source manifest
    src_paths = []
    for sub in ("src", "ocellus_bridge", "cli_a001", "oracles", "v2"):
        d = os.path.join(PKG, sub)
        for root, _, files in os.walk(d):
            for fn in files:
                src_paths.append(os.path.join(root, fn))
    for top in ("build-a001.ps1", "seal_and_verify_cs.py"):
        p = os.path.join(PKG, top)
        if os.path.isfile(p):
            src_paths.append(p)
    src_entries = collect_files(src_paths, set())
    src_man = {
        "schema": "chronospindle-a001-source-manifest-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "chronospindle-a001",
        "tag": "Tempest",
        "file_count": len(src_entries),
        "files": src_entries,
    }
    src_man_path = os.path.join(ATT, "CHRONOSPINDLE-A001-SOURCE-MANIFEST.json")
    with open(src_man_path, "w", encoding="ascii", newline="\n") as f:
        json.dump(src_man, f, indent=2)
        f.write("\n")

    # 3. Artifact manifest (excludes itself and WORKBENCH-RECEIPT-A001.json which references it)
    art_paths = []
    for d in (ATT, ATT_V2):
        for root, _, files in os.walk(d):
            for fn in files:
                art_paths.append(os.path.join(root, fn))
    excl = {"attempts/a001/CHRONOSPINDLE-A001-ARTIFACT-MANIFEST.json"}
    art_entries = collect_files(art_paths, excl)
    art_man = {
        "schema": "chronospindle-a001-artifact-manifest-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "chronospindle-a001",
        "tag": "Tempest",
        "file_count": len(art_entries),
        "files": art_entries,
    }
    art_man_path = os.path.join(ATT, "CHRONOSPINDLE-A001-ARTIFACT-MANIFEST.json")
    with open(art_man_path, "w", encoding="ascii", newline="\n") as f:
        json.dump(art_man, f, indent=2)
        f.write("\n")

    # 4. Self-verify both manifests
    for label, mpath, excl_set in (("SRC", src_man_path, set()), ("ART", art_man_path, excl)):
        with open(mpath, encoding="ascii") as f:
            doc = json.load(f)
        mismatches = 0
        missing = 0
        listed = set()
        for e in doc["files"]:
            listed.add(e["path"])
            fp = os.path.join(PKG, e["path"].replace("/", os.sep))
            if not os.path.isfile(fp):
                missing += 1
                continue
            sz, dg = sha256_file(fp)
            if sz != e["bytes"] or dg != e["sha256"]:
                mismatches += 1
        actual = set()
        if label == "ART":
            for d in (ATT, ATT_V2):
                for root, _, files in os.walk(d):
                    for fn in files:
                        rel = os.path.relpath(os.path.join(root, fn), PKG).replace("\\", "/")
                        if rel not in excl_set:
                            actual.add(rel)
            unlisted = len(actual - listed)
        else:
            unlisted = 0
        msz, mdg = sha256_file(mpath)
        print(f"{label}_MANIFEST count={doc['file_count']} bytes={msz} sha256={mdg} mismatches={mismatches} missing={missing} unlisted={unlisted}")
        if mismatches or missing or unlisted:
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

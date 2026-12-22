"""Seal and self-verify PRISM-A001 source & artifact manifests + 10 frozen anchors."""

import hashlib
import json
import os

REPO = r"C:\code land\clean-rust"
PKG = os.path.join(REPO, "Orraea-Odin", "prism")
ATT = os.path.join(PKG, "attempts", "a001")
ATT_V2 = os.path.join(PKG, "attempts", "v2")

FROZEN = {
    "gw_a001_src": (r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-SOURCE-MANIFEST.json", "1b5bf7ec60febf9ef67c81bccb029fdd7a3ade93bbc2550f1045e46d66b9a819"),
    "gw_a001_art": (r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-ARTIFACT-MANIFEST.json", "3ee304f43b9d6c25a4b6901a5810828a922d2ee8d060236a52d330beaaf6ef2d"),
    "gw_a002_src": (r"Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-SOURCE-MANIFEST.json", "213e8635476c988874a3bd3c21f7bc037ec2a0d70fad48c419bf2b00608189f5"),
    "gw_a002_art": (r"Orraea-Odin\glasswing-tempest-a002\attempts\a002\GLASSWING-TEMPEST-A002-ARTIFACT-MANIFEST.json", "09218705140b37bda667cbe97aa852ba6e044fc662b33f6eab94d868f201c16d"),
    "cs_a001_src": (r"Orraea-Odin\chronospindle\attempts\a001\CHRONOSPINDLE-A001-SOURCE-MANIFEST.json", "995dbaa006360c022ad81891ca74d4bd88f05dfa4f26fa561d720e0d728d3809"),
    "cs_a001_art": (r"Orraea-Odin\chronospindle\attempts\a001\CHRONOSPINDLE-A001-ARTIFACT-MANIFEST.json", "8199f618e63631272ee24321ffd7e5a8e7f4d94cde6122ddbeb222a30605a41b"),
    "ml2_art":     (r"Orraea-Odin\mallabor-a002\attempts\a002\MALLABOR-A002-ARTIFACT-MANIFEST.json", "5addc58656a20942029a45cd66479fa4d3d6a2f02722a1a47d21c320be07a110"),
    "fov_man":     (r"Orraea-Odin\fang-of-victory\FANG-OF-VICTORY-MANIFEST.json", "5a9b988d11d1d0b8f313452a3148d41a3e0a1721eb1efa0b2e7c7ba61f8f976a"),
    "ocv2":        (r"Orraea-Odin\orraea-eyes\ocellus_abi_v2\ocellus_abi_v2.odin", "fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89"),
    "wal_front":   (r"Orraea-Odin\mnemosyne-bc01\src\wal_frontier.odin", "afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d"),
}


def sha256_file(path: str) -> tuple[int, str]:
    h = hashlib.sha256()
    n = 0
    with open(path, "rb") as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            n += len(b)
            h.update(b)
    return n, h.hexdigest()


def collect(paths: list[str], excl: set[str]) -> list[dict]:
    out = []
    for full in sorted(paths):
        rel = os.path.relpath(full, PKG).replace("\\", "/")
        if rel in excl:
            continue
        sz, dg = sha256_file(full)
        out.append({"path": rel, "bytes": sz, "sha256": dg})
    out.sort(key=lambda e: e["path"])
    return out


def main() -> int:
    for name, (rel, exp) in FROZEN.items():
        _, got = sha256_file(os.path.join(REPO, rel))
        if got != exp:
            raise SystemExit(f"CUSTODY_MISMATCH {name}: {got} != {exp}")
    print(f"FROZEN_ANCHORS_OK={len(FROZEN)}/{len(FROZEN)}")

    src_paths = []
    for sub in ("src", "ocellus_bridge", "cli_a001", "oracles", "v2"):
        for root, _, files in os.walk(os.path.join(PKG, sub)):
            for fn in files:
                src_paths.append(os.path.join(root, fn))
    for top in ("build-a001.ps1", "seal_and_verify_prism.py"):
        p = os.path.join(PKG, top)
        if os.path.isfile(p):
            src_paths.append(p)
    src_e = collect(src_paths, set())
    src_mp = os.path.join(ATT, "PRISM-A001-SOURCE-MANIFEST.json")
    with open(src_mp, "w", encoding="ascii", newline="\n") as f:
        json.dump({"schema": "prism-a001-source-manifest-v1", "campaign": "ginger-kitsune-odin-lab-v01", "run": "prism-a001", "tag": "Tempest", "file_count": len(src_e), "files": src_e}, f, indent=2)
        f.write("\n")

    art_paths = []
    for d in (ATT, ATT_V2):
        for root, _, files in os.walk(d):
            for fn in files:
                art_paths.append(os.path.join(root, fn))
    excl = {"attempts/a001/PRISM-A001-ARTIFACT-MANIFEST.json"}
    art_e = collect(art_paths, excl)
    art_mp = os.path.join(ATT, "PRISM-A001-ARTIFACT-MANIFEST.json")
    with open(art_mp, "w", encoding="ascii", newline="\n") as f:
        json.dump({"schema": "prism-a001-artifact-manifest-v1", "campaign": "ginger-kitsune-odin-lab-v01", "run": "prism-a001", "tag": "Tempest", "file_count": len(art_e), "files": art_e}, f, indent=2)
        f.write("\n")

    for lbl, mp, ex in (("SRC", src_mp, set()), ("ART", art_mp, excl)):
        doc = json.load(open(mp, encoding="ascii"))
        mm = ms = 0
        listed = set()
        for e in doc["files"]:
            listed.add(e["path"])
            fp = os.path.join(PKG, e["path"].replace("/", os.sep))
            if not os.path.isfile(fp):
                ms += 1; continue
            sz, dg = sha256_file(fp)
            if sz != e["bytes"] or dg != e["sha256"]:
                mm += 1
        un = 0
        if lbl == "ART":
            act = set()
            for d in (ATT, ATT_V2):
                for root, _, files in os.walk(d):
                    for fn in files:
                        rel = os.path.relpath(os.path.join(root, fn), PKG).replace("\\", "/")
                        if rel not in ex:
                            act.add(rel)
            un = len(act - listed)
        msz, mdg = sha256_file(mp)
        print(f"{lbl}_MANIFEST count={doc['file_count']} bytes={msz} sha256={mdg} mismatches={mm} missing={ms} unlisted={un}")
        if mm or ms or un:
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

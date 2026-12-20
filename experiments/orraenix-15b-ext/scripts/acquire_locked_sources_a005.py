"""Verify all pinned source bytes and seal the corrected WSC schema mapping."""
from __future__ import annotations

import csv
import hashlib
import json
import shutil
import urllib.request
from collections import Counter
from pathlib import Path

import pyarrow.parquet as pq

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "data" / "source-cache-v01"
PREV = ROOT / "data" / "source-cache-v04"
OUT = ROOT / "data" / "source-cache-v05"
REPOS = {
    "ewt": ("UniversalDependencies/UD_English-EWT", "491be069d36e378f67c29f183699eea88308ea42"),
    "gum": ("UniversalDependencies/UD_English-GUM", "8e168382a25686ca6253deb7c4ef839494ddb154"),
    "med": ("verypluming/MED", "860ba36ce95ecba9f1ebe348d3d8cf1b3cba435a"),
    "marvin": ("BeckyMarvin/LM_syneval", "edb737877a02092807ac55e165d653108b8e1509"),
    "syntaxgym": ("cpllab/syntactic-generalization", "2f42038477a9f03ab66f308a963ed49864cd8111"),
}
HF_BLOBS = {
    "fracas/fracas_in_english_and_french.tsv": "79f01d0e90fa4897e6ef4a68f5908573a4fd2c8f",
    "wsc273/test-00000-of-00001.parquet": "f70b91a16b6125d56092b41e78fc585aa29e83a54fbe03877899a48599dbb6ad",
}


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "FrozenFabrique-15B-ext-a005/1.0"})
    with urllib.request.urlopen(req, timeout=45) as response:
        return response.read()


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def git_blob(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUT}")
    a001 = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A001.json").read_text(encoding="utf-8"))
    a001_hash = {x["path"].split("source-cache-v01/", 1)[1]: x["sha256"] for x in a001["partial_files"]}
    old_files = sorted(p for p in BASE.rglob("*") if p.is_file())
    if len(old_files) != 53 or len(a001_hash) != 53:
        raise RuntimeError("a001 pinned cache census changed")
    shutil.copytree(BASE, OUT)
    git_records = []
    for group, (repo, commit) in REPOS.items():
        tree = json.loads(fetch(f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"))
        if tree.get("sha") != commit:
            raise RuntimeError(f"pinned Git tree mismatch: {repo}@{commit}")
        blob_map = {x["path"]: x["sha"] for x in tree["tree"] if x.get("type") == "blob"}
        for p in sorted(x for x in old_files if x.relative_to(BASE).parts[0] == group):
            rel = p.relative_to(BASE).as_posix().split("/", 1)[1]
            data = p.read_bytes()
            if sha(data) != a001_hash[p.relative_to(BASE).as_posix()] or git_blob(data) != blob_map.get(rel):
                raise RuntimeError(f"pinned blob failed revalidation: {repo}:{rel}")
            git_records.append({"path": (OUT / p.relative_to(BASE)).relative_to(ROOT).as_posix(),
                                "source": f"{repo}@{commit}:{rel}", "bytes": len(data),
                                "git_blob_sha1": blob_map[rel], "sha256": sha(data)})

    prev_receipt = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A004.json").read_text(encoding="utf-8"))
    prev_hash = {x["path"].split("source-cache-v04/", 1)[1]: x["sha256"] for x in prev_receipt["partial_files"]}
    direct_records = []
    for rel, oid in HF_BLOBS.items():
        src = PREV / rel
        if sha(src.read_bytes()) != prev_hash[rel]:
            raise RuntimeError(f"a004 source changed: {src}")
        data = src.read_bytes()
        dest = OUT / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        if rel.endswith(".tsv"):
            if git_blob(data) != oid:
                raise RuntimeError("FraCaS mirror Git blob mismatch")
            rows = list(csv.DictReader(data.decode("utf-8-sig").splitlines(), delimiter="\t"))
            if len(rows) != 346 or len({r["id"] for r in rows}) != 346:
                raise RuntimeError("FraCaS mirror requires 346 unique IDs")
            if not {"premises_original", "hypothesis_original", "label", "id"}.issubset(rows[0]):
                raise RuntimeError("FraCaS English fields missing")
            direct_records.append({"path": dest.relative_to(ROOT).as_posix(),
                                   "source": "maximoss/fracas@3292c417483ae925810e49fecefc00fc577dbdde:fracas_in_english_and_french.tsv",
                                   "bytes": len(data), "source_git_blob_sha1": oid, "sha256": sha(data),
                                   "rows": len(rows), "unique_ids": len({r['id'] for r in rows}),
                                   "label_counts": dict(Counter(r["label"] for r in rows))})
        else:
            if sha(data) != oid:
                raise RuntimeError("WSC273 LFS SHA-256 mismatch")
            table = pq.read_table(dest)
            req = {"text", "pronoun", "pronoun_loc", "options", "label", "source"}
            if table.num_rows != 273 or not req.issubset(table.schema.names):
                raise RuntimeError(f"WSC273 schema mismatch: {table.num_rows}, {table.schema.names}")
            direct_records.append({"path": dest.relative_to(ROOT).as_posix(),
                                   "source": "lighteval/winograd_wsc@16a88d0c8bee6f44eee3f255081d70c40f7c1277:wsc273/test-00000-of-00001.parquet",
                                   "bytes": len(data), "source_lfs_sha256": oid, "sha256": sha(data),
                                   "rows": table.num_rows, "fields": table.schema.names})

    all_records = git_records + direct_records
    manifest = {"schema_version": "15B-EXT-SOURCE-MANIFEST-v5", "attempt": "15B-ext-a005",
                "pin": "15B-EXT-SOURCE-PIN-ADDENDUM-V03.json", "execution_addendum": "15B-EXT-EXECUTION-ADDENDUM-V02.json",
                "source_count": len(all_records), "sources": all_records,
                "integrity": {"github_tree_and_blob_bindings": "verified", "fraCas_rows_and_ids": 346,
                              "wsc273_rows_and_schema": 273},
                "status": "complete source lock; no model training or benchmark scoring yet"}
    path = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V05.json"
    path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"source_count": len(all_records), "fracas": 346, "wsc273": 273,
                      "manifest": path.as_posix(), "sha256": sha(path.read_bytes())}, indent=2))


if __name__ == "__main__":
    main()

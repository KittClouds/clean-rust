"""Finalize only the pinned GitHub and Hugging Face sources for 15B-ext."""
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
OUT = ROOT / "data" / "source-cache-v04"
REPOS = {
    "ewt": ("UniversalDependencies/UD_English-EWT", "491be069d36e378f67c29f183699eea88308ea42"),
    "gum": ("UniversalDependencies/UD_English-GUM", "8e168382a25686ca6253deb7c4ef839494ddb154"),
    "med": ("verypluming/MED", "860ba36ce95ecba9f1ebe348d3d8cf1b3cba435a"),
    "marvin": ("BeckyMarvin/LM_syneval", "edb737877a02092807ac55e165d653108b8e1509"),
    "syntaxgym": ("cpllab/syntactic-generalization", "2f42038477a9f03ab66f308a963ed49864cd8111"),
}
DIRECT = {
    "fracas/fracas_in_english_and_french.tsv": "https://huggingface.co/datasets/maximoss/fracas/resolve/3292c417483ae925810e49fecefc00fc577dbdde/fracas_in_english_and_french.tsv?download=true",
    "wsc273/test-00000-of-00001.parquet": "https://huggingface.co/datasets/lighteval/winograd_wsc/resolve/16a88d0c8bee6f44eee3f255081d70c40f7c1277/wsc273/test-00000-of-00001.parquet?download=true",
}
HF_BLOBS = {
    "fracas/fracas_in_english_and_french.tsv": ("79f01d0e90fa4897e6ef4a68f5908573a4fd2c8f", 185611),
    "wsc273/test-00000-of-00001.parquet": ("f70b91a16b6125d56092b41e78fc585aa29e83a54fbe03877899a48599dbb6ad", 22842),
}


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "FrozenFabrique-15B-ext-a004/1.0"})
    with urllib.request.urlopen(req, timeout=60) as response:
        return response.read()


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def git_blob(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUT}")
    failure = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A001.json").read_text(encoding="utf-8"))
    old_hashes = {x["path"].split("source-cache-v01/", 1)[1]: x["sha256"] for x in failure["partial_files"]}
    old_files = sorted(p for p in BASE.rglob("*") if p.is_file())
    if len(old_files) != 53 or len(old_hashes) != 53:
        raise RuntimeError("verified a001 cache census changed")
    for p in old_files:
        if sha(p.read_bytes()) != old_hashes[p.relative_to(BASE).as_posix()]:
            raise RuntimeError(f"a001 source cache changed: {p}")
    shutil.copytree(BASE, OUT)

    git_records = []
    for group, (repo, commit) in REPOS.items():
        tree = json.loads(fetch(f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"))
        if tree.get("sha") != commit:
            raise RuntimeError(f"Git tree changed: {repo}@{commit}")
        blobs = {x["path"]: x["sha"] for x in tree["tree"] if x.get("type") == "blob"}
        for p in sorted(x for x in old_files if x.relative_to(BASE).parts[0] == group):
            rel = p.relative_to(BASE).as_posix().split("/", 1)[1]
            data = (OUT / p.relative_to(BASE)).read_bytes()
            if blobs.get(rel) != git_blob(data):
                raise RuntimeError(f"Git blob mismatch: {repo}:{rel}")
            git_records.append({"path": (OUT / p.relative_to(BASE)).relative_to(ROOT).as_posix(),
                                "source": f"{repo}@{commit}:{rel}", "bytes": len(data),
                                "git_blob_sha1": blobs[rel], "sha256": sha(data)})

    direct_records = []
    for rel, url in DIRECT.items():
        data = fetch(url)
        oid, expected_bytes = HF_BLOBS[rel]
        if len(data) != expected_bytes:
            raise RuntimeError(f"HF size mismatch for {rel}: {len(data)} != {expected_bytes}")
        if rel.endswith(".tsv") and git_blob(data) != oid:
            raise RuntimeError(f"HF Git blob mismatch for {rel}")
        if rel.endswith(".parquet") and sha(data) != oid:
            raise RuntimeError(f"HF LFS SHA-256 mismatch for {rel}")
        dest = OUT / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        record = {"path": dest.relative_to(ROOT).as_posix(), "source": url,
                  "bytes": len(data), "sha256": sha(data), "source_object_id": oid}
        if rel.endswith(".tsv"):
            rows = list(csv.DictReader(data.decode("utf-8-sig").splitlines(), delimiter="\t"))
            if len(rows) != 346 or len({r.get("id") for r in rows}) != 346:
                raise RuntimeError(f"FraCaS TSV census mismatch: rows={len(rows)}, ids={len({r.get('id') for r in rows})}")
            required = {"premise1_original", "hypothesis_original", "label", "id"}
            if not required.issubset(rows[0]):
                raise RuntimeError(f"FraCaS TSV fields missing: {required - set(rows[0])}")
            record["item_count"] = len(rows)
            record["unique_ids"] = len({r["id"] for r in rows})
            record["label_counts"] = dict(Counter(r["label"] for r in rows))
            record["fields"] = sorted(rows[0].keys())
        else:
            table = pq.read_table(dest)
            required = {"text", "pronoun_text", "option1", "option2", "label", "idx"}
            if table.num_rows != 273 or not required.issubset(table.schema.names):
                raise RuntimeError(f"WSC273 census mismatch: rows={table.num_rows}, fields={table.schema.names}")
            record["item_count"] = table.num_rows
            record["fields"] = table.schema.names
        direct_records.append(record)

    all_records = git_records + direct_records
    manifest = {"schema_version": "15B-EXT-SOURCE-MANIFEST-v4", "attempt": "15B-ext-a004",
                "source_pin_addendum": "15B-EXT-SOURCE-PIN-ADDENDUM-V03.json",
                "source_count": len(all_records), "sources": all_records,
                "validation": {"github_blob_bindings_rechecked": True, "fracas_rows": 346,
                               "wsc273_rows": 273},
                "retention": "Developmental local use; no raw data in Library metadata."}
    mp = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V04.json"
    mp.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"source_count": len(all_records), "manifest": mp.as_posix(),
                      "manifest_sha256": sha(mp.read_bytes()),
                      "fracas_label_counts": next(x["label_counts"] for x in direct_records if "label_counts" in x),
                      "wsc273_rows": next(x["item_count"] for x in direct_records if x["path"].startswith("data/source-cache-v04/wsc273"))}, indent=2))


if __name__ == "__main__":
    main()

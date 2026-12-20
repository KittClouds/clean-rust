"""Verify the partial a001 cache and acquire pinned 15B-ext inputs for a002."""
from __future__ import annotations

import hashlib
import json
import shutil
import urllib.request
from pathlib import Path

import pyarrow.parquet as pq

ROOT = Path(__file__).resolve().parents[1]
OLD = ROOT / "data" / "source-cache-v01"
OUT = ROOT / "data" / "source-cache-v02"
REPOS = {
    "ewt": ("UniversalDependencies/UD_English-EWT", "491be069d36e378f67c29f183699eea88308ea42"),
    "gum": ("UniversalDependencies/UD_English-GUM", "8e168382a25686ca6253deb7c4ef839494ddb154"),
    "med": ("verypluming/MED", "860ba36ce95ecba9f1ebe348d3d8cf1b3cba435a"),
    "marvin": ("BeckyMarvin/LM_syneval", "edb737877a02092807ac55e165d653108b8e1509"),
    "syntaxgym": ("cpllab/syntactic-generalization", "2f42038477a9f03ab66f308a963ed49864cd8111"),
}
DIRECT = {
    "fracas/fracas.xml": "https://gist.githubusercontent.com/kumek/bcc326ef4352fcd6452c566ad9ad084f/raw/916f4c1545124b1bb3c4b23dc465af5fa32eb20f/fracas.xml",
    "wsc273/test-00000-of-00001.parquet": "https://huggingface.co/datasets/lighteval/winograd_wsc/resolve/16a88d0c8bee6f44eee3f255081d70c40f7c1277/wsc273/test-00000-of-00001.parquet?download=true",
}
UA = "FrozenFabrique-15B-ext-a002/1.0"


def get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def githash(data: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUT}")
    failure = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A001.json").read_text(encoding="utf-8"))
    old_hashes = {x["path"].split("source-cache-v01/", 1)[1]: x["sha256"] for x in failure["partial_files"]}
    local_paths = sorted(p for p in OLD.rglob("*") if p.is_file())
    if len(local_paths) != 53 or len(old_hashes) != 53:
        raise RuntimeError("a001 partial cache census changed")
    for p in local_paths:
        if sha256(p.read_bytes()) != old_hashes[p.relative_to(OLD).as_posix()]:
            raise RuntimeError(f"a001 partial cache changed: {p}")
    shutil.copytree(OLD, OUT)

    git_records = []
    for group, (repo, commit) in REPOS.items():
        tree = json.loads(get(f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"))
        if tree.get("sha") != commit:
            raise RuntimeError(f"commit/tree mismatch: {repo}@{commit}")
        blobs = {x["path"]: x["sha"] for x in tree["tree"] if x.get("type") == "blob"}
        paths = [p for p in old_hashes if p.startswith(group + "/")]
        for rel in paths:
            upstream_path = rel.split("/", 1)[1]
            expected = blobs.get(upstream_path)
            data = (OUT / rel).read_bytes()
            if not expected or githash(data) != expected:
                raise RuntimeError(f"Git blob mismatch after a001 reuse: {repo}:{upstream_path}")
            git_records.append({"path": (OUT / rel).relative_to(ROOT).as_posix(), "source": f"{repo}@{commit}:{upstream_path}",
                                "bytes": len(data), "sha256": sha256(data), "git_blob_sha1": expected})

    direct_records = []
    for rel, url in DIRECT.items():
        data = get(url)
        dest = OUT / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        record = {"path": dest.relative_to(ROOT).as_posix(), "source": url, "bytes": len(data), "sha256": sha256(data)}
        if rel.endswith("fracas.xml"):
            import xml.etree.ElementTree as ET
            xml_root = ET.fromstring(data)
            problems = xml_root.findall(".//problem")
            ids = [p.attrib.get("id") for p in problems]
            record["problem_count"] = len(problems)
            record["unique_ids"] = len(set(ids))
            if len(problems) != 346 or len(set(ids)) != 346:
                raise RuntimeError(f"FraCaS schema census mismatch: {len(problems)} problems, {len(set(ids))} ids")
        else:
            table = pq.read_table(dest)
            names = table.schema.names
            if table.num_rows != 273 or not {"text", "pronoun_text", "option1", "option2", "label", "idx"}.issubset(names):
                raise RuntimeError(f"WSC273 schema census mismatch: rows={table.num_rows}, fields={names}")
            record["row_count"] = table.num_rows
            record["fields"] = names
        direct_records.append(record)

    entries = git_records + direct_records
    manifest = {"schema_version": "15B-EXT-SOURCE-MANIFEST-v2", "attempt": "15B-ext-a002",
                "source_pin_addendum": "15B-EXT-SOURCE-PIN-ADDENDUM-V01.json", "source_count": len(entries),
                "sources": entries, "license_policy": "Local developmental analysis only; raw dataset content is not registered in the Library."}
    mp = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V02.json"
    mp.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"source_count": len(entries), "manifest": mp.as_posix(), "sha256": sha256(mp.read_bytes()),
                      "fracas": next(x.get("problem_count") for x in direct_records if "problem_count" in x),
                      "wsc273": next(x.get("row_count") for x in direct_records if "row_count" in x)}, indent=2))


if __name__ == "__main__":
    main()

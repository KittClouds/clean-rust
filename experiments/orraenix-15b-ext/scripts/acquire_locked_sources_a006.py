"""Seal the final source cache after WSC273 schema mapping was corrected."""
from __future__ import annotations
import csv, hashlib, json, shutil, urllib.request
from pathlib import Path
import pyarrow.parquet as pq

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "data" / "source-cache-v01"
PREV = ROOT / "data" / "source-cache-v05"
OUT = ROOT / "data" / "source-cache-v06"
REPOS = {
    "ewt": ("UniversalDependencies/UD_English-EWT", "491be069d36e378f67c29f183699eea88308ea42"),
    "gum": ("UniversalDependencies/UD_English-GUM", "8e168382a25686ca6253deb7c4ef839494ddb154"),
    "med": ("verypluming/MED", "860ba36ce95ecba9f1ebe348d3d8cf1b3cba435a"),
    "marvin": ("BeckyMarvin/LM_syneval", "edb737877a02092807ac55e165d653108b8e1509"),
    "syntaxgym": ("cpllab/syntactic-generalization", "2f42038477a9f03ab66f308a963ed49864cd8111"),
}

def get(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "FrozenFabrique-15B-ext-a006/1.0"})
    with urllib.request.urlopen(req, timeout=45) as response:
        return response.read()

def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def git_blob(b: bytes) -> str:
    return hashlib.sha1(b"blob " + str(len(b)).encode() + b"\0" + b).hexdigest()

def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUT}")
    r0 = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A001.json").read_text(encoding="utf-8"))
    r0_hash = {x["path"].split("source-cache-v01/",1)[1]: x["sha256"] for x in r0["partial_files"]}
    files = sorted(p for p in BASE.rglob("*") if p.is_file())
    shutil.copytree(PREV, OUT)
    git_records = []
    for group, (repo, commit) in REPOS.items():
        tree = json.loads(get(f"https://api.github.com/repos/{repo}/git/trees/{commit}?recursive=1"))
        if tree.get("sha") != commit:
            raise RuntimeError(f"Git tree mismatch for {repo}")
        blobs = {x["path"]: x["sha"] for x in tree["tree"] if x.get("type") == "blob"}
        for p in (x for x in files if x.relative_to(BASE).parts[0] == group):
            rel = p.relative_to(BASE).as_posix().split("/",1)[1]
            b = p.read_bytes()
            if sha(b) != r0_hash[p.relative_to(BASE).as_posix()] or git_blob(b) != blobs.get(rel):
                raise RuntimeError(f"Git blob mismatch for {repo}:{rel}")
            git_records.append({"path": (OUT / p.relative_to(BASE)).relative_to(ROOT).as_posix(),
                                "source": f"{repo}@{commit}:{rel}", "bytes": len(b),
                                "git_blob_sha1": blobs[rel], "sha256": sha(b)})
    pvt = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A005.json").read_text(encoding="utf-8"))
    p_hash = {x["path"].split("source-cache-v05/",1)[1]: x["sha256"] for x in pvt["partial_files"]}
    direct_records = []
    for rel, source, oid, kind in [
        ("fracas/fracas_in_english_and_french.tsv", "maximoss/fracas@3292c417483ae925810e49fecefc00fc577dbdde", "79f01d0e90fa4897e6ef4a68f5908573a4fd2c8f", "git"),
        ("wsc273/test-00000-of-00001.parquet", "lighteval/winograd_wsc@16a88d0c8bee6f44eee3f255081d70c40f7c1277", "f70b91a16b6125d56092b41e78fc585aa29e83a54fbe03877899a48599dbb6ad", "lfs"),
    ]:
        b = (PREV / rel).read_bytes()
        if sha(b) != p_hash[rel]:
            raise RuntimeError(f"Prior partial source changed: {rel}")
        if (git_blob(b) if kind == "git" else sha(b)) != oid:
            raise RuntimeError(f"HF object binding mismatch: {rel}")
        dest = OUT / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(PREV / rel, dest)
        record = {"path": dest.relative_to(ROOT).as_posix(), "source": source,
                  "bytes": len(b), "sha256": sha(b), "source_object_id": oid}
        if kind == "git":
            rows = list(csv.DictReader(b.decode("utf-8-sig").splitlines(), delimiter="\t"))
            if len(rows) != 346 or len({x["id"] for x in rows}) != 346:
                raise RuntimeError("FraCaS row/ID census mismatch")
            if not {"premises_original", "hypothesis_original", "label", "id"}.issubset(rows[0]):
                raise RuntimeError("FraCaS English fields missing")
            record.update({"rows": len(rows), "unique_ids": len({x["id"] for x in rows}),
                           "labels": {k: sum(x["label"] == k for x in rows) for k in sorted({x["label"] for x in rows})}})
        else:
            table = pq.read_table(dest)
            required = {"text", "pronoun", "pronoun_loc", "quote", "quote_loc", "options", "label", "source"}
            if table.num_rows != 273 or not required.issubset(table.schema.names):
                raise RuntimeError(f"WSC schema mismatch {table.num_rows}: {table.schema.names}")
            record.update({"rows": table.num_rows, "fields": table.schema.names})
        direct_records.append(record)
    allrecords = git_records + direct_records
    manifest = {"schema_version": "15B-EXT-SOURCE-MANIFEST-v6", "attempt": "15B-ext-a006",
                "source_pin_addenda": ["15B-EXT-SOURCE-PIN-ADDENDUM-V03.json", "15B-EXT-SOURCE-PIN-ADDENDUM-V04.json"],
                "execution_addendum": "15B-EXT-EXECUTION-ADDENDUM-V02.json", "source_count": len(allrecords),
                "sources": allrecords, "validation": {"pinned_Git_blobs": "reverified", "FraCaS": "346 unique IDs", "WSC273": "273 rows; actual schema verified"},
                "status": "ready for locked developmental scoring"}
    out = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V06.json"
    out.write_text(json.dumps(manifest, indent=2, ensure_ascii=False)+"\n", encoding="utf-8")
    print(json.dumps({"source_count": len(allrecords), "manifest": out.as_posix(), "sha256": sha(out.read_bytes())}, indent=2))

if __name__ == "__main__":
    main()

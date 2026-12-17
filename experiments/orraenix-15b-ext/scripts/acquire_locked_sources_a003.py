"""Seal source acquisition after a002 exposed a leading-whitespace XML edge."""
from __future__ import annotations

import hashlib
import json
import shutil
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

import pyarrow.parquet as pq

ROOT = Path(__file__).resolve().parents[1]
OLD = ROOT / "data" / "source-cache-v02"
OUT = ROOT / "data" / "source-cache-v03"
UA = "FrozenFabrique-15B-ext-a003/1.0"
WSC_URL = "https://huggingface.co/datasets/lighteval/winograd_wsc/resolve/16a88d0c8bee6f44eee3f255081d70c40f7c1277/wsc273/test-00000-of-00001.parquet?download=true"


def fetch(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as response:
        return response.read()


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    if OUT.exists():
        raise SystemExit(f"Refusing to overwrite {OUT}")
    old_receipt = json.loads((ROOT / "results" / "15B-EXT-ACQUISITION-FAILURE-A002.json").read_text(encoding="utf-8"))
    expected = {x["path"].split("source-cache-v02/", 1)[1]: x["sha256"] for x in old_receipt["partial_files"]}
    paths = sorted(p for p in OLD.rglob("*") if p.is_file())
    if len(paths) != len(expected) or len(paths) != 54:
        raise RuntimeError("a002 partial-cache census changed")
    for p in paths:
        if sha(p.read_bytes()) != expected[p.relative_to(OLD).as_posix()]:
            raise RuntimeError(f"a002 partial cache changed: {p}")
    shutil.copytree(OLD, OUT)
    fracas = OUT / "fracas" / "fracas.xml"
    fracas_bytes = fracas.read_bytes()
    root = ET.fromstring(fracas_bytes.lstrip())
    problems = root.findall(".//problem")
    ids = [x.attrib.get("id") for x in problems]
    if len(problems) != 346 or len(set(ids)) != 346:
        raise RuntimeError(f"FraCaS source census mismatch: {len(problems)} records, {len(set(ids))} IDs")
    wsc_bytes = fetch(WSC_URL)
    wsc_path = OUT / "wsc273" / "test-00000-of-00001.parquet"
    wsc_path.parent.mkdir(parents=True, exist_ok=True)
    wsc_path.write_bytes(wsc_bytes)
    table = pq.read_table(wsc_path)
    required = {"text", "pronoun_text", "option1", "option2", "label", "idx"}
    if table.num_rows != 273 or not required.issubset(table.schema.names):
        raise RuntimeError(f"WSC273 source census mismatch: {table.num_rows} rows; {table.schema.names}")
    entries = []
    for p in sorted(x for x in OUT.rglob("*") if x.is_file()):
        b = p.read_bytes()
        entries.append({"path": p.relative_to(ROOT).as_posix(), "bytes": len(b), "sha256": sha(b)})
    manifest = {"schema_version": "15B-EXT-SOURCE-MANIFEST-v3", "attempt": "15B-ext-a003",
                "source_pin_addendum": "15B-EXT-SOURCE-PIN-ADDENDUM-V01.json", "source_count": len(entries),
                "git_source_bindings_revalidated_in_a002": True,
                "direct_source_validation": {"fracas_problem_count": len(problems), "fracas_unique_ids": len(set(ids)),
                                             "wsc273_rows": table.num_rows, "wsc273_fields": table.schema.names},
                "sources": entries, "status": "acquired; no training or score output yet"}
    mp = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V03.json"
    mp.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"source_count": len(entries), "fracas": len(problems), "wsc273": table.num_rows,
                      "manifest": mp.as_posix(), "manifest_sha256": sha(mp.read_bytes())}, indent=2))


if __name__ == "__main__":
    main()

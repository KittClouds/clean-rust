import argparse
import hashlib
import json
import os
import shutil
import sqlite3
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
REPO = Path.cwd().resolve()
BASE = ROOT / "copy/LocalAppData"
BASE_STORE = BASE / "KammiHybridRuntime/fob01-operational"
BASE_DB = BASE / "KammiLinkV01/library_index.sqlite"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def file_sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def copy_store_readonly(src: Path, dst: Path):
    hardlinks = 0
    copies = 0
    for item in src.iterdir():
        target = dst / item.name
        if item.is_symlink():
            raise RuntimeError(f"refusing symlink in base store: {item}")
        if item.is_dir() and item.name == "generations":
            target.mkdir(parents=True)
            for gen in item.iterdir():
                if gen.is_symlink() or not gen.is_dir():
                    raise RuntimeError(f"unexpected generation entry: {gen}")
                gen_out = target / gen.name
                gen_out.mkdir()
                for file in gen.iterdir():
                    if file.is_symlink() or not file.is_file():
                        raise RuntimeError(f"unexpected artifact entry: {file}")
                    try:
                        os.link(file, gen_out / file.name)
                        hardlinks += 1
                    except OSError:
                        shutil.copy2(file, gen_out / file.name)
                        copies += 1
        elif item.is_dir():
            shutil.copytree(item, target)
            copies += sum(1 for p in target.rglob("*") if p.is_file())
        elif item.is_file():
            shutil.copy2(item, target)
            copies += 1
    return hardlinks, copies


parser = argparse.ArgumentParser()
parser.add_argument("--case", required=True, help="fresh case identifier")
parser.add_argument("--passages", type=int, required=True, choices=[1, 4, 32, 512])
args = parser.parse_args()

case_root = ROOT / "publication" / args.case
if case_root.exists():
    raise SystemExit(f"refusing to overwrite existing case: {case_root}")
case_root.mkdir(parents=True)
local_data = case_root / "LocalAppData"
store_out = local_data / "KammiHybridRuntime/fob01-operational"
db_out = local_data / "KammiLinkV01/library_index.sqlite"
store_out.mkdir(parents=True)
(local_data / "KammiLinkV01").mkdir(parents=True)
hardlinks, copied = copy_store_readonly(BASE_STORE, store_out)

fixture_dir = REPO / "orraenix-consolidation-phase-a-20261212-v01/fixtures/publication"
fixture_dir.mkdir(parents=True, exist_ok=True)
fixture_path = fixture_dir / f"{args.case}.md"
if fixture_path.exists():
    raise SystemExit(f"refusing to overwrite fixture: {fixture_path}")
body = ["# Phase A Synthetic Publication Fixture\n"]
for index in range(1, args.passages + 1):
    body.append(f"## Passage {index:04d}\n\nThis synthetic publication sample carries the unique quartzvane proofmark benchmark signal, item {index:04d}.\n\n")
content = "".join(body).encode("utf-8")
fixture_path.write_bytes(content)
content_hash = sha256(content)
artifact_id = "art_" + content_hash[:16]
rel_path = fixture_path.resolve().relative_to(REPO).as_posix()
mtime = int(fixture_path.stat().st_mtime)

src_uri = f"file:{BASE_DB.as_posix()}?mode=ro"
src = sqlite3.connect(src_uri, uri=True)
dst = sqlite3.connect(db_out)
try:
    src.backup(dst)
    row = (
        artifact_id,
        "phase-a-fixture",
        rel_path,
        str(fixture_path.resolve()),
        "phase-a-fixture",
        "Phase A synthetic publication fixture",
        "md",
        len(content),
        content_hash,
        mtime,
        "DEV_OPEN",
        datetime.now(timezone.utc).isoformat(),
    )
    dst.execute(
        "INSERT INTO library_artifacts "
        "(artifact_id,root_label,rel_path,abs_path,campaign,title,ext,bytes,sha256,mtime_secs,exposure_status,indexed_at_utc) "
        "VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
        row,
    )
    dst.execute(
        "INSERT INTO library_fts (artifact_id,campaign,title,rel_path,content) VALUES (?,?,?,?,?)",
        (artifact_id, "phase-a-fixture", row[5], rel_path, content.decode("utf-8")),
    )
    dst.commit()
finally:
    dst.close()
    src.close()

pointer = json.loads((store_out / "CURRENT.json").read_text(encoding="utf-8"))
manifest = store_out / "generations" / pointer["generation_id"] / "manifest.json"
manifest_sha = file_sha(manifest)
if manifest_sha != pointer["manifest_sha256"]:
    raise SystemExit("copied base CURRENT manifest digest mismatch")

receipt = {
    "schema": "orraenix-consolidation/publication-fixture-v1",
    "created_utc": datetime.now(timezone.utc).isoformat(),
    "case": args.case,
    "requested_passages": args.passages,
    "fixture": {
        "relative_path": rel_path,
        "absolute_path": str(fixture_path.resolve()),
        "sha256": content_hash,
        "bytes": len(content),
        "expected_artifact_id": artifact_id,
        "distinct_sections": args.passages,
        "admission": "synthetic DEV_OPEN row in cloned SQLite catalog; path inside repository but outside watched docs/ and experiments/ roots",
    },
    "base": {
        "generation_id": pointer["generation_id"],
        "manifest_sha256_expected": pointer["manifest_sha256"],
        "manifest_sha256_observed": manifest_sha,
        "store_copy_method": {"generation_file_hardlinks": hardlinks, "other_file_copies": copied},
        "database_sha256": file_sha(db_out),
        "base_current_pointer_sha256": file_sha(store_out / "CURRENT.json"),
        "source_copy_current_pointer_sha256": file_sha(BASE_STORE / "CURRENT.json"),
    },
    "test_root": str(local_data),
    "builder_configuration": {
        "repo_root": str(REPO),
        "publication_builder": "current-source kammi-hybrid-runtime publish-ops-generation",
        "model": str(Path(r"D:\phoenix-models\embeddinggemma-300m-ONNX")),
        "production_accessed": False,
    },
}
receipt_path = case_root / "PREPARATION-RECEIPT.json"
receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"case": args.case, "passages": args.passages, "generation": pointer["generation_id"],
                  "artifact_id": artifact_id, "receipt": str(receipt_path), "receipt_sha256": file_sha(receipt_path),
                  "hardlinks": hardlinks, "copies": copied}, indent=2))

import argparse
import hashlib
import json
import os
import shutil
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def copy_store(src, dst):
    hardlinks, copies = 0, 0
    for item in src.iterdir():
        target = dst / item.name
        if item.is_symlink():
            raise RuntimeError(f"refusing symlink: {item.name}")
        if item.is_dir() and item.name == "generations":
            target.mkdir(parents=True)
            for gen in item.iterdir():
                gen_out = target / gen.name
                gen_out.mkdir()
                for file in gen.iterdir():
                    try:
                        os.link(file, gen_out / file.name)
                        hardlinks += 1
                    except OSError:
                        shutil.copy2(file, gen_out / file.name)
                        copies += 1
        elif item.is_dir():
            shutil.copytree(item, target)
            copies += sum(1 for path in target.rglob("*") if path.is_file())
        elif item.is_file():
            shutil.copy2(item, target)
            copies += 1
    return hardlinks, copies


parser = argparse.ArgumentParser()
parser.add_argument("--source-case", required=True)
parser.add_argument("--case", required=True)
args = parser.parse_args()
source = ROOT / "publication" / args.source_case
target = ROOT / "publication" / args.case
if target.exists():
    raise SystemExit(f"refusing to overwrite existing case: {target}")
source_prep = json.loads((source / "PREPARATION-RECEIPT.json").read_text(encoding="utf-8"))
source_db = source / "LocalAppData/KammiLinkV01/library_index.sqlite"
source_store = ROOT / "copy/LocalAppData/KammiHybridRuntime/fob01-operational"
target_local = target / "LocalAppData"
target_db = target_local / "KammiLinkV01/library_index.sqlite"
target_store = target_local / "KammiHybridRuntime/fob01-operational"
target_db.parent.mkdir(parents=True)
target_store.mkdir(parents=True)
shutil.copy2(source_db, target_db)
hardlinks, copies = copy_store(source_store, target_store)
source_db_hash, copied_db_hash = digest(source_db), digest(target_db)
pointer = json.loads((target_store / "CURRENT.json").read_text(encoding="utf-8"))
receipt = {
    "schema": "orraenix-consolidation/same-input-rebuild-preparation-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "source_case": args.source_case,
    "case": args.case,
    "fixture": source_prep["fixture"],
    "catalog_sha256": copied_db_hash,
    "source_catalog_sha256": source_db_hash,
    "catalog_exact_copy": copied_db_hash == source_db_hash,
    "base": {"generation_id": pointer["generation_id"], "manifest_sha256": pointer["manifest_sha256"],
              "current_pointer_sha256": digest(target_store / "CURRENT.json"),
              "generation_hardlinks": hardlinks, "other_files_copied": copies},
    "comparison_binding": "same frozen base vectors, same catalog bytes, same fixture path/content, same source revisions, same model and build executable; independent store copy",
    "production_accessed": False,
}
dest = target / "PREPARATION-RECEIPT.json"
dest.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"case": args.case, "receipt": str(dest), "receipt_sha256": digest(dest),
                  "catalog_exact_copy": receipt["catalog_exact_copy"], "base_generation": pointer["generation_id"],
                  "hardlinks": hardlinks, "copies": copies}, indent=2))

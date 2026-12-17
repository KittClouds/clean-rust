"""Finalize the pinned a002 acquisition into a003 without new source contact."""
from __future__ import annotations

import gzip
import hashlib
import importlib.util
import json
import shutil
import sys
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parents[1]
ROOT = HERE.parents[1]
SOURCE_RUN = HERE / "run-15a-v02-a002"
RUN = HERE / "run-15a-v02-a003"
MANIFEST_NAME = "SOURCE-MANIFEST-V01.json.gz"


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def now_utc() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def load_builder():
    path = HERE / "scripts" / "build_omega_book_v02.py"
    spec = importlib.util.spec_from_file_location("omega_v02_builder", path)
    if spec is None or spec.loader is None:
        raise RuntimeError("builder module unavailable")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    module.RUN = RUN
    return module


def copy_frozen_inputs() -> None:
    if RUN.exists():
        raise RuntimeError(f"preserve existing attempt; output already exists: {RUN}")
    source_manifest = SOURCE_RUN / MANIFEST_NAME
    if not source_manifest.is_file():
        raise RuntimeError("a002 source manifest missing")
    failure = json.loads((SOURCE_RUN / "BUILD-FAILURE-RECEIPT-V01.json").read_text(encoding="utf-8"))
    if failure.get("attempt") != "15A-v02-a002" or failure.get("status") != "FAILED_OR_PARTIAL":
        raise RuntimeError("a002 is not the preserved partial acquisition this run expects")
    RUN.mkdir()
    shutil.copytree(SOURCE_RUN / "sources", RUN / "sources")
    shutil.copytree(SOURCE_RUN / "raw", RUN / "raw")
    governance = RUN / "governance"
    governance.mkdir()
    shutil.copy2(HERE / "SPLIT-LOCK-V01.json", governance / "SPLIT-LOCK-V01.json")
    shutil.copy2(HERE / "SPLIT-LOCK-AMENDMENT-01.json", governance / "SPLIT-LOCK-AMENDMENT-01.json")
    shutil.copy2(HERE / "source-resolution" / "blacksmithing-redirect-response.json",
                 governance / "blacksmithing-redirect-response.json")
    repro = RUN / "reproducibility"
    repro.mkdir()
    shutil.copy2(HERE / "scripts" / "build_omega_book_v02_a002.py",
                 repro / "build_omega_book_v02_a002.py")
    shutil.copy2(Path(__file__), repro / "finalize_omega_book_v02_a003.py")


def read_acquired_items(manifest: dict[str, Any]) -> list[dict[str, Any]]:
    items = []
    for metadata in manifest["source_items"]:
        item = dict(metadata)
        path = RUN / item["corpus_path"]
        corpus = path.read_bytes()
        start, end = int(item["byte_start"]), int(item["byte_end"])
        body = corpus[start:end]
        if end < start or len(body) != int(item["text_bytes"]) or sha(body) != item["text_sha256"]:
            raise RuntimeError(f"raw item binding failed: {item['item_id']}")
        item["text"] = body.decode("utf-8", errors="replace")
        if item.get("extraction") == "Exact RFC Editor plaintext bytes":
            item["raw_bytes"] = body
        items.append(item)
    if len({x["item_id"] for x in items}) != len(items):
        raise RuntimeError("duplicate item identity in acquired manifest")
    return items


def validate_source_bindings(manifest: dict[str, Any]) -> None:
    for source in manifest.get("source_snapshots", []):
        if not source.get("path"):
            continue
        path = RUN / source["path"]
        if not path.is_file():
            raise RuntimeError(f"source snapshot missing: {source['path']}")
        data = path.read_bytes()
        if len(data) != int(source["bytes"]) or sha(data) != source["sha256"]:
            raise RuntimeError(f"source hash mismatch: {source['path']}")


def build_lexical(items: list[dict[str, Any]]) -> dict[str, Any]:
    c14 = ROOT / "experiments" / "lg-c01-intervention-observatory-v01"
    implementation = c14 / "substrates" / "vesper" / "v5_contact" / "voice_echo00.py"
    if not implementation.is_file():
        raise RuntimeError("pinned Vesper LexicalStore8MiB implementation unavailable")
    sys.path.insert(0, str(c14))
    from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB
    documents = [x["text"] for x in items if x["split"] == "dev"]
    start_cpu, start_wall = time.process_time(), time.perf_counter()
    store = LexicalStore8MiB(max_vocab=6500, dim_ri=128, top_ppmi_cols=96, seed=26500)
    fit = store.fit_corpus(documents)
    path = RUN / "index" / "OMEGA-LEXICAL-STORE-V02.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    result = store.save_metered(path)
    if result["bytes_on_disk"] > 8 * 1024 * 1024:
        raise RuntimeError(f"dev-only lexical image exceeded 8 MiB: {result['bytes_on_disk']}")
    return {"status": "PASS_DEV_ONLY_8MIB", "implementation": "C14 Vesper LexicalStore8MiB", "implementation_sha256": sha(implementation.read_bytes()), "config": {"max_vocab": 6500, "dim_ri": 128, "top_ppmi_cols": 96, "seed": 26500}, "source_documents": len(documents), "fit_receipt": fit, "output": {"path": path.relative_to(RUN).as_posix(), **result}, "cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6)}


def write_manifest(source_manifest: dict[str, Any], items: list[dict[str, Any]]) -> dict[str, Any]:
    raw_outputs = {}
    for path in sorted((RUN / "raw").rglob("*.txt")):
        data = path.read_bytes()
        relative = path.relative_to(RUN).as_posix()
        raw_outputs[relative] = {"bytes": len(data), "sha256": sha(data)}
    manifest = dict(source_manifest)
    manifest["attempt"] = "15A-v02-a003"
    manifest["status"] = "BUILT_AWAITING_OVERLAP_REVIEW"
    manifest["split_lock"] = {"path": "governance/SPLIT-LOCK-V01.json", "sha256": sha((RUN / "governance" / "SPLIT-LOCK-V01.json").read_bytes())}
    manifest["split_lock_amendment"] = {"path": "governance/SPLIT-LOCK-AMENDMENT-01.json", "sha256": sha((RUN / "governance" / "SPLIT-LOCK-AMENDMENT-01.json").read_bytes())}
    manifest["source_resolution_capture"] = {"path": "governance/blacksmithing-redirect-response.json", "sha256": sha((RUN / "governance" / "blacksmithing-redirect-response.json").read_bytes())}
    manifest["reproducibility_sources"] = {
        "builder": {"path": "reproducibility/build_omega_book_v02_a002.py", "sha256": sha((RUN / "reproducibility" / "build_omega_book_v02_a002.py").read_bytes())},
        "finalizer": {"path": "reproducibility/finalize_omega_book_v02_a003.py", "sha256": sha((RUN / "reproducibility" / "finalize_omega_book_v02_a003.py").read_bytes())},
    }
    manifest["derived_from_acquisition_attempt"] = {"attempt": "15A-v02-a002", "failure_reason": "lexical implementation path was resolved incorrectly in the orchestration code; acquired sources and item byte bindings were valid", "source_manifest_sha256": sha((SOURCE_RUN / MANIFEST_NAME).read_bytes())}
    manifest["raw_outputs"] = raw_outputs
    manifest["source_items"] = [{k: v for k, v in item.items() if k not in {"text", "raw_bytes"}} for item in items]
    data = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode("utf-8") + b"\n"
    compressed = gzip.compress(data, compresslevel=9, mtime=0)
    path = RUN / MANIFEST_NAME
    path.write_bytes(compressed)
    return {"path": path.relative_to(RUN).as_posix(), "bytes": len(compressed), "sha256": sha(compressed), "uncompressed_sha256": sha(data)}


def write_inventory() -> dict[str, Any]:
    rows = []
    for path in sorted(RUN.rglob("*")):
        if not path.is_file() or path.name == "ARTIFACT-INVENTORY-V01.json":
            continue
        data = path.read_bytes()
        rows.append({"path": path.relative_to(RUN).as_posix(), "bytes": len(data), "sha256": sha(data)})
    inventory = {"schema_version": "OMEGA-BOOK-V02-ARTIFACT-INVENTORY-v1", "attempt": "15A-v02-a003", "files": rows}
    path = RUN / "ARTIFACT-INVENTORY-V01.json"
    path.write_text(json.dumps(inventory, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {"path": path.relative_to(RUN).as_posix(), "bytes": path.stat().st_size, "sha256": sha(path.read_bytes()), "listed_files": len(rows)}


def main() -> None:
    start_cpu, start_wall, started = time.process_time(), time.perf_counter(), now_utc()
    try:
        copy_frozen_inputs()
        with gzip.open(SOURCE_RUN / MANIFEST_NAME, "rt", encoding="utf-8") as f:
            acquired = json.load(f)
        validate_source_bindings(acquired)
        items = read_acquired_items(acquired)
        lineage: dict[str, set[str]] = defaultdict(set)
        for item in items:
            lineage[item["split_group"]].add(item["split"])
        crossed = [{"split_group": k, "splits": sorted(v)} for k, v in sorted(lineage.items()) if len(v) != 1]
        if crossed:
            raise RuntimeError(f"lineage family crosses splits: {crossed}")
        manifest_ref = write_manifest(acquired, items)
        lexical = build_lexical(items)
        builder = load_builder()
        overlap = builder.exact_overlap(items)
        duplicates: dict[str, list[str]] = defaultdict(list)
        for item in items:
            duplicates[item["text_sha256"]].append(item["item_id"])
        duplicate_groups = [v for v in duplicates.values() if len(v) > 1]
        status = "HOLD_OVERLAP_REVIEW_REQUIRED" if overlap["unique_cross_split_8grams"] or duplicate_groups else "PASS_15A_V02_PRESEAL"
        receipt = {"campaign": "OMEGA-BOOK-V02", "attempt": "15A-v02-a003", "created_at_utc": started, "derived_from_acquisition_attempt": "15A-v02-a002", "status": status, "scientific_qualification": "HOLD", "item_count": len(items), "split_counts": {s: sum(x["split"] == s for x in items) for s in ("dev", "confirm")}, "register_counts": {r: {s: sum(x["register"] == r and x["split"] == s for x in items) for s in ("dev", "confirm")} for r in sorted({x["register"] for x in items})}, "lineage_cross_split_groups": crossed, "duplicate_document_groups": duplicate_groups, "manifest": manifest_ref, "lexical_image": lexical, "overlap": overlap, "resource": {"cpu_seconds": round(time.process_time() - start_cpu, 6), "wall_seconds": round(time.perf_counter() - start_wall, 6), "cpu_cap_seconds": 144.0, "historical_attempt_cpu_seconds": {"15A-v02-a001": 2.234375, "15A-v02-a002": 2.921875}, "peak_rss_cap_bytes": 2 * 1024 * 1024 * 1024, "minimum_free_ram_cap_bytes": 4 * 1024 * 1024 * 1024}, "script_sha256": sha(Path(__file__).read_bytes())}
        result_path = RUN / "results" / "15A-V02-PRESEAL-RECEIPT-V01.json"
        result_path.parent.mkdir(parents=True, exist_ok=True)
        result_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        if receipt["resource"]["cpu_seconds"] + 2.234375 + 2.921875 > 144.0:
            raise RuntimeError("cumulative 15A-v02 CPU cap exceeded")
        inventory = write_inventory()
        print(json.dumps({"status": status, "items": len(items), "cpu_seconds_this_attempt": receipt["resource"]["cpu_seconds"], "cpu_seconds_cumulative": receipt["resource"]["cpu_seconds"] + 5.15625, "lexical_bytes": lexical["output"]["bytes_on_disk"], "cross_split_8grams": overlap["unique_cross_split_8grams"], "duplicate_groups": len(duplicate_groups), "inventory": inventory, "run": str(RUN)}, indent=2))
    except Exception as exc:
        failure = {"attempt": "15A-v02-a003", "status": "FAILED_OR_PARTIAL", "error_type": type(exc).__name__, "error": str(exc), "elapsed_cpu_seconds": round(time.process_time() - start_cpu, 6), "elapsed_wall_seconds": round(time.perf_counter() - start_wall, 6), "time_utc": now_utc()}
        RUN.mkdir(exist_ok=True)
        (RUN / "BUILD-FAILURE-RECEIPT-V01.json").write_text(json.dumps(failure, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        raise


if __name__ == "__main__":
    main()

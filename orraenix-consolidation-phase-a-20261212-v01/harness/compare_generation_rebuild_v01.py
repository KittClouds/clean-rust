import hashlib
import json
import struct
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(r"D:\orraenix-consolidation-phase-a-20261212-v01")
RECEIPTS = ROOT / "receipts"
CASE_A = "one-span-corrected-01"
CASE_B = "one-span-same-input-rebuild-01"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def graph_dynamic_field_only(path_a, path_b):
    size_a, size_b = path_a.stat().st_size, path_b.stat().st_size
    if size_a != size_b or size_a < 68:
        return {"pass": False, "reason": "file sizes differ or header too short"}
    first, last, payload_diffs = [], [], 0
    with path_a.open("rb") as a, path_b.open("rb") as b:
        header_a, header_b = a.read(52), b.read(52)
        if header_a[:20] != header_b[:20]:
            return {"pass": False, "reason": "versioned binary framing differs"}
        magic, version = header_a[:8].hex(), struct.unpack("<I", header_a[8:12])[0]
        payload_len = struct.unpack("<Q", header_a[12:20])[0]
        if payload_len != size_a - 52:
            return {"pass": False, "reason": "payload length does not match file size"}
        offset = 52
        while True:
            ca, cb = a.read(1024 * 1024), b.read(1024 * 1024)
            if not ca:
                break
            if ca != cb:
                for idx, (x, y) in enumerate(zip(ca, cb)):
                    if x != y:
                        absolute = offset + idx
                        payload_diffs += 1
                        if len(first) < 16:
                            first.append(absolute)
                        last.append(absolute)
                        if len(last) > 16:
                            last.pop(0)
            offset += len(ca)
        a.seek(size_a - 16)
        b.seek(size_b - 16)
        build_a, memory_a = a.read(8), a.read(8)
        build_b, memory_b = b.read(8), b.read(8)
        a.seek(52)
        b.seek(52)
        prefix_equal = True
        remain = payload_len - 16
        while remain:
            n = min(1024 * 1024, remain)
            if a.read(n) != b.read(n):
                prefix_equal = False
                break
            remain -= n
    return {
        "pass": prefix_equal and memory_a == memory_b and build_a != build_b,
        "magic_hex": magic,
        "version": version,
        "payload_bytes": payload_len,
        "payload_prefix_before_build_nanos_equal": prefix_equal,
        "build_nanos_field_differs": build_a != build_b,
        "estimated_memory_field_equal": memory_a == memory_b,
        "payload_differing_byte_count": payload_diffs,
        "first_payload_differences": first,
        "last_payload_differences": last,
        "expected_build_nanos_offset": size_a - 16,
        "blake3_header_digest_differs": header_a[20:52] != header_b[20:52],
    }


build_a = read_json(RECEIPTS / f"PUB-V02-phase-a-one-span-corrected-01.json")
build_b = read_json(RECEIPTS / f"PUB-V02-phase-a-one-span-same-input-rebuild-01.json")
query_a = read_json(RECEIPTS / f"GENERATION-QUERY-{CASE_A}.json")
query_b = read_json(RECEIPTS / f"GENERATION-QUERY-{CASE_B}.json")
case_a = ROOT / "publication" / CASE_A / "LocalAppData/KammiHybridRuntime/fob01-operational/generations" / build_a["requested_generation"]
case_b = ROOT / "publication" / CASE_B / "LocalAppData/KammiHybridRuntime/fob01-operational/generations" / build_b["requested_generation"]
files_a = {item["name"]: item for item in build_a["generation"]["files"]}
files_b = {item["name"]: item for item in build_b["generation"]["files"]}
same_files = sorted(name for name in set(files_a) & set(files_b) if files_a[name]["sha256"] == files_b[name]["sha256"])
different_files = sorted(name for name in set(files_a) | set(files_b) if name not in files_a or name not in files_b or files_a.get(name, {}).get("sha256") != files_b.get(name, {}).get("sha256"))
graph = graph_dynamic_field_only(case_a / "wild02_graph.phxw2", case_b / "wild02_graph.phxw2")
hits_equal = query_a.get("result", {}).get("hits") == query_b.get("result", {}).get("hits")
stable_names = [name for name in files_a if name not in ("manifest.json", "wild02_graph.phxw2")]
stable_files_exact = all(files_a.get(name, {}).get("sha256") == files_b.get(name, {}).get("sha256") for name in stable_names)
qualification = (
    build_a.get("qualification") == "PASS" and build_b.get("qualification") == "PASS"
    and build_a["generation"]["corpus_snapshot_sha256"] == build_b["generation"]["corpus_snapshot_sha256"]
    and build_a["population"]["observed_new_span_delta"] == build_b["population"]["observed_new_span_delta"] == 1
    and stable_files_exact and graph["pass"] and hits_equal
    and query_a.get("synthetic_fixture", {}).get("returned") is True
    and query_b.get("synthetic_fixture", {}).get("returned") is True
    and query_a.get("result", {}).get("actual_backend_used") == query_b.get("result", {}).get("actual_backend_used")
    and query_a.get("result", {}).get("fallback_used") is False
    and query_b.get("result", {}).get("fallback_used") is False
)
receipt = {
    "schema": "orraenix-consolidation/generation-rebuild-parity-v1",
    "captured_utc": datetime.now(timezone.utc).isoformat(),
    "status": "PASS" if qualification else "PARTIAL",
    "case_a": CASE_A,
    "case_b": CASE_B,
    "binding": {"same_corpus_snapshot_sha256": build_a["generation"]["corpus_snapshot_sha256"] == build_b["generation"]["corpus_snapshot_sha256"],
                "span_delta_a": build_a["population"]["observed_new_span_delta"],
                "span_delta_b": build_b["population"]["observed_new_span_delta"],
                "base_generation_a": build_a["population"]["base_generation"],
                "base_generation_b": build_b["population"]["base_generation"]},
    "artifact_comparison": {"exact_files": same_files, "different_files": different_files,
                            "all_non_manifest_non_graph_files_exact": stable_files_exact,
                            "wild02_dynamic_field_analysis": graph},
    "query_comparison": {"status_a": query_a.get("status"), "status_b": query_b.get("status"),
                         "backend_a": query_a.get("result", {}).get("actual_backend_used"),
                         "backend_b": query_b.get("result", {}).get("actual_backend_used"),
                         "synthetic_hit_a": query_a.get("synthetic_fixture", {}).get("returned"),
                         "synthetic_hit_b": query_b.get("synthetic_fixture", {}).get("returned"),
                         "ordered_score_bit_results_exact": hits_equal},
    "interpretation": "Both generations were built from the same pinned base vectors and identical source catalog. This verifies deterministic full derived-index rebuilding with one new embedding; it does not replace the interrupted no-reuse full-population inference comparison.",
}
out = RECEIPTS / "GENERATION-REBUILD-PARITY-V01.json"
out.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps({"receipt": str(out), "status": receipt["status"],
                  "exact_artifacts": len(same_files), "different_artifacts": different_files,
                  "wild02_dynamic_field_only": graph["pass"], "exact_query_results": hits_equal}, indent=2))

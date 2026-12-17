"""Commission 13 C13-00 (attempt a065): Intake, Custody, Pre-Gate A Check & Pre-Gate B Corpus Seal."""

from __future__ import annotations

import ast
import hashlib
import json
import sys
import sysconfig
import time
import tokenize
import tracemalloc
import warnings
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import AGENT_PROFILE, StdioMcpClient, WORKBENCH_EXE, WORKBENCH_PY, sha256_file
from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes

warnings.simplefilter("ignore")


def seal_corpus_manifest(out_path: Path) -> Dict[str, Any]:
    """Seal Python stdlib docstrings + verified 1917 public-domain sample; emit honest Pre-Gate B status."""
    stdlib_root = Path(sysconfig.get_path("stdlib"))
    exclude_parts = {"test", "tests", "site-packages", "dist-packages", "ensurepip", "idle_test"}
    stdlib_files: List[Dict[str, Any]] = []
    tot_docs = 0
    for p in sorted(stdlib_root.rglob("*.py")):
        rel = p.relative_to(stdlib_root)
        if exclude_parts & set(rel.parts):
            continue
        try:
            with tokenize.open(p) as f:
                code = f.read()
            tree = ast.parse(code)
            texts = [
                ast.get_docstring(n)
                for n in ast.walk(tree)
                if isinstance(n, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))
            ]
            texts = [s for s in texts if s]
        except Exception:
            continue
        if texts:
            sz, sh = sha256_file(p)
            stdlib_files.append({
                "relpath": str(rel).replace("\\", "/"),
                "bytes": sz,
                "sha256": sh,
                "doc_count": len(texts),
                "split": "train" if (len(stdlib_files) % 5 != 4) else "held_out",
            })
            tot_docs += len(texts)

    jub_path = Path(r"D:\Book of Jubilees - en - The Book of Jubilees, trans. R. H. Charles. London [1917].txt")
    jub_entry: Dict[str, Any] = {"present": jub_path.exists()}
    if jub_path.exists():
        jsz, jsha = sha256_file(jub_path)
        jub_entry.update({
            "path": str(jub_path),
            "bytes": jsz,
            "sha256": jsha,
            "rights": "Public domain (1917 R. H. Charles translation)",
            "split_policy": "First 80% lines = train; final 20% lines = held_out",
        })

    gutenberg_science_dir = Path(r"D:\gutenberg_public_domain")
    manifest = {
        "schema_version": "C13-CORPUS-MANIFEST-v1",
        "pregate_b_literature_status": "PREGATE_B_LITERATURE_UNSTAGED",
        "pregate_b_note": (
            "Full Project Gutenberg + Aesop + historical physical-science literature pack is NOT yet staged locally. "
            "Per C13 Owner GO Pre-Gate B stop rule: emit PREGATE_B_LITERATURE_UNSTAGED, execute lexical/voice tracks "
            "strictly on verified PSF-2.0 Python 3.13.15 stdlib docstrings + verified 1917 public-domain text "
            "(Book of Jubilees) + controlled synthetic Doppelganger worlds, and EXCLUDE all copyrighted texts in D:\\1Download."
        ),
        "excluded_paths": [r"D:\1Download (copyrighted modern novels strictly excluded)"],
        "partition_a_stdlib_docstrings": {
            "license": "PSF-2.0",
            "python_version": sys.version.split()[0],
            "file_count": len(stdlib_files),
            "total_docstrings": tot_docs,
            "train_files": sum(1 for r in stdlib_files if r["split"] == "train"),
            "held_out_files": sum(1 for r in stdlib_files if r["split"] == "held_out"),
            "files": stdlib_files,
        },
        "partition_b_public_domain_single_book": jub_entry,
        "partition_b_broader_gutenberg_science_staged": gutenberg_science_dir.exists(),
    }
    out_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return {
        "manifest_bytes": out_path.stat().st_size,
        "manifest_sha256": sha256_file(out_path)[1],
        "stdlib_files": len(stdlib_files),
        "stdlib_docstrings": tot_docs,
        "jubilees_present": jub_entry["present"],
        "pregate_b_status": manifest["pregate_b_literature_status"],
    }


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Verify all 5 Ch. XXVI NB revisions + C13 Owner GO record, C12 a056..a064 verified, a065..a073 free
    nb_targets = {
        "looking-glass-c01-c13-owner-go-first-contact-v01": "r-orraenix-680d49928d33e3934ba7b20cfd559cd3ba5a1b63d1995d597cd413a6ea5c2145",
        "looking-glass-c01-ch26-pylara-long-night-verdict-v01": "r-orraenix-6a7cef414dcc87217139defdf5e1fe4dd28061a81d062a11595cb0336dcdc76c",
        "looking-glass-c01-ch26-luz-witness-alphabet-v01": "r-orraenix-fecaeaf916b75c007fde8e246913c35d6ed693fee7609a0b0e9bfb1eebc1f068",
        "looking-glass-c01-ch26-pylara-price-of-tomorrow-v01": "r-orraenix-8a5a0ac2e722ca4b226cbcef1dd26bb0b177fd46ddb86c14e619caa715dbae63",
        "looking-glass-c01-ch26-pylara-pyrlar-bifocal-spec-v01": "r-orraenix-25379d10956eb7b5247aced3c6d0d19bac2857a49aa64e323c7c6c261f6a187b",
        "looking-glass-c01-ch26-luz-precursor-voice-v01": "r-orraenix-8d2bda9be524b10037d4e10e7ffef284ff8d565ae5e92ccf9fb9486af9a7eab2",
    }
    c12_receipts = sorted((ROOT / "manifests").glob("workbench_registration_receipt_a05[6-9]*.json")) + sorted(
        (ROOT / "manifests").glob("workbench_registration_receipt_a06[0-4]*.json")
    )
    c12_ok = (len(c12_receipts) == 9) and all(
        (json.loads(rp.read_text(encoding="utf-8")).get("workbench_status") == "VERIFIED")
        and bool(json.loads(rp.read_text(encoding="utf-8")).get("library_register", {}).get("data", {}).get("verified", False))
        for rp in c12_receipts
    )

    c13_slots = [
        ("a065", "c13-00-intake"),
        ("a066", "c13-01-anamnesis"),
        ("a067", "c13-02-price-of-tomorrow"),
        ("a068", "c13-03-shared-fault-compass"),
        ("a069", "c13-04-pyrlars-throne"),
        ("a070", "c13-05-semaphora-real-corpus"),
        ("a071", "c13-06-bifocal-echo"),
        ("a072", "c13-07-goal-shift-long-night"),
        ("a073", "c13-08-audit-profiler"),
    ]

    client = StdioMcpClient([sys.executable, "-I", "-B", str(WORKBENCH_PY), str(WORKBENCH_EXE), str(AGENT_PROFILE)])
    resolved_nb: Dict[str, Any] = {}
    free_slots: Dict[str, bool] = {}
    try:
        client.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "maeris-c13", "version": "1.0"}})
        client.notify("notifications/initialized")
        for lid, expected_rev in nb_targets.items():
            cur = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": lid})
            cd = cur["data"]
            rev_id = cd["current_revision_id"]
            plen = int(cd["payload_length"])
            pdig = cd["payload_digest"]
            rd = client.call_tool(
                "orraenix_source_read",
                {"domain": "notebook", "reference": {"key": {"domain_id": "notebook", "local_id": lid}, "revision_id": rev_id}, "offset": 0, "length": plen},
            )
            txt = rd.get("data", {}).get("data", "")
            sha_rb = hashlib.sha256(txt.encode("utf-8")).hexdigest()
            resolved_nb[lid] = {
                "available": True,
                "pinned_match": rev_id == expected_rev,
                "revision_id": rev_id,
                "payload_length": plen,
                "digest_match": sha_rb == pdig,
            }
        for att, slug in c13_slots:
            chk = client.call_tool("orraenix_record_current", {"domain": "notebook", "local_id": f"research-run-lg-c01-{slug}-{att}"})
            free_slots[att] = bool(chk.get("isError"))
    finally:
        client.close()

    # 2. Verify all 17 frozen digests + pin v2, v3, v4
    c12_dig = json.loads((ROOT / "manifests" / "commission12" / "C12-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    cur_17 = {rel: {"bytes": s, "sha256": h} for rel in c12_dig["frozen_17_before_c12"] for s, h in [sha256_file(ROOT / rel)]}
    frozen17_ok = cur_17 == c12_dig["frozen_17_before_c12"]

    v2_sz, v2_sha = sha256_file(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")
    v2_ok = (v2_sz == c12_dig["vesper_lg_v2_pinned"]["bytes"]) and (v2_sha == c12_dig["vesper_lg_v2_pinned"]["sha256"])

    v3_cur = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v3_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    }
    v3_ok = v3_cur == c12_dig["vesper_lg_v3_pinned"]

    v4_pinned = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v4_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    }

    # 3. Verify PreGate-A zip checksums intact
    pg_dir = ROOT / "immutable_originals" / "ch26_luz_pregate_a"
    sums_ok = 0
    for line in (pg_dir / "SHA256SUMS").read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        exp, fn = line.split()
        if hashlib.sha256((pg_dir / fn).read_bytes()).hexdigest() == exp:
            sums_ok += 1

    # 4. Seal Pre-Gate B Corpus Manifest
    c13_man = ROOT / "manifests" / "commission13"
    c13_man.mkdir(parents=True, exist_ok=True)
    c13_res = ROOT / "results" / "commission13"
    c13_res.mkdir(parents=True, exist_ok=True)

    corpus_summary = seal_corpus_manifest(c13_res / "C13-CORPUS-MANIFEST.json")

    c12_ledger = json.loads((ROOT / "results" / "commission12" / "C12-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    starting_cumul = float(c12_ledger["cumulative_lg_c01_core_hours"])
    starting_reserve = round(4.0 - starting_cumul, 6)

    (c13_man / "C13-FROZEN-DIGESTS.json").write_text(
        json.dumps(
            {
                "frozen_17_before_c13": cur_17,
                "frozen_17_unchanged": frozen17_ok,
                "vesper_lg_v2_unchanged": v2_ok,
                "vesper_lg_v3_unchanged": v3_ok,
                "vesper_lg_v4_pinned": v4_pinned,
                "pregate_a_sha256sums_verified": sums_ok,
                "inherited_c12_receipts_all_verified": c12_ok,
                "inherited_ch26_notebook_revisions": resolved_nb,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    (c13_man / "C13-PRE-REGISTRATION.json").write_text(
        json.dumps(
            {
                "campaign": "LG-C01",
                "commission": "Commission 13 · First Contact",
                "candidate": "VESPER-LG-v5-contact",
                "starting_cumulative_core_hours": starting_cumul,
                "starting_remaining_reserve": starting_reserve,
                "commission_13_cap_core_hours": 0.350,
                "governed_core_ceiling_bytes": 65536,
                "lexical_store_ceiling_bytes": 8 * 1024 * 1024,
                "allocated_attempts": dict(c13_slots),
                "slots_free_before_execution": free_slots,
                "seed_bases": {
                    "C13-01": 26100,
                    "C13-02": 26200,
                    "C13-03": 26300,
                    "C13-04": 26400,
                    "C13-05": 26500,
                    "C13-06": 26600,
                    "C13-07": 26700,
                    "C13-08": 26800,
                },
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    all_nb_ok = all(v["pinned_match"] and v["digest_match"] for v in resolved_nb.values())
    gate_ok = all_nb_ok and c12_ok and frozen17_ok and v2_ok and v3_ok and (sums_ok == 25) and all(free_slots.values()) and (avail_gib >= 4.0)

    receipt = {
        "attempt": "a065",
        "track": "Commission-13 C13-00: Intake, Custody & Pre-Gate B Corpus Seal",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "notebook_revisions_all_ok": all_nb_ok,
        "c12_9_receipts_verified": c12_ok,
        "frozen_17_unchanged": frozen17_ok,
        "v2_v3_unchanged": v2_ok and v3_ok,
        "pregate_a_checksums": sums_ok,
        "corpus_seal_summary": corpus_summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.015,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_00_intake_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C13-00 {receipt['status']} | NB={all_nb_ok} | C12_9={c12_ok} | F17/V2/V3={frozen17_ok}/{v2_ok}/{v3_ok} | "
        f"PG-A={sums_ok}/25 | Stdlib={corpus_summary['stdlib_files']}files/{corpus_summary['stdlib_docstrings']}docs | "
        f"PreGateB={corpus_summary['pregate_b_status']} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()

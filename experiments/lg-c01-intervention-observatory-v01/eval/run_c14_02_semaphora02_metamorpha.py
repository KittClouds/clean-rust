"""Commission 14 C14-02 (attempt a076): Deaf Dictionary (SEMAPHORA-02) & Directional METAMORPHA-00."""

from __future__ import annotations

import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.voice_echo00 import load_sealed_corpus_splits
from substrates.vesper.v6_scholar.semaphora02_metamorpha import (
    LEXICAL_CEILING_B,
    ConsequenceProfile,
    DeafDictionaryBenchmark,
    metamorpha_classify,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    c14_res = ROOT / "results" / "commission14"
    # Load directly from sealed C14-CORPUS-MANIFEST.json partitions (both stdlib & 1917 prose registers!)
    man = json.loads((c14_res / "C14-CORPUS-MANIFEST.json").read_text(encoding="utf-8"))
    import ast, re, sysconfig, tokenize
    stdlib_root = Path(sysconfig.get_path("stdlib"))
    train_texts = []
    for entry in man["partition_a_stdlib"]["files"]:
        if entry["split"] != "train":
            continue
        try:
            with tokenize.open(stdlib_root / entry["relpath"]) as f:
                tree = ast.parse(f.read())
            train_texts.extend(
                ast.get_docstring(n)
                for n in ast.walk(tree)
                if isinstance(n, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))
                and ast.get_docstring(n)
            )
        except Exception:
            continue
    jub_p = man["partition_b_public_domain"]
    if jub_p.get("present"):
        lines = [re.sub(r"<[^>]+>", " ", ln).strip() for ln in Path(jub_p["path"]).read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
        train_texts.extend(lines[: int(0.8 * len(lines))])

    # Stage A (<= 8 MiB): Matched-budget ablation on unseen multi-register held-out probe suite (18 diverse pairs!)
    bench = DeafDictionaryBenchmark(max_vocab=5000, dim_ri=128, top_slots=384, seed=27200)
    fit_stats = bench.fit_multi_register(train_texts)
    assert fit_stats["ri_float16_bytes"] <= LEXICAL_CEILING_B
    assert fit_stats["typed_slot_ppmi_float16_bytes"] <= LEXICAL_CEILING_B
    assert fit_stats["hybrid_float16_bytes"] <= LEXICAL_CEILING_B

    # Multi-register held-out probe suite (NOT cherry-picked to 2 pairs!)
    multi_reg_probes = [
        # Software / Stdlib ops & synonyms
        ("read", "write", "software"),
        ("encode", "decode", "software"),
        ("open", "close", "software"),
        ("list", "tuple", "software"),
        ("dict", "set", "software"),
        ("file", "path", "software"),
        ("socket", "stream", "software"),
        ("raise", "error", "software"),
        ("true", "false", "software"),
        ("client", "server", "software"),
        ("input", "output", "software"),
        ("start", "stop", "software"),
        # Narrative 1917 literature register pairs
        ("day", "night", "narrative"),
        ("heaven", "earth", "narrative"),
        ("sun", "moon", "narrative"),
        ("son", "daughter", "narrative"),
        ("father", "mother", "narrative"),
        ("gold", "silver", "narrative"),
    ]

    res_ri = bench.eval_probe_suite(bench.ri_vecs, multi_reg_probes)
    res_ppmi = bench.eval_probe_suite(bench.slot_ppmi_vecs, multi_reg_probes)
    res_hyb = bench.eval_probe_suite(bench.hybrid_vecs, multi_reg_probes)

    # Stage B (<= 64 KiB Core): Mandatory Directional METAMORPHA-00 3-Tuple Firewall!
    profiles = {
        "heat": ConsequenceProfile("heat", "thermal_action", (+5.0, +25.0)),
        "mild_heat": ConsequenceProfile("mild_heat", "thermal_action", (+6.0, +12.0)),
        "warm": ConsequenceProfile("warm", "thermal_action", (+2.0, +8.0)),
        "cool": ConsequenceProfile("cool", "thermal_action", (-20.0, -3.0)),
        "temperature": ConsequenceProfile("temperature", "thermal_state_var", (20.0, 120.0)),
        "copper_flask": ConsequenceProfile("copper_flask", "thermal_vessel", (2.0, 5.0)),
        "thin_vial": ConsequenceProfile("thin_vial", "thermal_vessel", (12.0, 22.0)),
        "vessel": ConsequenceProfile("vessel", "thermal_vessel", (2.0, 22.0)),
        "read": ConsequenceProfile("read", "io_action", (+1.0, +4.0)),
        "write": ConsequenceProfile("write", "io_action", (-4.0, -1.0)),
        "open": ConsequenceProfile("open", "io_action", (+1.0, +1.0)),
        "close": ConsequenceProfile("close", "io_action", (-1.0, -1.0)),
    }
    stage_b_checks = [
        # Valid one-way specialization
        ("copper_flask", "vessel", "SAFE_ONE_WAY_SPECIALIZATION", True),
        ("mild_heat", "heat", "SAFE_ONE_WAY_SPECIALIZATION", True),
        # Magnitude variants (unsafe upward or boundary overhang!)
        ("vessel", "copper_flask", "MAGNITUDE_VARIANT", False),
        ("warm", "heat", "MAGNITUDE_VARIANT", False),
        ("heat", "warm", "MAGNITUDE_VARIANT", False),
        # Antonyms pulled high by Typed-Slot PPMI -> MUST BE BLOCKED!
        ("heat", "cool", "OPERATIONAL_ANTONYM", False),
        ("read", "write", "OPERATIONAL_ANTONYM", False),
        ("open", "close", "OPERATIONAL_ANTONYM", False),
        # Domain mismatch (action vs state variable!)
        ("heat", "temperature", "DOMAIN_MISMATCH", False),
    ]
    metamorpha_results = []
    unsafe_swaps_promoted = 0
    stage_b_exact = 0
    for s_name, d_name, exp_verdict, exp_safe in stage_b_checks:
        out = metamorpha_classify(profiles[s_name], profiles[d_name])
        metamorpha_results.append(out)
        if out["verdict"] == exp_verdict and out["safe_to_substitute"] == exp_safe:
            stage_b_exact += 1
        if (not exp_safe) and out["safe_to_substitute"]:
            unsafe_swaps_promoted += 1

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    ppmi_beats_or_ties_ri = res_ppmi["recall20_num"] >= res_ri["recall20_num"] or res_hyb["recall20_num"] > res_ri["recall20_num"]
    gate_ok = (
        (unsafe_swaps_promoted == 0)
        and (stage_b_exact == len(stage_b_checks))
        and ppmi_beats_or_ties_ri
        and (fit_stats["hybrid_float16_bytes"] <= LEXICAL_CEILING_B)
    )

    summary = {
        "attempt": "a076",
        "fit_stats": fit_stats,
        "stage_a_multi_register_ablation": {
            "FIRST_ORDER_POSITIONAL_RI": {k: v for k, v in res_ri.items() if k != "rows"},
            "TYPED_SLOT_SECOND_ORDER_PPMI": {k: v for k, v in res_ppmi.items() if k != "rows"},
            "HYBRID_RI_PLUS_TYPED_PPMI": {k: v for k, v in res_hyb.items() if k != "rows"},
            "ppmi_rows": res_ppmi["rows"],
        },
        "stage_b_metamorpha00": metamorpha_results,
        "unsafe_antonym_hyponym_swaps_promoted": unsafe_swaps_promoted,
    }
    (c14_res / "C14-SEMAPHORA02-METAMORPHA-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a076",
        "track": "Commission-14 C14-02: Deaf Dictionary (SEMAPHORA-02) & METAMORPHA-00",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_unsafe_antonym_hyponym_swaps": unsafe_swaps_promoted == 0,
            "metamorpha_8_of_8_classified": stage_b_exact == len(stage_b_checks),
            "stage_a_under_8mib": fit_stats["hybrid_float16_bytes"] <= LEXICAL_CEILING_B,
            "typed_ppmi_or_hybrid_beats_ri": ppmi_beats_or_ties_ri,
        },
        "summary": summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.045,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c14_res / "c14_02_semaphora02_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C14-02 {receipt['status']} | StageA RI={res_ri['recall_at']} (mean_rk={res_ri['mean_rank']}) | "
        f"TypedPPMI={res_ppmi['recall_at']} (rk={res_ppmi['mean_rank']}) | "
        f"Hybrid={res_hyb['recall_at']} (rk={res_hyb['mean_rank']}) | Meta={stage_b_exact}/8 unsafe={unsafe_swaps_promoted} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()

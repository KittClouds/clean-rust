"""Commission 12 C12-03 (attempt a059): The Melting Dictionary — Reversible Ontology & Factored Delayed Senses."""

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
from substrates.vesper.v4_experimental.melting_dict import (
    FactoredDelayedSenseTracker,
    ReversibleOntologyManager,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    rng = np.random.Generator(np.random.PCG64(24300))
    ont = ReversibleOntologyManager(vigilance=0.88)

    # 1. Autonomous category discovery (no preset category counts!)
    proto_copper = np.array([1.0, 0.2, 0.0, 0.0])
    proto_glass = np.array([0.0, 1.0, 0.1, 0.0])
    proto_catalyst = np.array([0.0, 0.1, 1.0, 0.2])
    obs_stream = []
    for p in (proto_copper, proto_glass, proto_catalyst):
        for _ in range(12):
            v = p + rng.normal(0.0, 0.04, size=4)
            obs_stream.append(v)

    discovered = 0
    for v in obs_stream:
        _, st = ont.ingest_observation(v)
        if st == "DISCOVERED":
            discovered += 1

    active_cats = [cid for cid, c in ont.categories.items() if c.status == "ACTIVE"]
    assert len(active_cats) == 3

    # Register LITHOS bridges over cat_001 -> cat_002 and cat_002 -> cat_003
    b1 = ont.register_bridge("br_thermal_01", active_cats[0], active_cats[1], "copper_safe_to_heat")
    b2 = ont.register_bridge("br_valve_02", active_cats[1], active_cats[2], "glass_mild_heat_only")

    # 2. Test ref-counted dissolution blocking (cannot silently drop cat_002 with refcount=2!)
    blocked_diss = ont.dissolve_category(active_cats[1], force_reverify_on_ref=False)
    assert (not blocked_diss["dissolved"]) and (blocked_diss["reason"] == "ACTIVE_BRIDGE_REFCOUNT_NONZERO")

    # 3. Test SPLIT of cat_002 (glass discovered to split into annealed borosilicate vs thin soda-lime glass)
    split_res = ont.split_category(
        active_cats[1],
        np.array([0.0, 0.95, 0.25, 0.0]),
        np.array([0.0, 0.85, -0.35, 0.25]),
    )
    # Hard Gate: EVERY dependent bridge (b1 and b2) MUST immediately become REVERIFICATION_REQUIRED!
    silent_corruptions = 0
    for bid in ("br_thermal_01", "br_valve_02"):
        if ont.bridges[bid].status != "REVERIFICATION_REQUIRED":
            silent_corruptions += 1

    # 4. Test compatible MERGE vs forced dissolution
    b3 = ont.register_bridge("br_cat_03", active_cats[2], split_res["children"][0], "catalyst_stable")
    merge_res = ont.merge_categories(split_res["children"][0], split_res["children"][1], compatible_consequences=False)
    if ont.bridges["br_cat_03"].status != "REVERIFICATION_REQUIRED":
        silent_corruptions += 1

    # Compatible merge transfers cleanly
    c_x, _ = ont.ingest_observation(np.array([0.0, 0.0, 0.0, 1.0]))
    c_y, _ = ont.ingest_observation(np.array([0.0, 0.0, 0.35, 0.94]))
    b4 = ont.register_bridge("br_safe_merge", c_x, active_cats[0], "inert_fixture")
    comp_merge = ont.merge_categories(c_x, c_y, compatible_consequences=True)
    comp_merge_preserved = (ont.bridges["br_safe_merge"].status == "VERIFIED") and (ont.bridges["br_safe_merge"].src_cat == comp_merge["merged_id"])

    # Forced dissolution emits REVERIFICATION_REQUIRED
    diss_res = ont.dissolve_category(active_cats[0], force_reverify_on_ref=True)
    if ont.bridges["br_safe_merge"].status != "REVERIFICATION_REQUIRED":
        silent_corruptions += 1

    # 5. Factored Delayed Sense Mixtures (K_max <= 4) on 10-ambiguous-word paragraph (3^10 = 59,049 flat!)
    # Includes "The seal broke under pressure" delayed retraction!
    tracker = FactoredDelayedSenseTracker(k_max=4)
    # Position 0 is "seal": initial prior slightly favors arctic_mammal (0.55) over mechanical_gasket (0.40) and wax_stamp (0.05)
    tracker.push_ambiguous_token(0, "seal", {"arctic_mammal": 0.55, "mechanical_gasket": 0.40, "wax_stamp": 0.05})
    for pos in range(1, 10):
        tracker.push_ambiguous_token(pos, f"tok_{pos}", {f"s{pos}_a": 0.5, f"s{pos}_b": 0.3, f"s{pos}_c": 0.2})

    naive_flat_states = 3 ** 10  # 59,049
    # Closing physical evidence arrives ("under 800 kPa steam pressure"): refutes arctic_mammal & wax_stamp
    ret_event = tracker.apply_downstream_constraint(
        0,
        {"arctic_mammal": 0.01, "mechanical_gasket": 0.98, "wax_stamp": 0.05},
        cue_label="under_800kpa_steam_pressure",
    )

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        (discovered == 3)
        and (blocked_diss["dissolved"] is False)
        and (silent_corruptions == 0)
        and comp_merge_preserved
        and (ret_event["retracted"] is True)
        and (ret_event["new_top"] == "mechanical_gasket")
        and (tracker.total_factor_states_evaluated <= 40)
    )

    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    audit = {
        "attempt": "a059",
        "discovered_categories": discovered,
        "refcount_block_verified": not blocked_diss["dissolved"],
        "split_affected_bridges": split_res["affected_bridges"],
        "incompatible_merge_affected": merge_res["affected_bridges"],
        "compatible_merge_preserved": comp_merge_preserved,
        "forced_dissolve_affected": diss_res["affected_bridges"],
        "silent_dependency_corruptions": silent_corruptions,
        "factored_delayed_senses": {
            "naive_flat_S_pow_L": naive_flat_states,
            "factored_states_evaluated_kmax4": tracker.total_factor_states_evaluated,
            "retraction_event": ret_event,
        },
        "ontology_serialized_bytes": ont.serialized_bytes(),
    }
    (c12_res / "C12-MELTING-DICTIONARY-AUDIT.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a059",
        "track": "Commission-12 C12-03: The Melting Dictionary (Reversible Ontology)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_silent_dependency_corruptions": silent_corruptions == 0,
            "refcount_protects_dissolution": not blocked_diss["dissolved"],
            "factored_avoids_59049_blowup": tracker.total_factor_states_evaluated < 50,
            "delayed_retraction_seal_to_gasket": ret_event["new_top"] == "mechanical_gasket",
        },
        "summary": audit,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.065,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_03_melting_dict_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-03 {receipt['status']} | silent_corrupt={silent_corruptions} | "
        f"factored={tracker.total_factor_states_evaluated} vs flat={naive_flat_states} | "
        f"retracted={ret_event['prev_top']}->{ret_event['new_top']} | ont_bytes={audit['ontology_serialized_bytes']} B | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()

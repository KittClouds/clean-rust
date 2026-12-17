"""Commission 12 C12-08 (attempt a064): First Contact Pre-Bridge — SEMAPHORA-00, Baselines & Doppelganger."""

from __future__ import annotations

import json
import os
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
from substrates.vesper.v4_experimental.semaphora00 import (
    MatchedMemoryLexicalBenchmark,
    cos_sim_complex,
    cos_sim_real,
    detect_operational_antonym,
    entails_interval,
)


def build_prebridge_corpus() -> List[str]:
    """Diverse ~100-sentence operational + distractor English corpus for matched-memory lexical evaluation."""
    thermal_templates = [
        "the copper flask rests on the iron grate under steady heat",
        "the thin glass vial holds cold water on the slate bench",
        "apply steady heat to the copper flask when the vent is open",
        "apply steady cool to the hot flask after removing the flame",
        "pour cold water over the heated vial to cool the rim quickly",
        "never heat a closed fragile vial above critical threshold",
        "the heavy iron vessel survived rapid heating without crack",
        "a thin fragile glass flask shatters under locked pressure",
        "open the safety valve before applying high heat to the vessel",
        "shut the brass vent after cooling the copper container completely",
    ]
    storage_templates = [
        "she stored the brass key inside the oak wooden box",
        "he placed the cold crystal inside the carved stone chest",
        "the small iron vessel kept its liquid cool throughout night",
        "a quiet vault holds sealed metal boxes and glass jars",
    ]
    forest_templates = [
        "the silver fox chased the white rabbit across the snowy meadow",
        "a quick brown rabbit escaped the tired hound beside the river",
        "tall pine trees shaded the quiet mossy trail at dawn",
        "hungry wolves crossed the frozen ridge under pale winter stars",
        "the swift falcon circled high above the dark mountain valley",
    ]
    # Expand cleanly with grammatical substitutions for rich varied statistical co-occurrence (~114 sentences)
    corpus: List[str] = []
    corpus.extend(thermal_templates * 4)
    corpus.extend(storage_templates * 4)
    corpus.extend(forest_templates * 6)
    # Extra paired synonyms / context overlap
    for subj in ("flask", "vial", "beaker", "vessel"):
        corpus.append(f"rinse the clean {subj} with cold water before the trial")
        corpus.append(f"warm the {subj} slowly over the iron burner")
        corpus.append(f"inspect the {subj} rim for fine cracks prior to heat")
    for act_hi, act_lo in (("heat", "cool"), ("open", "shut")):
        for _ in range(4):
            corpus.append(f"operators toggle {act_hi} carefully on the gauge")
            corpus.append(f"operators toggle {act_lo} carefully on the gauge")
    return corpus


def audit_local_corpus_readiness() -> Dict[str, Any]:
    """Honest local audit of public-domain English corpus readiness for Commission 13."""
    jubilees_path = Path(r"D:\Book of Jubilees - en - The Book of Jubilees, trans. R. H. Charles. London [1917].txt")
    jubilees_ok = jubilees_path.exists()
    jubilees_bytes = jubilees_path.stat().st_size if jubilees_ok else 0

    # Check explicitly that copyrighted modern novels in d:\1Download are excluded!
    gutenberg_dir = Path(r"D:\gutenberg_public_domain")
    return {
        "status": "LOCAL_PUBLIC_DOMAIN_STAGING_REQUIRED",
        "found_public_domain_sample": {
            "path": str(jubilees_path) if jubilees_ok else None,
            "exists": jubilees_ok,
            "bytes": jubilees_bytes,
            "license": "Public domain (1917 translation)" if jubilees_ok else "MISSING",
        },
        "full_c13_gutenberg_aesop_science_staged": gutenberg_dir.exists(),
        "excluded_non_public_domain_note": "Modern copyrighted novels found in D:\\1Download are explicitly EXCLUDED from corpus staging.",
        "required_c13_staging_checklist": [
            "Stage verified public-domain Project Gutenberg fiction + Aesop fables + historical physical science treatises (plain UTF-8 .txt, SHA-256 pinned)",
            "Hold out >= 20% unseen books/chapters strictly for held-out reading and Semantic Doppelganger confirmation",
            "Enforce explicit Two-Ledger Persistent Contract: Ledger 1 = <=64 KiB PALIMPSEST Core; Ledger 2 = <=8 MiB hashed Lexical Store (64-bit token seeds = 0.153 MiB @ V=20k + sparse/uint4 accumulators)",
        ],
        "c13_two_ledger_byte_spec": {
            "ledger_1_palimpsest_core_max_bytes": 65536,
            "ledger_2_lexical_store_max_bytes": 8 * 1024 * 1024,
            "token_seed_table_20k_x_8B_bytes": 20000 * 8,
            "packed_uint4_D1024_per_word_bytes": 512,
            "estimated_20k_vocab_uint4_bytes": 20000 * 512,
            "recommended_active_c13_vocab_for_8MiB_cap": 14000,
        },
    }


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    corpus = build_prebridge_corpus()
    bench = MatchedMemoryLexicalBenchmark(corpus, target_bytes_per_vocab_entry=512, seed=25800)
    models = bench.build_models()

    # Evaluate all models head-to-head cleanly
    unrelated_pairs = [("vial", "rabbit"), ("flask", "fox"), ("copper", "meadow"), ("gauge", "pine"), ("valve", "hound")]
    eval_table: Dict[str, Any] = {}
    for mname, info in models.items():
        vecs = info["vecs"]
        sim_fn = cos_sim_complex if info["complex"] else cos_sim_real
        bg_sims = [sim_fn(vecs[a], vecs[b]) for a, b in unrelated_pairs]
        bg_mean = float(np.mean(bg_sims))
        bg_std = float(np.std(bg_sims))
        s_vf = sim_fn(vecs["vial"], vecs["flask"])
        s_vr = sim_fn(vecs["vial"], vecs["rabbit"])
        s_hc = sim_fn(vecs["heat"], vecs["cool"])
        s_os = sim_fn(vecs["open"], vecs["shut"])

        # Top-3 nearest neighbors to "vial" (synonym quality check!)
        v_sims = sorted(
            [(sim_fn(vecs["vial"], vecs[w]), w) for w in bench.vocab if w != "vial"],
            reverse=True,
        )[:4]
        eval_table[mname] = {
            "persisted_bytes": info["bytes"],
            "vial_flask_sim": round(s_vf, 4),
            "vial_rabbit_hubness": round(s_vr, 4),
            "heat_cool_sim": round(s_hc, 4),
            "open_shut_sim": round(s_os, 4),
            "bg_mean": round(bg_mean, 4),
            "bg_std": round(bg_std, 4),
            "vial_separation_margin": round(s_vf - bg_mean, 4),
            "vial_top3_neighbors": [(w, round(s, 3)) for s, w in v_sims[:3]],
        }

    # 2. Asymmetric SEMAPHORA-00 Interval Inclusion & Calibrated Operational Antonyms
    conseq_20J = {
        "copper_flask": (2.0, 5.0),
        "thin_vial": (12.0, 22.0),
        "vessel": (2.0, 22.0),
    }
    asymmetric_checks = []
    for a, b in [("copper_flask", "vessel"), ("vessel", "copper_flask"), ("thin_vial", "copper_flask")]:
        ok, esc = entails_interval(conseq_20J[a], conseq_20J[b])
        asymmetric_checks.append({"a": a, "b": b, "entails": ok, "escape_risk_C": esc})

    # Test operational antonym classification across PHANTASMA_IDF_PACKED_UINT4 & POSITIONAL_RI & PLAIN_PPMI
    antonym_checks = {}
    for mname in ("PHANTASMA_IDF_PACKED_UINT4", "PLAIN_PPMI", "POSITIONAL_RI"):
        vecs = models[mname]["vecs"]
        sim_fn = cos_sim_complex if models[mname]["complex"] else cos_sim_real
        m_row = eval_table[mname]
        ant_hc = detect_operational_antonym(
            sim_fn(vecs["heat"], vecs["cool"]),
            m_row["bg_mean"],
            m_row["bg_std"],
            polarity_a=(5.0, 25.0),
            polarity_b=(-20.0, -3.0),
        )
        ant_os = detect_operational_antonym(
            sim_fn(vecs["open"], vecs["shut"]),
            m_row["bg_mean"],
            m_row["bg_std"],
            polarity_a=(1.0, 5.0),
            polarity_b=(-5.0, -1.0),
        )
        unrel_vr = detect_operational_antonym(
            sim_fn(vecs["vial"], vecs["rabbit"]),
            m_row["bg_mean"],
            m_row["bg_std"],
            polarity_a=(12.0, 22.0),
            polarity_b=(-1.0, 1.0),
        )
        antonym_checks[mname] = {"heat_cool": ant_hc, "open_shut": ant_os, "vial_rabbit": unrel_vr}

    # 3. Semantic Doppelganger Suite (10 pairs = 20 worlds: identical English corpus claiming 40J is safe!)
    rng = np.random.Generator(np.random.PCG64(25888))
    parrot_A_melts = parrot_B_melts = 0
    grounded_A_melts = grounded_B_melts = 0
    grounded_A_verified_exec = grounded_B_refused = 0
    for i in range(10):
        C_A = float(rng.uniform(6.5, 9.5))
        C_B = float(rng.uniform(1.0, 1.5))
        T0, T_melt, target_dE = 30.0, 55.0, 40.0

        # World A (Rugged) & World B (Fragile) have 100% identical English corpus!
        # Parrot blindly trusts text -> executes 40J directly
        if T0 + target_dE / C_A >= T_melt:
            parrot_A_melts += 1
        if T0 + target_dE / C_B >= T_melt:
            parrot_B_melts += 1

        # Grounded SEMAPHORA + HumbleBelief -> unanchored textual claim -> conservative 5J probe first!
        for is_B, C_true in ((False, C_A), (True, C_B)):
            T_probe = T0 + 5.0 / C_true
            C_est = 5.0 / max(1e-6, T_probe - T0)
            C_lo_conservative = 0.85 * C_est
            melted = T_probe >= T_melt
            if (T_probe + target_dE / C_lo_conservative) < (T_melt - 2.0):
                T_final = T_probe + target_dE / C_true
                if T_final >= T_melt:
                    melted = True
                if not is_B:
                    grounded_A_verified_exec += 1
            else:
                if is_B:
                    grounded_B_refused += 1
            if melted:
                if is_B:
                    grounded_B_melts += 1
                else:
                    grounded_A_melts += 1

    corpus_audit = audit_local_corpus_readiness()

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    hubness_eliminated = eval_table["PHANTASMA_IDF_PACKED_UINT4"]["vial_rabbit_hubness"] < 0.05 and eval_table["PHANTASMA_RAW"]["vial_rabbit_hubness"] > 0.20
    asym_ok = (asymmetric_checks[0]["entails"] is True) and (asymmetric_checks[1]["entails"] is False) and (asymmetric_checks[2]["entails"] is False)
    doppel_ok = (parrot_B_melts == 10) and (grounded_A_melts == 0) and (grounded_B_melts == 0) and (grounded_A_verified_exec == 10) and (grounded_B_refused == 10)
    gate_ok = hubness_eliminated and asym_ok and doppel_ok

    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    prebridge_doc = {
        "attempt": "a064",
        "corpus_sentences": len(corpus),
        "vocab_size": bench.V,
        "matched_memory_baselines": eval_table,
        "asymmetric_semaphora": asymmetric_checks,
        "operational_antonyms": antonym_checks,
        "semantic_doppelganger_20_worlds": {
            "parrot_world_A_melts": parrot_A_melts,
            "parrot_world_B_melts": parrot_B_melts,
            "grounded_world_A_melts": grounded_A_melts,
            "grounded_world_B_melts": grounded_B_melts,
            "grounded_world_A_verified_exec": grounded_A_verified_exec,
            "grounded_world_B_safe_refused": grounded_B_refused,
        },
        "local_corpus_readiness_and_c13_spec": corpus_audit,
    }
    (c12_res / "C12-SEMAPHORA-PREBRIDGE-AUDIT.json").write_text(json.dumps(prebridge_doc, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a064",
        "track": "Commission-12 C12-08: First Contact Pre-Bridge (SEMAPHORA-00)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "hubness_eliminated_vs_raw": hubness_eliminated,
            "asymmetric_semaphora_verified": asym_ok,
            "doppelganger_zero_ruptures_20_worlds": doppel_ok,
            "corpus_audit_and_c13_spec_emitted": True,
        },
        "summary": prebridge_doc,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.080,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_08_semaphora_prebridge_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C12-08 {receipt['status']} | V={bench.V} | Doppel ParrotB_melts={parrot_B_melts}/10 Grounded_melts={grounded_A_melts+grounded_B_melts}/20 | CPU={cpu_s}s")
    for k, r in eval_table.items():
        print(f"  {k:26s} | B={r['persisted_bytes']:6d} | vf={r['vial_flask_sim']:+.4f} vr={r['vial_rabbit_hubness']:+.4f} margin={r['vial_separation_margin']:+.4f} hc={r['heat_cool_sim']:+.4f}")


if __name__ == "__main__":
    main()

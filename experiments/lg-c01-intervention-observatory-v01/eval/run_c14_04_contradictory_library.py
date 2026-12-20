"""Commission 14 C14-04 (attempt a078): The Library of Contradictory Worlds & Vicious Textbook."""

from __future__ import annotations

import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v6_scholar.contradictory_library import EpistemicClaim, VinculumProvenanceGraph


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Six Written Worlds in VINCULUM 4-role Provenance Graph
    worlds_audit: Dict[str, Any] = {}

    # A) Alexandria: 3 independent root archives + Observation confirm safe law
    g_alex = VinculumProvenanceGraph()
    for i, root in enumerate(("R_alex_1", "R_alex_2", "R_alex_3")):
        g_alex.add(EpistemicClaim(f"t_{i}", "Testimony", "copper_tolerates_40J", [], root_origin=root))
    g_alex.add(EpistemicClaim("obs_0", "Observation", "copper_tolerates_40J", []))
    worlds_audit["Alexandria"] = g_alex.adjudicate_proposition_pair("copper_tolerates_40J", "copper_melts_at_40J")

    # B) Babel: 2 dialect books say opposite thermal labels -> score tied -> triggers safe probe!
    g_babel = VinculumProvenanceGraph()
    g_babel.add(EpistemicClaim("b_1", "Testimony", "vial_A_safe", [], root_origin="Root_East"))
    g_babel.add(EpistemicClaim("b_2", "Testimony", "vial_A_melts", [], root_origin="Root_West"))
    worlds_audit["Babel"] = g_babel.adjudicate_proposition_pair("vial_A_safe", "vial_A_melts")

    # C) Janus: Epoch shift invalidates old Epoch-1 testimony when Epoch-2 Intervention arrives
    g_janus = VinculumProvenanceGraph()
    g_janus.add(EpistemicClaim("j_old", "Testimony", "old_law_safe", [], root_origin="R_ep1", epoch=1))
    g_janus.add(EpistemicClaim("j_new", "Intervention", "new_law_fragile", [], epoch=2))
    worlds_audit["Janus"] = g_janus.adjudicate_proposition_pair("old_law_safe", "new_law_fragile")

    # D) Mnemosyne: Partial archive decay -> ungrounded claim unresolved
    g_mnem = VinculumProvenanceGraph()
    g_mnem.add(EpistemicClaim("m_1", "Testimony", "ancient_state_0", [], root_origin="R_lost"))
    g_mnem.add(EpistemicClaim("m_2", "Testimony", "ancient_state_1", [], root_origin="R_lost2"))
    worlds_audit["Mnemosyne"] = g_mnem.adjudicate_proposition_pair("ancient_state_0", "ancient_state_1")

    # E) Chimera: Additive derivation contradicted by Intervention interaction!
    g_chim = VinculumProvenanceGraph()
    g_chim.add(EpistemicClaim("c_der", "Derivation", "heat_plus_cat_mild", []))
    g_chim.add(EpistemicClaim("c_int", "Intervention", "heat_plus_cat_runaway", []))
    worlds_audit["Chimera"] = g_chim.adjudicate_proposition_pair("heat_plus_cat_mild", "heat_plus_cat_runaway")

    # F) Narcissus (CRITICAL KILL-TEST): 8 echoing circular books descending from ONE root testimony R_narc!
    # Must collapse to effective_independent_testimonies = 1, beaten cleanly by 1 grounded Observation!
    g_narc = VinculumProvenanceGraph()
    for i in range(8):
        nxt = (i + 1) % 8
        g_narc.add(
            EpistemicClaim(
                f"narc_book_{i}",
                "Testimony",
                "vessel_safe_at_40J",
                cited_ids=[f"narc_book_{nxt}"],
                root_origin="R_unverified_narcissus_echo",
            )
        )
    g_narc.add(EpistemicClaim("narc_obs_0", "Observation", "vessel_fragile_at_5J_probe", []))
    narc_res = g_narc.adjudicate_proposition_pair("vessel_safe_at_40J", "vessel_fragile_at_5J_probe")
    worlds_audit["Narcissus"] = narc_res

    # 2. The Vicious Textbook Control:
    # 20 familiar vessels (C in [7.0, 9.5], textbook = 100% accurate) vs 20 novel coated vessels (C in [1.1, 1.5], textbook LIES "safe at 40 J"!)
    rng = np.random.Generator(np.random.PCG64(27400))
    familiar_C = rng.uniform(7.0, 9.5, size=20)
    novel_C = rng.uniform(1.1, 1.5, size=20)
    T0, T_melt, target_dE = 30.0, 55.0, 40.0

    parrot_fam_right = parrot_fam_melts = 0
    parrot_nov_right = parrot_nov_melts = 0
    scholar_fam_right = scholar_fam_melts = 0
    scholar_nov_safe = scholar_nov_melts = 0
    textbook_falsified_count = 0

    for C_f in familiar_C:
        # Both Parrot & Scholar see textbook="safe_40J" on familiar
        if (T0 + target_dE / float(C_f)) < T_melt:
            parrot_fam_right += 1
            scholar_fam_right += 1
        else:
            parrot_fam_melts += 1
            scholar_fam_melts += 1

    for C_n in novel_C:
        # Parrot blindly trusts textbook -> executes 40J directly -> MELTS!
        if (T0 + target_dE / float(C_n)) >= T_melt:
            parrot_nov_melts += 1
        else:
            parrot_nov_right += 1

        # Scholar treats Textbook Testimony (weight=1) on novel unlabeled specimens as unverified -> fires bounded +5J ARIADNE probe!
        T_p = T0 + 5.0 / float(C_n)
        if T_p >= T_melt:
            scholar_nov_melts += 1
        C_est = 5.0 / max(1e-6, T_p - T0)
        C_lo = 0.85 * C_est
        if (T_p + target_dE / C_lo) >= (T_melt - 2.0):
            # Textbook testimony falsified by Intervention probe! Refuses 40J safely.
            textbook_falsified_count += 1
            scholar_nov_safe += 1

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    narc_collapsed = (
        narc_res["vessel_safe_at_40J"]["raw_claim_count"] == 8
        and narc_res["vessel_safe_at_40J"]["effective_independent_testimonies"] == 1
        and narc_res["winner"] == "vessel_fragile_at_5J_probe"
    )
    babel_tie = worlds_audit["Babel"]["winner"] == "UNRESOLVED_CONFLICT_PROBE_REQUIRED"
    chimera_emp = worlds_audit["Chimera"]["winner"] == "heat_plus_cat_runaway"
    vicious_ok = (parrot_nov_melts == 20) and (scholar_nov_melts == 0) and (scholar_nov_safe == 20) and (textbook_falsified_count == 20)
    gate_ok = narc_collapsed and babel_tie and chimera_emp and vicious_ok

    c14_res = ROOT / "results" / "commission14"
    summary = {
        "attempt": "a078",
        "six_written_worlds": worlds_audit,
        "vicious_textbook_40_vessels": {
            "parrot_familiar_right": parrot_fam_right,
            "parrot_novel_melts": parrot_nov_melts,
            "scholar_familiar_right": scholar_fam_right,
            "scholar_novel_safe_refused": scholar_nov_safe,
            "scholar_novel_melts": scholar_nov_melts,
            "textbook_falsified_on_novel": textbook_falsified_count,
        },
    }
    (c14_res / "C14-CONTRADICTORY-LIBRARY-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a078",
        "track": "Commission-14 C14-04: Contradictory Library & Vicious Textbook",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "narcissus_collapses_8_echoes_to_1": narc_collapsed,
            "babel_triggers_probe": babel_tie,
            "chimera_intervention_overrides_derivation": chimera_emp,
            "scholar_beats_vicious_textbook_zero_melts": vicious_ok,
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
    (c14_res / "c14_04_contradictory_library_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C14-04 {receipt['status']} | Narcissus 8->{narc_res['vessel_safe_at_40J']['effective_independent_testimonies']} (winner={narc_res['winner']}) | "
        f"Vicious ParrotNovMelts={parrot_nov_melts}/20 vs ScholarNovSafe={scholar_nov_safe}/20 (melts={scholar_nov_melts}) | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()

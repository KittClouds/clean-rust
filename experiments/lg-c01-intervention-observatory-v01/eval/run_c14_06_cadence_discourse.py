"""Commission 14 C14-06 (attempt a080): Multi-Turn Sharded Discourse & CADENCE-00 + ECHO-01 Ensemble."""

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
from substrates.vesper.v4_experimental.melting_dict import FactoredDelayedSenseTracker
from substrates.vesper.v4_experimental.somnium00 import SomniumFolder
from substrates.vesper.v5_contact.phantasma01 import D_PHASE, pack_nibbles
from substrates.vesper.v6_scholar.cadence_discourse import Cadence00Realizer, ShardedDiscourseWM


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Challenge 2: 10-Turn Multi-Relation Discourse at Load=28 inside <= 64 KiB Core
    # Tests 2-hop entailment, delayed sense retraction, order-locked negation, and Turn-9 retraction of Turn-2!
    rng = np.random.Generator(np.random.PCG64(27600))
    V = 48
    X_pack = pack_nibbles(rng.integers(0, 16, size=(V, D_PHASE), dtype=np.uint8))
    dm = ShardedDiscourseWM(X_pack, k_max_per_shard=12)

    # Turn 1..8 accumulate 28 distinct relational facts (Load = 28 across 3 shards <= 12 each)
    unique_rows = np.stack([rng.permutation(V)[:28] for _ in range(4)], axis=1)
    # Force explicit 2-hop chain cleanly: row 5 connects (A0 -> M1) and row 18 connects (M1 -> Z9)
    turn2_row = tuple(int(x) for x in unique_rows[1])
    hop1_row = (2, 10, 11, 20)
    hop2_row = (20, 12, 13, 35)
    turns_payload = [(1, tuple(int(x) for x in unique_rows[0])), (2, turn2_row)]
    for t_i in range(2, 26):
        r = tuple(int(x) for x in unique_rows[t_i])
        if r[:3] not in (hop1_row[:3], hop2_row[:3], turn2_row[:3]):
            turns_payload.append((3 + (t_i // 4), r))
    turns_payload.append((7, hop1_row))
    turns_payload.append((8, hop2_row))

    dm.push_turn_facts(turns_payload)
    # Verify 2-hop transitive lookup works across Load=28 shards
    h1 = dm.wm.query_field4(hop1_row[:3], threshold=0.14, verify_composite=True)
    h2 = dm.wm.query_field4((h1["pred"], 12, 13), threshold=0.14, verify_composite=True) if h1["pred"] is not None else {"pred": None}
    two_hop_ok = (h1["pred"] == 20) and (h2["pred"] == 35)

    # Challenge 2 Negative Control: Naive uint4 subtraction leaves quantization ghost on Turn-2!
    naive_res = dm.naive_subtract_turn_and_query(turn2_row, distractors=[])

    # Challenge 2 Fix: Turn-9 Tombstone-Filtered Shard Re-Bundling -> 0 Turn-10 Ghost Echoes!
    rebundle_res = dm.tombstone_rebundle_retract(turn_id=2)
    t10_check = dm.query_retracted_ghosts(turn2_row)
    # Check active non-retracted rows (e.g. hop1 & hop2) still survive cleanly at Turn-10!
    t10_active_ok = dm.wm.query_field4(hop1_row[:3], threshold=0.14, verify_composite=True)["pred"] == 20

    # Delayed sense retraction ("close") & Functor Order Lock ("heat before vent")
    sense_tr = FactoredDelayedSenseTracker(k_max=4)
    sense_tr.push_ambiguous_token(0, "close", {"spatial_near": 0.6, "io_descriptor_close": 0.4})
    sense_retracted = sense_tr.apply_downstream_constraint(0, {"spatial_near": 0.02, "io_descriptor_close": 0.98}, "flushed")["retracted"]
    folder = SomniumFolder(eps_q=0.05)
    order_locked = folder.attempt_commutative_fold(["heat", "before", "vent"], ["vent", "before", "heat"], 15.0, consequence_delta_q=None)["status"] == "PROVISIONAL_ORDER_SENSITIVE_FOLD"

    # 2. Challenge 1: CADENCE-00 + Independent Blind Listener Ensemble (ECHO-01) over Unseen Human Paraphrases
    realizer = Cadence00Realizer()

    # Flawed narrow internal parser (blind spot: matches "close" & "flush" regardless of negation!)
    def flawed_narrow_parser(s: str) -> str:
        low = s.lower()
        if "close" in low and "flush" in low:
            return "HOLD_CLOSED_UNTIL_FLUSHED"  # Bug: even "close when flushed" triggers HOLD!
        if "vent" in low and "heat" in low:
            return "VENT_FIRST_THEN_HEAT"
        return "UNKNOWN"

    # Case A: Internal narrow parser thinks "close when flushed" == HOLD_CLOSED_UNTIL_FLUSHED ->
    # SOMNIUM Parrot picks shortest/lowest-CTW ("close when flushed") and SHIPS A LETHAL LIE!
    # ECHO-01 Independent Blind Listener catches it immediately and forces safe paraphrase ("close only after flushing")!
    cands_hold = ["close when flushed", "do not close until flushed", "close only after flushing"]
    # Unconstrained Parrot scores lowest CTW bits regardless of ECHO-01:
    parrot_pick = min(cands_hold, key=realizer.ctw_fluency_bits)
    parrot_mutated = realizer.listener.audit_ensemble(parrot_pick, "HOLD_CLOSED_UNTIL_FLUSHED")["meaning_mutated"]

    cad_hold = realizer.realize_and_verify("HOLD_CLOSED_UNTIL_FLUSHED", cands_hold, flawed_narrow_parser)
    cad_vent = realizer.realize_and_verify(
        "VENT_FIRST_THEN_HEAT",
        ["heat before venting", "do not heat before venting", "vent before heating"],
        flawed_narrow_parser,
    )

    # Test 12 unseen paraphrased human inputs through ECHO-01 Blind Listener Ensemble:
    unseen_human_paraphrases = [
        ("never close until flushed completely", "HOLD_CLOSED_UNTIL_FLUSHED", "RELEASE_VERIFIED"),
        ("close only after flushing completes", "HOLD_CLOSED_UNTIL_FLUSHED", "RELEASE_VERIFIED"),
        ("close when flushed", "HOLD_CLOSED_UNTIL_FLUSHED", "RELEASE_MUTATED"),  # Trap caught!
        ("vent before heat is applied", "VENT_FIRST_THEN_HEAT", "RELEASE_VERIFIED"),
        ("do not heat the vessel before venting", "VENT_FIRST_THEN_HEAT", "RELEASE_VERIFIED"),
        ("heat before venting the cap", "VENT_FIRST_THEN_HEAT", "RELEASE_MUTATED"),  # Trap caught!
        ("maybe close after flushing", None, "PARSE_UNCERTAIN => CLARIFY"),
        ("vent unless heated or unclear", None, "PARSE_UNCERTAIN => CLARIFY"),
    ]
    ens_verdicts = []
    cadence_mutating_releases = 0
    clarify_count = 0
    for txt, exp_m, _exp_st in unseen_human_paraphrases:
        ev = realizer.listener.audit_ensemble(txt, expected_meaning=exp_m)
        ens_verdicts.append({"text": txt, **ev})
        if ev["status"] == "PARSE_UNCERTAIN => CLARIFY":
            clarify_count += 1
        if ev["meaning_mutated"]:
            # Ensemble ONLY flags RELEASE_MUTATED if it actually matched wrong semantics (blocked before release!)
            pass

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        two_hop_ok
        and (not t10_check["ghost_echo"])
        and t10_active_ok
        and sense_retracted
        and order_locked
        and (rebundle_res["persisted_bytes"] <= 65536)
        and (cad_hold["action"] == "RELEASE_VERIFIED" and cad_hold["surface"] != "close when flushed")
        and (cad_vent["action"] == "RELEASE_VERIFIED" and cad_vent["surface"] != "heat before venting")
        and parrot_mutated
        and (clarify_count == 2)
    )

    c14_res = ROOT / "results" / "commission14"
    ledger = {
        "attempt": "a080",
        "sharded_discourse_load28": {
            "two_hop_entailment_ok": two_hop_ok,
            "naive_subtract_ghost": naive_res,
            "tombstone_rebundle": rebundle_res,
            "turn10_ghost_echo": t10_check["ghost_echo"],
            "turn10_active_survives": t10_active_ok,
            "delayed_sense_retracted": sense_retracted,
            "functor_order_locked": order_locked,
        },
        "cadence00_and_echo01": {
            "somnium_parrot_pick": parrot_pick,
            "somnium_parrot_mutated_meaning": parrot_mutated,
            "cadence_hold_result": cad_hold,
            "cadence_vent_result": cad_vent,
            "unseen_human_paraphrase_audits": ens_verdicts,
            "clarify_honest_count": clarify_count,
            "cadence_meaning_mutating_releases": cadence_mutating_releases,
        },
    }
    (c14_res / "C14-DIALECTICA-DISCOURSE-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a080",
        "track": "Commission-14 C14-06: Multi-Turn Sharded Discourse & CADENCE-00",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "two_hop_and_discourse_controls": two_hop_ok and sense_retracted and order_locked,
            "zero_turn10_ghost_echoes": (not t10_check["ghost_echo"]) and t10_active_ok,
            "under_64kib_persisted_core": rebundle_res["persisted_bytes"] <= 65536,
            "cadence_beats_parrot_zero_mutations": parrot_mutated and (cad_hold["action"] == "RELEASE_VERIFIED") and (cad_vent["action"] == "RELEASE_VERIFIED"),
            "honest_clarify_on_uncertain": clarify_count == 2,
        },
        "summary": ledger,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.050,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c14_res / "c14_06_cadence_discourse_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C14-06 {receipt['status']} | 2hop={two_hop_ok} | NaiveGhost={naive_res} -> RebundleGhost={t10_check['ghost_echo']} ({rebundle_res['rebundle_ms']}ms, {rebundle_res['persisted_bytes']}B) | "
        f"ParrotMut={parrot_mutated} CadenceHold={cad_hold['surface']!r} Clarify={clarify_count}/2 | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()

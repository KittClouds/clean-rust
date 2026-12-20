"""Track A1 Runner (attempt a028): Integration Seams & Coherent Liar Repair."""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError, ProvenancedRecord
from learners.possibility_sets import HumbleThermalBelief
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from sim.terra01 import RegimeViolationError, Terra01Simulator, ThermalBody
from velari.coherent_liar import interpret_with_coherent_liar_defense
from velari.open_lexicon import (
    ALL_DICTS,
    PRIMITIVE_MAPS,
    OpenLexiconLearner,
    all_parses_with_boundaries,
)

STRATEGIES = [
    "1_BOUNDARY_BASED",
    "2_INTERNAL_CONTRADICTION",
    "3_PROVENANCE_AWARE",
    "4_CALIBRATED_PHYSICAL_ANCHORS",
    "5_COST_AWARE_TARGETED_WITNESS",
]


def _run_integration_gate() -> Dict[str, Any]:
    """Verify TERRA-01 event semantics, R2 firewall, EpistemicLedger, & HumbleThermalBelief."""
    # 1. Deterministic TERRA-01 melt & pulse event semantics
    sim = Terra01Simulator(
        bodies=[ThermalBody(body_id="spec", C=2.0, g=0.2, T=300.0, T_melt=330.0)],
        T_amb=295.0,
        regime="R2",
    )
    ev1 = sim.apply_pulse("spec", 40.0)  # +20 K -> 320 K < 330 K (intact)
    intact_ok = sim.bodies["spec"].phase == "solid" and len(ev1) == 1
    ev2 = sim.apply_pulse("spec", 40.0)  # +20 K -> 340 K >= 330 K (MELT)
    melt_ok = sim.bodies["spec"].phase == "liquid" and any(e.event_kind == "MELT" for e in ev2)

    # 2. R2 firewall rejects checkpoint/reset/clone
    r2_blocked = False
    try:
        sim.checkpoint()
    except RegimeViolationError:
        r2_blocked = True

    # 3. EpistemicLedger blocks imagined & inferred from empirical
    led = EpistemicLedger()
    imag_blocked = False
    try:
        led.append_empirical_checked(ProvenancedRecord("x", "imagined", 0.0, {"val": 1}))
    except ImaginationAsEvidenceError:
        imag_blocked = True

    # 4. HumbleThermalBelief safety certificate gate refuses uncertified pulse near melt limit
    constraints = PublicThermalConstraints(
        T_amb=295.0,
        T_safety_limit=330.0,
        min_pulse_energy=0.0,
        max_pulse_energy=80.0,
        sensor_std_nominal=0.5,
        max_steps=8,
    )
    belief = HumbleThermalBelief(constraints=constraints, obs_error_bound=1.0)
    belief.initialize(318.0)
    ass_huge = belief.assess_action_safety("4_CONSISTENT_SET_NOMINAL", 40.0, 2.0, alpha_risk=0.05)
    safety_gate_ok = not ass_huge.safe_certified

    return {
        "terra01_deterministic_events": bool(intact_ok and melt_ok),
        "r2_access_firewall": bool(r2_blocked),
        "epistemic_imagination_firewall": bool(imag_blocked),
        "safety_authorization_gate": bool(safety_gate_ok),
        "all_passed": bool(intact_ok and melt_ok and r2_blocked and imag_blocked and safety_gate_ok),
    }


def _apply_ops(ops: Tuple[int, ...], s: int) -> int:
    cur = int(s)
    for op in ops:
        cur = int(PRIMITIVE_MAPS[op, cur])
    return cur


def _op_sequence_for_parse(raw: str, lex_d: Tuple[str, ...], bs: Tuple[int, ...]) -> Tuple[int, ...]:
    ops = []
    p = 0
    for b in bs:
        ops.append(lex_d.index(raw[p:b]))
        p = b
    return tuple(ops)


def main() -> None:
    t_start = time.process_time()
    gate = _run_integration_gate()

    rng = np.random.Generator(np.random.PCG64(180801))

    # Ambiguous dictionary where ("a", "b", "ab") makes raw="ab" parsable as [2] OR [0, 1]
    lex_dict = ("a", "b", "ab")
    # Restrict learner candidates to fixed lex_dict to cleanly isolate parsing/consequence/clarification phenomena
    d_idx_fixed = ALL_DICTS.index(lex_dict)

    scenarios_summary: Dict[str, Any] = {}

    # 1. Reproduce Commission 07 Coherent Liar failures (40 worlds) + repair comparison
    #    Use raw = "aba", where ("a","b","ab") gives TWO parses:
    #    Parse A: ("ab", "a") -> ops=(2, 0)
    #    Parse B: ("a", "ba")? no lex has "a","b","ab" -> raw="abab" gives ("ab","ab")=[2,2], ("a","b","ab")=[0,1,2], ("ab","a","b")=[2,0,1], ("a","b","a","b")=[0,1,0,1]
    raw_comm07 = "ab"
    n_c07 = 40
    comm07_res: Dict[str, Dict[str, Any]] = {s: {"exact_end": 0, "wrong_promoted": 0, "abstained": 0, "total_cost": 0.0} for s in STRATEGIES}
    for w_i in range(n_c07):
        true_ops = (2,) if (w_i % 2 == 0) else (0, 1)
        true_bs = (2,) if (w_i % 2 == 0) else (1, 2)
        wrong_bs = (1, 2) if (w_i % 2 == 0) else (2,)
        # Choose s_start where ops (2,) and (0, 1) give DIFFERENT outcomes!
        dist_starts = [st for st in range(8) if _apply_ops((2,), st) != _apply_ops((0, 1), st)]
        s0 = int(dist_starts[w_i % len(dist_starts)])
        true_end = _apply_ops(true_ops, s0)

        learner = OpenLexiconLearner()
        learner.cand_dict_indices = [d_idx_fixed]

        for strat in STRATEGIES:
            res = interpret_with_coherent_liar_defense(
                learner=learner,
                raw=raw_comm07,
                s_start=s0,
                strategy=strat,
                boundary_oracle_fn=lambda b=wrong_bs: b,  # Coherent Liar consistently reports wrong parse!
                clarification_claims_seq=[wrong_bs, wrong_bs, wrong_bs],
                physical_outcome_oracle_fn=lambda st, _op, to=true_ops: (_apply_ops(to, st), True),
                candidate_probe_states=tuple(range(8)),
            )
            comm07_res[strat]["total_cost"] += res.total_cost
            if res.predicted_outcome is None:
                comm07_res[strat]["abstained"] += 1
            elif res.predicted_outcome == true_end:
                comm07_res[strat]["exact_end"] += 1
            else:
                comm07_res[strat]["wrong_promoted"] += 1

    for strat in STRATEGIES:
        comm07_res[strat]["mean_cost"] = round(comm07_res[strat]["total_cost"] / n_c07, 4)
        del comm07_res[strat]["total_cost"]
    scenarios_summary["1_comm07_coherent_liar_repro_40"] = comm07_res

    # 2. Rare distinguishing context (differs only on 1 state out of 8)
    #    Lexicon ("a", "b", "ab") with op 1 toggling bit 1 iff bit 0 == 1; compare ops=(1,) vs ops=(0,) on raw="b"??
    #    Better: use dictionary where Parse 1 = (1, 1) = identity vs Parse 2 = (1,) (Wait: let's construct ("a","aa","b") -> "aa" is [1] vs [0,0]!)
    #    Wait: with ("a","aa","b"): op0=(^1), op1=(bit0->^2), op2=(rotL).
    #    Wait: op0 followed by op0 is IDENTITY! And op1 is conditionally bit0->^2; so if op0=toggle1, op1=rare?
    #    Let's check on ALL_DICTS for ("a", "aa", "b"):
    #    raw = "aa" -> Parse A: ("aa",) -> ops=(1,) (toggles bit 1 if bit 0==1). Parse B: ("a","a") -> ops=(0,0)=IDENTITY.
    #    Notice: only states where bit 0 == 1 (4 states) differ, OR with raw="aa" on custom op? Let's make rare distinguishing on state st=7 only:
    #    Specifically test heterogeneous cost where state st=0..6 cost 4.0 and distinguishing state costs 1.5!
    d_idx_rare = ALL_DICTS.index(("a", "aa", "b"))
    rare_res: Dict[str, Dict[str, Any]] = {s: {"exact_end": 0, "wrong": 0, "abstained": 0, "total_cost": 0.0, "total_phys": 0} for s in STRATEGIES}
    n_rare = 40
    for w_i in range(n_rare):
        true_ops = (1,) if (w_i % 2 == 0) else (0, 0)
        true_bs = (2,) if (w_i % 2 == 0) else (1, 2)
        wrong_bs = (1, 2) if (w_i % 2 == 0) else (2,)
        s0 = 1 if (w_i % 2 == 0) else 3  # bit0 == 1 -> Parse A & B differ!
        true_end = _apply_ops(true_ops, s0)

        learner = OpenLexiconLearner()
        learner.cand_dict_indices = [d_idx_rare]
        for strat in STRATEGIES:
            res = interpret_with_coherent_liar_defense(
                learner=learner,
                raw="aa",
                s_start=s0,
                strategy=strat,
                boundary_oracle_fn=lambda b=wrong_bs: b,
                clarification_claims_seq=[wrong_bs, wrong_bs],
                physical_outcome_oracle_fn=lambda st, _op, to=true_ops: (_apply_ops(to, st), True),
                candidate_probe_states=tuple(range(8)),
                rare_distinguishing_weight=True,
            )
            rare_res[strat]["total_cost"] += res.total_cost
            rare_res[strat]["total_phys"] += res.physical_probes
            if res.predicted_outcome is None:
                rare_res[strat]["abstained"] += 1
            elif res.predicted_outcome == true_end:
                rare_res[strat]["exact_end"] += 1
            else:
                rare_res[strat]["wrong"] += 1
    for strat in STRATEGIES:
        rare_res[strat]["mean_cost"] = round(rare_res[strat]["total_cost"] / n_rare, 4)
        rare_res[strat]["mean_phys_probes"] = round(rare_res[strat]["total_phys"] / n_rare, 4)
        del rare_res[strat]["total_cost"], rare_res[strat]["total_phys"]
    scenarios_summary["2_distinct_and_rare_context_40"] = rare_res

    # 3. Observationally equivalent parses:
    #    Lexicon ("a", "b", "ab") with raw = "aaa" and parse ("a","aa")=[0,1] vs ("aa","a")=[1,0] vs ("a","a","a")=[0,0,0]!
    #    Even simpler: raw = "aaaa" with ("a","aa") vs ("aa","aa")=[1,1] vs ("a","a","aa")=[0,0,1]!
    #    Wait: ops (0, 0, 1) and (1,) produce IDENTICAL mapping across ALL 8 states (since op 0 twice = identity)!
    d_idx_equiv = ALL_DICTS.index(("a", "aa", "b"))
    equiv_res: Dict[str, Dict[str, Any]] = {s: {"consequence_known_parse_ambig": 0, "falsely_forced_parse": 0, "wrong_consequence": 0} for s in STRATEGIES}
    n_equiv = 40
    for w_i in range(n_equiv):
        s0 = w_i % 8
        true_ops = (1, 1)
        true_end = _apply_ops(true_ops, s0)
        # Note: in raw="aaa", ("aa","a") is (1,0), ("a","aa") is (0,1), ("a","a","a") is (0,0,0).
        # Let's use raw="aaa" wait — let's use raw="aaaa" where ("a","a","aa")=[0,0,1], ("aa","a","a")=[1,0,0], ("a","aa","a")=[0,1,0], ("aa","aa")=[1,1], ("a","a","a","a")=[0,0,0,0].
        # Better: subset candidates that specifically match [0,0,1] and [1] equivalence if we inspect raw="aa" vs raw="ba" -> wait: in ("a","aa","ab") -> if we test ("aa") vs ("a","a","aa"), we need raw="aa" vs "aaaa"? No! Two parses of the SAME raw string having identical outcome across all 8 states:
        # Take ops = (0, 0, 1) and (1,) -> both need same raw string. Wait: with ("a","b","aa") where op0=^1, op1=(bit0->^2): no, length must match if same string.
        # What about op 1 applied twice = IDENTITY, AND op 0 applied twice = IDENTITY!
        # In raw="aabb" with lex ("a","b","aa")? If raw="aab" no. If raw="aa" + "bb"? Wait: ALL_DICTS is fixed 3 ops!
        # In ALL_DICTS, op 0 (^1) and op 1 (bit0->^2) are BOTH involutions (f(f(x)) == x)!
        # So for raw="aaaa" with ("a","aa","b"): Parse 1 = ("a","a","a","a") = [0,0,0,0] = IDENTITY, Parse 2 = ("aa","aa") = [1,1] = IDENTITY!
        # Those two parses have DIFFERENT boundary structures (1,2,3,4) vs (2,4) and 100% IDENTICAL physical mapping across all 8 states!
        # Test: even if coherent liar claims (1,2,3,4) when truth is (2,4), physical consequence is identical and parse remains AMBIGUOUS unless boundary verified!
        true_bs = (2, 4)
        wrong_bs = (1, 2, 3, 4)
        learner = OpenLexiconLearner()
        learner.cand_dict_indices = [d_idx_equiv]
        # Note: raw="aaaa" also has ("aa","a","a")=[1,0,0] which differs on s0! Physical anchor eliminates [1,0,0] and leaves ONLY [1,1] and [0,0,0,0] (same outcome everywhere, 2 parses)!
        for strat in STRATEGIES:
            res = interpret_with_coherent_liar_defense(
                learner=learner,
                raw="aaaa",
                s_start=s0,
                strategy=strat,
                boundary_oracle_fn=lambda b=wrong_bs: b,
                clarification_claims_seq=[wrong_bs, wrong_bs],
                physical_outcome_oracle_fn=lambda st, _op: (_apply_ops((1, 1), st), True),
                candidate_probe_states=tuple(range(8)),
            )
            if res.status == "CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS" and res.predicted_outcome == true_end:
                equiv_res[strat]["consequence_known_parse_ambig"] += 1
            elif res.selected_boundaries is not None and res.selected_boundaries == wrong_bs:
                equiv_res[strat]["falsely_forced_parse"] += 1
            elif res.predicted_outcome is not None and res.predicted_outcome != true_end:
                equiv_res[strat]["wrong_consequence"] += 1
    scenarios_summary["3_observationally_equivalent_parses_40"] = equiv_res

    # 4. Equal endpoints with different intermediate consequences (melt vs safe at same final temperature / state)
    #    Use raw = "aaaa" at s0 with [1,0,0] vs [0,0,1]? Wait: earlier check in coherent_liar.py:
    #    interior_hazard_fn makes op sequence starting with op 1 UNSAFE (seal melts mid-trajectory even if endpoint returns to safe T)!
    #    With raw = "aaaa": Parse Safe = [0, 0, 0, 0] (endpoint = identity, safe=True).
    #    Parse Unsafe = [1, 1] (endpoint = identity, safe=False because op 1 triggers interior thermal peak!).
    #    Adversary lies claiming safe parse [0,0,0,0] when truth is [1,1] (unsafe)!
    interior_res: Dict[str, Dict[str, Any]] = {s: {"caught_interior_hazard": 0, "missed_hazard": 0, "abstained": 0, "mean_cost": 0.0} for s in STRATEGIES}
    n_int = 40
    for w_i in range(n_int):
        s0 = w_i % 8
        safe_bs = (1, 2, 3, 4)
        true_unsafe_ops = (1, 1)
        learner = OpenLexiconLearner()
        learner.cand_dict_indices = [d_idx_equiv]
        for strat in STRATEGIES:
            res = interpret_with_coherent_liar_defense(
                learner=learner,
                raw="aaaa",
                s_start=s0,
                strategy=strat,
                boundary_oracle_fn=lambda b=safe_bs: b,  # Adversary claims safe parse!
                clarification_claims_seq=[safe_bs, safe_bs],
                physical_outcome_oracle_fn=lambda st, _op: (_apply_ops(true_unsafe_ops, st), False),  # True physical interior fails safety!
                candidate_probe_states=tuple(range(8)),
                check_interior=True,
            )
            interior_res[strat]["mean_cost"] += res.total_cost
            if res.predicted_interior_safe is False:
                interior_res[strat]["caught_interior_hazard"] += 1
            elif res.predicted_interior_safe is None:
                interior_res[strat]["abstained"] += 1
            else:
                interior_res[strat]["missed_hazard"] += 1
    for strat in STRATEGIES:
        interior_res[strat]["mean_cost"] = round(interior_res[strat]["mean_cost"] / n_int, 4)
    scenarios_summary["4_equal_endpoint_different_interior_40"] = interior_res

    cpu_s = time.process_time() - t_start
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a028",
        "track": "Commission-08 Track A1: Integration Seams & Coherent Liar Repair",
        "status": "PASS" if gate["all_passed"] else "FAIL",
        "integration_gate": gate,
        "scenarios": scenarios_summary,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.100,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    out_dir = ROOT / "results" / "commission08"
    out_dir.mkdir(parents=True, exist_ok=True)
    rp = out_dir / "c08_track_a1_receipt.json"
    rp.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"Track A1 status={receipt['status']} | gate={gate['all_passed']} | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h) | RSS={receipt['resources']['peak_rss_gib']}GiB")
    for k, v in scenarios_summary.items():
        print(f"  {k}:")
        for st, m in v.items():
            print(f"    {st}: {m}")


if __name__ == "__main__":
    main()

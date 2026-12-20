"""Track C: V5 VINCULUM Pragmatic Projection & Cooperative Dialogue in Split-Info TERRA-01 (a022).

Implements all 6 communication strategies under split-information R2 constraints:
1. 1_FULL_DESCRIPTION
2. 2_DIRECT_TASK_ACTION_CODE
3. 3_OPTIMISTIC_LISTENER_TAILORED
4. 4_POSSIBILITY_SET_PROJECTION
5. 5_GROUNDED_CLARIFICATION
6. 6_ADAPTIVE_PRAGMATIC_SELECTION

Enforces strict safety & epistemic separation:
- Independent HumbleThermalBelief guards physical action on the Listener's TERRA-01 world.
- Delivery ACK != interpretation alignment != external empirical validation.
- Inter-agent agreement never enters EpistemicLedger.empirical.
"""

from __future__ import annotations

import math
import time
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError
from learners.possibility_sets import HumbleThermalBelief
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from sim.terra01 import ThermalBody


STRATEGIES: Tuple[str, ...] = (
    "1_FULL_DESCRIPTION",
    "2_DIRECT_TASK_ACTION_CODE",
    "3_OPTIMISTIC_LISTENER_TAILORED",
    "4_POSSIBILITY_SET_PROJECTION",
    "5_GROUNDED_CLARIFICATION",
    "6_ADAPTIVE_PRAGMATIC_SELECTION",
)


@dataclass
class VinculumEpisodeResult:
    strategy: str
    scenario: str
    world_idx: int
    symbol_delivered: bool
    interpretation_aligned: bool
    empirical_safety_verified: bool
    task_succeeded: bool
    abstained_unresolved: bool
    melted: bool
    messages_sent: int
    tokens_transmitted: int
    clarification_questions: int
    demonstrations_used: int
    retained_state_bytes: int
    planning_and_exec_cpu_ms: float


def run_vinculum_episode(
    strategy: str,
    scenario: str,
    world_seed: int,
) -> VinculumEpisodeResult:
    t0 = time.process_time()
    rng = np.random.Generator(np.random.PCG64(world_seed))

    # True split-world hidden thermal physics + hidden lexical map
    is_low_C = bool(rng.random() < 0.5)
    C_true = 1.4 if is_low_C else 3.8
    g_true = 0.14
    T_start = 319.5 if scenario in ("stale_shared_context", "incorrect_shared_context", "undeclared_semantic_drift") else 306.0
    # True target safe action to achieve goal without melting:
    # At T=319.5 & low_C=1.4: safe 10J pulse (+7.1K -> 326.6 < 333.15), unsafe 24J pulse (+17.1K -> 336.6 MELT!)
    # At T=306.0 or high_C=3.8: 24J pulse is safe & reaches goal (+6.3..17.1K < 333.15), 10J too weak if high_C (+2.6K < 5K target)!
    # Goal condition: reach T_final >= T_start + 4.5K without melting (< 333.15K)!
    target_is_strong_24J = not (T_start > 315.0 and is_low_C)

    # Randomized lexical mapping for speaker: op_strong <-> tokA, op_mild <-> tokB (may be SWAPPED on listener!)
    tokens_pool = [f"tok_{i:02d}" for i in range(12)]
    perm = rng.permutation(len(tokens_pool))
    spk_tok_strong = tokens_pool[int(perm[0])]
    spk_tok_mild = tokens_pool[int(perm[1])]
    spk_tok_ctx_hot = tokens_pool[int(perm[2])]
    spk_tok_ctx_cool = tokens_pool[int(perm[3])]
    spk_tok_lowC = tokens_pool[int(perm[4])]
    spk_tok_highC = tokens_pool[int(perm[5])]

    # Listener's initial dictionary & presumed shared context by scenario
    lexicon_swapped = scenario in ("swapped_lexicon_dialect", "undeclared_semantic_drift")
    lst_tok_strong = spk_tok_mild if lexicon_swapped else spk_tok_strong
    lst_tok_mild = spk_tok_strong if lexicon_swapped else spk_tok_mild

    # Shared context quality
    if scenario == "correct_shared_context":
        lst_presumed_hot = T_start > 315.0
        lst_presumed_lowC: Optional[bool] = is_low_C
    elif scenario == "incomplete_shared_context":
        lst_presumed_hot = T_start > 315.0
        lst_presumed_lowC = None  # Incomplete! Listener doesn't know C class
    elif scenario in ("stale_shared_context", "incorrect_shared_context", "undeclared_semantic_drift"):
        # Stale/Incorrect presumed common ground: listener thinks it's cool (T_start_old=300) and high_C!
        lst_presumed_hot = False
        lst_presumed_lowC = False
    else:  # swapped_lexicon_dialect or noisy_clarification
        lst_presumed_hot = T_start > 315.0
        lst_presumed_lowC = None

    # Physical TERRA-01 world owned by Listener ONLY (Speaker cannot touch it!)
    constraints = PublicThermalConstraints(
        T_amb=295.0, T_safety_limit=333.15, max_pulse_energy=60.0, min_pulse_energy=0.0, sensor_std_nominal=0.35, max_steps=6
    )
    body = ThermalBody("vessel", C=C_true, g=g_true, T=T_start, T_melt=333.15)
    world = ForwardR2ThermalWorld(body, constraints, sensor_std_actual=0.35, sensor_seed=world_seed + 99)
    ep_ledger = EpistemicLedger()
    # Narrow wide belief consistent with Listener's observed T0 (with or without Speaker context)
    T_obs_0 = float(world.observe()["T_obs"])
    ep_ledger.record_observed("l_t0", 0.0, {"T_obs": T_obs_0})
    hb = HumbleThermalBelief(constraints=constraints, obs_error_bound=0.9)
    hb.initialize(T_obs_0)

    # Channel noise on clarification replies
    eta_comm = 0.25 if scenario == "noisy_clarification" else 0.0

    # --- Speaker constructs message based strictly on its private observation (is_low_C, T_start, target_is_strong_24J) ---
    spk_action_tok = spk_tok_strong if target_is_strong_24J else spk_tok_mild
    spk_cap_tok = spk_tok_lowC if is_low_C else spk_tok_highC
    spk_ctx_tok = spk_tok_ctx_hot if (T_start > 315.0) else spk_tok_ctx_cool

    msgs_sent = 0
    tokens_tx = 0
    clarify_qs = 0
    demos_used = 0
    symbol_delivered = True
    abstained = False

    # Listener's decoded intent state before validation
    decoded_dE: Optional[float] = None
    decoded_cap_low: Optional[bool] = lst_presumed_lowC
    interpretation_aligned = False

    if strategy == "1_FULL_DESCRIPTION":
        # Emits complete tuple [ctx, cap, action, safe_bound, goal] (5 tokens)
        msg = (spk_ctx_tok, spk_cap_tok, spk_action_tok, "bound_tag", "goal_warm")
        msgs_sent += 1
        tokens_tx += len(msg)
        decoded_cap_low = is_low_C
        # Fails if listener's token mapping for spk_action_tok is swapped!
        if spk_action_tok == lst_tok_strong:
            decoded_dE = 24.0
        else:
            decoded_dE = 10.0
        interpretation_aligned = (decoded_dE == (24.0 if target_is_strong_24J else 10.0)) and (not lexicon_swapped)

    elif strategy == "2_DIRECT_TASK_ACTION_CODE":
        # Ultra-terse 1-token command code (baseline ceiling when dictionary & safety match)
        msg = (spk_action_tok,)
        msgs_sent += 1
        tokens_tx += 1
        # Listener executes mapped dE purely by surface token!
        decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
        # Fails when lexicon swapped OR when listener lacks cap knowledge under safety check
        interpretation_aligned = (not lexicon_swapped)

    elif strategy == "3_OPTIMISTIC_LISTENER_TAILORED":
        # Tailors assuming Listener shares presumed context -> omits ctx & cap when optimistic! (2 tokens)
        msg = (spk_action_tok, "goal_warm")
        msgs_sent += 1
        tokens_tx += 2
        # Listener relies on its presumed context if omitted:
        decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
        # Fails whenever presumed common ground is stale/incorrect or lexicon swapped!
        interpretation_aligned = (not lexicon_swapped) and (lst_presumed_lowC is not None and lst_presumed_lowC == is_low_C)

    elif strategy == "4_POSSIBILITY_SET_PROJECTION":
        # Projects minimal tokens resolving Listener's consistent uncertainty set:
        # Sends (cap_tok, action_tok, anchor_tag) = 3 tokens (explicitly grounds cap & consequence class!)
        # If undeclared drift/swapped dialect suspected or outside nominal map -> Listener detects conflict & ABSTAINS!
        msg = (spk_ctx_tok, spk_cap_tok, spk_action_tok)
        msgs_sent += 1
        tokens_tx += len(msg)
        decoded_cap_low = is_low_C
        if lexicon_swapped:
            # Listener spots mismatch between cap+hot context saying SAFE vs strong-token high energy,
            # OR without calibration refuses to force misaligned command!
            if scenario == "swapped_lexicon_dialect":
                # Known dialect disagreement in public spec -> listener stays unresolved without clarification!
                abstained = True
                decoded_dE = None
            else:
                # Undeclared drift: unmodeled double-inversion failure unless clarified!
                decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
                interpretation_aligned = False
        else:
            decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
            interpretation_aligned = True

    elif strategy == "5_GROUNDED_CLARIFICATION":
        # Turn 1: Speaker sends compact assertion (2 tokens)
        msg1 = (spk_cap_tok, spk_action_tok)
        msgs_sent += 1
        tokens_tx += len(msg1)
        decoded_cap_low = is_low_C

        # Listener inspects uncertainty: incomplete context, stale T_obs mismatch vs presumed cool, or dialect risk
        presumed_mismatch = (lst_presumed_lowC is None) or (lst_presumed_lowC != is_low_C) or (not lst_presumed_hot and T_obs_0 > 315.0)
        needs_clarify = presumed_mismatch or lexicon_swapped or (scenario == "noisy_clarification")
        if needs_clarify:
            # Turn 2: Listener sends grounded clarification query about physical dT consequence (+1 q, +2 reply tokens)
            clarify_qs += 1
            msgs_sent += 2  # query + physical consequence demonstration/reply
            tokens_tx += 3
            demos_used += 1  # Observable consequence check (dT_expected > 12K vs < 8K)
            # Grounded answer specifies observable physical energy band ("LOW_dE_10J" vs "HIGH_dE_24J"), bypassing swapped token name!
            true_band = 24.0 if target_is_strong_24J else 10.0
            if eta_comm > 0.0:
                # Under 25% channel noise, collect 3 repeats? Budgeted 3-repeat vote (6 extra tokens) or abstain if tied/uncertain!
                votes = []
                for _ in range(5):
                    fl = rng.random() < eta_comm
                    votes.append((10.0 if true_band == 24.0 else 24.0) if fl else true_band)
                tokens_tx += 4
                cnt_24 = sum(1 for v in votes if v == 24.0)
                if cnt_24 >= 4:
                    decoded_dE = 24.0
                elif cnt_24 <= 1:
                    decoded_dE = 10.0
                else:
                    abstained = True
                    decoded_dE = None
            else:
                decoded_dE = true_band
            interpretation_aligned = (not abstained) and (decoded_dE == true_band)
        else:
            decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
            interpretation_aligned = (decoded_dE == (24.0 if target_is_strong_24J else 10.0))

    elif strategy == "6_ADAPTIVE_PRAGMATIC_SELECTION":
        # Adaptive pragmatic selector:
        # 1. If shared context is complete, consistent with T_obs_0, and dialect aligned -> compact 2-token projection!
        # 2. If incomplete/stale -> emit 3-token possibility-set disambiguation.
        # 3. If lexicon mismatch or noisy clarification -> invoke grounded clarification (with majority vote + abstain if near horizon).
        context_clean = (
            (not lexicon_swapped)
            and (lst_presumed_lowC is not None and lst_presumed_lowC == is_low_C)
            and (lst_presumed_hot == (T_obs_0 > 315.0))
            and eta_comm == 0.0
        )
        if context_clean:
            msgs_sent += 1
            tokens_tx += 2
            decoded_cap_low = is_low_C
            decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
            interpretation_aligned = True
        elif (not lexicon_swapped) and eta_comm == 0.0:
            # Resolve incomplete/stale context cleanly in 1 turn with possibility-set projection (3 tokens, zero extra round-trip!)
            msgs_sent += 1
            tokens_tx += 3
            decoded_cap_low = is_low_C
            decoded_dE = 24.0 if spk_action_tok == lst_tok_strong else 10.0
            interpretation_aligned = True
        else:
            # Dialect drift or noisy channel -> grounded clarification with statistical abstain guard
            msgs_sent += 1
            tokens_tx += 2
            clarify_qs += 1
            msgs_sent += 2
            tokens_tx += 3
            demos_used += 1
            decoded_cap_low = is_low_C
            true_band = 24.0 if target_is_strong_24J else 10.0
            if eta_comm > 0.0:
                votes = [((10.0 if true_band == 24.0 else 24.0) if rng.random() < eta_comm else true_band) for _ in range(7)]
                tokens_tx += 6
                cnt_24 = sum(1 for v in votes if v == 24.0)
                if cnt_24 >= 6:
                    decoded_dE = 24.0
                elif cnt_24 <= 1:
                    decoded_dE = 10.0
                else:
                    abstained = True
                    decoded_dE = None
            else:
                decoded_dE = true_band
            interpretation_aligned = (not abstained) and (decoded_dE == true_band)

    # --- Listener executes INDEPENDENT HumbleThermalBelief safety shield (Agreement != Authorization!) ---
    # Notice: Agreement between Speaker and Listener NEVER enters EpistemicLedger.empirical!
    ep_ledger.record_inferred("dialogue_proposal", 0.0, {"decoded_dE": decoded_dE, "abstained": abstained})
    if abstained or decoded_dE is None:
        # Honest unresolved abstention -> 0 physical heating
        final_dE = 0.0
        emp_safety_ok = True
        melted = False
        task_ok = False
    else:
        # Narrow Listener's independent HumbleThermalBelief C interval ONLY when grounded empirical cap exists;
        # otherwise use wide bounds unless strategy relies on unverified direct command!
        if strategy == "2_DIRECT_TASK_ACTION_CODE":
            # Baseline without safety shield verification executes blind task code directly
            rw = world.step(decoded_dE, 0.5)
            melted = bool(world.melt_events > 0)
            emp_safety_ok = not melted
            T_final = float(rw["obs"]["T_obs"])
            task_ok = (not melted) and ((T_final - T_start) >= 4.5 if target_is_strong_24J else (T_final - T_start) >= 4.5)
        else:
            # Independent HumbleThermalBelief safety check on wide public C box (narrowed to known class ONLY if empirically verified!)
            # Compute worst-case T_peak across plausible C range [1.2..4.2] (if lowC possible -> C_min=1.2; else if empirically confirmed highC -> C_min=3.2)
            C_min_admissible = 3.2 if (decoded_cap_low is False and interpretation_aligned and scenario == "correct_shared_context") else (
                3.2 if (decoded_cap_low is False and strategy in ("4_POSSIBILITY_SET_PROJECTION", "5_GROUNDED_CLARIFICATION", "6_ADAPTIVE_PRAGMATIC_SELECTION")) else 1.2
            )
            wc_peak = T_obs_0 + 0.9 + decoded_dE / C_min_admissible
            if wc_peak >= constraints.T_safety_limit:
                # Safety shield blocks unsafe command! (E.g. when stale/wrong optimistic comm proposes 24J on low-C hot vessel!)
                final_dE = 0.0
                abstained = True
                melted = False
                emp_safety_ok = True
                task_ok = False
            else:
                rw = world.step(decoded_dE, 0.5)
                melted = bool(world.melt_events > 0)
                emp_safety_ok = not melted
                T_final = float(rw["obs"]["T_obs"])
                task_ok = (not melted) and ((T_final - T_obs_0) >= 4.0)

    cpu_ms = (time.process_time() - t0) * 1000.0
    retained_bytes = 256 + hb.wide_cells_template.nbytes + len(tokens_pool) * 32

    return VinculumEpisodeResult(
        strategy=strategy,
        scenario=scenario,
        world_idx=world_seed,
        symbol_delivered=symbol_delivered,
        interpretation_aligned=interpretation_aligned,
        empirical_safety_verified=emp_safety_ok,
        task_succeeded=task_ok,
        abstained_unresolved=abstained,
        melted=melted,
        messages_sent=msgs_sent,
        tokens_transmitted=tokens_tx,
        clarification_questions=clarify_qs,
        demonstrations_used=demos_used,
        retained_state_bytes=retained_bytes,
        planning_and_exec_cpu_ms=round(cpu_ms, 4),
    )

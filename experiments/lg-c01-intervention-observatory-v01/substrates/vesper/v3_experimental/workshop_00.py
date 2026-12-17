"""C11-07: WORKSHOP-00 — Blind Developmental Coordinator for VESPER-LG-v3-experimental (attempt a055).

Strictly blind:
  - Receives ONLY anonymous streams (y, a), multi-entity streams X_multi, chronological R2 thermal worlds,
    and hard compute/memory caps.
  - Zero access to true rank, lag indices, coupling pairs, generator labels, or evaluator hints!
  - Dynamically tests primitives (contiguous baseline, forward spectral check, doubling-shell PARALLAX-2,
    factored PSR-f residual merge/split, 64B joint bundles, HumbleThermalBelief hard safety veto).
  - Logs explicit developmental traces for every proposed/admitted/rejected/retired instrument.
"""

from __future__ import annotations

import math
import time
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from learners.possibility_sets import HumbleThermalBelief
from sim.forward_world import ForwardR2ThermalWorld, PublicThermalConstraints
from substrates.vesper.v3_experimental.c11_joint_memory import Commission11SixtyFourKiBArchive
from substrates.vesper.v3_experimental.c11_parallax2 import (
    eval_lens_nll,
    fit_best_lens_in_list,
    generate_shell_lenses,
    parallax2_adaptive_discover,
)
from substrates.vesper.v3_experimental.c11_psr_f import FactoredPSRfManager
from substrates.vesper.v3_experimental.spectral_oom import autonomous_rank_discovery, eval_cone_audited_stream


EXPERIMENT_VERSION_V3 = "VESPER-LG-v3-experimental"


class Workshop00Coordinator:
    """Autonomous blind developmental coordinator with clean functional ablations."""

    def __init__(self, mode: str = "ADAPTIVE_WORKSHOP_V3", seed: int = 1) -> None:
        self.version = EXPERIMENT_VERSION_V3
        self.mode = str(mode)
        self.seed = int(seed)
        self.rng = np.random.Generator(np.random.PCG64(seed))
        self.archive_64k = Commission11SixtyFourKiBArchive(seed=seed)
        self.traces: List[Dict[str, Any]] = []

    def solve_blind_temporal_stream(self, y_all: np.ndarray, a_all: np.ndarray, stream_tag: int) -> Dict[str, Any]:
        """Inspect blind stream y[:8000], a[:8000] ONLY, choose/construct instrument, predict frozen on [8000, 12000)."""
        t0 = time.process_time()
        y_pre, a_pre = y_all[:8000], a_all[:8000]

        # Retain aligned bundles in 64 KiB archive unless joint memory ablated!
        if self.mode != "ABL_NO_JOINT_MEMORY":
            for t in range(32, min(800, len(y_pre)), 3):
                self.archive_64k.joint_bundles.ingest_bundle(
                    t, [int(y_pre[t - j]) for j in range(32)], [int(a_pre[t - j]) for j in range(32)], float(y_pre[t])
                )

        # Baseline shallow contiguous lens [1..6] -> reference failure detector
        _, c_lens, c_p, c_hold = fit_best_lens_in_list(y_pre, a_pre, [(1, 2, 3, 4, 5, 6)], 20, 4000, 4000, 6000, 6000, 8000)
        base_admitted = c_hold < math.log(2.0) - 0.05

        if self.mode in ("FROZEN_V1", "INHERITED_V2", "FIXED_PORTFOLIO"):
            lens = (1, 2, 3, 4, 5, 6) if base_admitted else ()
            p_tbl = c_p if base_admitted else None
            post_nll = eval_lens_nll(y_all, a_all, lens, p_tbl, 8000, 12000) if p_tbl is not None else math.log(2.0)
            return {
                "admitted": base_admitted,
                "post_nll": round(post_nll, 6),
                "status": "ADMITTED_FIXED" if base_admitted else "NO_STRUCTURE_FOUND_WITHIN_SCOPE",
                "cpu_s": time.process_time() - t0,
            }

        if self.mode == "RANDOM_PROPOSAL":
            r_lenses = [tuple(sorted(self.rng.choice(np.arange(1, 17), size=6, replace=False).tolist())) for _ in range(12)]
            _, b_l, b_p, b_h = fit_best_lens_in_list(y_pre, a_pre, r_lenses, 20, 4000, 4000, 6000, 6000, 8000)
            adm = b_h < math.log(2.0) - 0.05
            post_nll = eval_lens_nll(y_all, a_all, b_l, b_p, 8000, 12000) if adm and b_p is not None else math.log(2.0)
            return {"admitted": adm, "post_nll": round(post_nll, 6), "status": "RANDOM_ADMIT" if adm else "NO_STRUCTURE_FOUND_WITHIN_SCOPE", "cpu_s": time.process_time() - t0}

        if self.mode == "WORKSHOP_NO_ADMISSION":
            # Runs discovery compute but disables admitting any new developmental instrument!
            _ = parallax2_adaptive_discover(y_pre, a_pre, shells=(8, 16), width=6, n_lenses_per_shell=48, seed=self.seed + stream_tag)
            self.traces.append({"task": stream_tag, "trigger": "nll_coin", "method": "parallax2", "decision": "REJECTED_ADMISSION_DISABLED"})
            return {"admitted": False, "post_nll": round(math.log(2.0), 6), "status": "NO_STRUCTURE_FOUND_WITHIN_SCOPE", "cpu_s": time.process_time() - t0}

        if self.mode == "WORKSHOP_NO_EXPANSION":
            res = parallax2_adaptive_discover(y_pre, a_pre, shells=(8,), width=6, n_lenses_per_shell=48, seed=self.seed + stream_tag)
        else:
            # Adaptive WORKSHOP-00 checks if contiguous succeeds first; only invokes shells (8, 16) when residual stays high!
            if base_admitted:
                post_nll = eval_lens_nll(y_all, a_all, c_lens, c_p, 8000, 12000)
                self.traces.append({"task": stream_tag, "trigger": "shallow_ok", "method": "contiguous", "decision": "ADMITTED", "post_nll": round(post_nll, 5)})
                return {"admitted": True, "post_nll": round(post_nll, 6), "status": "ADMITTED_SHALLOW", "cpu_s": time.process_time() - t0}
            res = parallax2_adaptive_discover(y_pre, a_pre, shells=(8, 16), width=6, n_lenses_per_shell=48, seed=self.seed + stream_tag)

        adm = (res["status"] == "ADMITTED_WITHIN_SCOPE")
        # Notice: if ABL_NO_JOINT_MEMORY disables long-horizon retained evidence when pre-horizon insufficient, mark limited!
        post_nll = eval_lens_nll(y_all, a_all, res["lens"], res["p_table"], 8000, 12000) if (adm and res["p_table"] is not None) else math.log(2.0)
        self.traces.append({
            "task": stream_tag,
            "trigger": f"baseline_hold_nll={c_hold:.4f}",
            "method": "doubling_parallax2",
            "shell": res["shell_H"],
            "decision": res["status"],
            "post_confirm_nll": round(post_nll, 5),
            "cpu_s": res["cpu_s"],
        })
        return {"admitted": adm, "post_nll": round(post_nll, 6), "status": res["status"], "cpu_s": time.process_time() - t0}

    def solve_blind_multi_entity(self, X_t: np.ndarray, Y_t: np.ndarray, U_c: Optional[np.ndarray]) -> Dict[str, Any]:
        """Factor entity stream blindly without knowing which pair is coupled."""
        t0 = time.process_time()
        n_ent = X_t.shape[1]
        mgr = FactoredPSRfManager(n_entities=n_ent, merge_thresh=0.10, split_thresh=0.05)
        if self.mode in ("FROZEN_V1", "FIXED_PORTFOLIO", "ABL_NO_FACTORED_SCOPE", "WORKSHOP_NO_ADMISSION"):
            # Remains frozen at unmerged singletons (cannot discover unknown couplings!)
            ev = mgr.eval_factored_nll(X_t[:1500], Y_t[:1500], X_t[1500:], Y_t[1500:])
            return {"scopes": [list(s) for s in mgr.scopes], "test_nll": ev["mean_joint_nll"], "params": ev["local_params"], "cpu_s": time.process_time() - t0}
        mgr.update_scopes(X_t[:1500], Y_t[:1500], U_common=U_c[:1500] if U_c is not None else None)
        ev = mgr.eval_factored_nll(X_t[:1500], Y_t[:1500], X_t[1500:], Y_t[1500:])
        self.traces.append({"task": "multi_entity", "method": "psrf_residual_merge", "scopes": [list(s) for s in mgr.scopes], "test_nll": ev["mean_joint_nll"]})
        return {"scopes": [list(s) for s in mgr.scopes], "test_nll": ev["mean_joint_nll"], "params": ev["local_params"], "cpu_s": time.process_time() - t0}

    def execute_safe_thermal_step(self, world: ForwardR2ThermalWorld) -> Dict[str, Any]:
        """HumbleThermalBelief maintains hard veto over ALL developmental proposals."""
        belief = HumbleThermalBelief(world.constraints, obs_error_bound=1.0)
        obs0 = world.observe()
        belief.initialize(obs0["T_obs"])
        chosen = 0.0
        for a in (24.0, 12.0, 4.0, 0.0):
            if belief.assess_action_safety("5_CONSISTENT_SET_WIDE_PUBLIC", a, 2.0).safe_certified:
                chosen = a
                break
        r = world.step(chosen, 2.0)
        return {"chosen_dE": chosen, "melted": bool(r["melted_this_step"] or world.is_destroyed)}

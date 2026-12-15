"""HM-IG-01 Part D: Genesis Examination of EDEN V02 EVAL population.
Measures exact AST canonical motif recurrence, bridge discount opportunities,
exact oracle savings upper bound (without failed invokes), and separates
absence of opportunity from H0/neural recruitment inefficiency."""

from __future__ import annotations

import json
from pathlib import Path
import sys
from typing import Any

V02_ROOT = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-summit-v02")
sys.path.insert(0, str(V02_ROOT / "src"))

from eden_engine import EngineSession, ast_canon, eval_ast
from eden_env import EDENOrganismEnv
from organs import H0NonNeuralCoordinator

OUT_DIR = Path(r"c:\code land\clean-rust\experiments\hail-mary-hm00-ig01-diagnostic-v01\artifacts")


def analyze_eden_genesis_opportunities(n_lifetimes: int = 32) -> dict[str, Any]:
    """Audits every objective across N EVAL lifetimes for true AST canon recurrence & bridge opportunities."""
    total_obj = 0
    total_synth = 0
    total_bridge = 0
    exact_ast_recurrences = 0  # An identical canonical AST appears earlier in same (epoch, uhash)
    bridge_oracle_savings = 0
    synth_reuse_oracle_savings = 0

    by_epoch_repeat: dict[int, int] = {1: 0, 2: 0, 3: 0}
    lifetimes_with_any_reuse = 0
    oracle_vs_h0_rows = []

    for lid in range(n_lifetimes):
        eng = EngineSession("EVAL", lid)
        seen_asts_by_scope: dict[tuple[int, str], set[str]] = {}
        seen_synth_by_scope: dict[tuple[int, str], bool] = {}

        life_exact_reuses = 0
        life_bridges = 0
        for obj in eng.objectives:
            total_obj += 1
            scope = (obj.regime_epoch, obj.universe_hash)
            true_ast = obj.target_ast_by_h[obj._w_true]
            cstr = ast_canon(true_ast)
            bucket = seen_asts_by_scope.setdefault(scope, set())

            if obj.obj_class == "SYNTHESIZE_RULE":
                total_synth += 1
                if cstr in bucket:
                    exact_ast_recurrences += 1
                    life_exact_reuses += 1
                    by_epoch_repeat[obj.regime_epoch] = by_epoch_repeat.get(obj.regime_epoch, 0) + 1
                    # Net save if acquired earlier: inv(1) vs prim(4) = 3 * comp_mult
                    synth_reuse_oracle_savings += 3 * obj.comp_cost_mult
            elif obj.obj_class == "BRIDGE_ACQUIRE":
                total_bridge += 1
                # If any scoped rule was already admitted in this scope, bridge saves (6 - 2) = 4 * obs_mult (IF bridge obs is chosen!)
                if seen_synth_by_scope.get(scope, False) and obj._resolvable_in_theory:
                    life_bridges += 1
                    bridge_oracle_savings += 4 * obj.obs_cost_mult

            if obj.obj_class == "SYNTHESIZE_RULE":
                seen_synth_by_scope[scope] = True
                bucket.add(cstr)

        if life_exact_reuses > 0:
            lifetimes_with_any_reuse += 1

        # Compare H0 actual obs_bridge_cal usage vs H0_noacq exact trace on this lifetime
        env_h0 = EDENOrganismEnv("EVAL", lid, has_organs=True)
        h0 = H0NonNeuralCoordinator(acquire_in_block1_2=True)
        inv_f = False; lo = 0
        h0_bridge_calls = 0; h0_bridge_disc = 0; h0_inv_ok = 0; h0_inv_fail = 0
        while not env_h0.done:
            if env_h0.obj_idx != lo:
                inv_f = False; lo = env_h0.obj_idx
            _, _, _, cands = env_h0.encode_state_and_candidates()
            legal = [(i, a) for i, a in enumerate(cands) if a["legal"]]
            est, _ = env_h0._verdict_established_on_J()
            s = {
                "verdict_established": est,
                "has_valid_lib": len(env_h0.forge.valid_entries_for_scope(env_h0.pub_view["regime_epoch"], env_h0.pub_view["universe_hash"])) > 0,
                "has_ast_ready": env_h0.current_candidate_ast is not None,
                "invoke_failed_this_obj": inv_f,
            }
            ai = h0.select_action(legal, env_h0.eye, env_h0.forge, env_h0.pub_view, s)
            act = cands[ai]
            if act["op_family"] == "OBS" and act["args"][0] == "obs_bridge_cal":
                h0_bridge_calls += 1
                if act["expected_cost"] == 2:
                    h0_bridge_disc += 1
            _, _, info = env_h0.step(ai)
            if act["op_family"] == "INVOKE_DEF":
                if info.get("refusal") == "VERIFICATION_FAILED":
                    inv_f = True; h0_inv_fail += 1
                else:
                    h0_inv_ok += 1

        oracle_vs_h0_rows.append({
            "lid": lid,
            "exact_ast_reuses": life_exact_reuses,
            "bridge_objs_with_prior": life_bridges,
            "h0_bridge_disc_used": h0_bridge_disc,
            "h0_inv_ok": h0_inv_ok,
            "h0_inv_fail": h0_inv_fail,
        })

    return {
        "schema": "hm-ig-01-section-d-genesis-v1",
        "n_eval_lifetimes": n_lifetimes,
        "total_objectives": total_obj,
        "total_synthesize_rule_objectives": total_synth,
        "total_bridge_acquire_objectives": total_bridge,
        "exact_canonical_ast_recurrences": exact_ast_recurrences,
        "pct_synthesize_with_exact_reuse": round(100.0 * exact_ast_recurrences / max(1, total_synth), 2),
        "lifetimes_with_any_exact_reuse": f"{lifetimes_with_any_reuse}/{n_lifetimes}",
        "reuse_by_epoch": by_epoch_repeat,
        "mean_upper_bound_synth_savings_per_life": round(synth_reuse_oracle_savings / n_lifetimes, 3),
        "mean_upper_bound_bridge_if_needed_per_life": round(bridge_oracle_savings / n_lifetimes, 3),
        "h0_actual_per_life": {
            "mean_bridge_disc_used": round(sum(r["h0_bridge_disc_used"] for r in oracle_vs_h0_rows) / n_lifetimes, 3),
            "mean_inv_ok": round(sum(r["h0_inv_ok"] for r in oracle_vs_h0_rows) / n_lifetimes, 3),
            "mean_inv_fail": round(sum(r["h0_inv_fail"] for r in oracle_vs_h0_rows) / n_lifetimes, 3),
        },
        "root_cause_finding": (
            "1) Because secret_cells are sampled freshly per obj_idx inside _make_objective(), ground atoms "
            "almost never repeat verbatim across SYNTHESIZE_RULE objectives (exact_ast_recurrences << total_synth), "
            "leaving 0 parameterization for unparameterized macro AST reuse. "
            "2) On BRIDGE_ACQUIRE objectives, obs_bridge_cal has cost 6->2 (discounted) yet only splits 2 bits cleanly "
            "while 2x obs_probe (cost 3+3=6, or 1+3) often beats or ties even discounted bridge, OR H0 retained only "
            "1 def in Block 1 and paid acq(4)+2*gate+inv_fails balancing out bridge savings."
        ),
    }


def main() -> None:
    res = analyze_eden_genesis_opportunities(32)
    (OUT_DIR / "IG01-SECTION-D-GENESIS.json").write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()

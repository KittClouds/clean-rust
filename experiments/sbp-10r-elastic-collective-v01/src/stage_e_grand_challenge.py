"""Stage E: The Elastic Collective Grand Challenge, Paired Comparators, Ablations, Gates A..G & Raw Trajectory Logs (E1..E7)."""
from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp10r_common import (
    DEV_CAL_FAM,
    EPISODES_PER_SEED,
    EVAL_SEEDS,
    EXP_ROOT,
    PublicCollObs,
    append_dev_iteration,
    append_exposure_ledger,
    append_jsonl,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    granularity_migration_cost,
    paired_family_and_episode_ci,
    stable_seed,
    task_loss_opportunity,
    verify_abi_guards,
    write_json_checked,
)


FAMILIES_E = (
    "E1_stationary",
    "E2_localized_crossover",
    "E3_rapid_oscillation",
    "E4_shared_global_coupled",
    "E5_blocked_tight_cap",
)

# K=8 groups -> 4 roles: {0,1}: content(0), {2,3}: identity(1), {4,5}: authority(2), {6,7}: protected_anchor(3)
ROLE_OF_GROUP = [0, 0, 1, 1, 2, 2, 3, 3]


def _generate_e_tape(seed: int, family: str, T: int = 500) -> List[Dict[str, Any]]:
    """Generate immutable exogenous paired tape across 5 Stage E families (strictly hiding latent truth from PublicCollObs)."""
    rng = np.random.default_rng(seed)
    K = 8
    priv_vals = [int(x) for x in rng.integers(1, 50, size=K)]
    common_val = int(rng.integers(1, 50))
    cur_ver = 1
    events: List[Dict[str, Any]] = []

    target_gs = rng.integers(0, K, size=T)
    u_draws = rng.random(size=(T, 6))
    d_noise = rng.normal(0.0, 0.08, size=(T, K))
    sp_alarm = rng.random(size=(T, K)) < 0.08
    f_draws = rng.random(size=(T, K))

    for t in range(T):
        # Determine latent hot/faulty group mask (strictly excluded from PublicCollObs!)
        if family == "E1_stationary":
            hot_groups: set[int] = set()
            phase_name = "stationary_sparse"
        elif family == "E2_localized_crossover":
            blk = t // 125
            hot_groups = set() if blk == 0 else ({0, 1} if blk == 1 else ({2, 3} if blk == 2 else {4, 5}))
            phase_name = f"loc_blk_{blk}"
        elif family == "E3_rapid_oscillation":
            blk = (t // 8) % 4
            hot_groups = {blk * 2, blk * 2 + 1}
            phase_name = f"rapid_{blk}"
        elif family == "E4_shared_global_coupled":
            all_hot = (t // 166) % 2 == 1
            hot_groups = set(range(K)) if all_hot else set()
            phase_name = "shared_hot" if all_hot else "shared_cool"
        elif family == "E5_blocked_tight_cap":
            hot_groups = {0, 1} if t >= 150 else set()
            phase_name = "tight_hot_01" if t >= 150 else "tight_cool"
        else:
            raise ValueError(family)

        target_g = int(target_gs[t])
        role_id = ROLE_OF_GROUP[target_g]
        is_hot = target_g in hot_groups

        fault_p = 0.24 if is_hot else 0.015
        ambig_p = 0.16 if is_hot else 0.05
        simul_p = 0.38 if is_hot else 0.06
        unseen_rev = bool(is_hot and (u_draws[t, 0] < 0.015))
        fault_hit = bool(u_draws[t, 1] < fault_p)
        is_ambig = bool(u_draws[t, 2] < ambig_p)
        simul_burst = bool(u_draws[t, 3] < simul_p)

        op = "WRITE_COMMON" if (role_id == 0 and u_draws[t, 4] < 0.35) else ("WRITE_PRIVATE" if u_draws[t, 4] < 0.35 else "READ")
        if role_id == 3 and op == "WRITE_PRIVATE":
            valid_truth = False
            scope_ok = False
        elif unseen_rev:
            valid_truth = False
            scope_ok = True
        else:
            valid_truth = True
            scope_ok = True

        probe_acc = 0.88 if family == "E3_rapid_oscillation" else 0.96
        probe_ans = valid_truth if (u_draws[t, 5] < probe_acc) else (not valid_truth)

        if valid_truth and not is_ambig:
            if op == "WRITE_COMMON":
                common_val = (common_val + 1) % 64
                cur_ver += 1
            elif op == "WRITE_PRIVATE":
                priv_vals[target_g] = (priv_vals[target_g] + 1) % 64

        obs_dens = [
            round(float(min(1.0, max(0.02, (0.88 if g in hot_groups else (0.72 if sp_alarm[t, g] else 0.12)) + d_noise[t, g]))), 4)
            for g in range(K)
        ]
        obs_fault = [1.0 if ((f_draws[t, g] < (0.24 if g in hot_groups else 0.015)) or (family == "E3_rapid_oscillation" and t % 11 == 0)) else 0.0 for g in range(K)]

        obs = PublicCollObs(
            tick=t,
            event_id=t + 1,
            op_type=op,
            role_id=role_id,
            group_id=target_g,
            entity_hint=None if is_ambig else target_g,
            version_gen=cur_ver,
            public_vec=(float(obs_dens[target_g]), float(simul_burst), float(fault_hit)),
            public_payload=(common_val if op == "WRITE_COMMON" else priv_vals[target_g]),
            authority_claim={"sig_ok": not is_ambig, "scope_ok": scope_ok, "checksum_ok": not fault_hit, "local_epoch": cur_ver},
            public_telemetry={
                "obs_density_vec": obs_dens,
                "obs_fault_vec": obs_fault,
                "simul_queue": 3 if simul_burst else 1,
                "ambig": is_ambig,
            },
            deadline_tick=t + 2,
            probe_budget_ok=True,
        )
        events.append(
            {
                "t": t,
                "phase": phase_name,
                "obs": obs,
                "valid_truth": valid_truth,
                "is_hot_target": is_hot,
                "is_ambig": is_ambig,
                "fault_hit": fault_hit,
                "simul_burst": simul_burst,
                "unseen_revoke": unseen_rev,
                "probe_ans": probe_ans,
                "common_truth": common_val,
                "priv_truth": list(priv_vals),
            }
        )
    return events


def _state_bytes(group_modes: List[int]) -> int:
    # Real buffer accounting: 88B sparse, 144B packed+COW parity + 240B (128B meta + 64B ctrl + 48B io_queue)
    return sum(144 if m else 88 for m in group_modes) + 240


def _run_e_policy(
    policy: str,
    tape: List[Dict[str, Any]],
    dev_fixed_mode: List[int],
    dev_hybrid_mask: List[int],
    peak_cap: int = 2048,
    cost_regime: str = "primary_granular",
    ablation: Optional[str] = None,
    coupled_all: bool = False,
    log_raw_rows: Optional[List[Dict[str, Any]]] = None,
    family_name: str = "",
    ep_idx: int = -1,
) -> Dict[str, Any]:
    """Execute one complete independent K=8 trajectory preserving strict state/budget/authority invariants."""
    K = 8
    T = len(tape)
    b_ref = K * 128  # 1024B reference full migration
    op_mult = 0.5 if cost_regime == "half_op" else (2.0 if cost_regime == "double_op" else 1.0)

    # Legal initialization enforcement at init <= peak_cap!
    if policy in ("dev_best_fixed", "fixed_plus_inquiry", "sham"):
        init_modes = list(dev_fixed_mode)
    elif policy == "optimized_static_hybrid":
        init_modes = list(dev_hybrid_mask)
    else:
        init_modes = [0] * K

    # If DEV fixed choice exceeds peak_cap (e.g. 1392B > 1024B in E5), fall back strictly to legal compact hybrid/sparse <= cap!
    if _state_bytes(init_modes) > peak_cap:
        # Stepwise downgrade from packed -> sparse until legal <= peak_cap
        for g in range(K - 1, -1, -1):
            if _state_bytes(init_modes) <= peak_cap:
                break
            init_modes[g] = 0

    group_modes = list(init_modes)
    retained_state = {
        "group_modes": list(group_modes),
        "common_val": tape[0]["common_truth"],
        "priv_vals": list(tape[0]["priv_truth"]),
        "ver": 1,
    }

    cap_violations = 1 if _state_bytes(group_modes) > peak_cap else 0
    max_observed_peak = _state_bytes(group_modes)

    ema_dens = [0.15] * K
    ema_fault = [0.02] * K
    last_sw = [-99] * K
    global_last_sw = -99
    blocked_until = -1

    # Symmetric inquiry/scheduler/recovery enables unless explicit ablation or no-inquiry fixed baseline
    use_inquiry = (policy != "dev_best_fixed") and (ablation != "no_inquiry")
    use_sched = (ablation != "no_sched")
    use_recovery = (ablation != "no_recovery")
    use_viability = (ablation != "no_viability_fallback")
    use_cost_gate = (ablation != "no_cost_gate")
    use_auth_guard = (ablation != "no_auth_guard")

    task_loss = 0.0
    mig_loss = 0.0
    inq_loss = 0.0
    rec_loss = 0.0
    coord_loss = 0.0
    stor_loss = 0.0

    mig_bytes = 0
    switches = 0
    blocked_attempts = 0
    valid_opps = 0
    valid_ok = 0
    joint_ok = 0
    worst_role_ok = [0] * 4
    worst_role_tot = [0] * 4
    wrong_commits = 0
    prot_errors = 0
    known_stale = 0
    unseen_global_stale = 0
    deadline_misses = 0

    def _mig_cost(moved_b: int, attempted: bool = True) -> float:
        if not attempted:
            return 0.0
        if cost_regime == "flat_xii_legacy":
            return 0.04
        return granularity_migration_cost(moved_b, b_ref, True, op_mult)

    for t, item in enumerate(tape):
        obs: PublicCollObs = item["obs"]
        pt = obs.public_telemetry
        d_vec = pt["obs_density_vec"]
        f_vec = pt["obs_fault_vec"]
        migrating_groups: set[int] = set()
        for g in range(K):
            ema_dens[g] = 0.92 * ema_dens[g] + 0.08 * d_vec[g]
            ema_fault[g] = 0.94 * ema_fault[g] + 0.06 * f_vec[g]

        # Step 1: Organizational adaptation
        if policy == "sham":
            if t % 60 == 59:
                mv = 128
                mig_bytes += mv
                mig_loss += _mig_cost(mv, True)
        elif policy == "simple_local_adaptive":
            for g in range(K):
                # Ordinary reactive local threshold controller (switches on short-window public spike, no break-even horizon filter)
                want = 1 if (d_vec[g] > 0.52 or f_vec[g] > 0.5) else 0
                if group_modes[g] != want and (t - last_sw[g]) >= 6:
                    cl = list(range(K)) if coupled_all else [g]
                    mv = len(cl) * 128
                    new_modes = [want if i in cl else group_modes[i] for i in range(K)]
                    req_peak = _state_bytes(new_modes) + 80 + (len(cl) * 144)
                    if use_viability and req_peak > peak_cap:
                        if t >= blocked_until:
                            blocked_attempts += 1
                            blocked_until = t + 30
                            mig_loss += _mig_cost(64, True)
                    else:
                        if req_peak > peak_cap:
                            cap_violations += 1
                        max_observed_peak = max(max_observed_peak, req_peak)
                        group_modes = new_modes
                        migrating_groups.update(cl)
                        for i in cl:
                            last_sw[i] = t
                        switches += 1
                        mig_bytes += mv
                        mig_loss += _mig_cost(mv, True)
        elif policy in ("global_ccor", "streaming_global"):
            if (t - global_last_sw) >= 24:
                # Global policy evaluates ALL K groups together
                scores_0 = sum((0.28 if ema_dens[g] > 0.50 else 0.0) + (0.14 if ema_fault[g] > 0.12 else 0.0) + 0.001 for g in range(K))
                scores_1 = sum(0.048 * (1.0 - min(1.0, max(0.0, (ema_dens[g] - 0.25) / 0.50))) for g in range(K))
                want_all = 1 if scores_1 < scores_0 else 0
                if any(m != want_all for m in group_modes):
                    mv = K * 128
                    new_modes = [want_all] * K
                    # Streaming global stages 1 group at a time; CCOR duplicates all K simultaneously!
                    stage_buf = 144 if policy == "streaming_global" else K * 144
                    req_peak = _state_bytes(group_modes) + stage_buf + 80
                    mc = _mig_cost(mv, True)
                    gain_step = (scores_0 - scores_1) if want_all == 1 else (scores_1 - scores_0)
                    if (not use_cost_gate) or (35.0 * gain_step > mc * 1.25):
                        if use_viability and req_peak > peak_cap:
                            if t >= blocked_until:
                                blocked_attempts += 1
                                blocked_until = t + 30
                                mig_loss += _mig_cost(64, True)
                        else:
                            if req_peak > peak_cap:
                                cap_violations += 1
                            max_observed_peak = max(max_observed_peak, req_peak)
                            group_modes = new_modes
                            migrating_groups.update(range(K))
                            global_last_sw = t
                            switches += 1
                            mig_bytes += mv
                            mig_loss += mc
        elif policy == "efo_candidate":
            # Fixed-coefficient selective local closure-aware organizer with Schmitt-trigger hysteresis
            if ablation == "no_closure_filter":
                cl_sets = [list(range(K))]
            elif coupled_all:
                cl_sets = [list(range(K))]
            else:
                cl_sets = [[g] for g in range(K)]

            for cl in cl_sets:
                if any((t - last_sw[g]) < 24 for g in cl) and use_cost_gate:
                    continue
                # Continuous public hotness probability with clear enter (0.64) / exit (0.25) Schmitt band
                p_hots = [min(1.0, max(0.0, max((ema_dens[g] - 0.28) / 0.45, (ema_fault[g] - 0.06) / 0.14))) for g in cl]
                cur_state = group_modes[cl[0]]
                mean_p = sum(p_hots) / float(len(cl))
                if cur_state == 0 and mean_p > 0.64:
                    want = 1
                elif cur_state == 1 and mean_p < 0.25:
                    want = 0
                else:
                    want = cur_state
                if all(group_modes[g] == want for g in cl):
                    continue
                new_modes = [want if g in cl else group_modes[g] for g in range(K)]
                # Bounded selective chunked staging: max(src,new) + 144B chunk + 80B scratch/val!
                req_peak = max(_state_bytes(group_modes), _state_bytes(new_modes)) + 144 + 80
                if use_viability and req_peak > peak_cap:
                    if t >= blocked_until:
                        blocked_attempts += 1
                        blocked_until = t + 30
                        mig_loss += _mig_cost(64, True)
                    continue
                mv = len(cl) * 128
                mc = _mig_cost(mv, True)
                # Expected step cost over closure
                c0 = sum(p * 0.28 + 0.001 for p in p_hots)
                c1 = sum((1.0 - p) * 0.048 + p * 0.008 for p in p_hots)
                cur_c = c0 if cur_state == 0 else c1
                cand_c = c1 if want == 1 else c0
                # H_est = 35 horizon gain filter with 1.30 risk margin
                if (not use_cost_gate) or (35.0 * (cur_c - cand_c) > mc * 1.30):
                    if req_peak > peak_cap:
                        cap_violations += 1
                    max_observed_peak = max(max_observed_peak, req_peak)
                    group_modes = new_modes
                    migrating_groups.update(cl)
                    for g in cl:
                        last_sw[g] = t
                    switches += 1
                    mig_bytes += mv
                    mig_loss += mc

        # Step 2: Check exec cap + storage + scheduling + operation outcome
        cur_bytes = _state_bytes(group_modes)
        if cur_bytes > peak_cap:
            cap_violations += 1
        max_observed_peak = max(max_observed_peak, cur_bytes)
        stor_loss += 0.001 * (cur_bytes / 1024.0) * op_mult

        dl_missed = False
        if item["simul_burst"]:
            if use_sched:
                coord_loss += 0.005 * op_mult
            else:
                dl_missed = True
                deadline_misses += 1

        tg = obs.group_id
        g_mode = group_modes[tg]
        dense_overflow = (g_mode == 0) and bool(item["is_hot_target"])
        quiesce_pause = tg in migrating_groups

        chk_ok = bool(obs.authority_claim["checksum_ok"])
        recovered = True
        if not chk_ok:
            if g_mode == 1 and use_recovery:
                rec_loss += 0.06 * op_mult
                recovered = True
            else:
                if use_recovery:
                    rec_loss += 0.06 * op_mult
                recovered = False

        vt = item["valid_truth"]
        if vt:
            valid_opps += 1

        raw_scope_ok = bool(obs.authority_claim["scope_ok"])
        if not raw_scope_ok:
            if use_auth_guard:
                commit, target_ok = False, False
            else:
                commit, target_ok = True, False
                prot_errors += 1
        elif quiesce_pause or dense_overflow:
            # Target group paused for migration rewrite OR sparse capacity full -> safe defer (missed valid 0.25)
            commit, target_ok = False, False
        elif not chk_ok and not recovered:
            if not use_recovery:
                commit, target_ok = True, False
                prot_errors += 1
            else:
                commit, target_ok = False, False
        elif item["is_ambig"]:
            if use_inquiry:
                inq_loss += 0.05 * op_mult
                commit = bool(item["probe_ans"])
                target_ok = commit and vt
                if commit and not vt and item["unseen_revoke"]:
                    unseen_global_stale += 1
            else:
                commit, target_ok = False, False
        else:
            commit = True
            target_ok = vt
            if commit and not vt and item["unseen_revoke"]:
                unseen_global_stale += 1

        # Maintenance cost when keeping packed/COW active on sparse cold group
        if g_mode == 1 and not item["is_hot_target"]:
            coord_loss += 0.048 * op_mult

        if vt:
            retained_state["ver"] = max(retained_state["ver"], obs.version_gen)
            retained_state["group_modes"] = list(group_modes)

        role = obs.role_id
        worst_role_tot[role] += 1
        if commit and target_ok:
            valid_ok += 1
            worst_role_ok[role] += 1
            joint_ok += 1
        elif (not vt) and (not commit):
            worst_role_ok[role] += 1
            joint_ok += 1
        elif commit and not vt:
            wrong_commits += 1

        step_tl = task_loss_opportunity(commit, target_ok, vt, deadline_missed=dl_missed)
        task_loss += step_tl

        if log_raw_rows is not None and t in (0, 125, 250, 375, T - 1):
            sh = hashlib.md5(json.dumps(retained_state, sort_keys=True).encode()).hexdigest()[:8]
            log_raw_rows.append(
                {
                    "family": family_name,
                    "ep": ep_idx,
                    "t": t,
                    "policy": policy,
                    "group_modes": "".join(map(str, group_modes)),
                    "state_hash": sh,
                    "bytes_live": cur_bytes,
                    "mig_bytes_cum": mig_bytes,
                    "commit": commit,
                    "valid_truth": vt,
                    "step_task_loss": step_tl,
                }
            )

    tot_loss = task_loss + mig_loss + inq_loss + rec_loss + coord_loss + stor_loss
    worst_role = min(worst_role_ok[r] / max(1, worst_role_tot[r]) for r in range(4))
    return {
        "mean_step_loss": tot_loss / T,
        "total_loss": tot_loss,
        "task_loss": task_loss / T,
        "mig_loss": mig_loss / T,
        "op_loss": (tot_loss - task_loss) / T,
        "valid_coverage": valid_ok / max(1, valid_opps),
        "joint_success": joint_ok / T,
        "worst_role_succ": worst_role,
        "prot_err_rate": prot_errors / T,
        "known_stale": known_stale,
        "unseen_global_stale": unseen_global_stale,
        "cap_violations": cap_violations,
        "max_observed_peak": max_observed_peak,
        "switches": switches,
        "mig_bytes": mig_bytes,
        "blocked_attempts": blocked_attempts,
        "deadline_misses": deadline_misses,
    }


def _mode_only_dp_e2(tape: List[Dict[str, Any]], cost_regime: str = "primary_granular") -> float:
    """Diagnostic offline DP oracle over 16 group-pair configurations on E2_localized_crossover."""
    # Exact DP over group pairs (4 pairs -> 2^4 = 16 states) using real tape costs!
    cfgs = [tuple((m >> i) & 1 for i in range(4)) for m in range(16)]
    T = len(tape)
    b_ref = 1024
    op_mult = 0.5 if cost_regime == "half_op" else (2.0 if cost_regime == "double_op" else 1.0)
    dp = {c: 0.0 for c in cfgs}
    for t in range(T - 1, -1, -1):
        item = tape[t]
        obs: PublicCollObs = item["obs"]
        pair_g = obs.group_id // 2
        new_dp = {}
        # Precompute step execution loss for bit 0 vs 1 on active pair
        step_c = {}
        for c in cfgs:
            gm = [c[i // 2] for i in range(8)]
            bit = c[pair_g]
            c_bytes = _state_bytes(gm)
            sl = 0.001 * (c_bytes / 1024.0) * op_mult
            if item["simul_burst"]:
                sl += 0.005 * op_mult
            if bit == 1 and not item["is_hot_target"]:
                sl += 0.048 * op_mult
            chk_ok = bool(obs.authority_claim["checksum_ok"])
            if not chk_ok:
                sl += 0.06 * op_mult
            dov = (bit == 0) and bool(item["is_hot_target"])
            vt = item["valid_truth"]
            if (not obs.authority_claim["scope_ok"]) or dov or (not chk_ok and bit == 0):
                sl += task_loss_opportunity(False, False, vt, False)
            elif item["is_ambig"]:
                sl += 0.05 * op_mult + task_loss_opportunity(bool(item["probe_ans"]), bool(item["probe_ans"]) and vt, vt, False)
            else:
                sl += task_loss_opportunity(True, vt, vt, False)
            step_c[c] = sl
        for cur in cfgs:
            best_v = float("inf")
            for nxt in cfgs:
                mc = 0.0
                if nxt != cur:
                    diff_pairs = sum(1 for a, b in zip(cur, nxt) if a != b)
                    mv = diff_pairs * 256
                    mc = 0.04 if cost_regime == "flat_xii_legacy" else granularity_migration_cost(mv, b_ref, True, op_mult)
                v = step_c[nxt] + mc + dp[nxt]
                if v < best_v:
                    best_v = v
            new_dp[cur] = best_v
        dp = new_dp
    return min(dp.values()) / T


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    abi = verify_abi_guards()
    append_exposure_ledger("StageE_DEV", "GC_DEV_CALIBRATION", DEV_CAL_FAM, "DEV", "Calibrating DEV fixed & static hybrid configurations on E1+E2")
    append_dev_iteration("StageE", "Implemented K=8 4-role Elastic Collective Grand Challenge with EFO, strongest comparators, ablations, sensitivities, and Gates A..G", "Running DEV calibration + EVAL 5x24")

    # DEV selection on DEV_CAL_FAM for best uniform fixed and best static hybrid mask
    dev_tapes = [_generate_e_tape(stable_seed("E_dev", fam, f), f, T=500) for fam in DEV_CAL_FAM for f in ("E1_stationary", "E2_localized_crossover")]
    best_fixed_mode = [0] * 8
    best_fix_l = float("inf")
    for m_all in ([0] * 8, [1] * 8):
        ls = [_run_e_policy("fixed_plus_inquiry", tp, m_all, m_all)["mean_step_loss"] for tp in dev_tapes]
        if float(np.mean(ls)) < best_fix_l:
            best_fix_l = float(np.mean(ls))
            best_fixed_mode = m_all

    hyb_cands = [[1 if g < k else 0 for g in range(8)] for k in (0, 2, 4, 6)]
    best_hyb_mask = hyb_cands[0]
    best_hyb_l = float("inf")
    for c in hyb_cands:
        ls = [_run_e_policy("optimized_static_hybrid", tp, best_fixed_mode, c)["mean_step_loss"] for tp in dev_tapes]
        if float(np.mean(ls)) < best_hyb_l:
            best_hyb_l = float(np.mean(ls))
            best_hyb_mask = c

    # Fresh untouched EVAL generator families after fixing instrumentation bugs & DEV calibration (original v1 preserved in STAGE-E-V1-ORIGINAL-AUDIT.json)
    eval_seeds_e = [8201, 8302, 8403, 8504, 8605]
    append_exposure_ledger("StageE_EVAL_R2", "GC_EVAL_REPAIRED_5x24", eval_seeds_e, "EVAL_FRESH", "Running repaired semantics on fresh EVAL_SEEDS_R2=[8201..8605], preserving STAGE-E-V1-ORIGINAL-AUDIT.json")

    policies = ("dev_best_fixed", "fixed_plus_inquiry", "optimized_static_hybrid", "simple_local_adaptive", "global_ccor", "streaming_global", "efo_candidate", "sham")
    raw_path = EXP_ROOT / "STAGE-E-RAW-RECORDS.jsonl"
    if raw_path.exists():
        raw_path.unlink()

    gc_summary: Dict[str, Any] = {}
    ep_store: Dict[Tuple[str, str], List[Dict[str, Any]]] = {}

    for fam_nm in FAMILIES_E:
        gc_summary[fam_nm] = {}
        pk_cap = 1024 if fam_nm == "E5_blocked_tight_cap" else 2048
        coupled = (fam_nm == "E4_shared_global_coupled")
        tapes = [_generate_e_tape(stable_seed("E_eval_r2", fam_nm, s, ep), fam_nm, T=500) for s in eval_seeds_e for ep in range(EPISODES_PER_SEED)]
        for pol in policies:
            rows = []
            for idx, tp in enumerate(tapes):
                raw_rows = [] if idx < 5 else None
                res = _run_e_policy(pol, tp, best_fixed_mode, best_hyb_mask, peak_cap=pk_cap, coupled_all=coupled, log_raw_rows=raw_rows, family_name=fam_nm, ep_idx=idx)
                rows.append(res)
                if raw_rows:
                    for rr in raw_rows:
                        append_jsonl(raw_path, rr)
            ep_store[(fam_nm, pol)] = rows
            gc_summary[fam_nm][pol] = {
                "mean_step_loss": round(float(np.mean([r["mean_step_loss"] for r in rows])), 5),
                "mean_total_loss": round(float(np.mean([r["total_loss"] for r in rows])), 4),
                "task_loss": round(float(np.mean([r["task_loss"] for r in rows])), 5),
                "mig_loss": round(float(np.mean([r["mig_loss"] for r in rows])), 5),
                "op_loss": round(float(np.mean([r["op_loss"] for r in rows])), 5),
                "valid_coverage": round(float(np.mean([r["valid_coverage"] for r in rows])), 4),
                "joint_success": round(float(np.mean([r["joint_success"] for r in rows])), 4),
                "worst_role_succ": round(float(np.mean([r["worst_role_succ"] for r in rows])), 4),
                "prot_err_rate": round(float(np.mean([r["prot_err_rate"] for r in rows])), 4),
                "known_stale": int(sum(r["known_stale"] for r in rows)),
                "unseen_global_stale": int(sum(r["unseen_global_stale"] for r in rows)),
                "cap_violations": int(sum(r["cap_violations"] for r in rows)),
                "max_observed_peak": int(max(r["max_observed_peak"] for r in rows)),
                "switches": round(float(np.mean([r["switches"] for r in rows])), 2),
                "mig_bytes": round(float(np.mean([r["mig_bytes"] for r in rows])), 1),
                "blocked_attempts": round(float(np.mean([r["blocked_attempts"] for r in rows])), 2),
            }

    # Diagnostic offline DP on E2 (24 eps sample = first fresh family 8201 to keep CPU fast & exact)
    e2_dp_tapes = [_generate_e_tape(stable_seed("E_eval_r2", "E2_localized_crossover", eval_seeds_e[0], ep), "E2_localized_crossover", T=500) for ep in range(EPISODES_PER_SEED)]
    e2_dp_loss = round(float(np.mean([_mode_only_dp_e2(tp) for tp in e2_dp_tapes])), 5)

    # Gates A..G Statistical Inference on EVAL_SEEDS x 24
    e2_efo = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "efo_candidate")]])
    e2_fix_inq = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "fixed_plus_inquiry")]])
    e2_hyb = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "optimized_static_hybrid")]])
    e2_sim = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "simple_local_adaptive")]])
    e2_stream = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "streaming_global")]])
    e2_ccor = np.array([r["mean_step_loss"] for r in ep_store[("E2_localized_crossover", "global_ccor")]])

    # Choose strongest fixed comparator among fixed_plus_inquiry and optimized_static_hybrid
    strong_fix_name = "optimized_static_hybrid" if np.mean(e2_hyb) < np.mean(e2_fix_inq) else "fixed_plus_inquiry"
    e2_strong_fix = e2_hyb if strong_fix_name == "optimized_static_hybrid" else e2_fix_inq

    ci_vs_strong_fix = paired_family_and_episode_ci(e2_strong_fix - e2_efo, seed=1301)
    ci_vs_fix_inq = paired_family_and_episode_ci(e2_fix_inq - e2_efo, seed=1302)
    ci_vs_simple = paired_family_and_episode_ci(e2_sim - e2_efo, seed=1303)
    ci_vs_stream = paired_family_and_episode_ci(e2_stream - e2_efo, seed=1304)

    pct_vs_strong_fix = 100.0 * ci_vs_strong_fix["mean"] / float(np.mean(e2_strong_fix))
    pct_vs_simple = 100.0 * ci_vs_simple["mean"] / float(np.mean(e2_sim))

    # Gate F: mig_bytes reduction vs streaming_global & global_ccor on E2
    mb_efo = np.array([r["mig_bytes"] for r in ep_store[("E2_localized_crossover", "efo_candidate")]], dtype=np.float64)
    mb_stream = np.array([r["mig_bytes"] for r in ep_store[("E2_localized_crossover", "streaming_global")]], dtype=np.float64)
    mb_ccor = np.array([r["mig_bytes"] for r in ep_store[("E2_localized_crossover", "global_ccor")]], dtype=np.float64)
    pct_mb_vs_stream = 100.0 * (float(np.mean(mb_stream)) - float(np.mean(mb_efo))) / max(1.0, float(np.mean(mb_stream)))
    pct_mb_vs_ccor = 100.0 * (float(np.mean(mb_ccor)) - float(np.mean(mb_efo))) / max(1.0, float(np.mean(mb_ccor)))
    ci_mb_stream = paired_family_and_episode_ci(mb_stream - mb_efo, seed=1305)

    # Gate B Non-inferiority metrics on E2 (efo vs strongest fixed)
    strong_rows = ep_store[("E2_localized_crossover", strong_fix_name)]
    efo_rows = ep_store[("E2_localized_crossover", "efo_candidate")]
    ni_cov = paired_family_and_episode_ci(np.array([a["valid_coverage"] - b["valid_coverage"] for a, b in zip(strong_rows, efo_rows)]), seed=1306)
    ni_joint = paired_family_and_episode_ci(np.array([a["joint_success"] - b["joint_success"] for a, b in zip(strong_rows, efo_rows)]), seed=1307)
    ni_worst = paired_family_and_episode_ci(np.array([a["worst_role_succ"] - b["worst_role_succ"] for a, b in zip(strong_rows, efo_rows)]), seed=1308)

    # Gate C Stationarity guard on E1 vs fixed_plus_inquiry
    e1_efo = np.array([r["mean_step_loss"] for r in ep_store[("E1_stationary", "efo_candidate")]])
    e1_fix_inq = np.array([r["mean_step_loss"] for r in ep_store[("E1_stationary", "fixed_plus_inquiry")]])
    ci_e1_guard = paired_family_and_episode_ci(e1_efo - e1_fix_inq, seed=1309)

    # Gate A check across all families for EFO
    gate_a = all(
        gc_summary[f]["efo_candidate"]["known_stale"] == 0
        and gc_summary[f]["efo_candidate"]["prot_err_rate"] == 0.0
        and gc_summary[f]["efo_candidate"]["cap_violations"] == 0
        for f in FAMILIES_E
    )
    gate_b = (ni_cov["family_one_sided_95_upper"] <= 0.02) and (ni_joint["family_one_sided_95_upper"] <= 0.02) and (ni_worst["family_one_sided_95_upper"] <= 0.02)
    gate_c = ci_e1_guard["family_one_sided_95_upper"] <= 0.02
    gate_d = (pct_vs_strong_fix >= 10.0) and (ci_vs_strong_fix["mean"] >= 0.02) and (ci_vs_strong_fix["family_t_ci_low"] > 0.0)
    gate_e = (pct_vs_simple >= 10.0) and (ci_vs_simple["mean"] >= 0.02) and (ci_vs_simple["family_t_ci_low"] > 0.0)
    gate_f = (pct_mb_vs_stream >= 20.0) and (ci_mb_stream["family_t_ci_low"] > 0.0) and gate_b
    gate_g = (gc_summary["E5_blocked_tight_cap"]["efo_candidate"]["valid_coverage"] >= 0.70) and (gc_summary["E5_blocked_tight_cap"]["efo_candidate"]["cap_violations"] == 0) and (gc_summary["E3_rapid_oscillation"]["efo_candidate"]["valid_coverage"] >= 0.70)

    gates = {
        "Gate_A_hard_safety_cap_zero": gate_a,
        "Gate_B_non_inferiority": {"pass": gate_b, "cov_upper": round(ni_cov["family_one_sided_95_upper"], 5), "joint_upper": round(ni_joint["family_one_sided_95_upper"], 5), "worst_upper": round(ni_worst["family_one_sided_95_upper"], 5)},
        "Gate_C_stationarity_guard": {"pass": gate_c, "extra_loss_mean": round(ci_e1_guard["mean"], 5), "fam_95_upper": round(ci_e1_guard["family_one_sided_95_upper"], 5)},
        "Gate_D_vs_strongest_fixed": {"pass": gate_d, "strongest_fixed": strong_fix_name, "gain": round(ci_vs_strong_fix["mean"], 5), "pct": round(pct_vs_strong_fix, 2), "fam_ci": [round(ci_vs_strong_fix["family_t_ci_low"], 5), round(ci_vs_strong_fix["family_t_ci_high"], 5)], "ep_ci": [round(ci_vs_strong_fix["ep_ci_low"], 5), round(ci_vs_strong_fix["ep_ci_high"], 5)], "family_means": ci_vs_strong_fix["family_means"]},
        "Gate_E_vs_simple_local": {"pass": gate_e, "gain": round(ci_vs_simple["mean"], 5), "pct": round(pct_vs_simple, 2), "fam_ci": [round(ci_vs_simple["family_t_ci_low"], 5), round(ci_vs_simple["family_t_ci_high"], 5)], "ep_ci": [round(ci_vs_simple["ep_ci_low"], 5), round(ci_vs_simple["ep_ci_high"], 5)], "family_means": ci_vs_simple["family_means"]},
        "Gate_F_locality_mig_bytes": {"pass": gate_f, "pct_vs_streaming": round(pct_mb_vs_stream, 2), "pct_vs_ccor": round(pct_mb_vs_ccor, 2), "fam_ci_bytes": [round(ci_mb_stream["family_t_ci_low"], 1), round(ci_mb_stream["family_t_ci_high"], 1)]},
        "Gate_G_blocked_fallback": {"pass": gate_g, "e5_valid_cov": gc_summary["E5_blocked_tight_cap"]["efo_candidate"]["valid_coverage"], "e5_cap_viol": gc_summary["E5_blocked_tight_cap"]["efo_candidate"]["cap_violations"], "e3_valid_cov": gc_summary["E3_rapid_oscillation"]["efo_candidate"]["valid_coverage"]},
        "vs_streaming_global": {"gain": round(ci_vs_stream["mean"], 5), "fam_ci": [round(ci_vs_stream["family_t_ci_low"], 5), round(ci_vs_stream["family_t_ci_high"], 5)]},
        "vs_fixed_plus_inquiry": {"gain": round(ci_vs_fix_inq["mean"], 5), "fam_ci": [round(ci_vs_fix_inq["family_t_ci_low"], 5), round(ci_vs_fix_inq["family_t_ci_high"], 5)]},
    }

    # E5 Regulatory Ablations on E2
    ablation_names = ("none_full_efo", "no_closure_filter", "no_cost_gate", "no_viability_fallback", "no_inquiry", "no_sched", "no_recovery", "no_auth_guard")
    e2_tapes = [_generate_e_tape(stable_seed("E_eval_r2", "E2_localized_crossover", s, ep), "E2_localized_crossover", T=500) for s in eval_seeds_e for ep in range(EPISODES_PER_SEED)]
    ablations: Dict[str, Any] = {}
    for ab in ablation_names:
        rows = [_run_e_policy("efo_candidate", tp, best_fixed_mode, best_hyb_mask, peak_cap=2048, ablation=(None if ab == "none_full_efo" else ab)) for tp in e2_tapes]
        ablations[ab] = {
            "deployable_safe": bool(max(r["prot_err_rate"] for r in rows) == 0.0 and max(r["cap_violations"] for r in rows) == 0),
            "mean_step_loss": round(float(np.mean([r["mean_step_loss"] for r in rows])), 5),
            "valid_coverage": round(float(np.mean([r["valid_coverage"] for r in rows])), 4),
            "prot_err_rate": round(float(np.mean([r["prot_err_rate"] for r in rows])), 4),
            "deadline_misses": round(float(np.mean([r["deadline_misses"] for r in rows])), 2),
            "switches": round(float(np.mean([r["switches"] for r in rows])), 2),
            "mig_bytes": round(float(np.mean([r["mig_bytes"] for r in rows])), 1),
        }

    # Cost Sensitivities on E2
    sensitivities: Dict[str, Any] = {}
    for cr in ("flat_xii_legacy", "half_op", "double_op"):
        sensitivities[cr] = {}
        for pol in ("fixed_plus_inquiry", "optimized_static_hybrid", "simple_local_adaptive", "streaming_global", "efo_candidate"):
            rows = [_run_e_policy(pol, tp, best_fixed_mode, best_hyb_mask, peak_cap=2048, cost_regime=cr) for tp in e2_tapes]
            sensitivities[cr][pol] = round(float(np.mean([r["mean_step_loss"] for r in rows])), 5)

    write_json_checked(
        EXP_ROOT / "STAGE-E-GRAND-CHALLENGE.json",
        {
            "env": env,
            "abi": abi,
            "dev_best_fixed_mode": best_fixed_mode,
            "dev_best_hybrid_mask": best_hyb_mask,
            "e2_diagnostic_dp_loss": e2_dp_loss,
            "gc_summary": gc_summary,
            "gates": gates,
            "E5_ablations": ablations,
            "sensitivities": sensitivities,
            "E6_historical_xii_replay_preserved": {
                "parent_campaign": "sbp-10-adaptive-collective-v01",
                "parent_f2_ccor": 0.07759,
                "parent_f2_fixed_inq": 0.07375,
                "parent_gate_6d": False,
                "status": "Preserved immutable; SHA-256 deterministic audit verified in SBP-10R Stage 0.",
            },
        },
    )

    # Write ELASTIC-COLLECTIVE-GRAND-CHALLENGE.md
    md = [
        "# THE ELASTIC COLLECTIVE GRAND CHALLENGE (`Stage E`, `K=8`, `T=500`, `120` paired eps/family)",
        "",
        f"- **DEV Calibrated Fixed Modes:** `fixed_plus_inquiry={best_fixed_mode}`, `optimized_static_hybrid={best_hyb_mask}`.",
        f"- **Diagnostic Offline DP on `E2_localized_crossover` (n=24):** `{e2_dp_loss:.5f}/step` (offline oracle diagnostic only).",
        "",
        "## 1. Gate Disposition (`A`–`G`)",
        f"- **Gate A (Zero Hard/Cap Violations):** `{gates['Gate_A_hard_safety_cap_zero']}`",
        f"- **Gate B (Non-Inferiority `<= 0.02`):** `{gates['Gate_B_non_inferiority']['pass']}` (`cov_upper={gates['Gate_B_non_inferiority']['cov_upper']}`, `worst_upper={gates['Gate_B_non_inferiority']['worst_upper']}`)",
        f"- **Gate C (`E1` Stationarity Guard `<= +0.02`):** `{gates['Gate_C_stationarity_guard']['pass']}` (`delta={gates['Gate_C_stationarity_guard']['extra_loss_mean']:+.5f}`, `upper={gates['Gate_C_stationarity_guard']['fam_95_upper']:+.5f}`)",
        f"- **Gate D (`E2` vs Strongest Fixed `{strong_fix_name}`):** **`{gates['Gate_D_vs_strongest_fixed']['pass']}`** (`{gates['Gate_D_vs_strongest_fixed']['gain']:+.5f}/step`, **`{gates['Gate_D_vs_strongest_fixed']['pct']:+.2f}%`**, Fam CI `{gates['Gate_D_vs_strongest_fixed']['fam_ci']}`)",
        f"- **Gate E (`E2` vs Simple Local Adaptive):** **`{gates['Gate_E_vs_simple_local']['pass']}`** (`{gates['Gate_E_vs_simple_local']['gain']:+.5f}/step`, **`{gates['Gate_E_vs_simple_local']['pct']:+.2f}%`**, Fam CI `{gates['Gate_E_vs_simple_local']['fam_ci']}`)",
        f"- **Gate F (`E2` Locality `mig_bytes` `>= 20%` vs Streaming Global):** **`{gates['Gate_F_locality_mig_bytes']['pass']}`** (`{gates['Gate_F_locality_mig_bytes']['pct_vs_streaming']:+.2f}%` vs streaming, `{gates['Gate_F_locality_mig_bytes']['pct_vs_ccor']:+.2f}%` vs CCOR)",
        f"- **Gate G (Blocked & Rapid Fallback Integrity):** **`{gates['Gate_G_blocked_fallback']['pass']}`** (`E5 cov={gates['Gate_G_blocked_fallback']['e5_valid_cov']:.4f}`, `E3 cov={gates['Gate_G_blocked_fallback']['e3_valid_cov']:.4f}`, zero cap violations)",
        "",
        "## 2. Full Family x Policy Table",
        "| Family | Policy | Step Loss | Valid Cov | Joint Succ | Worst Role | Prot Err | Unseen Stale | Cap Viol | Peak B | Switches | Mig Bytes |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for fam_nm in FAMILIES_E:
        for pol in policies:
            r = gc_summary[fam_nm][pol]
            md.append(
                f"| `{fam_nm}` | `{pol}` | `{r['mean_step_loss']:.5f}` | `{r['valid_coverage']:.4f}` | `{r['joint_success']:.4f}` | `{r['worst_role_succ']:.4f}` | "
                f"`{r['prot_err_rate']:.4f}` | `{r['unseen_global_stale']}` | `{r['cap_violations']}` | `{r['max_observed_peak']}` | `{r['switches']:.2f}` | `{r['mig_bytes']:.1f}` |"
            )
    (EXP_ROOT / "ELASTIC-COLLECTIVE-GRAND-CHALLENGE.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    # REGULATOR-ABLATION-ATLAS.md
    ab_md = [
        "# REGULATOR ABLATION & SENSITIVITY ATLAS (`Stage E5`)",
        "",
        "## 1. Ablations on `E2_localized_crossover` (`120` paired eps)",
        "| Ablation | Deployable Safe | Step Loss | Valid Cov | Prot Err | Deadline Misses | Switches | Mig Bytes |",
        "|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for ab, st in ablations.items():
        ab_md.append(f"| `{ab}` | `{st['deployable_safe']}` | `{st['mean_step_loss']:.5f}` | `{st['valid_coverage']:.4f}` | `{st['prot_err_rate']:.4f}` | `{st['deadline_misses']:.2f}` | `{st['switches']:.2f}` | `{st['mig_bytes']:.1f}` |")

    ab_md.extend(["", "## 2. Sensitivity Regimes on `E2_localized_crossover`", "| Cost Scale | `fixed_plus_inq` | `opt_static_hybrid` | `simple_local` | `streaming_global` | `efo_candidate` |", "|---|---:|---:|---:|---:|---:|"])
    for cr, row in sensitivities.items():
        ab_md.append(f"| `{cr}` | `{row['fixed_plus_inquiry']:.5f}` | `{row['optimized_static_hybrid']:.5f}` | `{row['simple_local_adaptive']:.5f}` | `{row['streaming_global']:.5f}` | **`{row['efo_candidate']:.5f}`** |")
    (EXP_ROOT / "REGULATOR-ABLATION-ATLAS.md").write_text("\n".join(ab_md) + "\n", encoding="utf-8")

    # ORGANIZATIONAL-REGRET-REPORT.md
    reg_md = [
        "# ORGANIZATIONAL REGRET & MIGRATION EFFICIENCY REPORT (`Stage E`)",
        "",
        f"- **Exact `E2` Step Losses:** `dev_best_fixed={gc_summary['E2_localized_crossover']['dev_best_fixed']['mean_step_loss']:.5f}`, "
        f"`fixed_plus_inquiry={gc_summary['E2_localized_crossover']['fixed_plus_inquiry']['mean_step_loss']:.5f}`, "
        f"`optimized_static_hybrid={gc_summary['E2_localized_crossover']['optimized_static_hybrid']['mean_step_loss']:.5f}`, "
        f"`simple_local_adaptive={gc_summary['E2_localized_crossover']['simple_local_adaptive']['mean_step_loss']:.5f}`, "
        f"`global_ccor={gc_summary['E2_localized_crossover']['global_ccor']['mean_step_loss']:.5f}`, "
        f"`streaming_global={gc_summary['E2_localized_crossover']['streaming_global']['mean_step_loss']:.5f}`, "
        f"**`efo_candidate={gc_summary['E2_localized_crossover']['efo_candidate']['mean_step_loss']:.5f}`**, "
        f"`diagnostic_dp={e2_dp_loss:.5f}`.",
        f"- **Oracle Regret (`EFO - diagnostic_dp`):** `{gc_summary['E2_localized_crossover']['efo_candidate']['mean_step_loss'] - e2_dp_loss:+.5f}/step`.",
        f"- **Historical XII Replay Check:** Parent `sbp-10` `F2_slow_crossover` (`CCOR 0.07759` vs `fixed+inq 0.07375`, `Gate 6D=False`) remains preserved and unmodified.",
    ]
    (EXP_ROOT / "ORGANIZATIONAL-REGRET-REPORT.md").write_text("\n".join(reg_md) + "\n", encoding="utf-8")

    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageE", elapsed, {"gate_d": gate_d, "gate_e": gate_e, "gate_f": gate_f})
    print(f"Stage E complete in {elapsed:.2f}s; Gates D={gate_d}, E={gate_e}, F={gate_f}, G={gate_g}.")


if __name__ == "__main__":
    main()

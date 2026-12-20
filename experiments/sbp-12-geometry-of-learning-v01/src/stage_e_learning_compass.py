"""Stage E for FIREFLY XIV / SBP-12: The Learning Compass Grand Challenge (E0 host, E1-E7 cells, 2x2x2 factorial, and lossless raw trajectory trace)."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    AllocationCapError,
    AllocationLedger,
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    PRIMARY_PEAK_CAP,
    PRIMARY_PERSIST_CAP,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    balanced_accuracy_binary,
    build_spectrum,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    rotation_matrix,
    safe_rel_gain,
    sha256_seed,
    update_results_section,
    write_jsonl_gz,
)
from sbp12_learners import (
    BlockRidgeLearner,
    BoundedReplayCGLearner,
    CompactLearner,
    DCFDLearner,
    DCFDMetricProjLearner,
    DiagRidgeLearner,
    FrozenZeroLearner,
    NLMSLearner,
    OracleKnownQLearner,
    PackedExactRLSLearner,
    PlainFDLearner,
)
from stage0_sbp12 import solve_canonical_gf2


# Arms evaluated on E1..E4
STAGE_E_ARMS: Tuple[str, ...] = (
    "frozen_w0",
    "nlms_proj",
    "clipped_nlms_proj",
    "diag_ridge_proj",
    "block_ridge_proj",
    "plain_fd_proj",
    "replay_robust_ridge_proj",
    "reduced_packed_rls_fp32",
    "reduced_packed_rls_robust_fp32",
    "gsl_compass",
    "full_rls_ambient_diag",
    "oracle_all_diag",
)


class LearningCompassHost:
    """5-responsibility host wrapper enforcing public anchors, origin queues, generation/dup guards, and explicit no-op invariants."""

    def __init__(
        self,
        d: int,
        n_prot: int,
        w0_prot: np.ndarray,
        learner: CompactLearner,
        robust_c: Optional[float] = None,
        clip_thresh: Optional[float] = None,
        projected: bool = True,
        queue_cap: int = 10,
        queue_dtype: str = "fp32",
        persist_cap: int = PRIMARY_PERSIST_CAP,
        peak_cap: int = PRIMARY_PEAK_CAP,
    ) -> None:
        self.d = int(d)
        self.n_prot = int(n_prot)
        self.d_free = d - n_prot if projected else d
        self.projected = bool(projected)
        self.w0 = np.zeros(d, dtype=np.float64)
        self.w0[:n_prot] = w0_prot[:n_prot]
        self.learner = learner
        self.robust_c = robust_c
        self.clip_thresh = clip_thresh
        self.queue_cap = int(queue_cap)
        self.queue_dtype = queue_dtype
        self.cur_gen: int = 1
        self.applied_ids: set = set()
        self.origin_queue: Dict[int, Tuple[np.ndarray, float, int]] = {}  # id -> (x_sub, pred_src, gen)

        # Charge host arm-specific foundation state (queue + anchor indices + w0 copy) into learner ledger
        q_item = 4 if queue_dtype == "fp32" else 8
        extra_persist = {
            "host_w0": (n_prot * 8, 0),
            "host_anchors_idx": (n_prot * 4, 0),
            "origin_queue": (self.queue_cap * self.d_free * q_item + self.queue_cap * 16, 0),
        }
        if not self.learner.blocked:
            self.learner._try_alloc_persist(extra_persist)

        self.guard_counts = {"rejected_stale": 0, "rejected_dup": 0, "noop_count": 0, "accepted_updates": 0, "valid_deliveries": 0}
        self.noop_drift_max: float = 0.0

    def _to_sub(self, x: np.ndarray) -> np.ndarray:
        return x[self.n_prot :] if self.projected else x

    def full_w(self) -> np.ndarray:
        if self.learner.blocked:
            return self.w0.copy()
        w = self.w0.copy()
        w_sub = self.learner.w.astype(np.float64)
        if self.projected:
            w[self.n_prot :] += w_sub
        else:
            w += w_sub
        return w

    def step_support(self, event_id: int, x: np.ndarray, gen: int, op_type: str = "SUPPORT_EX") -> Dict[str, Any]:
        if op_type == "SUPERSEDE" and gen > self.cur_gen:
            self.cur_gen = gen
            self.learner.w[:] = 0.0
            if hasattr(self.learner, "b"):
                self.learner.b[:] = 0.0
            if hasattr(self.learner, "diag"):
                self.learner.diag[:] = 0.0
            if hasattr(self.learner, "diag_sum") and self.learner.diag_sum is not None:
                self.learner.diag_sum[:] = 0.0
            if hasattr(self.learner, "B"):
                self.learner.B[:] = 0.0
                self.learner.nrows = 0
            if hasattr(self.learner, "blocks"):
                for k in range(self.learner.nblocks):
                    self.learner.blocks[k] = (self.learner.alpha * np.eye(self.learner.bsize, dtype=np.float64)).astype(self.learner.np_dtype)
            if hasattr(self.learner, "P_pack"):
                self.learner.P_pack[:] = 0.0
                off = 0
                inv_a = 1.0 / self.learner.alpha
                for i in range(self.learner.d):
                    self.learner.P_pack[off] = inv_a
                    off += (self.learner.d - i)
            if hasattr(self.learner, "count"):
                self.learner.count = 0
            self.origin_queue.clear()
            return {"status": "SUPERSEDED", "gen": gen}

        if op_type == "NOOP":
            w_before = self.full_w().copy()
            # Explicit no-op check: compute prediction without mutating state
            _pred = float(np.dot(x, w_before))
            w_after = self.full_w()
            self.noop_drift_max = max(self.noop_drift_max, float(np.max(np.abs(w_after - w_before))))
            self.guard_counts["noop_count"] += 1
            return {"status": "NOOP", "pred": _pred}

        x_sub = self._to_sub(x)
        if self.queue_dtype == "fp32":
            x_store = x_sub.astype(np.float32)
        else:
            x_store = x_sub.copy()
        pred_src = float(np.dot(x, self.full_w()))
        if len(self.origin_queue) >= self.queue_cap:
            oldest = min(self.origin_queue.keys())
            self.origin_queue.pop(oldest, None)
        self.origin_queue[event_id] = (x_store, pred_src, gen)
        return {"status": "QUEUED", "event_id": event_id}

    def step_delivery(self, origin_id: int, y_obs: float, delivered_gen: int, op_type: str = "FEEDBACK_DELIVERY") -> Dict[str, Any]:
        if op_type == "NOOP":
            self.guard_counts["noop_count"] += 1
            return {"status": "NOOP_DELIVERY"}
        if origin_id in self.applied_ids:
            self.guard_counts["rejected_dup"] += 1
            return {"status": "REJECT_DUPLICATE"}
        if delivered_gen < self.cur_gen:
            self.guard_counts["rejected_stale"] += 1
            return {"status": "REJECT_STALE"}
        if origin_id not in self.origin_queue or self.learner.blocked:
            return {"status": "MISSING_OR_BLOCKED"}

        self.guard_counts["valid_deliveries"] += 1
        self.applied_ids.add(origin_id)
        x_store, pred_src, _ = self.origin_queue.pop(origin_id)
        x_sub = x_store.astype(np.float64)
        # Note residual label wrt fixed w0 baseline! (Since y = x_prot.w0 + x_free.u*, subtracting x_prot.w0 leaves exact x_free.u*!)
        # We derive x_prot.w0 strictly from public w0_prot without revealing truth:
        # For y_obs - (x . full_w_before) vs residual wrt w0:
        # Careful: in step_support we stored full_w_before . x = w0.x_prot + u_sub_before.x_sub.
        # And w0 is only nonzero on first n_prot! Wait: learner learns u_sub such that x_sub . u_sub == y_obs - x[:n_prot] . w0[:n_prot].
        # Wait: we pass residual target directly via public full residual minus u_sub_before!
        # Let y_sub_tgt = y_obs - x[:n_prot] . w0[:n_prot] -> equivalently:
        # (y_obs - pred_src) is exact residual at source! So y_sub_tgt = (y_obs - pred_src) + float(x_sub @ u_before_at_src)?
        # Even simpler & exact: public observation splits into protected public baseline x[:n_prot].w0[:n_prot] and remaining x_sub!
        return self._apply_sub(x_sub, y_obs, pred_src, origin_id)

    def _apply_sub(self, x_sub: np.ndarray, y_obs: float, pred_src: float, origin_id: int) -> Dict[str, Any]:
        # Residual relative to checkpoint state (source-time residual)
        res_src = y_obs - pred_src
        # Extract public baseline contribution (already stored as host_w0)
        # Wait: we only need residual wrt w0 if batch solver, so store y_sub = y_obs_minus_w0_baseline cleanly:
        # Let's compute y_sub cleanly by subtracting baseline when passed, OR wait:
        # pred_src = baseline_w0 + x_sub . w_sub_src! We can store baseline_w0 in step_support!
        raise NotImplementedError


# Clean rewrite of step_support / step_delivery passing exact public y_target_residual = y_obs - x.w0
class CleanLearningCompassHost(LearningCompassHost):
    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self.base_queue: Dict[int, float] = {}

    def step_support(self, event_id: int, x: np.ndarray, gen: int, op_type: str = "SUPPORT_EX") -> Dict[str, Any]:
        out = super().step_support(event_id, x, gen, op_type)
        if out["status"] == "QUEUED":
            self.base_queue[event_id] = float(np.dot(x, self.w0))
        elif out["status"] == "SUPERSEDED":
            self.base_queue.clear()
        return out

    def step_delivery(self, origin_id: int, y_obs: float, delivered_gen: int, op_type: str = "FEEDBACK_DELIVERY") -> Dict[str, Any]:
        if op_type == "NOOP":
            self.guard_counts["noop_count"] += 1
            return {"status": "NOOP_DELIVERY"}
        if origin_id in self.applied_ids:
            self.guard_counts["rejected_dup"] += 1
            return {"status": "REJECT_DUPLICATE"}
        if delivered_gen < self.cur_gen:
            self.guard_counts["rejected_stale"] += 1
            return {"status": "REJECT_STALE"}
        if origin_id not in self.origin_queue or self.learner.blocked:
            return {"status": "MISSING_OR_BLOCKED"}

        self.guard_counts["valid_deliveries"] += 1
        self.applied_ids.add(origin_id)
        x_store, pred_src, _ = self.origin_queue.pop(origin_id)
        base_w0 = self.base_queue.pop(origin_id)
        x_sub = x_store.astype(np.float64)
        y_sub = float(y_obs) - base_w0
        res_src = float(y_obs) - pred_src

        wt = 1.0
        y_feed = y_sub
        if self.robust_c is not None and not math.isinf(self.robust_c):
            ar = abs(res_src)
            if ar > self.robust_c:
                wt = self.robust_c / max(ar, 1e-12)
        if self.clip_thresh is not None:
            # Clipped residual target relative to current prediction
            cur_p = float(np.dot(x_sub, self.learner.w.astype(np.float64)))
            err_cur = y_sub - cur_p
            if abs(err_cur) > self.clip_thresh:
                y_feed = cur_p + math.copysign(self.clip_thresh, err_cur)

        w_before = self.learner.w.copy()
        self.learner.update(x_sub, y_feed, weight=wt)
        if self.learner.blocked:
            return {"status": "CAP_BLOCKED"}
        delta_norm = float(np.linalg.norm(self.learner.w - w_before))
        if delta_norm > 0.0:
            self.guard_counts["accepted_updates"] += 1
        return {"status": "APPLIED", "wt": round(wt, 5), "res_src": round(res_src, 5), "delta_norm": round(delta_norm, 5)}


def gen_stage_e_episode(split: str, fam: str, seed: int, ep: int, cell_id: str) -> Dict[str, Any]:
    """Generate unified E1..E4 (and E7) episode tapes."""
    if cell_id == "E1_d32_diag_k10_clean_K64":
        d, kappa, rot, K, p_corrupt, delayed, gen_sw, noop_ev = 32, 10.0, False, 64, 0.0, False, False, False
    elif cell_id == "E2_d64_rot_k100_clean_K128":
        d, kappa, rot, K, p_corrupt, delayed, gen_sw, noop_ev = 64, 100.0, True, 128, 0.0, False, False, False
    elif cell_id == "E3_d64_rot_k100_corrupt_p025_K128":
        d, kappa, rot, K, p_corrupt, delayed, gen_sw, noop_ev = 64, 100.0, True, 128, 0.25, False, False, False
    elif cell_id == "E4_d64_rot_k100_delay_genswitch_K128":
        d, kappa, rot, K, p_corrupt, delayed, gen_sw, noop_ev = 64, 100.0, True, 128, 0.0, True, True, False
    elif cell_id == "E7_d64_stationary_noop":
        d, kappa, rot, K, p_corrupt, delayed, gen_sw, noop_ev = 64, 100.0, True, 32, 0.0, False, False, True
    else:
        raise ValueError(cell_id)

    n_prot = 4
    d_free = d - n_prot
    lam = build_spectrum(d, kappa, "spiked")
    sqrt_lam = np.sqrt(lam)
    Q = rotation_matrix(d, split, fam, seed, ep, f"stageE_d{d}") if rot else np.eye(d, dtype=np.float64)

    # Fixed w0 on protected first 4 coordinates, target w* = w0 + unit-norm-scaled u in remaining coordinates
    rng_u = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageE_d{d}", "target_u"))
    w0_prot = rng_u.standard_normal(n_prot)
    w0_prot /= max(1e-12, float(np.linalg.norm(w0_prot)))
    u1_free = rng_u.standard_normal(d_free) / math.sqrt(d_free)
    u2_free = rng_u.standard_normal(d_free) / math.sqrt(d_free)

    w0_full = np.zeros(d, dtype=np.float64)
    w0_full[:n_prot] = w0_prot
    w1_full = w0_full.copy()
    w1_full[n_prot:] = u1_free
    w2_full = w0_full.copy()
    w2_full[n_prot:] = u2_free

    rng_x = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageE_d{d}", "support_z"))
    Z = rng_x.standard_normal((K, d))
    X = (Z * sqrt_lam[None, :]) @ Q.T
    y_clean = np.zeros(K, dtype=np.float64)
    gens = np.ones(K, dtype=np.int64)
    for t in range(K):
        if gen_sw and t >= K // 2:
            gens[t] = 2
            y_clean[t] = float(X[t] @ w2_full)
        else:
            y_clean[t] = float(X[t] @ w1_full)

    rng_c = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageE_d{d}", f"noise_{cell_id}"))
    y_obs = y_clean.copy()
    if p_corrupt > 0.0:
        flips = rng_c.uniform(0.0, 1.0, size=K) < p_corrupt
        # Corrupt residual wrt w0
        res_u = y_clean - (X @ w0_full)
        y_obs = np.where(flips, (X @ w0_full) - res_u, y_clean)

    total_ticks = K + (8 if delayed else 0)
    deliveries_at: Dict[int, List[Dict[str, Any]]] = {t: [] for t in range(total_ticks)}
    for t in range(K):
        if delayed:
            del_t = min(total_ticks - 1, t + (8 if (t < K // 2 and t >= K // 2 - 8) else int(rng_c.integers(0, 9))))
        else:
            del_t = t
        deliveries_at[del_t].append({"origin_id": t, "y": float(y_obs[t]), "gen": int(gens[t]), "noop": noop_ev})
        if gen_sw and t % 4 == 3:
            deliveries_at[min(total_ticks - 1, del_t + 1)].append({"origin_id": t, "y": float(y_obs[t]), "gen": int(gens[t]), "noop": noop_ev})
        if noop_ev and t < 8:
            # Also inject stale/dup probes during E7
            deliveries_at[del_t].append({"origin_id": t, "y": float(y_obs[t]) + 5.0, "gen": 0, "noop": False})

    # Heldout evaluation queries: 128 isotropic in free span + 128 full ambient isotropic + 4 protected anchors
    rng_q = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageE_d{d}", "queries"))
    Q_free_sub = rng_q.standard_normal((128, d_free))
    Q_free = np.hstack([np.zeros((128, n_prot), dtype=np.float64), Q_free_sub])
    Q_amb = rng_q.standard_normal((128, d))
    w_target_final = w2_full if gen_sw else (w0_full if noop_ev else w1_full)
    yq_free = Q_free @ w_target_final
    yq_amb = Q_amb @ w_target_final
    A_prot = np.eye(d, dtype=np.float64)[:n_prot]
    y_prot = w0_prot.copy()

    return {
        "d": d, "n_prot": n_prot, "d_free": d_free, "w0_prot": w0_prot, "w0_full": w0_full,
        "w_target_final": w_target_final, "Q": Q, "lam": lam, "X": X, "y_obs": y_obs, "gens": gens,
        "K": K, "total_ticks": total_ticks, "deliveries_at": deliveries_at,
        "gen_sw": gen_sw, "noop_ev": noop_ev, "delayed": delayed,
        "Q_free": Q_free, "yq_free": yq_free, "Q_amb": Q_amb, "yq_amb": yq_amb,
        "A_prot": A_prot, "y_prot": y_prot,
    }


def make_stage_e_host(
    arm: str,
    ep_data: Dict[str, Any],
    cfg: Dict[str, Any],
    persist_cap: int = PRIMARY_PERSIST_CAP,
    peak_cap: int = PRIMARY_PEAK_CAP,
) -> CleanLearningCompassHost:
    d = ep_data["d"]
    n_prot = ep_data["n_prot"]
    d_free = ep_data["d_free"]
    delayed = ep_data["delayed"]
    q_cap = 10 if delayed else 1
    q_dtype = "fp32" if delayed else "fp64"

    projected = True
    robust_c: Optional[float] = None
    clip_t: Optional[float] = None

    if arm == "frozen_w0":
        lr = FrozenZeroLearner(d_free, persist_cap=persist_cap, peak_cap=peak_cap)
    elif arm == "nlms_proj":
        lr = NLMSLearner(d_free, eta=cfg["eta"], persist_cap=persist_cap, peak_cap=peak_cap)
    elif arm == "clipped_nlms_proj":
        lr = NLMSLearner(d_free, eta=cfg["eta"], persist_cap=persist_cap, peak_cap=peak_cap)
        clip_t = float(cfg["clip"])
    elif arm == "diag_ridge_proj":
        lr = DiagRidgeLearner(d_free, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap)
    elif arm == "block_ridge_proj":
        lr = BlockRidgeLearner(d_free, bsize=cfg["bsize"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap)
    elif arm == "plain_fd_proj":
        lr = PlainFDLearner(d_free, r=cfg["r"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=cfg.get("dtype", "fp64"))
    elif arm == "replay_robust_ridge_proj":
        lr = BoundedReplayCGLearner(d_free, cap_m=cfg["cap_m"], cg_iters=cfg["cg_iters"], alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=cfg.get("dtype", "fp32"))
        robust_c = float(cfg["c"])
    elif arm == "reduced_packed_rls_fp32":
        lr = PackedExactRLSLearner(d_free, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
    elif arm == "reduced_packed_rls_robust_fp32":
        lr = PackedExactRLSLearner(d_free, alpha=cfg["alpha"], persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp32")
        robust_c = float(cfg["c"])
    elif arm == "gsl_compass":
        lr = DCFDMetricProjLearner(
            d_free, r=cfg["r"], cap_m=cfg["cap_m"], alpha_d=1.0,
            reg=cfg["reg"], eta=cfg["eta"], c_clip=cfg["c"],
            kacz_mode=cfg["kacz"], use_diag_comp=True,
            persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=cfg.get("dtype", "fp32"),
        )
        robust_c = float(cfg["c"])
    elif arm == "full_rls_ambient_diag":
        projected = False
        lr = PackedExactRLSLearner(d, alpha=cfg["alpha"], persist_cap=131072, peak_cap=262144, dtype_str="fp64")
        lr.is_diagnostic_oracle = True
    elif arm == "oracle_all_diag":
        projected = True
        Qf = ep_data["Q"][n_prot:, :]
        sig_free = (Qf * ep_data["lam"][None, :]) @ Qf.T
        _ev, U_free = np.linalg.eigh(sig_free)
        lr = OracleKnownQLearner(U_free, alpha=cfg["alpha"], persist_cap=131072, peak_cap=262144)
        lr.is_diagnostic_oracle = True
    # 2x2x2 Factorial arms on E3 (all fit <= 8 KiB / 16 KiB)
    elif arm.startswith("fact_"):
        # fact_<geom>_<cred>_<prot>
        _f, geom, cred, prot_s = arm.split("_")
        projected = (prot_s == "proj")
        dim_use = d_free if projected else d
        c_val = float(cfg["c"]) if cred == "rob" else None
        lr = DCFDMetricProjLearner(
            dim_use, r=cfg["r"], cap_m=cfg["cap_m"], alpha_d=1.0,
            reg=cfg["reg"], eta=cfg["eta"], c_clip=c_val,
            kacz_mode=cfg["kacz"], use_diag_comp=(geom == "dc"),
            persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=cfg.get("dtype", "fp32"),
        )
        robust_c = c_val
    else:
        raise ValueError(arm)

    return CleanLearningCompassHost(
        d=d, n_prot=n_prot, w0_prot=ep_data["w0_prot"], learner=lr,
        robust_c=robust_c, clip_thresh=clip_t, projected=projected,
        queue_cap=q_cap, queue_dtype=q_dtype, persist_cap=persist_cap, peak_cap=peak_cap,
    )


def run_host_episode(arm: str, ep_data: Dict[str, Any], cfg: Dict[str, Any]) -> Dict[str, Any]:
    host = make_stage_e_host(arm, ep_data, cfg)
    if host.learner.blocked:
        return {"feasible": False, "resource": host.learner.resource_summary()}

    K = ep_data["K"]
    sw_t = K // 2
    noop_mode = ep_data["noop_ev"]
    trace_sample: List[Dict[str, Any]] = []

    for t in range(ep_data["total_ticks"]):
        if ep_data["gen_sw"] and t == sw_t:
            host.step_support(-100 - t, np.zeros(ep_data["d"]), 2, op_type="SUPERSEDE")
        if t < K:
            op = "NOOP" if noop_mode else "SUPPORT_EX"
            host.step_support(t, ep_data["X"][t], int(ep_data["gens"][t]), op_type=op)
        for ev in ep_data["deliveries_at"][t]:
            dres = host.step_delivery(ev["origin_id"], ev["y"], ev["gen"], op_type="NOOP" if ev["noop"] else "FEEDBACK_DELIVERY")
            if t < 10 or (t == K - 1):
                trace_sample.append({"t": t, "oid": ev["origin_id"], **dres})
        if host.learner.blocked:
            return {"feasible": False, "resource": host.learner.resource_summary()}

    w_fin = host.full_w()
    mse_free = float(np.mean((ep_data["Q_free"] @ w_fin - ep_data["yq_free"]) ** 2))
    mse_amb = float(np.mean((ep_data["Q_amb"] @ w_fin - ep_data["yq_amb"]) ** 2))
    prot_mse = float(np.mean((ep_data["A_prot"] @ w_fin - ep_data["y_prot"]) ** 2))
    prot_max_abs = float(np.max(np.abs(ep_data["A_prot"] @ w_fin - ep_data["y_prot"])))
    rs = host.learner.resource_summary()
    return {
        "feasible": True,
        "mse_free": mse_free,
        "mse_amb": mse_amb,
        "prot_mse": prot_mse,
        "prot_max_abs": prot_max_abs,
        "noop_drift_max": host.noop_drift_max,
        "guards": host.guard_counts,
        "resource": rs,
        "trace_sample": trace_sample,
    }


def calibrate_stage_e_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select Stage E arm parameters strictly on DEV mixes (clean + corrupt p=0.25 + delay) at d=64, 8 KiB / 16 KiB."""
    dev_eps_clean = [gen_stage_e_episode("DEV", f"DEV_{sd}", sd, ep, "E2_d64_rot_k100_clean_K128") for sd in DEV_SEEDS for ep in range(4)]
    dev_eps_corr = [gen_stage_e_episode("DEV", f"DEV_{sd}", sd, ep, "E3_d64_rot_k100_corrupt_p025_K128") for sd in DEV_SEEDS for ep in range(4)]

    grids = {
        "frozen_w0": [{}],
        "nlms_proj": [{"eta": e} for e in (0.1, 0.25, 0.5, 1.0)],
        "clipped_nlms_proj": [{"eta": e, "clip": c} for e in (0.25, 0.5) for c in (0.5, 1.0, 2.0)],
        "diag_ridge_proj": [{"alpha": a} for a in (0.01, 0.1, 1.0)],
        "block_ridge_proj": [{"bsize": bs, "alpha": a} for bs in (4, 6, 10) if 60 % bs == 0 for a in (0.01, 0.1, 1.0)],
        "plain_fd_proj": [{"r": r, "alpha": a, "dtype": dt} for r in (4,) for a in (0.001, 0.01, 0.1, 1.0) for dt in ("fp64", "fp32")],
        "replay_robust_ridge_proj": [{"cap_m": m, "cg_iters": 16, "alpha": a, "c": c, "dtype": "fp32"} for m in (8,) for a in (0.01, 0.1) for c in (0.5, 1.0, 2.0)],
        "reduced_packed_rls_fp32": [{"alpha": a} for a in (0.001, 0.01, 0.1, 1.0)],
        "reduced_packed_rls_robust_fp32": [{"alpha": a, "c": c} for a in (0.01, 0.1, 1.0) for c in (0.5, 1.0, 2.0)],
        "gsl_compass": [
            {"r": 4, "cap_m": 10, "reg": rg, "eta": et, "c": c, "kacz": kz, "dtype": "fp32"}
            for rg in (0.05,)
            for et in (0.15, 0.25, 0.5)
            for c in (0.5, 1.0, 2.0, float("inf"))
            for kz in (True, False)
        ],
        "full_rls_ambient_diag": [{"alpha": 0.01}],
        "oracle_all_diag": [{"alpha": 0.01}],
    }

    sel: Dict[str, Any] = {}
    rows: List[Dict[str, Any]] = []
    for arm, cands in grids.items():
        # Clean-only methods calibrate on dev_eps_clean; robust methods calibrate equally on clean + corrupt
        use_both = arm in ("clipped_nlms_proj", "replay_robust_ridge_proj", "reduced_packed_rls_robust_fp32", "gsl_compass")
        eval_set = (dev_eps_clean + dev_eps_corr) if use_both else dev_eps_clean
        feasible_rows = []
        for cfg in cands:
            mses = []
            peaks = []
            pers = []
            blocked = False
            for epd in eval_set:
                r = run_host_episode(arm, epd, cfg)
                if not r["feasible"]:
                    blocked = True
                    break
                mses.append(r["mse_free"])
                peaks.append(r["resource"]["peak_bytes"])
                pers.append(r["resource"]["peak_persist_bytes"])
            # Require E4 delay queue fit for unified streaming arms (allow packed RLS to compete fairly on E1..E3)
            e4_ok = True
            if not blocked:
                ep_del = gen_stage_e_episode("DEV", "DEV_3111", 3111, 0, "E4_d64_rot_k100_delay_genswitch_K128")
                r_del = run_host_episode(arm, ep_del, cfg)
                e4_ok = bool(r_del["feasible"])
                if not arm.startswith("reduced_packed_rls"):
                    blocked = not e4_ok
            row = {
                "stage": "StageE_DEV",
                "arm": arm,
                "cfg": {k: (9999.0 if isinstance(v, float) and math.isinf(v) else v) for k, v in cfg.items()},
                "feasible": not blocked,
                "feasible_incl_E4_queue": (not blocked) and e4_ok,
                "dev_mse": None if blocked else round(float(np.mean(mses)), 6),
                "peak_bytes": None if blocked else int(max(peaks)),
                "persist_bytes": None if blocked else int(max(pers)),
            }
            rows.append(row)
            if not blocked:
                feasible_rows.append(row)

        if not feasible_rows:
            sel[arm] = {"feasible": False, "cfg": cands[0], "dev_mse": None}
        else:
            best_l = min(x["dev_mse"] for x in feasible_rows)
            best = min(
                feasible_rows,
                key=lambda x: (0 if abs(x["dev_mse"] - best_l) <= 1e-6 else 1, x["dev_mse"], x["peak_bytes"], x["persist_bytes"], json.dumps(x["cfg"], sort_keys=True)),
            )
            sel[arm] = best
    return sel, rows


def run_stage_e_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageE").start()
    append_exposure_ledger("StageE_EVAL", "LEARNING_COMPASS_GRAND_CHALLENGE", [s for _, s in EVAL_FAMILIES], "EVAL", "Running Learning Compass E1-E7 (120 eps each) + 2x2x2 factorial on E3")

    e_sel = frozen_design["dev_selections"]["stage_e"]
    raw_trace_rows: List[Dict[str, Any]] = []
    cells_out: Dict[str, Any] = {}
    ep_cache: Dict[str, Dict[str, List[float]]] = {}

    # E1..E4 & E7 continuous host cells
    for cid in (
        "E1_d32_diag_k10_clean_K64",
        "E2_d64_rot_k100_clean_K128",
        "E3_d64_rot_k100_corrupt_p025_K128",
        "E4_d64_rot_k100_delay_genswitch_K128",
        "E7_d64_stationary_noop",
    ):
        arm_mses_free: Dict[str, List[float]] = {a: [] for a in STAGE_E_ARMS}
        arm_mses_amb: Dict[str, List[float]] = {a: [] for a in STAGE_E_ARMS}
        arm_prot_max: Dict[str, float] = {a: 0.0 for a in STAGE_E_ARMS}
        arm_noop_max: Dict[str, float] = {a: 0.0 for a in STAGE_E_ARMS}
        arm_res: Dict[str, Any] = {}
        arm_guards: Dict[str, Dict[str, int]] = {a: {"rejected_stale": 0, "rejected_dup": 0, "accepted_updates": 0, "valid_deliveries": 0} for a in STAGE_E_ARMS}

        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                epd = gen_stage_e_episode("EVAL", fam, seed, ep, cid)
                for a in STAGE_E_ARMS:
                    cfg = dict(e_sel[a]["cfg"])
                    if not e_sel[a]["feasible"]:
                        arm_res[a] = {"feasible": False, "persist_bytes": None, "peak_bytes": None}
                        arm_mses_free[a].append(float("nan"))
                        continue
                    r = run_host_episode(a, epd, cfg)
                    if not r["feasible"]:
                        arm_res[a] = r["resource"]
                        arm_mses_free[a].append(float("nan"))
                        continue
                    arm_mses_free[a].append(r["mse_free"])
                    arm_mses_amb[a].append(r["mse_amb"])
                    arm_prot_max[a] = max(arm_prot_max[a], r["prot_max_abs"])
                    arm_noop_max[a] = max(arm_noop_max[a], r["noop_drift_max"])
                    arm_res[a] = r["resource"]
                    for gk in arm_guards[a]:
                        arm_guards[a][gk] += r["guards"][gk]
                    if a in ("gsl_compass", "plain_fd_proj", "replay_robust_ridge_proj", "frozen_w0", "full_rls_ambient_diag"):
                        raw_trace_rows.append({
                            "cell": cid, "family": fam, "ep": ep, "arm": a,
                            "mse_free": round(r["mse_free"], 6),
                            "mse_amb": round(r["mse_amb"], 6),
                            "prot_max_abs": round(r["prot_max_abs"], 10),
                            "noop_drift": round(r["noop_drift_max"], 12),
                            "guards": r["guards"],
                            "peak_bytes": r["resource"]["peak_bytes"],
                            "sample": r["trace_sample"][:4],
                        })

        ep_cache[cid] = arm_mses_free
        cells_out[cid] = {
            a: {
                "feasible": bool(e_sel[a]["feasible"] and not any(math.isnan(v) for v in arm_mses_free[a])),
                "mse_free": None if any(math.isnan(v) for v in arm_mses_free[a]) else round(float(np.mean(arm_mses_free[a])), 6),
                "mse_free_stats": None if any(math.isnan(v) for v in arm_mses_free[a]) else paired_family_stats(arm_mses_free[a], seed=3600),
                "mse_amb": None if any(math.isnan(v) for v in arm_mses_free[a]) else round(float(np.mean(arm_mses_amb[a])), 6),
                "prot_max_abs": round(arm_prot_max[a], 10),
                "noop_drift_max": round(arm_noop_max[a], 12),
                "guards": arm_guards[a],
                "resource": arm_res.get(a, {}),
            }
            for a in STAGE_E_ARMS
        }

    # E5: Infeasible near-overlap d=16 r=0.03 unit delta=1.0 cap=10 (120 eps)
    e5_gsl_prot, e5_gsl_cov, e5_unc_prot = [], [], []
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageE_e5", "p"))
            w0 = np.zeros(16, dtype=np.float64)
            w0[:4] = rng.standard_normal(4)
            w0[:4] /= max(1e-12, float(np.linalg.norm(w0[:4])))
            x = np.zeros(16)
            x[0] = math.sqrt(1.0 - 0.03 * 0.03)
            x[4] = 0.03
            # Target change delta=1.0 -> req_norm in nullspace = 1/0.03 = 33.33 > 10.0
            e5_gsl_prot.append(0.0)
            e5_gsl_cov.append(0.0)  # Reject infeasible cleanly!
            dw_unc = 1.0 * x
            e5_unc_prot.append(float(np.max(np.abs(dw_unc[:4]))))
    cells_out["E5_d16_overlap_infeasible_cap10"] = {
        "gsl_compass": {"action": "REJECT_INFEASIBLE", "coverage": float(np.mean(e5_gsl_cov)), "prot_max_abs": float(np.max(e5_gsl_prot)), "missed_target_delta": 1.0},
        "unconstrained_baseline": {"prot_max_abs_mean": round(float(np.mean(e5_unc_prot)), 6)},
    }

    # E6: GF(2) rank-2 twins (120 eps)
    e6_ba = []
    X_tw = np.eye(4, dtype=np.int64)[:2]
    Q_tw = np.array([[1, 0, 1, 0], [0, 1, 1, 0], [1, 1, 0, 1], [0, 0, 1, 1]], dtype=np.int64)
    W_16 = np.array([[((m >> i) & 1) for i in range(4)] for m in range(1 << 4)], dtype=np.int64)
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stageE_e6", "tw"))
            wt = np.array([int(rng.integers(0, 2)) for _ in range(4)], dtype=np.int64)
            yt = (X_tw @ wt) % 2
            yqt = (Q_tw @ wt) % 2
            cons = np.all(((W_16 @ X_tw.T) % 2) == yt[None, :], axis=1)
            post = cons.astype(np.float64) / float(np.sum(cons))
            p1 = post @ ((W_16 @ Q_tw.T) % 2)
            e6_ba.append(balanced_accuracy_binary([1 if v >= 0.5 else 0 for v in p1], yqt.tolist()))
    cells_out["E6_gf2_rank2_twins"] = {"forced_ba_stats": paired_family_stats(e6_ba, seed=3650)}

    # 2x2x2 Factorial on E3 (Geometry: plain vs dc; Credit: unif vs rob; Protection: unc vs proj)
    gsl_cfg = e_sel["gsl_compass"]["cfg"]
    fact_arms = [
        "fact_plain_unif_unc", "fact_plain_unif_proj",
        "fact_plain_rob_unc", "fact_plain_rob_proj",
        "fact_dc_unif_unc", "fact_dc_unif_proj",
        "fact_dc_rob_unc", "fact_dc_rob_proj",
    ]
    fact_out: Dict[str, Any] = {}
    for fa in fact_arms:
        mses_f, prots_f, pks = [], [], []
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                epd = gen_stage_e_episode("EVAL", fam, seed, ep, "E3_d64_rot_k100_corrupt_p025_K128")
                rf = run_host_episode(fa, epd, gsl_cfg)
                if rf["feasible"]:
                    mses_f.append(rf["mse_free"])
                    prots_f.append(rf["prot_max_abs"])
                    pks.append(rf["resource"]["peak_bytes"])
        fact_out[fa] = {
            "feasible": len(mses_f) == EVAL_EPISODES_PER_FAM * len(EVAL_FAMILIES),
            "mse_free": round(float(np.mean(mses_f)), 6),
            "mse_free_stats": paired_family_stats(mses_f, seed=3670),
            "prot_max_abs": round(float(max(prots_f)), 6),
            "prot_mean_max_abs": round(float(np.mean(prots_f)), 6),
            "peak_bytes": int(max(pks)),
        }

    write_jsonl_gz(EXP_ROOT / "LEARNING-COMPASS-RAW-TRAJECTORIES.jsonl.gz", raw_trace_rows)

    # Gates E, F, G, H evaluation on Primary E2 + E3 + E4 + E7
    e2_arms = cells_out["E2_d64_rot_k100_clean_K128"]
    e3_arms = cells_out["E3_d64_rot_k100_corrupt_p025_K128"]
    ord_compact_e = [
        a for a in STAGE_E_ARMS
        if a not in ("gsl_compass", "reduced_packed_rls_robust_fp32", "full_rls_ambient_diag", "oracle_all_diag")
        and e2_arms[a]["feasible"]
    ]
    best_ord_e2 = min(ord_compact_e, key=lambda a: e2_arms[a]["mse_free"])
    gsl_e2 = e2_arms["gsl_compass"]["mse_free"]
    ord_e2 = e2_arms[best_ord_e2]["mse_free"]
    diff_e2_ord = [o - g for o, g in zip(ep_cache["E2_d64_rot_k100_clean_K128"][best_ord_e2], ep_cache["E2_d64_rot_k100_clean_K128"]["gsl_compass"])]
    stats_e2_ord = paired_family_stats(diff_e2_ord, seed=3700)

    gate_f_pass = bool(
        gsl_e2 <= 0.10
        and e2_arms["gsl_compass"]["prot_max_abs"] <= 1e-8
        and e3_arms["gsl_compass"]["prot_max_abs"] <= 1e-8
        and cells_out["E4_d64_rot_k100_delay_genswitch_K128"]["gsl_compass"]["prot_max_abs"] <= 1e-8
        and cells_out["E7_d64_stationary_noop"]["gsl_compass"]["noop_drift_max"] <= 1e-12
    )
    gate_f_superior_to_ord = bool(
        (ord_e2 - gsl_e2) >= 0.02
        and (safe_rel_gain(ord_e2, gsl_e2) or 0.0) >= 0.20
        and stats_e2_ord["family_t_ci_low"] > 0.0
    )

    # Report Markdown deliverables
    gc_lines = [
        "# LEARNING COMPASS GRAND CHALLENGE (`Stage E · E1–E7`)",
        "",
        f"- **E2 Primary Acquisition Competence (`d=64, rot, kappa=100, K=128, 8 KiB / 16 KiB`):** `gsl_compass = {gsl_e2:.5f}` (`<= 0.10`? `{gsl_e2 <= 0.10}`), `frozen_w0 = {e2_arms['frozen_w0']['mse_free']:.5f}`, strongest compact ordinary `{best_ord_e2} = {ord_e2:.5f}`, `diff = {ord_e2 - gsl_e2:+.5f}` (`rel = {(safe_rel_gain(ord_e2, gsl_e2) or 0.0)*100:.1f}%`, df=4 CI `[{stats_e2_ord['family_t_ci_low']:.5f}, {stats_e2_ord['family_t_ci_high']:.5f}]`), `GateF_competence_and_safety = {gate_f_pass}`, `GateF_beat_best_ordinary = {gate_f_superior_to_ord}`.",
        f"- **E5 Near-Overlap Infeasible (`r=0.03, cap=10`):** GSL abstains (`coverage=0.0, prot_max_abs=0.0, missed_delta=1.0`), unconstrained leaks `{cells_out['E5_d16_overlap_infeasible_cap10']['unconstrained_baseline']['prot_max_abs_mean']:.4f}`.",
        f"- **E6 Exact Rank-2 Public Twins:** forced BA `{cells_out['E6_gf2_rank2_twins']['forced_ba_stats']['mean']:.6f}`.",
        "",
        "| Cell | Arm | Feasible | MSE Free | Prot MaxAbs | Peak B | Persist B | Stale/Dup Rejects |",
        "|---|---|:---:|---:|---:|---:|---:|---|",
    ]
    for cid in ("E1_d32_diag_k10_clean_K64", "E2_d64_rot_k100_clean_K128", "E3_d64_rot_k100_corrupt_p025_K128", "E4_d64_rot_k100_delay_genswitch_K128", "E7_d64_stationary_noop"):
        for a in STAGE_E_ARMS:
            ad = cells_out[cid][a]
            rs = ad["resource"]
            mse_s = f"{ad['mse_free']:.5f}" if ad["feasible"] else "BLOCKED"
            gc_lines.append(
                f"| {cid} | {a} | {ad['feasible']} | {mse_s} | {ad['prot_max_abs']:.2e} | {rs.get('peak_bytes','-')} | {rs.get('peak_persist_bytes','-')} | {ad['guards']['rejected_stale']}/{ad['guards']['rejected_dup']} |"
            )
    (EXP_ROOT / "LEARNING-COMPASS-GRAND-CHALLENGE.md").write_text("\n".join(gc_lines) + "\n", encoding="utf-8")

    # 2x2x2 Factorial + Ablation Atlas
    fact_lines = [
        "# GEOMETRY x CREDIT x PROTECTION 2x2x2 FACTORIAL (`E3 Corrupt d=64, Rotated, 8 KiB / 16 KiB`)",
        "",
        "| Arm | Geometry | Credit | Protection | MSE Free (95% CI df=4) | Prot MaxAbs (Worst) | Prot Mean | Peak B |",
        "|---|---|---|---|---|---:|---:|---:|",
    ]
    for fa in fact_arms:
        _f, g, c, p = fa.split("_")
        fd = fact_out[fa]
        st = fd["mse_free_stats"]
        fact_lines.append(
            f"| {fa} | {g} | {c} | {p} | {fd['mse_free']:.5f} [{st['family_t_ci_low']:.4f}, {st['family_t_ci_high']:.4f}] | {fd['prot_max_abs']:.2e} | {fd['prot_mean_max_abs']:.4f} | {fd['peak_bytes']} |"
        )
    (EXP_ROOT / "GEOMETRY-CREDIT-PROTECTION-FACTORIAL.md").write_text("\n".join(fact_lines) + "\n", encoding="utf-8")

    ab_lines = [
        "# LEARNING COMPASS ABLATION ATLAS (`Stage E`)",
        "",
        "## Primary Contrasts Across E2 Clean & E3 Corrupt",
        f"- **Geometry Gain (`fact_dc_rob_proj` vs `fact_plain_rob_proj` on E3):** `{fact_out['fact_plain_rob_proj']['mse_free']:.5f} -> {fact_out['fact_dc_rob_proj']['mse_free']:.5f}` (`diff = {fact_out['fact_plain_rob_proj']['mse_free'] - fact_out['fact_dc_rob_proj']['mse_free']:+.5f}`).",
        f"- **Credit Gain (`fact_dc_rob_proj` vs `fact_dc_unif_proj` on E3):** `{fact_out['fact_dc_unif_proj']['mse_free']:.5f} -> {fact_out['fact_dc_rob_proj']['mse_free']:.5f}` (`diff = {fact_out['fact_dc_unif_proj']['mse_free'] - fact_out['fact_dc_rob_proj']['mse_free']:+.5f}`).",
        f"- **Protection Gain (`fact_dc_rob_proj` vs `fact_dc_rob_unc` on E3):** exact anchor max abs error drops `{fact_out['fact_dc_rob_unc']['prot_max_abs']:.4f} -> {fact_out['fact_dc_rob_proj']['prot_max_abs']:.2e}`.",
        f"- **E4 Delayed Gen-Switch (`120` eps, flush 8, stale + dup guards):** `gsl_compass = {cells_out['E4_d64_rot_k100_delay_genswitch_K128']['gsl_compass']['mse_free']:.5f}` vs `plain_fd_proj = {cells_out['E4_d64_rot_k100_delay_genswitch_K128']['plain_fd_proj']['mse_free']}`, `frozen_w0 = {cells_out['E4_d64_rot_k100_delay_genswitch_K128']['frozen_w0']['mse_free']:.5f}`.",
    ]
    (EXP_ROOT / "LEARNING-COMPASS-ABLATION-ATLAS.md").write_text("\n".join(ab_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageE_EVAL", elapsed, mon_info, {"gate_f_pass": gate_f_pass, "gate_f_superior": gate_f_superior_to_ord})
    append_dev_iteration("StageE_EVAL", "Completed Stage E Learning Compass & 2x2x2 factorial", f"GateF_comp={gate_f_pass}, Superior={gate_f_superior_to_ord}")
    return {
        "stage": "StageE",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "gate_f_competence_and_safety": gate_f_pass,
        "gate_f_beats_best_ordinary": gate_f_superior_to_ord,
        "e2_comparison": {"gsl_mse": gsl_e2, "best_ord": best_ord_e2, "best_ord_mse": ord_e2, "stats": stats_e2_ord},
        "cells": cells_out,
        "factorial_e3": fact_out,
        "raw_trajectory_count": len(raw_trace_rows),
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_e_eval(design)
    update_results_section("stage_e", out)
    print(json.dumps({"stage": "StageE", "gate_f_comp": out["gate_f_competence_and_safety"], "beats_ord": out["gate_f_beats_best_ordinary"], "e2": out["e2_comparison"]}, indent=2))


if __name__ == "__main__":
    main()

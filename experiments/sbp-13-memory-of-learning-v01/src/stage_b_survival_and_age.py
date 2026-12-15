"""Stage B for FIREFLY XV / SBP-13: B1 Acquired-Function Survival (d=16), B2 Neural Adaptive Potential Probe (ReLU & tanh Age 0..500), and B3 Causal Plasticity Restoration."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp13_common import (
    AllocationCapError,
    AllocationLedger,
    CAMPAIGN,
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    NEURAL_PEAK_CAP,
    NEURAL_PERSIST_CAP,
    PRIMARY_VAULT_PEAK,
    PRIMARY_VAULT_PERSIST,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    sample_real_inputs,
    sha256_seed,
    update_results_section,
    write_json_checked,
    write_jsonl,
)


# ---------------------------------------------------------------------------
# Packed fp32 upper-triangular Ridge helper (exact d=16: 136 floats = 544 B)
# ---------------------------------------------------------------------------

def _pack_sym(G: np.ndarray) -> np.ndarray:
    idx = np.triu_indices(G.shape[0])
    return G[idx].astype(np.float32)


def _unpack_sym(vec: np.ndarray, d: int) -> np.ndarray:
    G = np.zeros((d, d), dtype=np.float64)
    idx = np.triu_indices(d)
    G[idx] = vec.astype(np.float64)
    G = G + G.T - np.diag(np.diag(G))
    return G


# ---------------------------------------------------------------------------
# B1: Acquired-Function Survival (d=16, K=32, T in {0,1,10,100,500})
# ---------------------------------------------------------------------------

B1_ARMS: Tuple[str, ...] = (
    "frozen_zero",
    "shared_nlms",
    "ctx_nlms_bank",
    "ctx_packed_ridge_bank",
    "snapshot_w_store",
    "replay_fifo",
    "replay_reservoir",
    "replay_ctx_balanced",
    "anchor_penalty_shared",
    "ewc_ogd_shared",
    "joint_history_oracle_diag",
)


def _gen_b1_episode(split: str, fam: str, seed: int, ep: int) -> Dict[str, Any]:
    d, K = 16, 32
    rng_w = np.random.default_rng(sha256_seed(split, fam, seed, ep, "B1", "targets"))
    targets = {}
    for cname in ("A", "B", "C", "A_prime", "U"):
        v = rng_w.standard_normal(d)
        targets[cname] = v / max(1e-12, float(np.linalg.norm(v)))

    # 32 support samples per context (capped max 500 intervening draws for T<=500)
    sup = {
        cname: sample_real_inputs(K, d, split, fam, seed, ep, "B1", f"sup_{cname}", ensure_full_rank=True)
        for cname in ("A", "B", "C", "A_prime")
    }
    inter_B = sample_real_inputs(500, d, split, fam, seed, ep, "B1", "inter_B", ensure_full_rank=False)
    relearn_A = sample_real_inputs(32, d, split, fam, seed, ep, "B1", "relearn_A", ensure_full_rank=True)
    # 128 isotropic queries for evaluation
    rng_q = np.random.default_rng(sha256_seed(split, fam, seed, ep, "B1", "queries"))
    Q = rng_q.standard_normal((128, d))
    return {"d": d, "K": K, "targets": targets, "sup": sup, "inter_B": inter_B, "relearn_A": relearn_A, "Q": Q}


def _run_b1_arm(arm: str, epd: Dict[str, Any], cfg: Dict[str, Any], schedule: str, T_inter: int) -> Dict[str, Any]:
    """Run one Stage B1 trajectory and return native A MSE, restored A MSE, relearning curve MSEs, U drift, bytes."""
    d, K = epd["d"], epd["K"]
    Q = epd["Q"]
    tgts = epd["targets"]
    alpha = float(cfg.get("alpha", 0.1))
    eta = float(cfg.get("eta", 0.5))
    mu = float(cfg.get("mu", 10.0))
    cap_m = int(cfg.get("cap_m", 16))

    ledger = AllocationLedger(PRIMARY_VAULT_PERSIST, PRIMARY_VAULT_PEAK, strict_preflight=(arm != "joint_history_oracle_diag"))
    blocked = False
    w_shared = np.zeros(d, dtype=np.float64)
    ctx_w: Dict[str, np.ndarray] = {}
    ctx_G: Dict[str, np.ndarray] = {}
    ctx_b: Dict[str, np.ndarray] = {}
    snaps: Dict[str, np.ndarray] = {}
    rep_buf: List[Tuple[str, np.ndarray, float]] = []
    seen_cnt = 0
    anchor_X: Optional[np.ndarray] = None
    anchor_y: Optional[np.ndarray] = None
    G_diag_A = np.zeros(d, dtype=np.float64)
    w_A_ref = np.zeros(d, dtype=np.float64)

    def _charge_state() -> bool:
        nonlocal blocked
        try:
            if arm in ("frozen_zero",):
                ledger.set_persist("base", 32, 0)
            elif arm in ("shared_nlms",):
                ledger.set_persist("w", d * 4, 64)
            elif arm in ("ctx_nlms_bank",):
                ledger.set_persist("bank", max(1, len(ctx_w)) * (d * 4 + 32), 64)
            elif arm in ("ctx_packed_ridge_bank",):
                ledger.set_persist("bank", max(1, len(ctx_w)) * ((d * (d + 1) // 2 + 2 * d) * 4 + 32), 64)
            elif arm in ("snapshot_w_store",):
                ledger.set_persist("w_snap", d * 4 + max(1, len(snaps)) * (d * 4 + 32), 64)
            elif arm.startswith("replay_"):
                ledger.set_persist("replay", d * 4 + len(rep_buf) * ((d + 2) * 4), 64)
            elif arm in ("anchor_penalty_shared", "ewc_ogd_shared"):
                ledger.set_persist("prot", 3 * d * 4 + (0 if anchor_X is None else anchor_X.size * 4), 64)
            else:
                ledger.set_persist("joint", d * 8 + len(rep_buf) * (d + 2) * 8, 64)
            return True
        except AllocationCapError:
            blocked = True
            return False

    def _learn_step(ctx: str, x: np.ndarray, y: float) -> None:
        nonlocal w_shared, seen_cnt, anchor_X, anchor_y, G_diag_A
        if blocked:
            return
        if arm == "frozen_zero":
            return
        if arm == "shared_nlms":
            err = y - float(x @ w_shared)
            w_shared += (eta * err / (float(x @ x) + 1e-8)) * x
        elif arm == "ctx_nlms_bank":
            wc = ctx_w.setdefault(ctx, np.zeros(d, dtype=np.float64))
            err = y - float(x @ wc)
            wc += (eta * err / (float(x @ x) + 1e-8)) * x
        elif arm == "ctx_packed_ridge_bank":
            if ctx not in ctx_G:
                ctx_G[ctx] = np.zeros(d * (d + 1) // 2, dtype=np.float32)
                ctx_b[ctx] = np.zeros(d, dtype=np.float32)
                ctx_w[ctx] = np.zeros(d, dtype=np.float64)
                if not _charge_state():
                    return
            G_full = _unpack_sym(ctx_G[ctx], d) + np.outer(x, x)
            ctx_G[ctx] = _pack_sym(G_full)
            ctx_b[ctx] = (ctx_b[ctx].astype(np.float64) + x * y).astype(np.float32)
            ctx_w[ctx] = np.linalg.solve(G_full + alpha * np.eye(d), ctx_b[ctx].astype(np.float64))
        elif arm == "snapshot_w_store":
            err = y - float(x @ w_shared)
            w_shared += (eta * err / (float(x @ x) + 1e-8)) * x
        elif arm.startswith("replay_"):
            seen_cnt += 1
            if arm == "replay_fifo":
                if len(rep_buf) >= cap_m:
                    rep_buf.pop(0)
                rep_buf.append((ctx, x.astype(np.float32), y))
            elif arm == "replay_reservoir":
                if len(rep_buf) < cap_m:
                    rep_buf.append((ctx, x.astype(np.float32), y))
                else:
                    rng_r = np.random.default_rng(40000 + seen_cnt)
                    j = int(rng_r.integers(0, seen_cnt))
                    if j < cap_m:
                        rep_buf[j] = (ctx, x.astype(np.float32), y)
            else:  # replay_ctx_balanced
                if len(rep_buf) < cap_m:
                    rep_buf.append((ctx, x.astype(np.float32), y))
                else:
                    # Replace oldest in most-overrepresented context
                    counts: Dict[str, int] = {}
                    for c_r, _, _ in rep_buf:
                        counts[c_r] = counts.get(c_r, 0) + 1
                    top_c = max(counts, key=lambda k: counts[k])
                    for idx_r, (c_r, _, _) in enumerate(rep_buf):
                        if c_r == top_c:
                            rep_buf.pop(idx_r)
                            break
                    rep_buf.append((ctx, x.astype(np.float32), y))
            # Update shared w + balanced replay step
            err = y - float(x @ w_shared)
            w_shared += (eta * err / (float(x @ x) + 1e-8)) * x
            for _cr, xr, yr in rep_buf:
                xr64 = xr.astype(np.float64)
                w_shared += (eta * (yr - float(xr64 @ w_shared)) / (float(xr64 @ xr64) + 1e-8)) * xr64
        elif arm == "anchor_penalty_shared":
            # Online update + penalty pulling toward saved anchor_X predictions
            err = y - float(x @ w_shared)
            grad = -err * x
            if anchor_X is not None and anchor_y is not None:
                res_a = anchor_X @ w_shared - anchor_y
                grad += (mu / len(anchor_X)) * (anchor_X.T @ res_a)
            w_shared -= (eta / (float(x @ x) + 1.0 + (mu if anchor_X is not None else 0.0))) * grad
        elif arm == "ewc_ogd_shared":
            if ctx == "A":
                err = y - float(x @ w_shared)
                w_shared += (eta * err / (float(x @ x) + 1e-8)) * x
                G_diag_A += x * x
            else:
                # Diagonal EWC step against (w_A_ref, G_diag_A)
                err = y - float(x @ w_shared)
                w_shared = w_shared + (eta * err / (float(x @ x) + mu * float(np.mean(G_diag_A)) + 1.0)) * x
                w_shared = (w_shared + (eta * 0.1 * mu * G_diag_A * w_A_ref)) / (1.0 + eta * 0.1 * mu * G_diag_A)
        elif arm == "joint_history_oracle_diag":
            rep_buf.append((ctx, x, y))
            X_all = np.array([r[1] for r in rep_buf if r[0] == ctx], dtype=np.float64)
            y_all = np.array([r[2] for r in rep_buf if r[0] == ctx], dtype=np.float64)
            ctx_w[ctx] = np.linalg.solve(X_all.T @ X_all + alpha * np.eye(d), X_all.T @ y_all)

    def _predict_ctx(ctx: str, w_vec: np.ndarray) -> float:
        return float(np.mean((Q @ w_vec - (Q @ tgts[ctx])) ** 2))

    def _cur_w(ctx: str) -> np.ndarray:
        if arm in ("ctx_nlms_bank", "ctx_packed_ridge_bank", "joint_history_oracle_diag"):
            return ctx_w.get(ctx, np.zeros(d, dtype=np.float64))
        return w_shared

    _charge_state()
    # 1. Acquire A (K=32)
    XA = epd["sup"]["A"]
    yA = XA @ tgts["A"]
    for t in range(K):
        _learn_step("A", XA[t], float(yA[t]))
    if arm == "snapshot_w_store":
        snaps["A"] = w_shared.astype(np.float32).copy()
        _charge_state()
    elif arm == "anchor_penalty_shared":
        anchor_X = XA[:4].astype(np.float32).copy()
        anchor_y = (anchor_X.astype(np.float64) @ w_shared).astype(np.float32)
        _charge_state()
    elif arm == "ewc_ogd_shared":
        w_A_ref = w_shared.copy()
    wA_ckpt = _cur_w("A").copy()
    mseA_post = _predict_ctx("A", wA_ckpt)

    # 2. Intervening phase by schedule
    if schedule == "recurrence_active":
        XB_all = epd["inter_B"]
        yB_all = XB_all @ tgts["B"]
        for t in range(T_inter):
            _learn_step("B", XB_all[t], float(yB_all[t]))
    elif schedule == "recurrence_quiet":
        pass  # T quiet / nonlearning operations
    elif schedule == "expansion_ABC":
        for c_mid in ("B", "C"):
            Xm = epd["sup"][c_mid]
            ym = Xm @ tgts[c_mid]
            for t in range(K):
                _learn_step(c_mid, Xm[t], float(ym[t]))
    elif schedule == "coexist_conflict":
        XB = epd["sup"]["B"]
        yB = XB @ tgts["B"]
        for t in range(K):
            _learn_step("B", XB[t], float(yB[t]))
            # Conflicting same-input probe in A vs B
            _learn_step("A", XB[t], float(XB[t] @ tgts["A"]))
    elif schedule == "replacement_A_prime":
        Xp = epd["sup"]["A_prime"]
        yp = Xp @ tgts["A_prime"]
        for t in range(K):
            _learn_step("A_prime", Xp[t], float(yp[t]))

    # 3. Return to A (zero-feedback native -> lawful restore -> relearn curve)
    mseA_native = _predict_ctx("A", _cur_w("A"))
    if arm == "snapshot_w_store" and "A" in snaps and not blocked:
        w_shared = snaps["A"].astype(np.float64).copy()
    elif arm == "replay_ctx_balanced" and not blocked:
        # Lawful zero-feedback replay consolidation from retained buffer only for A!
        a_rows = [(xr.astype(np.float64), yr) for c_r, xr, yr in rep_buf if c_r == "A"]
        if a_rows:
            Xa_r = np.array([r[0] for r in a_rows])
            ya_r = np.array([r[1] for r in a_rows])
            w_shared = np.linalg.solve(Xa_r.T @ Xa_r + alpha * np.eye(d), Xa_r.T @ ya_r)
    mseA_restored = _predict_ctx("A", _cur_w("A"))

    # Relearning support K in {1, 2, 4, 8, 16, 32} on cloned state
    relearn_curve: Dict[str, float] = {}
    XR = epd["relearn_A"]
    yR = XR @ tgts["A"]
    # Clone vector for relearning simulation
    w_re = _cur_w("A").copy()
    G_re = _unpack_sym(ctx_G["A"], d) if (arm == "ctx_packed_ridge_bank" and "A" in ctx_G) else None
    b_re = ctx_b["A"].astype(np.float64).copy() if (arm == "ctx_packed_ridge_bank" and "A" in ctx_b) else None
    for t in range(32):
        if arm == "ctx_packed_ridge_bank" and G_re is not None and b_re is not None:
            G_re += np.outer(XR[t], XR[t])
            b_re += XR[t] * float(yR[t])
            w_re = np.linalg.solve(G_re + alpha * np.eye(d), b_re)
        elif arm != "frozen_zero":
            w_re += (eta * (float(yR[t]) - float(XR[t] @ w_re)) / (float(XR[t] @ XR[t]) + 1e-8)) * XR[t]
        if (t + 1) in (1, 2, 4, 8, 16, 32):
            relearn_curve[str(t + 1)] = round(_predict_ctx("A", w_re), 6)

    rs = ledger.summary()
    return {
        "feasible": not blocked and rs["feasible"],
        "mseA_post": round(mseA_post, 6),
        "mseA_native": round(mseA_native, 6),
        "mseA_restored": round(mseA_restored, 6),
        "relearn_curve": relearn_curve,
        "peak_bytes": rs["peak_bytes"],
        "persist_bytes": rs["peak_persist_bytes"],
    }


# ---------------------------------------------------------------------------
# B2 & B3: Neural Adaptive Potential Probe & Restoration (ReLU / tanh)
# ---------------------------------------------------------------------------

def _act_and_deriv(pre: np.ndarray, phi: str) -> Tuple[np.ndarray, np.ndarray]:
    if phi == "relu":
        a = np.maximum(0.0, pre)
        d = (pre > 0.0).astype(np.float64)
        return a, d
    a = np.tanh(pre)
    d = 1.0 - a * a
    return a, d


class NeuralProbeModel:
    """f(x) = x0 + v^T [phi(W z + b) - phi(b)], protected (x0=1, z=0) == 1.0 identically."""

    def __init__(self, split: str, fam: str, seed: int, ep: int, phi: str, opt_type: str, lr: float, wd: float) -> None:
        self.d_z = 8
        self.width = 16
        self.phi = phi
        self.opt_type = opt_type
        self.lr = float(lr)
        self.wd = float(wd)
        self.ledger = AllocationLedger(NEURAL_PERSIST_CAP, NEURAL_PEAK_CAP, strict_preflight=True)

        rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"B2_{phi}", "init"))
        self.W = rng.standard_normal((self.width, self.d_z)) / math.sqrt(self.d_z)
        self.b = np.zeros(self.width, dtype=np.float64)
        self.v = rng.standard_normal(self.width) / math.sqrt(self.width)
        # Adam states
        self.mW = np.zeros_like(self.W)
        self.vW = np.zeros_like(self.W)
        self.mb = np.zeros_like(self.b)
        self.vb = np.zeros_like(self.b)
        self.mv = np.zeros_like(self.v)
        self.vv = np.zeros_like(self.v)
        self.step_t = 0
        self.ledger.set_persist("params_opt", (self.W.size + self.b.size + self.v.size) * 8 * (3 if opt_type == "adam" else 1), 128)

    def clone(self) -> "NeuralProbeModel":
        m = NeuralProbeModel.__new__(NeuralProbeModel)
        m.d_z, m.width, m.phi, m.opt_type, m.lr, m.wd = self.d_z, self.width, self.phi, self.opt_type, self.lr, self.wd
        m.ledger = AllocationLedger(NEURAL_PERSIST_CAP, NEURAL_PEAK_CAP, strict_preflight=True)
        m.ledger.set_persist("params_opt", self.ledger.current_persist(), 0)
        m.W, m.b, m.v = self.W.copy(), self.b.copy(), self.v.copy()
        m.mW, m.vW, m.mb, m.vb, m.mv, m.vv = self.mW.copy(), self.vW.copy(), self.mb.copy(), self.vb.copy(), self.mv.copy(), self.vv.copy()
        m.step_t = self.step_t
        return m

    def forward_z(self, Z: np.ndarray) -> np.ndarray:
        """Evaluate centered component v^T [phi(W z + b) - phi(b)] (x0 term is additive 1*x0)."""
        pre = Z @ self.W.T + self.b[None, :]
        h, _ = _act_and_deriv(pre, self.phi)
        hb, _ = _act_and_deriv(self.b, self.phi)
        return (h - hb[None, :]) @ self.v

    def protected_output(self) -> float:
        return float(1.0 + self.forward_z(np.zeros((1, self.d_z)))[0])

    def step_batch(self, Z: np.ndarray, y: np.ndarray) -> Tuple[float, float]:
        """One gradient step over batch (Z, y) returning (grad_norm, param_delta_norm)."""
        n = len(Z)
        pre = Z @ self.W.T + self.b[None, :]
        h, dh = _act_and_deriv(pre, self.phi)
        hb, dhb = _act_and_deriv(self.b, self.phi)
        diff_h = h - hb[None, :]
        pred = diff_h @ self.v
        err = (pred - y) / n  # dL/dpred for L = 0.5/n sum (pred - y)^2

        g_v = diff_h.T @ err
        g_h = err[:, None] * self.v[None, :]
        g_pre = g_h * dh
        g_W = g_pre.T @ Z
        g_b = np.sum(g_pre, axis=0) - np.sum(err) * self.v * dhb
        if self.wd > 0.0:
            g_W += self.wd * self.W
            g_v += self.wd * self.v

        gnorm = math.sqrt(float(np.sum(g_W ** 2) + np.sum(g_b ** 2) + np.sum(g_v ** 2)))
        W0, b0, v0 = self.W.copy(), self.b.copy(), self.v.copy()
        self.step_t += 1

        if self.opt_type == "sgd":
            self.W -= self.lr * g_W
            self.b -= self.lr * g_b
            self.v -= self.lr * g_v
        else:
            b1, b2, eps = 0.90, 0.999, 1e-8
            t = self.step_t
            for p, g, m_arr, v_arr in ((self.W, g_W, self.mW, self.vW), (self.b, g_b, self.mb, self.vb), (self.v, g_v, self.mv, self.vv)):
                m_arr[:] = b1 * m_arr + (1.0 - b1) * g
                v_arr[:] = b2 * v_arr + (1.0 - b2) * (g * g)
                mhat = m_arr / (1.0 - b1 ** t)
                vhat = v_arr / (1.0 - b2 ** t)
                p -= self.lr * mhat / (np.sqrt(vhat) + eps)

        pdelta = math.sqrt(float(np.sum((self.W - W0) ** 2) + np.sum((self.b - b0) ** 2) + np.sum((self.v - v0) ** 2)))
        return gnorm, pdelta

    def unit_diagnostics(self, Z_probe: np.ndarray) -> Dict[str, Any]:
        pre = Z_probe @ self.W.T + self.b[None, :]
        h, dh = _act_and_deriv(pre, self.phi)
        hb, _ = _act_and_deriv(self.b, self.phi)
        acts = np.abs(h - hb[None, :])
        dead_frac = float(np.mean(np.max(acts, axis=0) <= 1e-8))
        # Effective Jacobian wrt (W, b, v) on Z_probe
        svals = np.linalg.svd(h, compute_uv=False)
        act_rank = int(np.sum(svals > 1e-6))
        return {"dead_unit_frac": round(dead_frac, 4), "act_rank": act_rank, "top_sval": round(float(svals[0]), 4)}


def _build_norm_bank() -> np.ndarray:
    rng = np.random.default_rng(sha256_seed("EVAL", "BANK", 37101, 0, "norm_bank", "z"))
    return rng.standard_normal((4096, 8))


def _sample_teacher(Z_bank: np.ndarray, split: str, fam: str, seed: int, ep: int, task_tag: str) -> Tuple[np.ndarray, np.ndarray, np.ndarray, float]:
    rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, "B2_teacher", task_tag))
    Wt = rng.standard_normal((4, 8)) / math.sqrt(8)
    vt = rng.standard_normal(4) / math.sqrt(4)
    raw = np.tanh(Z_bank @ Wt.T) @ vt
    rms = max(1e-8, float(np.sqrt(np.mean(raw * raw))))
    return Wt, vt, 1.0 / rms, rms


def _eval_teacher(Z: np.ndarray, Wt: np.ndarray, vt: np.ndarray, scale: float) -> np.ndarray:
    return (np.tanh(Z @ Wt.T) @ vt) * scale


def calibrate_stage_b_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Calibrate B1 (linear) and B2 (neural SGD/Adam at Age 0 and Age 100 ONLY!) strictly on DEV_SEEDS."""
    rows: List[Dict[str, Any]] = []
    # B1 linear calibration on recurrence_active T=100
    dev_b1 = [_gen_b1_episode("DEV", f"DEV_{sd}", sd, ep) for sd in DEV_SEEDS for ep in range(DEV_EPISODES_PER_SEED)]
    b1_grids = {
        "frozen_zero": [{}],
        "shared_nlms": [{"eta": e} for e in (0.10, 0.25, 0.50, 1.00)],
        "ctx_nlms_bank": [{"eta": e} for e in (0.10, 0.25, 0.50, 1.00)],
        "ctx_packed_ridge_bank": [{"alpha": a} for a in (0.01, 0.10, 1.00)],
        "snapshot_w_store": [{"eta": e} for e in (0.25, 0.50, 1.00)],
        "replay_fifo": [{"eta": 0.50, "cap_m": m} for m in (8, 16, 32)],
        "replay_reservoir": [{"eta": 0.50, "cap_m": m} for m in (8, 16, 32)],
        "replay_ctx_balanced": [{"eta": 0.50, "cap_m": m} for m in (8, 16, 32)],
        "anchor_penalty_shared": [{"eta": 0.50, "mu": mu} for mu in (1.0, 10.0, 100.0)],
        "ewc_ogd_shared": [{"eta": 0.50, "mu": mu} for mu in (1.0, 10.0, 100.0)],
        "joint_history_oracle_diag": [{"alpha": 0.01}],
    }
    b1_sel: Dict[str, Any] = {}
    for arm, cands in b1_grids.items():
        feas_rows = []
        for cfg in cands:
            mses, peaks, pers, blocked = [], [], [], False
            for epd in dev_b1[:12]:
                r = _run_b1_arm(arm, epd, cfg, "recurrence_active", 100)
                if not r["feasible"]:
                    blocked = True
                    break
                mses.append(r["mseA_restored"])
                peaks.append(r["peak_bytes"])
                pers.append(r["persist_bytes"])
            row = {"stage": "B1_DEV", "arm": arm, "cfg": cfg, "feasible": not blocked, "dev_mse": None if blocked else round(float(np.mean(mses)), 6), "peak": None if blocked else int(max(peaks)), "persist": None if blocked else int(max(pers))}
            rows.append(row)
            if not blocked:
                feas_rows.append(row)
        b1_sel[arm] = min(feas_rows, key=lambda x: (round(x["dev_mse"], 6), x["peak"], x["persist"], json.dumps(x["cfg"], sort_keys=True))) if feas_rows else {"feasible": False, "cfg": cands[0], "dev_mse": None}

    # B2 Neural calibration STRICTLY at Age 0 and Age 100 (NEVER Age 500!) per Section 6
    Z_bank = _build_norm_bank()
    b2_grids = (
        [("sgd", lr, wd) for lr in (0.01, 0.03, 0.10) for wd in (0.0, 0.0001)]
        + [("adam", lr, wd) for lr in (0.001, 0.003, 0.010) for wd in (0.0, 0.0001)]
    )
    b2_sel: Dict[str, Any] = {}
    for phi in ("relu", "tanh"):
        best_r = None
        for opt_t, lr, wd in b2_grids:
            mses = []
            for sd in DEV_SEEDS:
                for ep in range(4):  # 12 DEV eps across 3 families
                    m = NeuralProbeModel("DEV", f"DEV_{sd}", sd, ep, phi, opt_t, lr, wd)
                    rng_d = np.random.default_rng(sha256_seed("DEV", f"DEV_{sd}", sd, ep, "B2_data", "age"))
                    # Evaluate Age 0 probe
                    Wt_p, vt_p, sc_p, _ = _sample_teacher(Z_bank, "DEV", f"DEV_{sd}", sd, ep, "probe0")
                    Zp = rng_d.standard_normal((32, 8))
                    yp = _eval_teacher(Zp, Wt_p, vt_p, sc_p)
                    Zq = rng_d.standard_normal((64, 8))
                    yq = _eval_teacher(Zq, Wt_p, vt_p, sc_p)
                    c0 = m.clone()
                    for k in range(32):
                        c0.step_batch(Zp[k : k + 1], yp[k : k + 1])
                    mses.append(float(np.mean((c0.forward_z(Zq) - yq) ** 2)))
                    # Age 100 steps
                    for t in range(100):
                        Wt_a, vt_a, sc_a, _ = _sample_teacher(Z_bank, "DEV", f"DEV_{sd}", sd, ep, f"age_{t}")
                        Za = rng_d.standard_normal((8, 8))
                        m.step_batch(Za, _eval_teacher(Za, Wt_a, vt_a, sc_a))
                    c100 = m.clone()
                    for k in range(32):
                        c100.step_batch(Zp[k : k + 1], yp[k : k + 1])
                    mses.append(float(np.mean((c100.forward_z(Zq) - yq) ** 2)))
            row = {"stage": f"B2_DEV_{phi}", "opt": opt_t, "lr": lr, "wd": wd, "dev_mse_age0_100": round(float(np.mean(mses)), 6)}
            rows.append(row)
            if best_r is None or row["dev_mse_age0_100"] < best_r["dev_mse_age0_100"] - 1e-6:
                best_r = row
        b2_sel[phi] = best_r

    return {"b1": b1_sel, "b2": b2_sel}, rows


def run_stage_b_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageB").start()
    append_exposure_ledger("StageB_EVAL", "SURVIVAL_AND_NEURAL_AGE", [s for _, s in EVAL_FAMILIES], "EVAL", "Running B1 survival (120 eps) & B2/B3 ReLU/tanh Age 0..500 + causal restoration")

    b_sel = frozen_design["dev_selections"]["stage_b"]
    b1_sel = b_sel["b1"]
    b2_sel = b_sel["b2"]

    # 1. Run B1 across schedules & T=100 primary (plus recurrence active T={0,1,10,100,500} for primary comparators)
    b1_schedules = (
        ("recurrence_active", 100),
        ("recurrence_quiet", 100),
        ("expansion_ABC", 32),
        ("coexist_conflict", 32),
        ("replacement_A_prime", 32),
    )
    b1_out: Dict[str, Any] = {}
    zero_fb_ledger: List[Dict[str, Any]] = []
    fresh_baseline_relearn: Dict[str, List[float]] = {str(k): [] for k in (1, 2, 4, 8, 16, 32)}

    # Compute fresh no-prior-A NLMS baseline once for relearning savings comparison
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            epd = _gen_b1_episode("EVAL", fam, seed, ep)
            wf = np.zeros(16)
            XR = epd["relearn_A"]
            yR = XR @ epd["targets"]["A"]
            for t in range(32):
                wf += (0.5 * (float(yR[t]) - float(XR[t] @ wf)) / (float(XR[t] @ XR[t]) + 1e-8)) * XR[t]
                if (t + 1) in (1, 2, 4, 8, 16, 32):
                    fresh_baseline_relearn[str(t + 1)].append(float(np.mean((epd["Q"] @ wf - epd["Q"] @ epd["targets"]["A"]) ** 2)))

    for sched, T_val in b1_schedules:
        arm_ep_res: Dict[str, List[Dict[str, Any]]] = {a: [] for a in B1_ARMS}
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                epd = _gen_b1_episode("EVAL", fam, seed, ep)
                for a in B1_ARMS:
                    if not b1_sel[a]["feasible"]:
                        arm_ep_res[a].append({"feasible": False})
                        continue
                    r = _run_b1_arm(a, epd, b1_sel[a]["cfg"], sched, T_val)
                    arm_ep_res[a].append(r)
                    if ep == 0 and a in ("shared_nlms", "ctx_packed_ridge_bank", "snapshot_w_store", "replay_ctx_balanced", "ewc_ogd_shared"):
                        zero_fb_ledger.append({"schedule": sched, "family": fam, "arm": a, **{k: v for k, v in r.items() if k != "relearn_curve"}})
        s_out = {}
        for a in B1_ARMS:
            rows_a = arm_ep_res[a]
            if not rows_a[0]["feasible"]:
                s_out[a] = {"feasible": False}
            else:
                s_out[a] = {
                    "feasible": True,
                    "mseA_post": round(float(np.mean([r["mseA_post"] for r in rows_a])), 6),
                    "mseA_native": round(float(np.mean([r["mseA_native"] for r in rows_a])), 6),
                    "mseA_restored": round(float(np.mean([r["mseA_restored"] for r in rows_a])), 6),
                    "relearn_k4": round(float(np.mean([r["relearn_curve"]["4"] for r in rows_a])), 6),
                    "relearn_k32": round(float(np.mean([r["relearn_curve"]["32"] for r in rows_a])), 6),
                    "peak_bytes": max(r["peak_bytes"] for r in rows_a),
                    "persist_bytes": max(r["persist_bytes"] for r in rows_a),
                    "native_stats": paired_family_stats([r["mseA_native"] for r in rows_a], seed=4200),
                    "restored_stats": paired_family_stats([r["mseA_restored"] for r in rows_a], seed=4201),
                }
        b1_out[sched] = s_out
    write_jsonl(EXP_ROOT / "ZERO-FEEDBACK-RECOVERY-LEDGER.jsonl", zero_fb_ledger)

    # 2. Run B2 & B3 Neural Adaptive Potential Probe (ReLU & tanh, Age 0, 10, 100, 500 + B3 Rescue Clones)
    Z_bank = _build_norm_bank()
    ages = (0, 10, 100, 500)
    k_checks = (0, 1, 2, 4, 8, 16, 32)
    b2_out: Dict[str, Any] = {}
    b3_out: Dict[str, Any] = {}
    renewal_ledger: List[Dict[str, Any]] = []
    curves_dump: Dict[str, Any] = {}

    for phi in ("relu", "tanh"):
        cfg_n = b2_sel[phi]
        age_curves: Dict[int, Dict[int, List[float]]] = {ag: {k: [] for k in k_checks} for ag in ages}
        age_init: Dict[int, List[float]] = {ag: [] for ag in ages}
        age_gain: Dict[int, List[float]] = {ag: [] for ag in ages}
        age_prot_drift: Dict[int, List[float]] = {ag: [] for ag in ages}
        age_dead: Dict[int, List[float]] = {ag: [] for ag in ages}
        age_s2t: Dict[int, List[Optional[int]]] = {ag: [] for ag in ages}

        rescue_arms = ("native", "opt_reset", "selective_renewal", "random_renewal", "full_reset_diag")
        b3_fresh_mse: Dict[str, List[float]] = {ra: [] for ra in rescue_arms}
        b3_old_drift: Dict[str, List[float]] = {ra: [] for ra in rescue_arms}
        b3_prot_drift: Dict[str, List[float]] = {ra: [] for ra in rescue_arms}
        b3_rollbacks: Dict[str, int] = {ra: 0 for ra in rescue_arms}

        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                m = NeuralProbeModel("EVAL", fam, seed, ep, phi, cfg_n["opt"], cfg_n["lr"], cfg_n["wd"])
                # Fresh probe support + query (independent of aging sequence!)
                Wt_p, vt_p, sc_p, _ = _sample_teacher(Z_bank, "EVAL", fam, seed, ep, "fresh_probe")
                Zp = sample_real_inputs(32, 8, "EVAL", fam, seed, ep, f"B2_{phi}", "probe_sup", ensure_full_rank=False)
                yp = _eval_teacher(Zp, Wt_p, vt_p, sc_p)
                rng_q = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"B2_{phi}", "probe_q"))
                Zq = rng_q.standard_normal((64, 8))
                yq = _eval_teacher(Zq, Wt_p, vt_p, sc_p)

                Z_last_age = None
                y_last_age = None

                def _probe_clone(cl: NeuralProbeModel) -> Tuple[Dict[int, float], float]:
                    res_k: Dict[int, float] = {}
                    res_k[0] = float(np.mean((cl.forward_z(Zq) - yq) ** 2))
                    for k in range(32):
                        cl.step_batch(Zp[k : k + 1], yp[k : k + 1])
                        if (k + 1) in k_checks:
                            res_k[k + 1] = float(np.mean((cl.forward_z(Zq) - yq) ** 2))
                    return res_k, abs(cl.protected_output() - 1.0)

                for t_age in range(501):
                    if t_age in ages:
                        cl = m.clone()
                        rk, pdrift = _probe_clone(cl)
                        for kk, kv in rk.items():
                            age_curves[t_age][kk].append(kv)
                        age_init[t_age].append(rk[0])
                        age_gain[t_age].append(rk[0] - rk[32])
                        age_prot_drift[t_age].append(pdrift)
                        age_dead[t_age].append(m.unit_diagnostics(Zq)["dead_unit_frac"])
                        hit_k = next((kk for kk in (1, 2, 4, 8, 16, 32) if rk[kk] <= 0.10), None)
                        age_s2t[t_age].append(hit_k)

                    if t_age == 500:
                        # Run B3 interventions on Age-500 clone!
                        assert Z_last_age is not None and y_last_age is not None
                        Z_old_q = rng_q.standard_normal((32, 8))
                        y_old_q_pre = m.forward_z(Z_old_q)
                        y_sup_pre = m.forward_z(Z_last_age)

                        for ra in rescue_arms:
                            cl_r = m.clone()
                            rolled = False
                            if ra == "opt_reset":
                                cl_r.mW[:] = 0.0; cl_r.vW[:] = 0.0; cl_r.mb[:] = 0.0; cl_r.vb[:] = 0.0; cl_r.mv[:] = 0.0; cl_r.vv[:] = 0.0; cl_r.step_t = 0
                            elif ra in ("selective_renewal", "random_renewal"):
                                pre_a = Z_last_age @ cl_r.W.T + cl_r.b[None, :]
                                ha, _ = _act_and_deriv(pre_a, phi)
                                hb, _ = _act_and_deriv(cl_r.b, phi)
                                util = np.abs(cl_r.v) * np.mean(np.abs(ha - hb[None, :]), axis=0)
                                rng_arm = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"B3_{phi}", ra))
                                uid = int(np.argmin(util)) if ra == "selective_renewal" else int(rng_arm.integers(0, cl_r.width))
                                W_bak, b_bak, v_bak = cl_r.W[uid].copy(), float(cl_r.b[uid]), float(cl_r.v[uid])
                                cl_r.v[uid] = 0.0
                                cl_r.W[uid] = rng_arm.standard_normal(cl_r.d_z) / math.sqrt(cl_r.d_z)
                                cl_r.b[uid] = 0.0
                                cl_r.mW[uid] = 0.0; cl_r.vW[uid] = 0.0; cl_r.mb[uid] = 0.0; cl_r.vb[uid] = 0.0; cl_r.mv[uid] = 0.0; cl_r.vv[uid] = 0.0
                                # Public support preservation validation (<= 0.02 MSE change!)
                                sup_mse_chg = float(np.mean((cl_r.forward_z(Z_last_age) - y_sup_pre) ** 2))
                                if sup_mse_chg > 0.02:
                                    cl_r.W[uid], cl_r.b[uid], cl_r.v[uid] = W_bak, b_bak, v_bak
                                    rolled = True
                                    b3_rollbacks[ra] += 1
                            elif ra == "full_reset_diag":
                                rng_rst = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, f"B3_{phi}", "full_reset"))
                                cl_r.W = rng_rst.standard_normal((cl_r.width, cl_r.d_z)) / math.sqrt(cl_r.d_z)
                                cl_r.b[:] = 0.0
                                cl_r.v = rng_rst.standard_normal(cl_r.width) / math.sqrt(cl_r.width)
                                cl_r.mW[:] = 0.0; cl_r.vW[:] = 0.0; cl_r.mb[:] = 0.0; cl_r.vb[:] = 0.0; cl_r.mv[:] = 0.0; cl_r.vv[:] = 0.0; cl_r.step_t = 0

                            old_drift = float(np.mean((cl_r.forward_z(Z_old_q) - y_old_q_pre) ** 2))
                            rk_b3, pdr_b3 = _probe_clone(cl_r)
                            b3_fresh_mse[ra].append(rk_b3[32])
                            b3_old_drift[ra].append(old_drift)
                            b3_prot_drift[ra].append(pdr_b3)
                            if ep == 0:
                                renewal_ledger.append({"phi": phi, "family": fam, "arm": ra, "rolled_back": rolled, "old_drift": round(old_drift, 6), "fresh_k32_mse": round(rk_b3[32], 6), "anchor_drift": round(pdr_b3, 10)})
                        break

                    # Aging task step t_age
                    Z_last_age = sample_real_inputs(8, 8, "EVAL", fam, seed, ep, f"B2_{phi}", f"age_sup_{t_age}", ensure_full_rank=False)
                    Wt_a, vt_a, sc_a, _ = _sample_teacher(Z_bank, "EVAL", fam, seed, ep, f"age_{t_age}")
                    y_last_age = _eval_teacher(Z_last_age, Wt_a, vt_a, sc_a)
                    m.step_batch(Z_last_age, y_last_age)

        b2_out[phi] = {
            str(ag): {
                "init_mse": round(float(np.mean(age_init[ag])), 6),
                "final_k32_mse": round(float(np.mean(age_curves[ag][32])), 6),
                "abs_gain": round(float(np.mean(age_gain[ag])), 6),
                "curve": {str(k): round(float(np.mean(age_curves[ag][k])), 6) for k in k_checks},
                "dead_unit_frac": round(float(np.mean(age_dead[ag])), 4),
                "uncensored_s2t_0.10_rate": round(sum(1 for v in age_s2t[ag] if v is not None) / len(age_s2t[ag]), 4),
                "anchor_max_abs_drift": float(np.max(age_prot_drift[ag])),
                "final_stats": paired_family_stats(age_curves[ag][32], seed=4300),
            }
            for ag in ages
        }
        # Primary Gate C1: ReLU Age 500 vs Age 0 degradation
        diffs_500_0 = [a500 - a0 for a500, a0 in zip(age_curves[500][32], age_curves[0][32])]
        b2_out[f"{phi}_age500_vs_age0_degradation"] = paired_family_stats(diffs_500_0, seed=4310)
        curves_dump[phi] = b2_out[phi]

        b3_out[phi] = {
            ra: {
                "fresh_k32_mse": round(float(np.mean(b3_fresh_mse[ra])), 6),
                "old_drift_mse": round(float(np.mean(b3_old_drift[ra])), 6),
                "anchor_max_abs": float(np.max(b3_prot_drift[ra])),
                "rollbacks": b3_rollbacks[ra],
                "vs_native_gain": paired_family_stats([n - r for n, r in zip(b3_fresh_mse["native"], b3_fresh_mse[ra])], seed=4350),
            }
            for ra in rescue_arms
        }

    write_json_checked(EXP_ROOT / "LEARNING-AGE-ACQUISITION-CURVES.json", curves_dump)
    write_jsonl(EXP_ROOT / "FUNCTIONAL-PRESERVATION-AFTER-RENEWAL.jsonl", renewal_ledger)

    # Gate B & Gate C1 / C2
    gate_b_ctx = b1_out["recurrence_active"]["ctx_packed_ridge_bank"]
    gate_b_pass = bool(gate_b_ctx["mseA_native"] <= 0.10 and gate_b_ctx["mseA_restored"] <= 0.10)
    deg_relu = b2_out["relu_age500_vs_age0_degradation"]
    m0 = b2_out["relu"]["0"]["final_k32_mse"]
    gate_c1_degradation_detected = bool(deg_relu["mean"] >= 0.02 and (deg_relu["mean"] / max(1e-9, m0)) >= 0.20 and deg_relu["family_t_ci_low"] > 0.0)
    sel_vs_nat = b3_out["relu"]["selective_renewal"]["vs_native_gain"]
    gate_c2_rescue_pass = bool(
        gate_c1_degradation_detected
        and sel_vs_nat["mean"] >= 0.02
        and (sel_vs_nat["mean"] / max(1e-9, b3_out["relu"]["native"]["fresh_k32_mse"])) >= 0.20
        and sel_vs_nat["family_t_ci_low"] > 0.0
        and b3_out["relu"]["selective_renewal"]["old_drift_mse"] <= 0.02
    )

    # Reports
    surv_lines = ["# ACQUIRED FUNCTION SURVIVAL ATLAS (`Stage B1 · d=16`)", "", "| Schedule | Arm | Feasible | Post-A MSE | Native Return | Restored Return | Relearn K=4 | Relearn K=32 | Peak B |", "|---|---|:---:|---:|---:|---:|---:|---:|---:|"]
    for sc in ("recurrence_active", "recurrence_quiet", "expansion_ABC", "coexist_conflict", "replacement_A_prime"):
        for a in B1_ARMS:
            ad = b1_out[sc][a]
            if not ad["feasible"]:
                surv_lines.append(f"| {sc} | {a} | False | - | BLOCKED | BLOCKED | - | - | - |")
            else:
                surv_lines.append(f"| {sc} | {a} | True | {ad['mseA_post']:.4f} | {ad['mseA_native']:.4f} | {ad['mseA_restored']:.4f} | {ad['relearn_k4']:.4f} | {ad['relearn_k32']:.4f} | {ad['peak_bytes']} |")
    (EXP_ROOT / "ACQUIRED-FUNCTION-SURVIVAL-ATLAS.md").write_text("\n".join(surv_lines) + "\n", encoding="utf-8")

    rel_lines = ["# RELEARNING SAVINGS REPORT (`Stage B1`)", "", f"- Fresh no-prior-A NLMS baseline: `K=1:{np.mean(fresh_baseline_relearn['1']):.4f}`, `K=4:{np.mean(fresh_baseline_relearn['4']):.4f}`, `K=32:{np.mean(fresh_baseline_relearn['32']):.4f}`."]
    for a in ("shared_nlms", "ctx_packed_ridge_bank", "snapshot_w_store", "replay_ctx_balanced", "ewc_ogd_shared"):
        ad = b1_out["recurrence_active"][a]
        if ad["feasible"]:
            rel_lines.append(f"- `{a}` (`recurrence_active`): `zero-fb={ad['mseA_native']:.4f}`, `restored={ad['mseA_restored']:.4f}`, `relearn K=4:{ad['relearn_k4']:.4f}`, `K=32:{ad['relearn_k32']:.4f}`.")
    (EXP_ROOT / "RELEARNING-SAVINGS-REPORT.md").write_text("\n".join(rel_lines) + "\n", encoding="utf-8")

    probe_lines = [
        "# ADAPTIVE POTENTIAL PROBE ATLAS (`Stage B2 · ReLU & tanh`)",
        "",
        f"- **Gate C1 ReLU Plasticity Degradation (Age 500 vs 0):** `Detected={gate_c1_degradation_detected}` (`diff={deg_relu['mean']:+.5f}`, df=4 CI `[{deg_relu['family_t_ci_low']:.5f}, {deg_relu['family_t_ci_high']:.5f}]`).",
        "",
        "| Phi | Age | Init MSE | Final K=32 MSE | Abs Gain | Dead Unit% | Anchor MaxDrift |",
        "|---|---:|---:|---:|---:|---:|---:|",
    ]
    for phi in ("relu", "tanh"):
        for ag in ages:
            d_ag = b2_out[phi][str(ag)]
            probe_lines.append(f"| {phi} | {ag} | {d_ag['init_mse']:.4f} | {d_ag['final_k32_mse']:.4f} | {d_ag['abs_gain']:+.4f} | {d_ag['dead_unit_frac']*100:.1f}% | {d_ag['anchor_max_abs_drift']:.2e} |")
    (EXP_ROOT / "ADAPTIVE-POTENTIAL-PROBE-ATLAS.md").write_text("\n".join(probe_lines) + "\n", encoding="utf-8")

    res_lines = [
        "# CAUSAL PLASTICITY RESTORATION ATLAS (`Stage B3 · Age 500 Clones`)",
        "",
        f"- **Gate C2 Selective Restoration Qualified:** `{gate_c2_rescue_pass}` (native `{b3_out['relu']['native']['fresh_k32_mse']:.5f}` vs selective `{b3_out['relu']['selective_renewal']['fresh_k32_mse']:.5f}`).",
        "",
        "| Phi | Intervention | Fresh K=32 MSE | Gain vs Native | Old Function Drift | Anchor Drift | Rollbacks |",
        "|---|---|---:|---:|---:|---:|---:|",
    ]
    for phi in ("relu", "tanh"):
        for ra in ("native", "opt_reset", "selective_renewal", "random_renewal", "full_reset_diag"):
            rd = b3_out[phi][ra]
            res_lines.append(f"| {phi} | {ra} | {rd['fresh_k32_mse']:.5f} | {rd['vs_native_gain']['mean']:+.5f} | {rd['old_drift_mse']:.5f} | {rd['anchor_max_abs']:.2e} | {rd['rollbacks']} |")
    (EXP_ROOT / "CAUSAL-PLASTICITY-RESTORATION-ATLAS.md").write_text("\n".join(res_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageB_EVAL", elapsed, mon_info, {"gate_b": gate_b_pass, "c1_deg": gate_c1_degradation_detected, "c2_rescue": gate_c2_rescue_pass})
    append_dev_iteration("StageB_EVAL", "Completed B1 survival & B2/B3 neural age probes", f"GateB={gate_b_pass}, C1_deg={gate_c1_degradation_detected}")
    return {
        "stage": "StageB",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "gate_b_pass": gate_b_pass,
        "gate_c1_degradation_detected": gate_c1_degradation_detected,
        "gate_c2_rescue_pass": gate_c2_rescue_pass,
        "b1_survival": b1_out,
        "b2_neural_age": b2_out,
        "b3_restoration": b3_out,
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_b_eval(design)
    update_results_section("stage_b", out)
    print(json.dumps({"stage": "StageB", "gate_b": out["gate_b_pass"], "c1_deg": out["gate_c1_degradation_detected"], "c2_rescue": out["gate_c2_rescue_pass"]}, indent=2))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Exact float64 centered neural model (SGD/Adam), strict AllocationLedger, finite/1e4 stability guard & multi-head R5 support."""

from __future__ import annotations

import hashlib
import math
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from sbp13r_common import (
    D_Z,
    LEARNER_PEAK_CAP,
    LEARNER_PERSIST_CAP,
    STABILITY_MAX_VALUE,
    WIDTH_H,
    AllocationLedger,
    sha256_seed,
)


def phi_and_deriv(pre: np.ndarray, act: str) -> Tuple[np.ndarray, np.ndarray]:
    """Centered activation helper; ReLU derivative at 0 is defined as 0.0."""
    if act == "relu":
        h = np.maximum(0.0, pre)
        dh = (pre > 0.0).astype(np.float64)
        return h, dh
    if act == "tanh":
        h = np.tanh(pre)
        dh = 1.0 - h * h
        return h, dh
    raise ValueError(f"Unknown activation {act}")


class StabilityViolation(RuntimeError):
    def __init__(self, op: str, reason: str, details: Dict[str, Any]) -> None:
        super().__init__(f"{op}: {reason}")
        self.op = op
        self.reason = reason
        self.details = details


class NeuralLearner:
    """Exact float64 centered neural probe f(x)=x0+v^T[phi(Wz+b)-phi(b)] supporting R2/R3/R4 and R5 dual-head."""

    def __init__(
        self,
        split: str,
        family: str,
        seed: int,
        episode: int,
        phi: str,
        opt: str,
        lr: float,
        stream_tag: str = "init",
        dual_head: bool = False,
        retain_support_limit: int = 8,
    ) -> None:
        self.phi = phi
        self.opt = opt
        self.lr = float(lr)
        self.dual_head = bool(dual_head)
        self.retain_support_limit = int(retain_support_limit)

        rng = np.random.default_rng(sha256_seed(split, family, seed, episode, "model_init", stream_tag))
        self.W = rng.standard_normal((WIDTH_H, D_Z)) / math.sqrt(D_Z)
        self.b = np.zeros(WIDTH_H, dtype=np.float64)
        self.v = rng.standard_normal(WIDTH_H) / math.sqrt(WIDTH_H)
        self.v_A = self.v.copy() if dual_head else np.zeros(0, dtype=np.float64)

        # Explicit optimizer state (float64)
        self.step_t = 0
        self.mW = np.zeros_like(self.W)
        self.vW = np.zeros_like(self.W)
        self.mb = np.zeros_like(self.b)
        self.vb = np.zeros_like(self.b)
        self.mv = np.zeros_like(self.v)
        self.vv = np.zeros_like(self.v)

        # Public retained support buffers (all charged)
        self.ret_Z: Optional[np.ndarray] = None
        self.ret_y: Optional[np.ndarray] = None
        self.ret_A_Z: Optional[np.ndarray] = None
        self.ret_A_y: Optional[np.ndarray] = None

        self.ledger = AllocationLedger(LEARNER_PERSIST_CAP, LEARNER_PEAK_CAP)
        self.frozen_trunk = False
        self.stable = True
        self.failure_record: Optional[Dict[str, Any]] = None
        self.update_alloc_ledger()

    def param_count(self) -> int:
        # W (128) + b (16) + v (16) [+ v_A (16)]
        return self.W.size + self.b.size + self.v.size + (self.v_A.size if self.dual_head else 0)

    def update_alloc_ledger(self) -> None:
        p_bytes = self.param_count() * 8
        opt_bytes = (2 * (self.W.size + self.b.size + self.v.size) * 8 + 8) if self.opt == "adam" else 0
        sup_bytes = 0
        if self.ret_Z is not None and self.ret_y is not None:
            sup_bytes += (self.ret_Z.size + self.ret_y.size) * 8
        if self.ret_A_Z is not None and self.ret_A_y is not None:
            sup_bytes += (self.ret_A_Z.size + self.ret_A_y.size) * 8
        self.ledger.set_persist("model_params", p_bytes, 64)
        if opt_bytes > 0:
            self.ledger.set_persist("opt_state", opt_bytes, 32)
        if sup_bytes > 0:
            self.ledger.set_persist("retained_support", sup_bytes, 32)

    def clone(self) -> "NeuralLearner":
        c = NeuralLearner.__new__(NeuralLearner)
        c.phi = self.phi
        c.opt = self.opt
        c.lr = self.lr
        c.dual_head = self.dual_head
        c.retain_support_limit = self.retain_support_limit
        c.W = self.W.copy()
        c.b = self.b.copy()
        c.v = self.v.copy()
        c.v_A = self.v_A.copy()
        c.step_t = int(self.step_t)
        c.mW = self.mW.copy()
        c.vW = self.vW.copy()
        c.mb = self.mb.copy()
        c.vb = self.vb.copy()
        c.mv = self.mv.copy()
        c.vv = self.vv.copy()
        c.ret_Z = None if self.ret_Z is None else self.ret_Z.copy()
        c.ret_y = None if self.ret_y is None else self.ret_y.copy()
        c.ret_A_Z = None if self.ret_A_Z is None else self.ret_A_Z.copy()
        c.ret_A_y = None if self.ret_A_y is None else self.ret_A_y.copy()
        c.frozen_trunk = self.frozen_trunk
        c.stable = self.stable
        c.failure_record = None if self.failure_record is None else dict(self.failure_record)
        c.ledger = AllocationLedger(LEARNER_PERSIST_CAP, LEARNER_PEAK_CAP)
        c.update_alloc_ledger()
        return c

    def state_digest(self) -> str:
        h = hashlib.sha256()
        for arr in (self.W, self.b, self.v, self.v_A, self.mW, self.vW, self.mb, self.vb, self.mv, self.vv):
            h.update(arr.tobytes())
        h.update(str(self.step_t).encode("utf-8"))
        return h.hexdigest()[:16]

    def reset_optimizer(self) -> None:
        self.step_t = 0
        self.mW[:] = 0.0
        self.vW[:] = 0.0
        self.mb[:] = 0.0
        self.vb[:] = 0.0
        self.mv[:] = 0.0
        self.vv[:] = 0.0

    def param_l2(self) -> float:
        return math.sqrt(float(np.sum(self.W * self.W) + np.sum(self.b * self.b) + np.sum(self.v * self.v)))

    def features(self, Z: np.ndarray) -> np.ndarray:
        pre = Z @ self.W.T + self.b[None, :]
        h, _ = phi_and_deriv(pre, self.phi)
        hb, _ = phi_and_deriv(self.b, self.phi)
        return h - hb[None, :]

    def forward_z(self, Z: np.ndarray, head: str = "active") -> np.ndarray:
        diff_h = self.features(Z)
        coef = self.v_A if (head == "A" and self.dual_head) else self.v
        return diff_h @ coef

    def protected_output(self) -> float:
        return float(1.0 + self.forward_z(np.zeros((1, D_Z), dtype=np.float64))[0])

    def anchor_drift(self) -> float:
        anc = self.protected_output()
        if not math.isfinite(anc):
            return float("nan")
        return abs(anc - 1.0)

    def _fail(self, op: str, reason: str, extra: Dict[str, Any]) -> None:
        self.stable = False
        self.failure_record = {"op": op, "reason": reason, **extra}
        raise StabilityViolation(op, reason, self.failure_record)

    def check_finite_and_bounds(self, op: str, extra: Optional[Dict[str, Any]] = None) -> None:
        for nm, arr in (("W", self.W), ("b", self.b), ("v", self.v), ("mW", self.mW), ("vW", self.vW), ("mb", self.mb), ("vb", self.vb), ("mv", self.mv), ("vv", self.vv)):
            if not np.all(np.isfinite(arr)):
                self._fail(op, f"nonfinite_{nm}", extra or {})
        pl2 = self.param_l2()
        if not math.isfinite(pl2) or pl2 > STABILITY_MAX_VALUE:
            self._fail(op, "param_l2_exceeded", {"param_l2": pl2, **(extra or {})})

    def retain_public_support(self, Z: np.ndarray, y: np.ndarray, slot: str = "active") -> None:
        if slot == "A":
            self.ret_A_Z = Z[-32:].copy()
            self.ret_A_y = y[-32:].copy()
        else:
            self.ret_Z = Z[-self.retain_support_limit :].copy()
            self.ret_y = y[-self.retain_support_limit :].copy()
        self.update_alloc_ledger()

    def step_batch(self, Z: np.ndarray, y: np.ndarray, update_A_head: bool = False) -> Dict[str, float]:
        """One gradient step under half-MSE L = 0.5/n sum (pred - y)^2. Exact stability guard on params/grads/moments/loss."""
        if not self.stable:
            raise StabilityViolation("step_batch", "already_failed", self.failure_record or {})
        n = len(Z)
        # Charge active batch + gradient temp scratchpad cleanly in peak ledger
        temp_bytes = (Z.size + y.size + n * WIDTH_H * 4 + (self.W.size + self.b.size + self.v.size) * 2) * 8
        self.ledger.set_temp("batch_work", temp_bytes, 64)
        try:
            pre = Z @ self.W.T + self.b[None, :]
            h, dh = phi_and_deriv(pre, self.phi)
            hb, dhb = phi_and_deriv(self.b, self.phi)
            diff_h = h - hb[None, :]
            coef = self.v_A if (update_A_head and self.dual_head) else self.v
            pred = diff_h @ coef
            if not np.all(np.isfinite(pred)):
                self._fail("forward", "nonfinite_pred", {})
            mse = float(np.mean((pred - y) ** 2))
            if not math.isfinite(mse) or mse > STABILITY_MAX_VALUE:
                self._fail("forward", "mse_bound_exceeded", {"mse": mse})

            err = (pred - y) / float(n)
            g_v = diff_h.T @ err
            if self.frozen_trunk and not update_A_head:
                g_W = np.zeros_like(self.W)
                g_b = np.zeros_like(self.b)
            else:
                g_h = err[:, None] * coef[None, :]
                g_pre = g_h * dh
                g_W = g_pre.T @ Z
                g_b = np.sum(g_pre, axis=0) - np.sum(err) * coef * dhb

            for nm, g_arr in (("g_W", g_W), ("g_b", g_b), ("g_v", g_v)):
                if not np.all(np.isfinite(g_arr)):
                    self._fail("backward", f"nonfinite_{nm}", {"mse": mse})

            gnorm = math.sqrt(float(np.sum(g_W * g_W) + np.sum(g_b * g_b) + np.sum(g_v * g_v)))
            self.step_t += 1

            if self.opt == "sgd":
                if not self.frozen_trunk:
                    self.W -= self.lr * g_W
                    self.b -= self.lr * g_b
                if update_A_head and self.dual_head:
                    self.v_A -= self.lr * g_v
                else:
                    self.v -= self.lr * g_v
            elif self.opt == "adam":
                b1, b2, eps = 0.9, 0.999, 1e-8
                t = self.step_t
                pairs = [
                    (self.v_A if (update_A_head and self.dual_head) else self.v, g_v, self.mv, self.vv),
                ]
                if not (self.frozen_trunk and not update_A_head):
                    pairs.extend([(self.W, g_W, self.mW, self.vW), (self.b, g_b, self.mb, self.vb)])
                for p, g, m_arr, v_arr in pairs:
                    m_arr[:] = b1 * m_arr + (1.0 - b1) * g
                    v_arr[:] = b2 * v_arr + (1.0 - b2) * (g * g)
                    mhat = m_arr / (1.0 - b1 ** t)
                    vhat = v_arr / (1.0 - b2 ** t)
                    p -= self.lr * mhat / (np.sqrt(vhat) + eps)
            else:
                raise ValueError(f"Unknown opt {self.opt}")

            self.check_finite_and_bounds("post_update", {"mse_pre_step": mse})
            return {"mse_pre_step": mse, "grad_norm": gnorm, "param_l2": self.param_l2()}
        finally:
            self.ledger.clear_temp()

    def activation_and_jacobian_stats(self, Z_probe: np.ndarray) -> Dict[str, Any]:
        """Compute activation stats, inactive ReLU unit fraction, and functional Jacobian singular values."""
        pre = Z_probe @ self.W.T + self.b[None, :]
        h, dh = phi_and_deriv(pre, self.phi)
        hb, dhb = phi_and_deriv(self.b, self.phi)
        diff_h = h - hb[None, :]
        inactive_frac = float(np.mean(np.max(np.abs(diff_h), axis=0) <= 1e-12)) if self.phi == "relu" else 0.0
        h_svals = np.linalg.svd(diff_h, compute_uv=False)

        # Build exact output Jacobian J[s, theta] across the 64 probe points and 160 params (W, b, v)
        n = len(Z_probe)
        J_v = diff_h  # (n, 16)
        J_b = (dh - dhb[None, :]) * self.v[None, :]  # (n, 16)
        J_W = (dh * self.v[None, :])[:, :, None] * Z_probe[:, None, :]  # (n, 16, 8)
        J = np.hstack([J_W.reshape(n, -1), J_b, J_v])  # (n, 160)
        j_svals = np.linalg.svd(J, compute_uv=False)
        eff_rank = int(np.sum(j_svals > 1e-6))
        return {
            "inactive_unit_frac": round(inactive_frac, 4),
            "h_top_sval": round(float(h_svals[0]), 4),
            "h_eff_rank": int(np.sum(h_svals > 1e-6)),
            "jac_top_sval": round(float(j_svals[0]), 4),
            "jac_eff_rank": eff_rank,
            "jac_cond": round(float(j_svals[0] / max(j_svals[min(15, len(j_svals)-1)], 1e-12)), 4),
        }

"""Compact geometry, exact packed, replay, and FD-family learners with strict AllocationLedger byte billing."""
from __future__ import annotations

import math
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from sbp12_common import AllocationCapError, AllocationLedger, PRIMARY_PEAK_CAP, PRIMARY_PERSIST_CAP


def _dtype_bytes(dtype_str: str) -> Tuple[Any, int]:
    if dtype_str == "fp32":
        return np.float32, 4
    return np.float64, 8


class CompactLearner:
    """Base interface for all Stage B/E spatial geometry learners with preflight byte billing."""

    name: str = "base"
    is_diagnostic_oracle: bool = False

    def __init__(self, d: int, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        self.d = int(d)
        self.dtype_str = str(dtype_str)
        self.np_dtype, self.itemsize = _dtype_bytes(self.dtype_str)
        self.ledger = AllocationLedger(persist_cap=persist_cap, peak_cap=peak_cap, strict_preflight=True)
        self.blocked: bool = False
        self.block_reason: Optional[str] = None
        self.w = np.zeros(self.d, dtype=self.np_dtype)
        self.steps: int = 0
        self.ops_flops_est: int = 0

    def _try_alloc_persist(self, items: Dict[str, Tuple[int, int]]) -> bool:
        try:
            for k, (p, o) in items.items():
                self.ledger.set_persist(k, p, o)
            return True
        except AllocationCapError as exc:
            self.blocked = True
            self.block_reason = str(exc)
            return False

    def _try_alloc_temp(self, items: Dict[str, Tuple[int, int]]) -> bool:
        try:
            for k, (p, o) in items.items():
                self.ledger.set_temp(k, p, o)
            return True
        except AllocationCapError as exc:
            self.blocked = True
            self.block_reason = str(exc)
            return False

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        raise NotImplementedError

    def predict(self, x: np.ndarray) -> float:
        if self.blocked:
            return 0.0
        return float(np.dot(x, self.w.astype(np.float64)))

    def predict_batch(self, X: np.ndarray) -> np.ndarray:
        if self.blocked:
            return np.zeros(len(X), dtype=np.float64)
        return X @ self.w.astype(np.float64)

    def resource_summary(self) -> Dict[str, Any]:
        s = self.ledger.summary()
        s["blocked"] = self.blocked
        s["block_reason"] = self.block_reason
        s["dtype"] = self.dtype_str
        s["ops_flops_est"] = self.ops_flops_est
        return s


class FrozenZeroLearner(CompactLearner):
    name = "frozen_zero"

    def __init__(self, d: int, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self._try_alloc_persist({"meta": (0, 32)})

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        self.steps += 1


class NLMSLearner(CompactLearner):
    name = "nlms"

    def __init__(self, d: int, eta: float = 0.5, eps: float = 1e-8, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.eta = float(eta)
        self.eps = float(eps)
        self._try_alloc_persist({"w": (d * self.itemsize, 0), "meta": (0, 64)})

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        if not self._try_alloc_temp({"x": (self.d * self.itemsize, 0)}):
            return
        xv = x.astype(self.np_dtype)
        pred = float(np.dot(xv.astype(np.float64), self.w.astype(np.float64)))
        err = float(y) - pred
        n2 = float(np.dot(xv.astype(np.float64), xv.astype(np.float64)))
        step = (self.eta * weight * err / (n2 + self.eps)) * xv.astype(np.float64)
        self.w = (self.w.astype(np.float64) + step).astype(self.np_dtype)
        self.ops_flops_est += 4 * self.d
        self.ledger.clear_all_temp()
        self.steps += 1


class AdaGradLearner(CompactLearner):
    name = "adagrad"

    def __init__(self, d: int, eta: float = 0.2, eps: float = 1e-8, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.eta = float(eta)
        self.eps = float(eps)
        self.g2 = np.zeros(d, dtype=self.np_dtype)
        self._try_alloc_persist({"w": (d * self.itemsize, 0), "g2": (d * self.itemsize, 0), "meta": (0, 64)})

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        if not self._try_alloc_temp({"x": (self.d * self.itemsize, 0), "grad": (self.d * self.itemsize, 0)}):
            return
        xw = x.astype(np.float64)
        err = float(np.dot(xw, self.w.astype(np.float64)) - float(y))
        grad = weight * err * xw
        g2_64 = self.g2.astype(np.float64) + grad * grad
        self.g2 = g2_64.astype(self.np_dtype)
        self.w = (self.w.astype(np.float64) - self.eta * grad / (np.sqrt(g2_64) + self.eps)).astype(self.np_dtype)
        self.ops_flops_est += 6 * self.d
        self.ledger.clear_all_temp()
        self.steps += 1


class DiagRidgeLearner(CompactLearner):
    name = "diag_ridge"

    def __init__(self, d: int, alpha: float = 0.1, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.alpha = float(alpha)
        self.b = np.zeros(d, dtype=self.np_dtype)
        self.diag = np.zeros(d, dtype=self.np_dtype)
        self._try_alloc_persist({"w": (d * self.itemsize, 0), "b": (d * self.itemsize, 0), "diag": (d * self.itemsize, 0), "meta": (0, 64)})

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        if not self._try_alloc_temp({"x": (self.d * self.itemsize, 0)}):
            return
        sx = math.sqrt(weight) * x.astype(np.float64)
        sy = math.sqrt(weight) * float(y)
        b64 = self.b.astype(np.float64) + sx * sy
        d64 = self.diag.astype(np.float64) + sx * sx
        self.b = b64.astype(self.np_dtype)
        self.diag = d64.astype(self.np_dtype)
        self.w = (b64 / (self.alpha + d64)).astype(self.np_dtype)
        self.ops_flops_est += 5 * self.d
        self.ledger.clear_all_temp()
        self.steps += 1


class BlockRidgeLearner(CompactLearner):
    name = "block_ridge"

    def __init__(self, d: int, bsize: int = 8, alpha: float = 0.01, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.bsize = min(int(bsize), d)
        self.alpha = float(alpha)
        self.nblocks = d // self.bsize
        self.blocks = np.zeros((self.nblocks, self.bsize, self.bsize), dtype=self.np_dtype)
        self.b = np.zeros(d, dtype=self.np_dtype)
        if self._try_alloc_persist({
            "blocks": (self.nblocks * self.bsize * self.bsize * self.itemsize, 0),
            "b": (d * self.itemsize, 0),
            "w": (d * self.itemsize, 0),
            "meta": (0, 64),
        }):
            for k in range(self.nblocks):
                self.blocks[k] = (self.alpha * np.eye(self.bsize, dtype=np.float64)).astype(self.np_dtype)

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        if not self._try_alloc_temp({"x": (self.d * self.itemsize, 0), "mat_blk": (self.bsize * self.bsize * self.itemsize, 0)}):
            return
        sx = math.sqrt(weight) * x.astype(np.float64)
        sy = math.sqrt(weight) * float(y)
        b64 = self.b.astype(np.float64) + sx * sy
        self.b = b64.astype(self.np_dtype)
        w64 = np.zeros(self.d, dtype=np.float64)
        bs = self.bsize
        for k in range(self.nblocks):
            sl = slice(k * bs, (k + 1) * bs)
            xk = sx[sl]
            G = self.blocks[k].astype(np.float64) + np.outer(xk, xk)
            self.blocks[k] = G.astype(self.np_dtype)
            w64[sl] = np.linalg.solve(G, b64[sl])
        self.w = w64.astype(self.np_dtype)
        self.ops_flops_est += self.nblocks * (bs * bs + (bs ** 3) // 3)
        self.ledger.clear_all_temp()
        self.steps += 1


class _BaseFDLearner(CompactLearner):
    """Frequent Directions base with full Woodbury and SVD workspace billing (never materializes d x d)."""

    def __init__(self, d: int, r: int = 4, alpha: float = 0.01, use_diag_comp: bool = False, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.r = max(1, min(int(r), d // 2))
        self.m_cap = 2 * self.r
        self.alpha = float(alpha)
        self.use_diag_comp = bool(use_diag_comp)
        self.B = np.zeros((self.m_cap, d), dtype=self.np_dtype)
        self.b = np.zeros(d, dtype=self.np_dtype)
        self.diag_sum = np.zeros(d, dtype=self.np_dtype) if self.use_diag_comp else None
        self.nrows: int = 0
        alloc = {
            "B": (self.m_cap * d * self.itemsize, 0),
            "b": (d * self.itemsize, 0),
            "w": (d * self.itemsize, 0),
            "meta": (0, 64),
        }
        if self.use_diag_comp:
            alloc["diag_sum"] = (d * self.itemsize, 0)
        self._try_alloc_persist(alloc)

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        sx = math.sqrt(weight) * x.astype(np.float64)
        sy = math.sqrt(weight) * float(y)
        self.b = (self.b.astype(np.float64) + sx * sy).astype(self.np_dtype)
        if self.use_diag_comp and self.diag_sum is not None:
            self.diag_sum = (self.diag_sum.astype(np.float64) + sx * sx).astype(self.np_dtype)
        self.B[self.nrows] = sx.astype(self.np_dtype)
        self.nrows += 1

        if self.nrows == self.m_cap:
            # Bill full SVD temp arrays before running
            if not self._try_alloc_temp({
                "x": (self.d * self.itemsize, 0),
                "B_work": (self.m_cap * self.d * self.itemsize, 0),
                "U": (self.m_cap * self.m_cap * self.itemsize, 0),
                "s": (self.m_cap * self.itemsize, 0),
                "Vt": (self.m_cap * self.d * self.itemsize, 0),
            }):
                return
            B64 = self.B.astype(np.float64)
            _U, s, Vt = np.linalg.svd(B64, full_matrices=False)
            delta = float(s[self.r - 1] ** 2)
            s_shrunk = np.sqrt(np.maximum(s[: self.r] ** 2 - delta, 0.0))
            self.B[: self.r] = (s_shrunk[:, None] * Vt[: self.r]).astype(self.np_dtype)
            self.B[self.r :] = 0.0
            self.nrows = self.r
            self.ops_flops_est += self.m_cap * self.m_cap * self.d
            self.ledger.clear_all_temp()

        self._solve_woodbury()
        self.steps += 1

    def _solve_woodbury(self) -> None:
        if self.blocked:
            return
        m = self.nrows
        d = self.d
        if not self._try_alloc_temp({
            "D_vec": (d * self.itemsize, 0),
            "D_inv": (d * self.itemsize, 0),
            "Dinv_b": (d * self.itemsize, 0),
            "BDinv": (m * d * self.itemsize, 0),
            "M_small": (m * m * self.itemsize, 0),
            "z_vec": (m * self.itemsize, 0),
        }):
            return
        B_live = self.B[:m].astype(np.float64)
        b64 = self.b.astype(np.float64)
        if self.use_diag_comp and self.diag_sum is not None:
            sketch_d = np.sum(B_live * B_live, axis=0) if m > 0 else np.zeros(d, dtype=np.float64)
            D = self.alpha + np.maximum(self.diag_sum.astype(np.float64) - sketch_d, 0.0)
        else:
            D = np.full(d, self.alpha, dtype=np.float64)
        D_inv = 1.0 / D
        Dinv_b = D_inv * b64
        if m == 0:
            self.w = Dinv_b.astype(self.np_dtype)
        else:
            BDinv = B_live * D_inv[None, :]
            M = np.eye(m, dtype=np.float64) + BDinv @ B_live.T
            rhs = B_live @ Dinv_b
            z = np.linalg.solve(M, rhs)
            self.w = (Dinv_b - BDinv.T @ z).astype(self.np_dtype)
        self.ops_flops_est += 4 * m * d + (m ** 3) // 3
        self.ledger.clear_all_temp()


class PlainFDLearner(_BaseFDLearner):
    name = "plain_fd"

    def __init__(self, d: int, r: int = 4, alpha: float = 0.01, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, r=r, alpha=alpha, use_diag_comp=False, persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=dtype_str)


class DCFDLearner(_BaseFDLearner):
    name = "dc_fd"

    def __init__(self, d: int, r: int = 4, alpha: float = 0.01, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, r=r, alpha=alpha, use_diag_comp=True, persist_cap=persist_cap, peak_cap=peak_cap, dtype_str=dtype_str)


class DCFDMetricProjLearner(CompactLearner):
    """Diagonal-Completed Frequent Directions global metric preconditioner + bounded M-row residual block/Kaczmarz projection."""

    name = "dc_fd_metric_proj"

    def __init__(
        self,
        d: int,
        r: int = 5,
        cap_m: int = 12,
        alpha_d: float = 1.0,
        reg: float = 0.01,
        eta: float = 1.0,
        c_clip: Optional[float] = None,
        kacz_mode: bool = False,
        use_diag_comp: bool = True,
        persist_cap: int = PRIMARY_PERSIST_CAP,
        peak_cap: int = PRIMARY_PEAK_CAP,
        dtype_str: str = "fp32",
    ) -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.r = max(1, min(int(r), max(1, d // 2)))
        self.m_cap = 2 * self.r
        self.cap_m = int(cap_m)
        self.alpha_d = float(alpha_d)
        self.reg = float(reg)
        self.eta = float(eta)
        self.c_clip = None if (c_clip is None or math.isinf(float(c_clip))) else float(c_clip)
        self.kacz_mode = bool(kacz_mode)
        self.use_diag_comp = bool(use_diag_comp)

        self.B = np.zeros((self.m_cap, d), dtype=self.np_dtype)
        self.X_buf = np.zeros((self.cap_m, d), dtype=self.np_dtype)
        self.y_buf = np.zeros(self.cap_m, dtype=self.np_dtype)
        self.dsum = np.zeros(d, dtype=self.np_dtype) if self.use_diag_comp else None
        self.nrows: int = 0
        self.count: int = 0

        alloc = {
            "B": (self.m_cap * d * self.itemsize, 0),
            "X_buf": (self.cap_m * d * self.itemsize, 0),
            "y_buf": (self.cap_m * self.itemsize, 0),
            "w": (d * self.itemsize, 0),
            "meta": (0, 64),
        }
        if self.use_diag_comp:
            alloc["dsum"] = (d * self.itemsize, 0)
        self._try_alloc_persist(alloc)

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        xt = x.astype(np.float64)
        yt = float(y)
        sx = math.sqrt(weight) * xt
        if self.use_diag_comp and self.dsum is not None:
            self.dsum = (self.dsum.astype(np.float64) + sx * sx).astype(self.np_dtype)
        self.B[self.nrows] = sx.astype(self.np_dtype)
        self.nrows += 1

        if self.nrows == self.m_cap:
            if not self._try_alloc_temp({
                "x": (self.d * self.itemsize, 0),
                "B_work": (self.m_cap * self.d * self.itemsize, 0),
                "U": (self.m_cap * self.m_cap * self.itemsize, 0),
                "s": (self.m_cap * self.itemsize, 0),
                "Vt": (self.m_cap * self.d * self.itemsize, 0),
            }):
                return
            _U, s, Vt = np.linalg.svd(self.B.astype(np.float64), full_matrices=False)
            delta = float(s[self.r - 1] ** 2)
            self.B[: self.r] = (np.sqrt(np.maximum(s[: self.r] ** 2 - delta, 0.0))[:, None] * Vt[: self.r]).astype(self.np_dtype)
            self.B[self.r :] = 0.0
            self.nrows = self.r
            self.ops_flops_est += self.m_cap * self.m_cap * self.d
            self.ledger.clear_all_temp()

        idx = self.count % self.cap_m
        self.X_buf[idx] = xt.astype(self.np_dtype)
        self.y_buf[idx] = np.asarray(yt, dtype=self.np_dtype)
        self.count += 1
        ml = min(self.count, self.cap_m)
        m_live = self.nrows

        # Strictly bill temporary metric/solve buffers before running
        temp_req = {
            "D_vec": (self.d * self.itemsize, 0),
            "BDi": (m_live * self.d * self.itemsize, 0),
            "W_inv": (m_live * m_live * self.itemsize, 0),
            "PXt": (ml * self.d * self.itemsize, 0),
            "S_mat": (ml * ml * self.itemsize, 0),
            "w_work": (self.d * self.itemsize, 0),
        }
        if not self._try_alloc_temp(temp_req):
            return

        Xm = self.X_buf[:ml].astype(np.float64)
        ym = self.y_buf[:ml].astype(np.float64)
        Bl = self.B[:m_live].astype(np.float64)
        sc = 1.0 / max(1.0, float(self.count) / 16.0) if self.kacz_mode else 1.0
        if self.use_diag_comp and self.dsum is not None:
            sketch_d = np.sum(Bl * Bl, axis=0) if m_live > 0 else np.zeros(self.d, dtype=np.float64)
            D = self.alpha_d + sc * np.maximum(self.dsum.astype(np.float64) - sketch_d, 0.0)
        else:
            D = np.full(self.d, self.alpha_d, dtype=np.float64)
        Di = 1.0 / D
        BDi = Bl * Di[None, :]
        W_inv = np.linalg.inv(np.eye(m_live, dtype=np.float64) + sc * (BDi @ Bl.T)) if m_live > 0 else np.zeros((0, 0))
        w64 = self.w.astype(np.float64).copy()

        if self.kacz_mode:
            for i in range(ml):
                xi = Xm[i]
                err = float(ym[i]) - float(np.dot(xi, w64))
                if self.c_clip is not None:
                    err = max(-self.c_clip, min(self.c_clip, err))
                Di_x = Di * xi
                px = Di_x - (sc * (BDi.T @ (W_inv @ (Bl @ Di_x))) if m_live > 0 else 0.0)
                w64 += (self.eta * err / (self.reg + float(np.dot(xi, px)))) * px
            self.ops_flops_est += ml * (4 * m_live * self.d + 4 * self.d)
        else:
            # In-place Woodbury P_t Xm^T using PXt workspace
            PXt = Di[:, None] * Xm.T
            if m_live > 0:
                PXt -= sc * (BDi.T @ (W_inv @ (Bl @ PXt)))
            res = ym - Xm @ w64
            if self.c_clip is not None:
                res = np.clip(res, -self.c_clip, self.c_clip)
            S = Xm @ PXt + self.reg * np.eye(ml, dtype=np.float64)
            w64 += self.eta * (PXt @ np.linalg.solve(S, res))
            self.ops_flops_est += 2 * ml * m_live * self.d + (ml ** 3) // 3

        self.w = w64.astype(self.np_dtype)
        self.ledger.clear_all_temp()
        self.steps += 1


class BoundedReplayCGLearner(CompactLearner):
    name = "bounded_replay_cg"

    def __init__(self, d: int, cap_m: int = 8, cg_iters: int = 16, alpha: float = 0.01, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.cap_m = int(cap_m)
        self.cg_iters = int(cg_iters)
        self.alpha = float(alpha)
        self.X_buf = np.zeros((self.cap_m, d), dtype=self.np_dtype)
        self.y_buf = np.zeros(self.cap_m, dtype=self.np_dtype)
        self.wt_buf = np.zeros(self.cap_m, dtype=self.np_dtype)
        self.count: int = 0
        self._try_alloc_persist({
            "X_buf": (self.cap_m * d * self.itemsize, 0),
            "y_buf": (self.cap_m * self.itemsize, 0),
            "wt_buf": (self.cap_m * self.itemsize, 0),
            "w": (d * self.itemsize, 0),
            "meta": (0, 64),
        })

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        idx = self.count % self.cap_m
        self.X_buf[idx] = x.astype(self.np_dtype)
        self.y_buf[idx] = np.asarray(y, dtype=self.np_dtype)
        self.wt_buf[idx] = np.asarray(weight, dtype=self.np_dtype)
        self.count += 1
        m_live = min(self.count, self.cap_m)
        if not self._try_alloc_temp({
            "cg_vecs": (4 * self.d * self.itemsize, 0),
            "Xv_tmp": (m_live * self.itemsize, 0),
        }):
            return
        Xm = self.X_buf[:m_live].astype(np.float64)
        ym = self.y_buf[:m_live].astype(np.float64)
        wm = self.wt_buf[:m_live].astype(np.float64)
        b_rhs = Xm.T @ (wm * ym)

        def matvec(v: np.ndarray) -> np.ndarray:
            return self.alpha * v + Xm.T @ (wm * (Xm @ v))

        w = self.w.astype(np.float64).copy()
        r = b_rhs - matvec(w)
        p = r.copy()
        rsold = float(np.dot(r, r))
        for _ in range(self.cg_iters):
            if rsold < 1e-20:
                break
            Ap = matvec(p)
            denom = float(np.dot(p, Ap))
            if denom <= 1e-20:
                break
            alp = rsold / denom
            w = w + alp * p
            r = r - alp * Ap
            rsnew = float(np.dot(r, r))
            p = r + (rsnew / rsold) * p
            rsold = rsnew
        self.w = w.astype(self.np_dtype)
        self.ops_flops_est += self.cg_iters * (4 * m_live * self.d)
        self.ledger.clear_all_temp()
        self.steps += 1


class PackedExactRLSLearner(CompactLearner):
    """Exact Sherman-Morrison RLS storing ONLY the upper-triangular packed matrix P (d*(d+1)//2)."""

    name = "packed_exact_rls"

    def __init__(self, d: int, alpha: float = 0.01, persist_cap: int = PRIMARY_PERSIST_CAP, peak_cap: int = PRIMARY_PEAK_CAP, dtype_str: str = "fp64") -> None:
        super().__init__(d, persist_cap, peak_cap, dtype_str)
        self.alpha = float(alpha)
        self.packed_len = d * (d + 1) // 2
        self.P_pack = np.zeros(self.packed_len, dtype=self.np_dtype)
        if self._try_alloc_persist({
            "P_pack": (self.packed_len * self.itemsize, 0),
            "w": (d * self.itemsize, 0),
            "meta": (0, 64),
        }):
            off = 0
            inv_a = 1.0 / self.alpha
            for i in range(d):
                self.P_pack[off] = inv_a
                off += (d - i)
        # Precompute row slices offsets in Python list of ints (trivial or computed inline without persisting index arrays)

    def _packed_matvec(self, x: np.ndarray) -> np.ndarray:
        """Compute y = P @ x directly from upper-triangular packed vector without unpacking d x d."""
        d = self.d
        out = np.zeros(d, dtype=np.float64)
        P64 = self.P_pack.astype(np.float64)
        off = 0
        for i in range(d):
            ln = d - i
            row = P64[off : off + ln]
            xi = x[i]
            out[i] += float(np.dot(row, x[i:]))
            if ln > 1:
                out[i + 1 :] += xi * row[1:]
            off += ln
        return out

    def _packed_rank1_sub(self, v: np.ndarray, scale: float) -> None:
        """Subtract scale * v @ v^T in-place on packed upper triangle."""
        d = self.d
        P64 = self.P_pack.astype(np.float64)
        off = 0
        for i in range(d):
            ln = d - i
            P64[off : off + ln] -= (scale * v[i]) * v[i:]
            off += ln
        self.P_pack = P64.astype(self.np_dtype)

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if self.blocked or weight <= 0.0:
            return
        if not self._try_alloc_temp({"x": (self.d * self.itemsize, 0), "Px": (self.d * self.itemsize, 0)}):
            return
        sx = math.sqrt(weight) * x.astype(np.float64)
        sy = math.sqrt(weight) * float(y)
        Px = self._packed_matvec(sx)
        denom = 1.0 + float(np.dot(sx, Px))
        err = sy - float(np.dot(sx, self.w.astype(np.float64)))
        self.w = (self.w.astype(np.float64) + (err / denom) * Px).astype(self.np_dtype)
        self._packed_rank1_sub(Px, 1.0 / denom)
        self.ops_flops_est += 4 * self.packed_len
        self.ledger.clear_all_temp()
        self.steps += 1


class OracleKnownQLearner(CompactLearner):
    """DIAGNOSTIC ONLY: receives latent population Q (not allowed for deployable comparators)."""

    name = "oracle_known_Q_diag"
    is_diagnostic_oracle = True

    def __init__(self, Q: np.ndarray, alpha: float = 0.01, persist_cap: int = 131072, peak_cap: int = 262144) -> None:
        d = Q.shape[0]
        super().__init__(d, persist_cap=persist_cap, peak_cap=peak_cap, dtype_str="fp64")
        self.Q = Q.astype(np.float64)
        self.alpha = float(alpha)
        self.b_rot = np.zeros(d, dtype=np.float64)
        self.diag_rot = np.zeros(d, dtype=np.float64)

    def update(self, x: np.ndarray, y: float, weight: float = 1.0) -> None:
        if weight <= 0.0:
            return
        z = self.Q.T @ (math.sqrt(weight) * x.astype(np.float64))
        self.b_rot += z * (math.sqrt(weight) * float(y))
        self.diag_rot += z * z
        w_rot = self.b_rot / (self.alpha + self.diag_rot)
        self.w = self.Q @ w_rot
        self.steps += 1

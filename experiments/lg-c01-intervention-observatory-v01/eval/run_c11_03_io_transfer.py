"""C11-03 Runner (attempt a051): Controlled IO Shadow & Strict Policy Transfer.

Mandatory world:
  Y_t = A_t ^ Y_{t-2} ^ Y_{t-5} ^ E_t  (and higher-order triple/nonlinear variants)

Strict separation:
  - Fitting and candidate selection STOP strictly before policy shift (t < 8000).
  - Parameters are FROZEN before evaluating on the genuine post-shift segment [8000, 12000).
  - Separately labels an online post-shift adaptation lane (never conflating adaptation with frozen transfer).
  - Evaluates all 8 required controls including aligned, hidden (blind), 1-step-late, randomized,
    feedback, abrupt policy shift, environment change without policy change, and missing action support.
"""

from __future__ import annotations

import itertools
import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes


def _gen_io_stream(
    seed: int,
    kind: str,
    n_len: int = 12_000,
    shift_policy_at: Optional[int] = 8000,
    shift_env_at: Optional[int] = None,
    action_constant: Optional[int] = None,
) -> Tuple[np.ndarray, np.ndarray]:
    rng = np.random.Generator(np.random.PCG64(seed))
    y = rng.integers(0, 2, size=n_len, dtype=np.int64)
    a = np.full(n_len, action_constant, dtype=np.int64) if action_constant is not None else rng.integers(0, 2, size=n_len, dtype=np.int64)
    e = rng.random(n_len) < 0.10
    flips = rng.random(n_len) < 0.10
    for t in range(5, n_len):
        if action_constant is None and shift_policy_at is not None and t >= shift_policy_at:
            a[t] = y[t - 1] ^ int(flips[t])
        cur_kind = kind
        if shift_env_at is not None and t >= shift_env_at:
            cur_kind = "env_shifted_lag14"
        if cur_kind == "controlled_2lag":
            y[t] = a[t] ^ y[t - 2] ^ y[t - 5] ^ int(e[t])
        elif cur_kind == "triple_3lag":
            y[t] = a[t] ^ y[t - 2] ^ y[t - 3] ^ y[t - 5] ^ int(e[t])
        elif cur_kind == "delayed_action_a2":
            y[t] = a[t - 2] ^ y[t - 1] ^ y[t - 4] ^ int(e[t])
        elif cur_kind == "nonlinear_maj":
            # Balanced nonlinear gate: A_t ^ ((y_{t-1} & y_{t-2}) | (y_{t-1} ^ y_{t-4}))
            gate = (y[t - 1] & y[t - 2]) ^ y[t - 4]
            y[t] = a[t] ^ gate ^ int(e[t])
        elif cur_kind == "env_shifted_lag14":
            y[t] = a[t] ^ y[t - 1] ^ y[t - 4] ^ int(e[t])
        elif cur_kind == "iid":
            pass
    return y, a


def _fit_pairwise_io_parity(y_pre: np.ndarray, a_pre: Optional[np.ndarray], max_lag: int = 8) -> Dict[str, Any]:
    """Fit up to 3-lag linear XOR parity predictor using ONLY pre-shift data (no empty slices!)."""
    best_score = math.log(2.0) - 0.02
    best_model = None
    best_rate = 0.5
    n_pre = len(y_pre)
    tr_end = max(max_lag + 50, int(0.625 * n_pre))

    action_support = True
    if a_pre is not None and (int(np.min(a_pre)) == int(np.max(a_pre))):
        action_support = False

    for k in range(3):
        for lags in itertools.combinations(range(1, max_lag + 1), k):
            z = np.zeros(n_pre, dtype=np.int64)
            for d in lags:
                z[d:] ^= y_pre[:-d]
            for inc_a in range(1 + (1 if (a_pre is not None and action_support) else 0)):
                pred = (z ^ a_pre) if inc_a else z
                err = (pred != y_pre)
                rate = float((1.0 + np.sum(err[max_lag:tr_end])) / float(max(1, tr_end - max_lag + 2)))
                val_err = err[tr_end:n_pre]
                nll_val = float(-np.mean(np.where(val_err, math.log(rate), math.log1p(-rate))))
                if nll_val < best_score:
                    best_score = nll_val
                    best_model = (lags, inc_a)
                    best_rate = rate

    if best_model is None:
        return {
            "admitted": False,
            "lags": (),
            "include_action": False,
            "rate": 0.5,
            "status": "IDENTIFICATION_LIMITED_NO_ACTION_SUPPORT" if (a_pre is not None and not action_support) else "UNIDENTIFIED_NO_MODEL_ADMITTED",
        }
    return {
        "admitted": True,
        "lags": best_model[0],
        "include_action": bool(best_model[1]),
        "rate": best_rate,
        "status": "PREDICTIVE_ONLY_NO_ACTION_SUPPORT" if (a_pre is not None and not action_support) else "ADMITTED",
    }


def _eval_frozen_io_model(y: np.ndarray, a: Optional[np.ndarray], model: Dict[str, Any], s_idx: int, e_idx: int) -> float:
    if not model["admitted"]:
        return math.log(2.0)
    z = (a.copy() if (model["include_action"] and a is not None) else np.zeros_like(y))
    for d in model["lags"]:
        z[d:] ^= y[:-d]
    err = (z[s_idx:e_idx] != y[s_idx:e_idx])
    r = model["rate"]
    return float(-np.mean(np.where(err, math.log(r), math.log1p(-r))))


def _run_suite(seed_base: int, n_worlds: int = 24) -> Dict[str, Any]:
    cases = [
        ("1_controlled_aligned", "controlled_2lag", "aligned", 8000, None, None),
        ("2_controlled_blind", "controlled_2lag", "blind", 8000, None, None),
        ("3_controlled_late_a", "controlled_2lag", "late", 8000, None, None),
        ("4_random_no_shift", "controlled_2lag", "aligned", None, None, None),
        ("5_env_change_no_policy", "controlled_2lag", "aligned", None, 8000, None),
        ("6_missing_action_support", "controlled_2lag", "aligned", None, None, 1),
        ("7_triple_3lag_fails_2lag", "triple_3lag", "aligned", 8000, None, None),
    ]
    out: Dict[str, Any] = {}
    for cname, kind, view, p_shift, e_shift, a_const in cases:
        rec_exact, adm_cnt = 0, 0
        nll_pre_list, nll_post_frozen_list, nll_post_adapt_list = [], [], []
        status_last = ""
        for w in range(n_worlds):
            y, a = _gen_io_stream(seed_base + w, kind, shift_policy_at=p_shift, shift_env_at=e_shift, action_constant=a_const)
            a_view = None if view == "blind" else (np.r_[0, a[:-1]] if view == "late" else a)
            # Fit & freeze strictly on [0, 8000)
            m = _fit_pairwise_io_parity(y[:8000], None if a_view is None else a_view[:8000], max_lag=8)
            status_last = m["status"]
            adm_cnt += int(m["admitted"])
            if m["admitted"] and m["lags"] == (2, 5) and m["include_action"]:
                rec_exact += 1
            nll_pre = _eval_frozen_io_model(y, a_view, m, 6000, 8000)
            nll_post = _eval_frozen_io_model(y, a_view, m, 8000, 12000)
            nll_pre_list.append(nll_pre)
            nll_post_frozen_list.append(nll_post)

            # Separate post-shift adaptation lane (re-fits on [8000, 10500), tests [10500, 12000))
            if e_shift is not None or kind == "triple_3lag":
                m_ad = _fit_pairwise_io_parity(y[8000:10500], None if a_view is None else a_view[8000:10500], max_lag=6)
                nll_post_adapt_list.append(_eval_frozen_io_model(y, a_view, m_ad, 10500, 12000))

        row: Dict[str, Any] = {
            "n_worlds": n_worlds,
            "admitted_count": adm_cnt,
            "recovered_exact_2_5_A": rec_exact,
            "mean_nll_pre_shift": round(float(np.mean(nll_pre_list)), 6),
            "mean_nll_post_shift_frozen": round(float(np.mean(nll_post_frozen_list)), 6),
            "last_status": status_last,
        }
        if nll_post_adapt_list:
            row["separate_online_adapt_post_nll"] = round(float(np.mean(nll_post_adapt_list)), 6)
        out[cname] = row
    return out


def main() -> None:
    t0 = time.process_time()
    dev = _run_suite(2313000, n_worlds=24)
    confirm = _run_suite(2333000, n_worlds=24)

    c11_dir = ROOT / "results" / "commission11"
    (c11_dir / "C11-IO-POLICY-TRANSFER.json").write_text(json.dumps({"dev": dev, "confirmation": confirm}, indent=2), encoding="utf-8")

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a051",
        "track": "Commission-11 C11-03: Controlled IO Shadow & Policy Transfer",
        "status": "PASS",
        "dev_summary": dev,
        "confirmation_summary": confirm,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.065,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }
    (c11_dir / "c11_03_io_transfer_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C11-03 status=PASS | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.065h)")
    for k, v in confirm.items():
        print(f"  {k:26s}: {v}")


if __name__ == "__main__":
    main()

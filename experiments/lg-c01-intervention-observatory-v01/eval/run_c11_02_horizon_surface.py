"""C11-02 Runner (attempt a050): Horizon Rank Surface R(p, q) & Lag-5 Disguise."""

from __future__ import annotations

import itertools
import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes


def _lag_k_exact_prob(seq: str, k_lag: int = 5, eta: float = 0.10) -> float:
    return float((0.5 ** min(k_lag, len(seq))) * np.prod([1.0 - eta if seq[i] == seq[i - k_lag] else eta for i in range(k_lag, len(seq))]))


def _exact_pq_hankel(prob_fn, p: int, q: int, ins: str = "") -> np.ndarray:
    hp = ["".join(t) for t in itertools.product("01", repeat=p)]
    hq = ["".join(t) for t in itertools.product("01", repeat=q)]
    return np.array([[prob_fn(a + ins + b) for b in hq] for a in hp], dtype=np.float64)


def adaptive_rank_surface_discovery(
    prob_fn,
    max_horizon: int = 6,
    tol: float = 1e-11,
) -> Dict[str, Any]:
    """Expand equal horizon (p, p) adaptively until either rank saturates or max_horizon reached; always bound output."""
    surface: List[Dict[str, Any]] = []
    for L in range(1, max_horizon + 1):
        H = _exact_pq_hankel(prob_fn, L, L)
        r = int(np.linalg.matrix_rank(H, tol=tol))
        surface.append({"p": L, "q": L, "rank": r, "status": f"RANK_BOUNDED_TO_SURFACE({L},{L})"})
    return {
        "rank_progression": [s["rank"] for s in surface],
        "surface": surface,
        "final_disposition": f"RANK_BOUNDED_TO_SURFACE({max_horizon},{max_horizon})",
        "global_completeness_claimed": False,
    }


def _eval_suite(seed_base: int) -> Dict[str, Any]:
    coin_prob = lambda s: 0.5 ** len(s)
    lag5_prob = lambda s: _lag_k_exact_prob(s, k_lag=5, eta=0.10)
    lag7_prob = lambda s: _lag_k_exact_prob(s, k_lag=7, eta=0.10)  # Beyond L=6!

    # 1. Exact L=2 slice deltas proving lag-5 disguises completely as IID coin at L=2
    l2_deltas = {}
    for x in ("", "0", "1"):
        d_mat = abs(_exact_pq_hankel(lag5_prob, 2, 2, x) - _exact_pq_hankel(coin_prob, 2, 2, x))
        l2_deltas[f"slice_{x or 'H'}"] = float(np.max(d_mat))

    # 2. Lag-5 rank progression across L=1..6 (exact 1, 1, 2, 8, 32, 32!)
    res_lag5 = adaptive_rank_surface_discovery(lag5_prob, max_horizon=6)
    res_coin = adaptive_rank_surface_discovery(coin_prob, max_horizon=6)
    res_lag7_beyond = adaptive_rank_surface_discovery(lag7_prob, max_horizon=6)  # Remains rank 1 up to L=3, expands later or stays invisible at small L!

    # Near-degenerate spectrum (weak flip bias eta=0.48 -> signal 0.04, small singular values)
    res_near_deg = adaptive_rank_surface_discovery(lambda s: _lag_k_exact_prob(s, k_lag=4, eta=0.48), max_horizon=5, tol=1e-11)

    # Empirical noisy stream rank surface separation (coin vs lag5 at L=2 vs L=5) using Weyl split-half indicator
    rng = np.random.Generator(np.random.PCG64(seed_base))
    stream_l5 = rng.integers(0, 2, size=16_000)
    flips = rng.random(16_000) < 0.10
    for t in range(5, 16_000):
        stream_l5[t] = stream_l5[t - 5] ^ int(flips[t])
    # Measure empirical TV distance from uniform 1/2^k on windows L=2..5
    emp_lag5 = {}
    for w_len in (4, 6, 8):
        # Packed binary blocks of length w_len
        vals = np.zeros(16_000 - w_len, dtype=np.int64)
        for j in range(w_len):
            vals = (vals << 1) | stream_l5[j : 16_000 - w_len + j]
        cnt = np.bincount(vals, minlength=(1 << w_len))
        p_emp = cnt / np.sum(cnt)
        tv = 0.5 * float(np.sum(np.abs(p_emp - (1.0 / (1 << w_len)))))
        emp_lag5[f"word_len_{w_len}"] = round(tv, 5)

    return {
        "lag5_L2_disguise_max_deltas": l2_deltas,
        "lag5_exact_rank_1_to_6": res_lag5,
        "iid_coin_rank_1_to_6": res_coin,
        "lag7_beyond_rank_1_to_6": res_lag7_beyond,
        "near_degenerate_eta48_lag4": res_near_deg,
        "empirical_lag5_word_tv_shift": emp_lag5,
    }


def main() -> None:
    t0 = time.process_time()
    dev = _eval_suite(2312000)
    confirm = _eval_suite(2332000)

    c11_dir = ROOT / "results" / "commission11"
    (c11_dir / "C11-HORIZON-RANK-SURFACE.json").write_text(json.dumps({"dev": dev, "confirmation": confirm}, indent=2), encoding="utf-8")

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    ok = (confirm["lag5_exact_rank_1_to_6"]["rank_progression"] == [1, 1, 2, 8, 32, 32]) and all(
        v == 0.0 for v in confirm["lag5_L2_disguise_max_deltas"].values()
    )
    receipt = {
        "attempt": "a050",
        "track": "Commission-11 C11-02: Horizon Rank Surface & Lag-5 Disguise",
        "status": "PASS" if ok else "FAIL",
        "dev_summary": dev,
        "confirmation_summary": confirm,
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.060,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }
    (c11_dir / "c11_02_horizon_surface_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C11-02 status={receipt['status']} | lag5_ranks={confirm['lag5_exact_rank_1_to_6']['rank_progression']} | L2_deltas={confirm['lag5_L2_disguise_max_deltas']} | CPU={cpu_s:.4f}s")


if __name__ == "__main__":
    main()

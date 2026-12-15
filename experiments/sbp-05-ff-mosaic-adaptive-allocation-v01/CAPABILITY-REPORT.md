# Capability Report (`SBP-05` — Separated Scientific Evaluation)

- **Stage A (`M2R`):** Calibrated candidate sets (`A04`) eliminate point-ID alias leaks (`A00`), satisfy `P(any miss) <= sum alpha_t`, and expose the sharp monotone `GroupOR` saturation frontier (`T=100 -> T=500`).
- **Stage B (`M5c`):** `256/256` exact `N=8` conservative operators (`D_old <= D_new`); `M3 (616 B)`, `M4q (448 B)`, `M6 (652 B)` achieve `0.0` hazards across 9 lifecycle scenarios.
- **Stage C (`M5a`/`M5b`):** `C08_cost_aware_online_192B` clears `>= 10%` task loss gain on abrupt long-dwell shifts (`+27.74%` on `W05_abrupt_zipf_to_scan` `T=1,000`), achieves `+3.77%` on `W06_recurring_H200` (`regret = +0.09`), prevents thrashing on `W07`, maintains `<= 0.0077` stationary regression, and preserves `0` cap/safety breaches across `7440` episodes.
- **Stage D (`M4R`):** Exact `X* = [M Q^(1/2)]_r Q^(-1/2)` validated; `AN4` direct snapshots dominate at small `k` matched bytes.

# Candidate-Set Calibration Report (`SBP-05 Stage A`)

Split-conformal calibration fit strictly on `DEV_CAL_FAM` (`[1601, 1602, 1603]`) with Rademacher keys, evaluated out-of-distribution on `EVAL_PRIMARY_FAM` (Haar + Zipf).

- **Fitted `DEV` Lower Cosine Thresholds (`sigma -> rho`):** `{"0.0": {"0.9": 1.0, "0.95": 1.0, "0.99": 1.0}, "0.08": {"0.9": 0.930764, "0.95": 0.921674, "0.99": 0.90166}, "0.16": {"0.9": 0.766498, "0.95": 0.743321, "0.99": 0.678677}, "0.24": {"0.9": 0.566549, "0.95": 0.507322, "0.99": 0.381155}}`
- **Feedback Regimes Tested:** `complete` (0-tick lag), `delayed` (10-tick lag), `unavailable` (zero verified feedback; static pre-calibrated fallback).
- **Deterministic Alias Fixture (`CE10`):** Within-group stale caught: `True`, cross-group alias stale caught by candidate set: `True` (`write_cand = [0, 4]`).

When public feedback is `unavailable`, `A04` relies purely on its frozen `DEV` quantile (safe against optimistic shrinkage, though slightly wider when Haar correlation exceeds Rademacher correlation).

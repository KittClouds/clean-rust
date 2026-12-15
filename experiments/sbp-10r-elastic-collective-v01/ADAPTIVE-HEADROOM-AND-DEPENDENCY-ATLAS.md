# ADAPTIVE HEADROOM & DEPENDENCY ATLAS (`Stage A`)

## 1. Dual Exact Finite-State Verification (`A1`, `A3`)
- **`A1_K2_payload_world`:** `128` reachable states, `46` Moore/BFS equivalence classes, `1152` verified edges, `quotient_violations=0`, `nontrivial_write_transitions=192` (zero self-loop write shortcuts).
- **`A3_migration_interleaving_fsm`:** `38` reachable states, `10` classes, `304` verified edges, `quotient_violations=0` (duplicates deduplicated, ghost reissue rejected, aborted rollback preserves canonical bit).
- **Exact `T=6` Brute-Force Check (`4^6` vs DP):** `opt_total=0.244250`, `bellman_residual=2.8e-17`, `exhaustive_bruteforce_match=True`.

## 2. Adaptive Headroom Certification Matrix (`A4` & `A5`, `120` paired eps x `T=120`)
Threshold rule: `CERTIFIED_ADAPTIVE_HEADROOM` iff `headroom >= 0.02/step` AND `>= 10%` against BOTH DEV-fixed and hindsight-fixed; else `INSUFFICIENT_ADAPTIVE_HEADROOM`.

| Cell | DEV Fixed Cfg | DEV Fixed | Hindsight Fixed | Simple Local Adapt | Exact DP `L*` | Headroom vs DEV (%) | Headroom vs Hind (%) | Oracle Sw / Bytes | Disposition |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `insuff_stationary` | `0000` | `0.03200` | `0.03200` | `0.03200` | `0.03200` | `+-0.00000` (`-0.0%`) | `+-0.00000` (`-0.0%`) | `0.00` / `0` | **`INSUFFICIENT_ADAPTIVE_HEADROOM`** |
| `insuff_low_contrast` | `1000` | `0.06150` | `0.06150` | `0.04145` | `0.03811` | `+0.02339` (`38.0%`) | `+0.02339` (`38.0%`) | `1.00` / `256` | **`CERTIFIED_ADAPTIVE_HEADROOM`** |
| `insuff_fast_osc` | `1100` | `0.10267` | `0.10267` | `0.23052` | `0.05655` | `+0.04611` (`44.9%`) | `+0.04611` (`44.9%`) | `119.00` / `40704` | **`CERTIFIED_ADAPTIVE_HEADROOM`** |
| `insuff_static_hybrid` | `1000` | `0.04400` | `0.04400` | `0.04400` | `0.04400` | `+0.00000` (`0.0%`) | `+0.00000` (`0.0%`) | `0.00` / `0` | **`INSUFFICIENT_ADAPTIVE_HEADROOM`** |
| `cert_local_dense_shift` | `1100` | `0.10267` | `0.10267` | `0.04741` | `0.04030` | `+0.06236` (`60.7%`) | `+0.06236` (`60.7%`) | `2.00` / `768` | **`CERTIFIED_ADAPTIVE_HEADROOM`** |
| `cert_local_fault_burst` | `1000` | `0.23838` | `0.08052` | `0.04911` | `0.04392` | `+0.19446` (`81.6%`) | `+0.03660` (`45.5%`) | `1.57` / `531` | **`CERTIFIED_ADAPTIVE_HEADROOM`** |

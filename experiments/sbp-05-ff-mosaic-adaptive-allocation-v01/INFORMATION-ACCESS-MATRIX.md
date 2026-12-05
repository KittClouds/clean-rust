# Information Access Matrix (`SBP-05`)

| Observable vs Hidden Field | Ordinary Policy (`A00..A06`, `C00..C08`) | Calibrated Ordinary (`A04`) | Segregated Diagnostic (`A07`, `C09`, `C10`) | Post-Hoc Evaluator |
|---|---|---|---|---|
| `key_obs`, `val_payload`, `op_type`, `tick`, `public_ver` | Yes | Yes | Yes | Yes |
| Observable workload telemetry (miss rate, hit freq, top-2 margin) | Yes (charged in `controller_bytes`) | Yes (charged) | Yes | Yes |
| Public delayed feedback (only in `complete`/`delayed` conditions!) | Condition-dependent | If available (`No` under `unavailable`) | Yes | Yes |
| `true_target_idx`, `K_clean`, `true_sup_mask`, `future_phases`, `eval_loss_reward`, `oracle_alloc` | **FORBIDDEN (`AttributeError`)** | **FORBIDDEN** | Yes (segregated!) | Yes |

Regression gate in `Stage 0`: explicit attribute access probes for all 10 forbidden fields fail with `AttributeError`.

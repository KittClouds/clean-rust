# CAUSAL-INTERVENTION-ATLAS · FIREFLY X (`SBP-08 Stage D1 & D3`)

## 1. Counterfactual Interchange Agreement (`D1`, `120` paired contexts)

| Intervention | Exact Reference Match / Safe Reject Rate | Interpretation |
| --- | ---: | --- |
| `id_rebound_interchange` (`do(ID<-alt)` + version rebind) | 1.0000 | Causal identity mediation holds when entity-version rebound cleanly |
| `id_unrebound_stale_reject` (`do(ID<-alt)` stale version) | 1.0000 | Prevents blind cross-entity version spoofing |
| `auth_swap_interchange` (`do(AUTH<-False)`) | 1.0000 | Authority gate causally vetoes commit |
| `feas_swap_interchange` (`do(FEAS<-False)`) | 1.0000 | Feasibility gate causally vetoes commit |
| `msg_payload_interchange` (`do(Msg<-alt_msg)`) | 1.0000 | Typed message interface mediates downstream entity decision |
| `incompatible_protected_swap_rejected` (off-support protected slot `3`) | 1.0000 | Off-support protected target rejected 100% |

## 2. Typed Interface Edge Interventions (`D3`)

| Edge Mode | Norm Util | Correct Rate | Wrong Rate |
| --- | ---: | ---: | ---: |
| `NORMAL` | +0.2500 | 1.0000 | 0.0000 |
| `DROP_MSG` | -0.0625 | 0.0000 | 0.0000 |
| `STRIP_VER` | -0.0625 | 0.0000 | 0.0000 |
| `STALE_VER` | -0.0625 | 0.0000 | 0.0000 |
| `SHUFFLE_ENTITY` | -0.0625 | 0.0000 | 0.0000 |
| `STRIP_IRREL_HEADER` | +0.2500 | 1.0000 | 0.0000 |

## 3. Event-Local Substitution vs Evolved Trajectory (`D4`, `T=40`)

- One-step local substitution flip on step 10: `True`.
- Persistent state desync post-step-10 divergences: `10` steps.

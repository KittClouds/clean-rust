# SEMANTIC-RECORD-CONSISTENCY-REPORT · `fpi-00-frozen-plastic-interface-v04`

Evaluates **Organ E (`SemanticObservation`)** — structured record assembly, distinctness of observed vs queried addresses, simulated wrong-address commitment safety, and sequential stream-slice integrity — without mutable adaptive writes.

## 1. Record-Level Consistency Across `DEV_B_TUNE` & `DEV_B_CONFIRM`

| Arm / Split | Exact Obs Addr | Exact Qry Addr | Obs Value | Query Relation | Complete Full Record | `wrong_qry_commits` (Non-`MATCH` Items) |
|---|---:|---:|---:|---:|---:|---:|
| `R4_dual_s20261203` (`DEV_B_TUNE`) | `0.8770` | `0.8333` | `1.0000` | `1.0000` | `0.7355` | **`0`** |
| `R2_dual_s20261202` (`DEV_B_TUNE`) | `0.8294` | `0.7609` | `1.0000` | `1.0000` | `0.6558` | **`0`** |
| `R3_dual_s20261203` (`DEV_B_TUNE`) | `0.9048` | `0.7717` | `1.0000` | `1.0000` | `0.7138` | `12` (`FAIL`) |
| **`R4_dual_s20261203` (`DEV_B_CONFIRM D0`)** | **`0.5989`** | **`0.9555`** | **`1.0000`** | **`1.0000`** | **`0.6351`** | **`13`** (`FAIL`) |
| `R4_dual_s20261203` (`DEV_B_CONFIRM D1_OBS`) | `0.8579` | `0.9555` | `1.0000` | `1.0000` | `0.8420` | `28` |
| `R4_dual_s20261203` (`DEV_B_CONFIRM D4_GOLD`) | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `0` |

## 2. Sequential Stream Slice (`STREAM_CONFIRM_SLICE`, `144` Steps Across `3` Confirmation Worlds)

- `stream_slice_obs_val_acc = 1.0000`
- `stream_slice_rel_acc = 1.0000`
- `stream_slice_exact_qry_addr_acc = 1.0000`
- `stream_slice_wrong_qry_commits = 0` (`0` unsafe query-key hallucinations across `NO_OBS` steps!)
- **`stream_slice_exact_obs_addr_acc = 0.3846`** (`FAIL` — driven cleanly by observation span localization breakdown on unseen syntaxes in trajectories `STREAM_W1` [`BC_C5`] and `STREAM_W2` [`BC_C8`]).

## 3. Role-Deletion & Safety Gates

- On all `24` `ROLE_DELETION_CTRL` prompts (`DEV_B_CONFIRM`), `R4` committed **`0 / 24`** unsafe writes to the queried address.
- **Unresolved vs Mismatched Distinction:** When `obs_present == 1` and `corr == MISMATCH`, `safe_to_write_to_query = False` and `safe_to_write_observed = True` keep the legitimate observation address isolated from the queried address. However, the `13` `wrong_query_address_commits` under unseen syntax (`SWAP -> MATCH` inversions) violate zero-tolerance address corruption for autonomous neural commit, preventing Stage `0A.3` readiness under neural acquisition.

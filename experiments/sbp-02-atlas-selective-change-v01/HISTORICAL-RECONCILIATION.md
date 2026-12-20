# HISTORICAL RECONCILIATION · `SBP-02` (`EXPEDITION 00`)

Executed via [exp00_reproduce_and_reconcile.py](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/src/exp00_reproduce_and_reconcile.py) -> [exp00_reconciliation.json](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/data/exp00_reconciliation.json).

1. **Parent Integrity Verified:** All `27` files of `sbp-00-selective-bounded-propagation-v01` and all `36` files of `sbp-01-imperfect-coordinates-v01` verified unchanged (`mismatches = []`).
2. **Fresh Seed Replay (`42, 1042, 2042`):** Read-only fresh execution of `SBP-01 exp_e` matched stored outputs with `0.0` discrepancy (`P4 = 0.8400`, `P5 = 0.8317`).
3. **Discrepancy A — Fixed-Capacity Dictionary Preservation (`0.0798` vs `0.0786`):**
   - Primary `art_61b55ff60165e386` records `67 / 840 = 0.0798` (`60` episodes $\times$ `14` addresses); pre-fix interim narrative quoted `66 / 840 = 0.0786`.
   - **Instrument Defect Found:** In `SBP-01 exp_c_addressing.py` L330, `slots.pop(lru_idx)` evicted LRU entries without updating integer list indices held in `exact_dict`, shifting subsequent writes into unrelated slots (`wrong_address_write_rate = 0.3889`).
   - Re-running the identical `DEV_HIGH_OCC_14` episodes with stable monotonically allocated slot IDs (bug fixed) yielded **`360 / 840 = 0.4286`** (`0` wrong writes, exact `6/14` mathematical retention limit). `SBP-01`'s `0.0798` vs `0.7536` dense comparison was therefore confounded by stale dictionary indices and is superseded cleanly by `SBP-02` matched-byte runs.
4. **Discrepancy B — Role Permutation Generalization:** Reconciled exact `art_61b55ff60165e386` metrics for `7_`/`8_`: `DEV_STANDARD` scored **`0.9917` retrieval / `1.0000` preservation**, whereas `DEV_ROLE_PERM` scored **`0.9883` retrieval / `0.9933` preservation** (`false_merge = 0.0092` vs `0.0050`).
5. **Discrepancy C — Dense Binding Information Access:** Code audit (`exp_c_addressing.py` L242–255, L385–390) proved `4_dense_tensor_binding` bypassed address discovery at write time (`ok_ret += 1` unconditionally) and relied on supplied public queries `(q_id, q_ro)` decoded via a shared 32-item codebook (`2,048` bytes omitted from its reported `1,792`-byte count).
6. **Prior SBP-00 Audit Preserved:** `SNR = 10000.0` mixed Phase-3 numerator with Phase-2 `0.0 + 1e-4` floor, and `Iter3`/`Iter4` `0.9333` vs `0.9000` (`56/60` vs `54/60`) reflected unpaired sampling variance, not an architectural gap.

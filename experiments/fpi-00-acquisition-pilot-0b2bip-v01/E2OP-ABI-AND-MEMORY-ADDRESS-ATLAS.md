# FPI-00 Stage 0B.2B-I-P — E2-OP ABI and Memory Address Atlas

## 1. Stream & Encoding Contract

- **Task domain:** Affine linear maps $f(x) = (w \cdot x + b) \bmod 3$ for $x \in \mathrm{GF}(3)^4$ (`81` points), $y \in \{0, 1, 2\}$.
- **Disjoint rule partitions (`216` candidate rules mapped into `216` total):**
  - `DEV_TRAIN_0B2B`: `135` rules, `1,080` episodes (`32,832` events; `17,280` query evaluations).
  - `DEV_TUNE_0B2B`: `27` disjoint rules, `240` episodes (`7,296` events; `3,840` query evaluations).
  - `DEV_CONFIRM_0B2B`: `54` sealed rules (`confirmation_materialized: false`).
  - Episode length statistics: `mean_support_count = 14.4`, fixed `k_qry = 16`, `mean_total_steps = 30.4`.
- **Observation & feedback dimensions:**
  - `d_in = 32`, `d_out = 3`, `d_fb = 20`.
  - Gate 01 verified `lossless_81_roundtrip_both_phases = true` across all `81` domain elements in both support and query encodings.

## 2. Public Address Function (`81 -> 8` Deterministic Hashing)

```python
public_addr_idx(x) = (27 * x[0] + 9 * x[1] + 3 * x[2] + x[3]) % 8
```

Verified audit properties (`gate00_04_receipt.json` `abi_audit`):
- `memory_slots = 8`, `domain_size = 81`.
- **Slot occupancy:** slot `0` holds `11` domain points; slots `1..7` hold `10` domain points each (`min_bucket_occupancy = 10`, `max_bucket_occupancy = 11`).
- **Theoretical pairwise collision probability:** `0.1142`.
- **Realized query-hits-support-bucket rate:** `0.73032` (`DEV_TRAIN_0B2B`), `0.74036` (`DEV_TUNE_0B2B`).
- **Public ABI symmetry locks:** `uses_gold_or_rule_id = false`, `identical_across_support_and_query = true`, `identical_across_P0_and_P1 = true`.

## 3. State Partition & Unused Context Verification

- Both `P0` and `P1` maintain mutable `h` (`64` floats, `256 B`) and `M` (`8 x 12 = 96` floats, `384 B`).
- `P1` allocates `P` with shape `[2 contexts x 16 x 16] = 512` floats (`2,048 B`), where `ctx0` holds `256` active floats during support steps and `ctx1` (`256` floats) remains permanently unaddressed.
- Gate 01/04 verified bitwise zero mutation during the query phase (`query_phase_zero_P_mutation_and_blk1_zero_verified = true`) and max contraction discrepancy `<= 7.2e-7` across all support rollouts.

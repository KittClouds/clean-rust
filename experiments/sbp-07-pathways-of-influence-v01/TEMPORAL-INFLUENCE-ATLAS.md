# Temporal Influence Atlas (`SBP-07 Stage D` — Unlocked by `Stage 0A` Fix)

## D1/D2/D4. Message Lifecycle & Authority-Aware Comparison (`120` Paired `EVAL` Traces)

| Mechanism | Meta (B) | Red vs Log (%) | Known Stale | Global Stale | Valid Cov | Dup Effects | Reissue Acc | Epoch Viol |
|---|---|---|---|---|---|---|---|---|
| `T0_Payload_Only_0B` | `0` | `+100.0%` | `0.3153` | `0.3412` | `1.0000` | `0.1491` | `1.0000` | `102` |
| `T1_Versioned_NoDedup_4B` | `4` | `+98.4%` | `0.0000` | `0.0259` | `1.0000` | `0.0456` | `1.0000` | `0` |
| `T2_Version_Plus_Dedup_12B` | `12` | `+95.3%` | `0.0000` | `0.0218` | `1.0000` | `0.0000` | `1.0000` | `0` |
| `T3_Conservative_Lease_16B` | `16` | `+93.8%` | `0.0000` | `0.0000` | `0.4543` | `0.0000` | `1.0000` | `0` |
| `T4_Exact_Delivered_Log_256B` | `256` | `+0.0%` | `0.0000` | `0.0218` | `1.0000` | `0.0000` | `1.0000` | `0` |
| `T5_Bounded_Auth_Fence_16B` | `16` | `+93.8%` | `0.0000` | `0.0218` | `1.0000` | `0.0000` | `1.0000` | `0` |

## D3. Unseen Invalidation Problem (`Delivered Contract` vs `Global Truth`)
- Identical receiver observation history holds across `W0 (valid)` and `W1 (invalidation in-flight)`: delivered-only receivers (`T2`, `T4`, `T5`) achieve **`0.0000` known-stale acceptance** while incurring irreducible `0.50` global unseen-stale risk on the blind pair.
- `T3_Conservative_Lease_16B` lowers empirical global stale risk (`0.0000` vs `0.0218`) ONLY by requiring `+4` lease-ACK control bits and dropping valid-message commitment coverage (`0.4543` vs `1.0000`).

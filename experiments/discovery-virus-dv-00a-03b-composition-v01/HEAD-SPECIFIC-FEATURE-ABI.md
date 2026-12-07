# HEAD-SPECIFIC-FEATURE-ABI · DV VII Physical Representation & Execution Specification

**Contract:** `dv00a3bc.head-specific-feature-abi/v1`  
**Artifact Module:** [head_abi.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-composition-v01/src/head_abi.rs)

## 1. Architectural Separation of Concerns

```text
Frozen Text -> Tokenize (UnicodeClosingQuotes) -> Frozen P6_UNION_B02 Candidates
  │
  ├─ Pass 1 (ALL P6 candidates):
  │    ├─ Emit Shared Base Spine (U_base = RF0 C0..C4 keys) -> OpenHashU64ToU32 (map_base)
  │    │    ├─ Cache (fid, v) hits in reusable L1 scratch_base
  │    │    └─ Accumulate scalar z_e on w_e[0..dim_base]
  │    └─ Emit Admission Extension (L_RF3: directional context backoff, df >= 6) -> map_rf3
  │         └─ Accumulate scalar z_e on w_e[dim_base..dim_adm]
  │    => q(x) = sigma(cal_scale * z_e + cal_shift)
  │
  ├─ Reject if q(x) < tau_exist (~90%+ of candidates: W_t, L_RF1, and U4 NEVER TOUCHED!)
  │
  ├─ Pass 2 (Admitted survivors ONLY):
  │    ├─ Replay L1 scratch_base for W_t[0..dim_base] and U4 w_u[0..dim_base]
  │    └─ Emit Typing Extension (L_RF1: char affixes, df >= 6) -> map_rf1
  │         ├─ Accumulate 4-ch z_t on w_t[dim_base..dim_typ] -> r_k(x) = softmax_4(z_t)
  │         └─ Optional onto_rf1 routing on w_u[dim_base..dim_onto] -> u(x) = sigma(z_u)
  │
  └─ Stage 3 Boundary Policy (BC1 Unary Boundary Quality on active survivors)
```

## 2. Exact Disjoint Partition Invariants

- **`U_base` (`RF0_PARENT_ABI`):** Exact sorted `C0..C4` packed keys built strictly from `acq_4096`. Shared identically across `w_e`, `W_t`, and `U4` baseline (`0..dim_base`).
- **`L_RF3` (Admission-Only Lane):** Sorted `fnv1a` directional context backoff keys (`0xA301..0xA305`) with acquisition `df >= 6` (`min_df_ext = 6`), checked disjoint from `U_base`. Allocates `1× f32` per key in `w_e` **and `0` bytes in `W_t` or `w_u`**.
- **`L_RF1` (Conditional Typing Lane):** Sorted `fnv1a` character affix keys (`0xA101..0xA105`) with acquisition `df >= 6` (`min_df_ext = 6`), checked disjoint from `U_base`. Allocates `4× f32` per key in `w_t` **and `0` bytes in `w_e`**.

## 3. Binary Capsule (`DV7CAP01`) & Runtime Guarantees

1. **Zero SipHash:** Runtime lookups use `OpenHashU64ToU32` (power-of-two capacity, load factor `<= 0.50`, Fibonacci multiply-shift + linear probing).
2. **Exact Mathematical Equivalence:** Deferred evaluation of `W_t` / `L_RF1` / `U4` behind `q >= tau_exist` and post-scoring `BC1` (which depends strictly on scalar `q`, span byte bounds, and token length) preserves bit-exact parity (`max_abs_logit_diff = 0.0`, `0` output mismatches) against un-deferred `HashMap` 6-channel evaluation.
3. **Integrity Commitment:** Every serialized `.dv7cap` binary capsule ends with a 32-byte FIPS 180-4 SHA-256 checksum verified on load in single-threaded benchmark child processes.

# ENG-IDX-01 · Standalone Engineering Closeout Report

**Status:** **`ENG_IDX_01_STANDALONE_COMPLETE`** (`INDEPENDENT_FROM_BANK_06`, Zero Live Phoenix/Kammi Integration)  
**Zero-Mutation Verification:** `phoenix-native/`, `experiments/neon-standalone/`, `osg-03-g9/`, and `D:/wtns008/` untouched.

---

## 1. `ENG-IDX-PROF-01` Empirical Complexity Profiling of Frozen `menu_v07.py`

Measured read-only via [profile_menu_v07.py](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/eng-idx-01/profile_menu_v07.py) against `D:/wtns008/v01-freeze/source.zip:menu_v07.py` across deterministic markdown docs (`2 KB` – `240 KB`, 3 seeds each; `SOURCE_BYTES` cap prevented `320 KB`):

| Size (`KB`) | Bounded Blocks | 1-Side Windows | `blocks` Median (`ms`) | `generate_windows` (`ms`) | `select_v07` E2E (`ms`) | Peak Traced Mem (`MiB`) |
|---:|---:|---:|---:|---:|---:|---:|
| `2` | `12` | `15` | `0.198` | `2.765` | `77.919` | `0.175` |
| `16` | `105` | `144` | `1.445` | `20.037` | `490.331` | `1.192` |
| `64` | `421` | `584` | `9.541` | `118.270` | `2,837.400` | `5.187` |
| `160` | `1,050` | `1,459` | `22.592` | `294.587` | `7,951.767` | `13.446` |
| `240` | `1,575` | `2,190` | `35.530` | `441.789` | `11,771.078` | `20.198` |

**Fitted Empirical Log-Log Scaling Exponents (`16 KB` -> `240 KB`):**
- `blocks_ms_median`: **$\alpha = 1.1746$**
- `generate_windows_ms_median`: **$\alpha = 1.1422$**
- `select_v07_e2e_ms_median`: **$\alpha = 1.1809$**

**Conclusion:** The previously hypothesized $O(N^2)$ quadratic complexity on `menu_v07.py` is **NOT supported** on structured markdown up to `240 KB` ($\alpha \approx 1.18$, nearly linear). Instead, `select_v07` carries a **`26.6x` constant-factor runtime overhead over `generate_windows`** (`11,771 ms` vs `441.79 ms` at `240 KB`) inside the Python selection/deduplication loop.

---

## 2. Standalone Rust Crate (`eng_idx_01`) Tests & Invariants (`5/5 PASS`)

All 5 adversarial and invariant tests passed in release mode (`cargo test --release --offline`, `0.05s`):
- `test_mid_codepoint_utf8_fails_closed`: verifies slice boundaries splitting 4-byte emoji codepoints fail strictly (`IndexError::InvalidUtf8Boundary`).
- `test_source_snapshot_mismatch_even_if_local_slice_identical`: verifies local span BLAKE3 match does NOT bypass full-document `content_blake3` snapshot verification.
- `test_historical_pinned_allowed_while_stale_current_rejected`: verifies `QueryRevision::Pinned(1)` succeeds cleanly after rev 2 publishes while `QueryRevision::Current` on rev 1 fails closed (`StaleCurrentRevision`).
- `test_unicode_tables_nested_headings_and_tail_channel_retrieval`: verifies Channel 2 surfaces tail `## Next` VERDICT blocks even at `top_k = 1`, emitting `interpreted_sections = 0` and `defeater_exhaustion_claimed = false`.
- `test_100k_token_log_memory_and_integrity`: verifies indexing and querying >4,000 log sections + tail `discontinued` cue cleanly.

---

## 3. Standalone Amortization & Churn Benchmarks (`eng_idx_bench`)

Benchmarked on `123,221` source bytes (`1,202` sections) across $Q \in \{1..32\}$ queries and revision churn $R \in \{0, 1, 4, 16\}$ ([ENG-IDX-01-BENCHMARK-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/eng-idx-01/ENG-IDX-01-BENCHMARK-RESULTS.json)):

| Workload | Direct Scan (`ms`) | Transient Index (`ms`) | Persistent Build (`ms`) | Lookup (`ms`) | Materialize (`ms`) | Maint/GC (`ms`) | Persistent Total (`ms`) | Disk (`bytes`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `Q=1, R=0` | `0.375` | `11.600` | `14.524` | `0.158` | `0.746` | `0.000` | `15.427` | `1,986,412` |
| `Q=2, R=0` | `0.635` | `21.371` | `14.753` | `0.263` | `0.986` | `0.000` | `16.002` | `1,986,412` |
| `Q=8, R=0` | `3.546` | `86.546` | `14.035` | `0.752` | `1.680` | `0.000` | `16.467` | `1,986,412` |
| `Q=32, R=0` | `11.354` | `357.592` | `18.422` | `2.306` | `4.243` | `0.000` | `24.972` | `1,986,412` |
| `Q=8, R=1` | `3.004` | — | `15.016` | `0.641` | `1.311` | `15.411` | `32.378` | `1,988,818` |
| `Q=8, R=16` | `2.705` | — | `14.885` | `0.625` | `1.463` | `229.134` | `246.106` | `2,004,496` |

### Preserved Engineering & Negative Findings (`ND-IDX-01` – `ND-IDX-03`)
1. **`ND-IDX-01` No End-to-End Crossover vs. Naive Direct Substring Scan on 123 KB (`crossover_q_vs_direct = null` at `Q <= 32`):** While steady-state `lookup + verified materialization` at `Q = 32` (`2.306 + 4.243 = 6.549 ms`) beats `direct_scan` (`11.354 ms`), persistent JSON snapshot serialization (`1.99 MB`) + atomic disk write (`18.4 ms`) keeps `persistent_total_ms` (`24.97 ms`) above raw in-RAM substring scanning up to `Q = 32`. Conversely, persistent beats **transient per-query indexing** immediately at **`Q = 2`** (`14.3x` faster at `Q = 32`).
2. **`ND-IDX-02` JSON Snapshot Storage Expansion (`16.1x`):** Storing duplicated section text/metadata inside JSON bundles expanded `123 KB` raw text to **`1,986,412` bytes** on disk; future compaction would need binary mmap/varint encoding rather than JSON snapshots.
3. **`ND-IDX-03` Revision Churn Dominance (`R = 16`):** Re-indexing and publishing `16` full revisions consumed `229.134 ms` maintenance overhead (`93%` of total time), confirming `O(1)` lookup pointers do NOT make full revision churn free. Peak OS RSS telemetry was not instrumented inside stdlib tests (`not_measured_in_rust_bench`).

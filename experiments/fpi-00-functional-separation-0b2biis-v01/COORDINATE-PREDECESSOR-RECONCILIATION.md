# FPI-00 Stage 0B.2B-II-S — Coordinate Bridge Predecessor Reconciliation (`Gate 00`)

Reconciles custody, weighting estimands, tensor dimensions, adapter buffers, and resource telemetry inherited from `0B.2B-I-CM` (`art_97997912033d89f3`) and `0B.2B-I-G` (`art_080087638798f4ee`, `art_51e7106cd8e8ca40`).

## 1. Checkpoint Custody Integrity (`16 / 16` Verified Bit-for-Bit)

All `16` frozen `u300` checkpoints match historical `file_sha256` and the two principal `K_M11` specimens match `model_state_sha256` (`b51d7ff4d48a1c9696fa6e787f4fd1bf95c329c16e4d9d49f04e794cd1487808` and `87a5c6da46a698374d56f22c65948672c6dd859ba014e2ab2643cf1e2ebb003c`). Zero neural training or checkpoint modification occurred ([FROZEN-CHECKPOINT-INTEGRITY.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/FROZEN-CHECKPOINT-INTEGRITY.json)).

## 2. Episode-Weighted vs Cluster-Weighted Contrasts & Exact `G-Novel` Counts

| Quantity | `K_M11_s20261204` | `K_M11_s20261205` | Mathematical Reason |
|---|---:|---:|---|
| Raw `18`-ep (`288 q`) `G0 -> G1` acc | `0.309028 -> 0.604167` (`+0.295139`) | `0.340278 -> 0.586806` (`+0.246528`) | Weights every episode equally (`1/18`) |
| Cluster-weighted (`14` `orig_rule_idx`) | `0.314732 -> 0.613839` (`+0.299107`) | `0.337054 -> 0.591518` (`+0.254464`) | Weights `14` unique original rules equally |
| `95%` cluster bootstrap CI | `[+0.120536, +0.477679]` | `[+0.082589, +0.426339]` | Both estimators agree smoothly (`< 0.8 pp` diff) |

Within **`Population G-Novel` (`18` eps, `288` q)** ([SEPARATION-POPULATION-LOCK.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/SEPARATION-POPULATION-LOCK.json)):
- **Unique original rules (`orig_rule_idx`):** `14` (`10` rules with `1` ep, `4` rules with `2` eps).
- **Unique transformed `G1` rules (`rule_idx`):** `13` (`9` rules with `1` ep, `3` rules with `2` eps, `1` rule with `3` eps).
- **Unique support geometries & `G1` frames:** `18` original support geometries, `18` transformed support geometries, `18` unique `(anchor_t, B_inv)` frames.

## 3. State Census Reconciliation: Explaining `"384 state"` vs Actual Allocations

The quantity `"384 state"` reported in `0B.2B-I-G`'s frontier table ([art_51e7106cd8e8ca40](file:///c:/code%20land/clean-rust/experiments/fpi-00-coordinate-bridge-0b2big-v01/COORDINATE-COMPATIBILITY-RESOURCE-FRONTIER.md)) equals the sum of **active FP32 numeric payload floats**: `64 (h) + 64 (M_payload 8×8) + 256 (P_ctx0 16×16) = 384 floats` (`1,536 bytes`), omitting two allocated runtime tensors ([SUPPORT-END-STATE-CENSUS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/SUPPORT-END-STATE-CENSUS.json)):
- **`M_meta` (`[8, 4]` = `32` floats = `128 B`):** Timestamps, authoritative flags, and observation write counts; **initializes to `-1.0`, not `0.0`** (must be respected on clean reset!).
- **`P_ctx1` (`[16, 16]` = `256` floats = `1,024 B`):** Inactive context block `1` (verified bitwise `0.0`).
- **Complete Totals:** `416` active mutable floats (`1,664 B`), `672` total allocated mutable floats (`2,688 B`), `320` floats (`1,280 B`) read by `C_omega(s_end)`, plus `15`-float (`60 B`) `omega_probs` / `omega_logits` buffers, integer scalar `tick=8`, `0` pending handles (`8` consumed), `36 B` persistent `G1` frame metadata, and `8 × 4 = 32` raw integer temporary support operand buffer during frame selection.

## 4. Resource Compliance Reconciliation

- **`0B.2B-I-CM` Historical Excursion Preserved:** `Fit_R_M01_s20261204` (`739.55 MiB < 2,048 MiB`) remains classified **`NONCOMPLIANT_TRANSIENT_HOST_RAM_FLOOR`** (`65.0 CPU-s` failed attempts preserved).
- **`0B.2B-I-G` Monitoring Scope Preserved:** `37.8907 CPU-s` (`7.0 s` billed dev failure) used synchronous pre/post-specimen boundary checks (`min_avail_ram = 6,963.68 MiB`), NOT continuous within-phase OS tracking. Stage `0B.2B-II-S` adds periodic `0.25 s` in-phase watchdog polling (`23` total checks, **`19.2188 / 300.0 CPU-s`**, `min_avail_ram = 8,599.54 MiB >= 2,048 MiB`, `max_inc_rss = 28.707 MiB`, strictly distinguishing periodic `0.25 s` sampling from hardware interrupt logging).

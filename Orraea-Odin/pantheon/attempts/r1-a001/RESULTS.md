# `PANTHEON-R1-a001` — Results (`echomantia × walshveil`)

- **Campaign / Attempt:** `pantheon-r1` / `r1-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Compiler:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds checks ON)
- **Hygiene & Custody (`R1-G0`):** `donor_changed = 0/18` across `echomantia/src/`, `echomantia/world/`, `walshveil/src/`; `float=0 do=0 src_divmod=0 world_peeks=0`; `size_of(R1_Receipt_64) == 64`, `align_of == 64`; `2/2` Odin unit tests (`85.85 ms`, incl. `0` warm heap allocs across `10,000` hot calls); `MEM leaks=0 bad_frees=0`; `run1 == run2` (`r1_receipts.bin` `17,728 B`, `277` receipts, `sha256: 3a988819bd31a690233c9087d81610941845308460bc16b581d298ff21d28581`, `chain_root: ebf8b1838eb94c9f`).

## 1. Exact `echomantia` Blind-Spot Suite (`R1-G1`)

| Case (`N`, remap `N+1` sc) | `ECHO_ONLY` | `ISO_A_SEQ` (DSATUR raw) | `ISO_B_REG` (Diff) | `ISO_C_FEEDBACK` | `ISO_D_PARALLEL` |
| --- | --- | --- | --- | --- | --- |
| `same_spectrum_swap` (`16`, `17`) | **FAIL** (`1` sc) | `det=true` (`20` vec) | `det=true` (`5` vec, `0` e, `16` amb) | **OK** (`5` vec + `16` sc) | **OK** (`5` vec + `17` sc, `t_diff=16`) |
| `leaf_moved_to_a_twin` (`30`, `31`) | **FAIL** (`1` sc) | **MISS** (`12` vec) | `det=true` (`6` vec, `2` e, `1` amb) | **OK** (`6` vec + `1` sc) | **OK** (`6` vec + `2` sc, `t_diff=16`) |
| `cut_beyond_seven_steps` (`20`, `21`) | **FAIL** (`1` sc) | **MISS** (`12` vec) | `det=true` (`6` vec, `1` e, `0` amb) | **OK** (`6` vec + `0` sc) | **OK** (`6` vec + `1` sc, `t_diff=16`) |
| `cut_at_seven_steps` (`20`, `21`) | OK (`2` sc) | **MISS** (`12` vec) | `det=true` (`6` vec, `1` e, `0` amb) | **OK** (`6` vec + `0` sc) | **OK** (`6` vec + `1` sc, `t_diff=14`) |

- Separate `vec` and `sc` billing kept explicit everywhere.
- Dense-swap penalty on `Rook → Shrikhande`: `ISO_C` `5 vec + 16 sc` (`21` total) and `ISO_D` `5 vec + 17 sc` (`22` total) vs `17` blind remap.

## 2. Bidirectional Emergence & Adjacent-Twin Ghost-Edge Guard (`R1-G2`)

- **$\mathbb{Z}_2^4$ Cayley `{1,6} → {2,5}` + static edge `(1,6)` (`16` ports, `32` edges flipped):**
  - `ISO_B_REG` / `ISO_C_FEEDBACK` alone: `located=0`, `ambig=0`, `max|base|=0`, `iso_c_ok=false` (`5` vec) — **100% blind**.
  - `ECHO_ONLY`: caught divergence at `t=3`, stopped after `6` sc (`echo_ok=false`).
  - `ISO_D_PARALLEL`: detected `t_diff=3` with `Diff-PARALLAX` blind → escalated directly to `echo.chart_acquire` → **`iso_d_ok=true`** (`5` vec + `18` sc).
- **Adjacent-twin opposite-sign ghost control (port `28`: lose `(28,12)`, gain `(28,13)`):**
  - `ghost_guard_fired = true`, `iso_b_status = REFUSED_AMBIGUOUS`, `iso_b_ambig = 1` (port `28` blocked, zero ghost edge `(28,29)`), `iso_b_edges = 2` (the two real single-change endpoints `(12,28)` and `(13,28)`).
  - `ISO_D_PARALLEL`: **`iso_d_ok = true`** (`6` vec + `2` sc, exact graph parity).

## 3. Held-Out Stress Benchmark — `250` Trials (`R1-G3`)

| Suite (`50` trials each, remap sc) | `ECHO_ONLY` ok (`mean sc`) | `ISO_D_PARALLEL` ok | `ISO_D` `mean/max vec` | `ISO_D` `mean/max sc` |
| --- | --- | --- | --- | --- |
| `q6_1cut` (`N=64`, `65`) | `50/50` (`9.74`) | **`50/50`** | `7.00 / 7` | `1.00 / 1` |
| `q6_2cut` (`N=64`, `65`) | `50/50` (`13.28`) | **`50/50`** | `7.00 / 7` | `1.06 / 2` |
| `q6_1cut_1add` (`N=64`, `65`) | `50/50` (`14.44`) | **`50/50`** | `7.00 / 7` | `1.02 / 2` |
| `line32_far` (`N=32`, `d ∈ [10..28]`, `33`) | **`0/50`** (`1.00`) | **`50/50`** | `6.00 / 6` | `1.00 / 1` |
| `tree31_move` (`N=31`, `32`) | `50/50` (`8.72`) | **`50/50`** | `6.00 / 6` | `2.00 / 2` |

## 4. Residual Blind Spot (`R1-G4`) & Native Latencies (`R1-G6`)

- **Far (`> 7` hop) bit-balanced Cayley swap (`32` ports):** `ISO_D_PARALLEL` returned `OK_CLEAN` (`t_diff=16`, `iso_d_repaired=false`, `6` vec + `1` sc). **1 extra deterministic random sign-plane probe `D(s)` caught it immediately** (`rand_sign_detected=true`, `max_abs=2`, `1` vec).
- **Native p50 / p95 Latency (`200` iters on `Tree 30`, standard dev host — `QUIET_HOST_BLOCKED` not isolated):**
  - `ISO_A_SEQ`: `8.70 / 14.40 µs`
  - `ISO_B_REG`: `6.80 / 9.60 µs`
  - `ISO_C_FEEDBACK`: `6.70 / 10.00 µs`
  - `ISO_D_PARALLEL`: `11.40 / 16.50 µs`

# CHRONOCYTE · `chronocyte-omega-v2` Results

- **Campaign:** `chronocyte-omega-v2` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Parent:** `chronocyte-a001` (preserved untouched)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Target:** Frontier extensions `Ω01`–`Ω07` over the zero-float, multiplier-/divider-/mod-free bit-sliced core (`v2/build-v2.ps1`).

## Hygiene & Reproducibility

- Static hygiene: `CHR_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Binary: `421,888` bytes, SHA-256 `28e90a7ac128789f09751f6b1345e881af9d287a79b39c1c3899a03225afaf01`.
- Dual-pass determinism: `CHR_V2_DET_OK`, `CHR-V2-RECEIPT.json` SHA-256 `928a7ba34332c40a8f443d29fa94bdea25a1f95c75fd0c831f74b0831ac8332a` identical across both passes.

## Verified `Ω01`–`Ω06` Outcomes

- **`Ω01` Adaptive temporal precision (`k=10 -> k=6 -> k=10`):** `ok=true`, sample `743 -> 46 -> 736`, quantization loss `7` (`<= 15/1024`).
- **`Ω02` Conserved trapezoidal input coupling (`512` random steps):** `exact_ok=true`, `end_rem_bit=1` (`2*sum(out) == sum(U_t + U_{t-1}) - r_T`).
- **`Ω03` `O(a^6)` shift-only rotation lifting (`b = 2a - 2a^3 + 2a^5`, `1,000` fwd+inv steps, `p=2`, initial `(240, 0)`):** `roundtrip_ok=true`, `max_r2_o4=58500`, `max_r2_o6=58500` (identical peak integer squared radius on this trajectory; `sqrt(58500) ≈ 241.87` vs `240`).
- **`Ω04` Compiled 8-tick decay macro:** `omega04_macro8_mismatches=0` (unrolled 8-call sequence vs looped 8-tick execution; not yet an algebraically folded single-pass `F^8` carry-save matrix).
- **`Ω05` Obligation-driven inactive-lane skip:** `omega05_inactive_skip_exact=true` (`any_nz == 0` guard witness).
- **`Ω06` Schmitt hysteresis (`hi=120, lo=60`) + 2-tick coincidence detector:** `transitions=3`, `coincidences=2` on `{40, 100, 130, 80, 50, 90, 140, 140}`.

## Native 64-Lane Economy (`Ω07`, `100,000` steps = `6.4M` lane-ticks)

| Kernel | Pass 1 (`ns`) | Pass 2 (`ns`) | `sink` |
| --- | ---: | ---: | ---: |
| `bitsliced_64lane_decay` | `2,595,400` | `2,963,200` | `0` |
| `scalar_64lane_decay` | `414,700` | `383,400` | `0` |

- **Honest negative finding:** The native scalar `i32` 64-lane decay loop is **`6.3×–7.7×` faster** than the 10-plane + 10-residual bit-sliced software implementation on CPU (auto-vectorized integer arithmetic outruns multi-plane software logic). Bit-slicing's advantage is structural — multiplier-/divider-free synthesis, branchless `u64` mask composition, and ROBDD-gated per-lane control — not raw CPU throughput over scalar `i32`.
- **Caveat:** `sink=0` because after `100,000` ticks of `1/1024` decay every lane settles to `0`. `Ω01`, `Ω02`, `Ω05`, and `Ω06` are deterministic micro-witnesses rather than broad population sweeps.

## Non-Claims & Scope Limits

- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production promotion.
- Preserves `chronocyte-a001` and all prior frozen tiles unmodified.

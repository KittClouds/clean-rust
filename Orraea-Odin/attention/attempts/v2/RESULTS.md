# ATTENTION · `attention-omega-v2` Frontier Report

- **Campaign:** `attention-omega-v2` (preserves `attention-a001`, `synapse`, `act`, `ocellus_abi_v2`, and `python_crucible_r2` completely untouched!)
- **Executable:** `C:/orraea-odin-target/attention/v2/attention_v2.exe` (`460,288` B, SHA-256 `8236243b52e404b96cf4812eb9184a1d7fd09ddb6506f705185b4ad16b2f3234`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0` · `V2_CUSTODY=VERIFIED_UNCHANGED`
- **Oracle:** `10/10` PASS ([ATTN-V2-ORACLE-VERIFY.json](ATTN-V2-ORACLE-VERIFY.json)) · **Dual-Pass Determinism:** `3/3` SHA-256 exact
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

---

## Frontier Discoveries (`Ω01`–`Ω06`)

### `Ω01` · Compact `64 B` Unit-Gap `LUT16` (`50%` Smaller ROM) + Degree-4 + `Q24`

- Exact structural property proved in 60-digit `Decimal`: `LUT16_HI[j] == LUT16_LO[j] + (0 if j==0 else 1)` in **both** `Q20` and `Q24`, halving serialized ROM from **`128 B → 64 B`**.
- **`LUT16_64B_D4` Q20 (`16,385` points):** **`0` fails**, mean width **`1.805` ULP**, **max width `12` ULP** (down from `19` in `a001`!). Degree-4 truncation remainder drops `10,649×` (`14.225 → 0.001336` Q20 ULP).
- **`LUT16_64B_D4` Q24 (`16,385` points):** **`0` fails**, mean width **`1.803` Q24 ULP (`0.000011%`)**, **max width `12` Q24 ULP**.
- **Pareto cost (honest):** `d4` takes `42.21 ms` / `250k` calls (`169 ns`) vs `a001` `128 B d3` at `15.15 ms` (`61 ns`, `2.79×` faster). Use `d3` for throughput, `64 B d4` for minimal ROM / tightest max-width / `Q24`.

### `Ω02` · Relational Attention Geometry (Common-Mode Shift Elimination)

- Under shared additive score uncertainty `c_common in [c_lo, c_hi]`, independent boxes certified **`56 / 200` (`28.0%`)** obligations; **exact common-mode shift cancellation certified `195 / 200` (`97.5%`, `3.48×` more certified predicates!), `0` errors!**

### `Ω03` · Hierarchical Dyadic Prefix Tree for BCA

- `T=4,096, E=16` (`1,024` queries): **`0` mismatches**, `max_hops = 14` (vs up to `256` flat epoch hops), `tree_bytes = 65,408` vs `flat_anchor_bytes = 32,768` (`2×` anchor space for `O(log(T/E))` jumps).
- `T=16,384, E=16` (`1,024` queries): **`0` mismatches**, `max_hops = 17` (vs up to `1,024` flat jumps), `tree_bytes = 262,016` vs `flat_anchor_bytes = 131,072`.

### `Ω04` · Certified GDA-2 Interval State, Eq. 34 Overflow Rescue & Continuation Obstruction

- **Outward-rounded `[S_t^-, S_t^+]` interval propagation** through real published Gated DeltaNet-2 (`16` steps, `d_k=d_v=4`): **`0` containment failures**, `end_max_width_q20 = 2,918`.
- **Paper Eq. 34 `gamma^{-1}` underflow/overflow witness (`g = -0.5, C = 32`):** naive Q20 `gamma_32` underflows to `0` (`eq34_gamma_inv_flag = -1`, division-by-zero!), whereas our **relative-decay WY reformulation** bounds every decay factor strictly in `(0, 1]` (`reldecay_max_factor_q20 = 1,048,576`).
- **Continuation obstruction witness:** two states matching bit-for-bit on readout 0 (`obstruction_ro0_diff = 0`) diverge by **`500,000` Q20 (`0.4768`)** after one update step — proving immediate readout certification does NOT authorize discarding continuation state!

### `Ω05` · Multi-Consumer Shared Contextual Acquisition (`M = 8` Consumers)

- Independent (`8` separate loops): **`18,720` bitplanes, `1.902 ms`**.
- **Shared `1`-pool (aggregate urgency + per-consumer early exit):** **`3,296` bitplanes (`5.68×` fewer, `82.39%` avoided!), `1.155 ms` (`1.65×` real native wall-clock speedup!), `0` errors!**
- *Scientific insight:* amortizing adaptive ODA scheduling across multiple consumers overcomes the single-consumer native overhead barrier observed in `a001`!

### `Ω06` · Live Native Composition `SYNAPSE -> ACT -> ATTENTION` + Hybrid `GDA-2 + SW-BCA`

- Read-only cross-tile composition verified live in Odin: `syn_mac_dual_bp_i64` (SYNAPSE) → `act_pwl_q8` 32 B folded `SiLU` (`act_silu_out_q8 = 181`, ACT) → `attn_gda2_step_q20` (`gda2_out_q20 = 353,516`, GDA-2) + `SW-BCA (w=8)` (`sw_bca_mismatches = 0`, `composed_ok = true`). Tagged explicitly as a *distinct hybrid research construction* (faithful to GDA-2 §3.5), zero semantic substitution.

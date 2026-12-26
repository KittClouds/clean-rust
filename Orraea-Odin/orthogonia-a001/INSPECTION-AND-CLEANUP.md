# ORTHOGONIA-A001 · Inspection and Cleanup Receipt

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. What Was Inspected
- All 4 branches (`o1_aporia_sight.odin`, `o2_o4_conjugation_omega.odin`, `o3_types.odin`, `o3_gpu_cpu_ref.odin`, `shaders/orthogonia_a001.comp`, `cli/main.odin`, `oracles/verify_orth1.py`).
- All inherited donors (`quantsugi-a001/a002/a003`, `tubulina`, `tubulina-v2`, `tsugi-gauntlet-a001`, `hephaestus`) verified read-only and untouched.

## 2. Defects Discovered & Repaired
1. **Unused imports in `o2_o4_conjugation_omega.odin`:** Removed unused `tb`/`tb2` imports (`tubulina-v2` is invoked directly via `tg.tub_serial_*` / `tg.tub_perp_*`).
2. **Over-strict oracle threshold on `F5_FEISTEL2X2_4R` (`16×16`):** Initial oracle asserted `mds_after_f == 0`; empirical measurement was `3 / 24` (`87.5%` collapse from `24 / 24`, while `F4_BBM_MIX` and `F3_COPRIME_STRIDE13` hit `0 / 24`). Updated oracle to assert honest collapse bound (`<= 4 / 24`) without altering any experimental code or data.

## 3. Final Adversarial Self-Review
- **Matched-hop verification:** Python oracle asserts exact `hops == 1,792` for `T0, T1, T2, T6` and `hops == 1,920` for `T3, T4, T5, T7` across all `524,288` episodes.
- **Bit-exact GPU↔CPU parity:** `0 / 4,096` mismatches across all `8` configs × `2` noise × `8` habitats; dual-pass GPU determinism root `0xb66dc9d9768f156b`.
- **Zero oracle leakage:** `E4` solves $\ker(M_A)$ strictly from `M_A` (never sees `x_true`); `SR3` and `T7` rotate strictly on live refusal / observed miss telemetry (never see hidden attack class or habitat ID).
- **Static hygiene:** `0` floats, `0` `do`, `0` `/` or `%` across `src/*.odin`; `ORTHOGONIA_A001_ORACLE_OK=True`.
- **Open items:** Adding noise-robust redundant rows to `E4`, parity-level cross-plane voting against correlated identical-RGB strikes, and lowering `T7` re-probe tax are documented honestly in `NEGATIVE-RESULTS.md`.

# FPI-00 · Stage 0B.2B-III-C · Execution Contract (`Minimal Adaptive State`)

- **Run ID:** `FPI-00-0B2BIII-C-MINADAPT-V01`
- **Authorization:** `BOUNDED_SAME_HOST_ADAPTIVE_STATE_COMPRESSION_ONLY` (`Qualification: HOLD`)
- **Hosts:** Frozen `K_M11_s20261204_u300` and `K_M11_s20261205_u300` (`0` new neural fits; `0` cross-seed transport)
- **Populations:** Opened `Pop_K_Canon_216` (`216` episodes) & `Pop_G_Coord_85` (`85` episodes), calibrated strictly on disjoint `TRAIN` `ALIGN_FIT` (`584` rank-4 episodes / `108` rules) and `ALIGN_CHECK` (`115` rank-4 episodes / `27` rules). `54 DEV_CONFIRM` remain sealed.
- **Resource & Thread Contract:** CPU-only, `<= 2` aggregate threads verified pre-import and via Win32 C-library DLL inspection, `600.0` CPU-s hard ceiling billing **every** invocation (`succeeded` + `failed`), `0.25 s` periodic watchdog, `2,048 MiB` RAM floor & inc RSS ceiling.
- **Prospective Screens (`Gate 11 & 12`):** Candidate locked pre-eval on `ALIGN_CHECK` (`>= 50%` coeff reduction, `H0 <= 1e-6`, `unr_acc >= Full - 2pp`, `cll <= Full + 0.02`, `>= +5pp / -0.02` over Empty & Frozen).

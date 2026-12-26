# HABITAT CONTRACT (`REC-10`, `REC-12`)

- **Historical correspondence fixtures:** `H0_ECHO` through `H7_SEASONS` and revealed `H8_EXILE_HIST` preserved verbatim for `R0→R1→N1` comparison.
- **Exogenous RNG isolation:** 5 independent SplitMix64 streams (`rng_in`, `rng_trans`, `rng_noise_a`, `rng_noise_b`, `rng_aux`) guarantee policy decisions never alter the exogenous environment stream.
- **Randomized transition generator families (`E0..E7`):**
  - `E0_FIXED_PER`: fixed non-power-of-two period `257`.
  - `E1_RAND_PHASE`: period `257` with randomized initial phase.
  - `E2_RAND_DWELL`: independent uniform integer dwell `[128..511]`.
  - `E3_GEOMETRIC`: memoryless hazard `p = 1/256` per tick.
  - `E4_CLUSTERED`: quiet spells (`448..703`) alternating with rapid bursts (`48..111`).
  - `E5_SLOW_DRIFT`: period drifting smoothly from `512` down to `128`.
  - `E6_ABRUPT`: abrupt midpoint shift from `512` to `96`.
  - `E7_STATIONARY`: zero true transitions.
- **Developmental twin habitats:** `D0_STILLWATER`, `D1_TEMPEST` (`period=192`), `D2_DESERT` (pure coin-flip VOID), `D3_DECEIVER` (short misleading 32-tick bursts), `D_DISC_REL_SHUFFLE` (`REL_B` stable 50%, `REL_COOP` oscillating 100%/50% every 128 ticks).
- **Fresh sealed transfer family (`H8R_EXILE_RECON`):** distinct laws (`X OR Y`, silent `COOP` XOR bloom, `Y` with burst noise, `XNOR`, nonharmonic `223/307` toggle) and isolated seed `0x88AA_0001`, gated behind `--with-h8r` after `CANDIDATE-FREEZE.json` + `HOLDOUT-CUSTODY-RECEIPT.json`.

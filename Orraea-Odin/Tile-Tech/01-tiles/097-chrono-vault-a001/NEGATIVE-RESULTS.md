# `CHRONO-VAULT-A001` — Negative Results, Limits & Honest Boundaries

1. **Tier-1 reverse-time checks are blind to forged legal codeword swaps (`0/64` across all 25 `PALINDROMIA` configs):**
   - Vault+mass checking catches random accidents (`64/64` for `>= 2` flips across all rules), never a valid replacement origin. Cryptographic authentication (`SHA-256`, **`32/32` caught** in `IRON-CLAD VAULT`) or algebraic subcode checks (`KERDOCK_20` / `AEGIS_SEAL_96B`) are mandatory against an adversary.
2. **`ANAMNESIS-KODI` `5`-qubit perfect code double-fault ceiling:**
   - Repairs `15/15` single-qubit `X/Y/Z` faults, **yet `90/90` double-qubit faults alias to a single-fault syndrome and apply the wrong logical correction** (`0/90` exact).
3. **`ANAMNESIS-KODI` `dyn_codebook` `steps=2` miscorrection (`past_mc = 1`):**
   - At `steps = 2` (`d_min = 1`, `radius = 0`), diffusion has not yet separated codewords; `past_mc = 1` at `radius + 2` flips. By `steps = 8..32`, `d_min` stabilizes at `14–16` (`radius = 6–7`) with `0` miscorrections inside radius.
4. **`ENTROPIA` `DFS` is strictly collective-noise only:**
   - Preserves `8/8` octants under collective dephasing, **`0/8`** under independent per-qubit dephasing or unencoded states.
5. **`TUBULINA-V2` `2 B/tick` log boundaries:**
   - Repairs `64/64` unknown-time flips up to `16` (1 per tick max), honestly refuses `64/64` same-tick double flips, and caught `32/32` tampered log entries — yet note the log itself has no cryptographic key/MAC against forged `(state, note)` pairs.
6. **GPU speedup caveat:**
   - CPU baseline in `cv_gpu.odin` is single-threaded `heph.ref_pal_step` scaled from `4,096` sampled states (`×256`) to `1,048,576`, so the **`85.6–96.9×`** ratio at `H = 64` compares 1T CPU against RTX 3080 Vulkan (not multi-threaded SIMD CPU).
7. **Novelty:** `unassessed` (no literature-wide novelty claim).

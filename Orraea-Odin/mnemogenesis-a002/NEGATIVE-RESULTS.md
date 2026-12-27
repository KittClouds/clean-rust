# `MNEMOGENESIS-A002` · Negative Results & Honest Boundaries

Standing: `proposed` · Qualification: **`HOLD`** · Review: `ai_only_self_audit`.

1. **Confirmed Two Real Defects in Frozen `mnemogenesis-a001` (Never Swept Under the Rug):**
   - `I1` empirically confirmed that frozen `a001` silently corrupted both `f1(x) = 2x+3` and `f2(x) = 4x+3` into `2x+0` and `4x+0` when generalizing `G(x;a) -> G'(x;a,b)` without coordinate migration (`a001_repro_f1_ok = false, a001_repro_f2_ok = false`).
   - `I2` empirically confirmed that frozen `a001`'s `mn_seal_cbwa_crystal` caught **`0 / 3`** body tampers (AST opcode flip, ticket param flip, juvenile AST flip).
   - Both defects are repaired and verified in `a002` (`I1` atomic $\phi$-migration + Lean S02 proofs; `I2` `6/6` full-payload CBWA SHA-256).
2. **Information-Theoretic Probe Floor vs. Original 75% Stretch Goal (`I3`):**
   - Even with EROTESIS (`O4_Erotesis_Apprentice`), total probes across the 24-world Forgotten Teacher Crucible dropped from `288 → 163` (`-43.4%`), NOT `75%`.
   - *Why (honest bound):* `12` of the `24` adult worlds (`6` XOR-Shift + `6` Composed) carry an arbitrary 6-bit mask $k \in \{0..63\}$. Extracting 6 independent bit polarities from black-box queries requires $\ge 7$ basis probes (`0, 1, 2, 4, 8, 16, 32`) + 1 falsifier (`8` probes × `12` = `96` probes alone!), plus `4` probes × `6` Affine (`24`) + `43` OOF Shock probes = `163`. Reaching `-75%` requires either larger raw search baselines or lower-dimensional parameter families.
3. **Non-Quiet-Host Wall-Clock Timings (`I3`):**
   - Observed `~55×` wall-clock ratio (`~3.3–3.7 ms` for `O4_Erotesis` vs `~195–200 ms` for `O0_Virgin`) is reported strictly as informational; host utilization was not quiet-host qualified.
4. **M4 Precursor Scope (`I5`):**
   - `I5` removes the hardcoded `if aff && xor` branch via exhaustive involution + closure screening over ordered generator pairs, and verifies composition evaluation via the discovered pair, but still uses a finite bit-peel parameter extractor rather than synthesizing arbitrary general-purpose solvers from scratch (true M4 Inventor remains an open frontier for Chapter III).
5. **Lifecycle Break-Even Simulation (`I4`):**
   - `I4`'s productive trajectory evaluates the exact break-even arithmetic model (`-140` upfront consolidation/verify vs `+432`/world net gain), while the dead-end trajectory runs live `Mn_Organism` ticket materialization & eviction (`2/2` preserved). Unifying `I1`, `I2`, `I3`, `I4`, and `I5` into one frozen Chapter I v0.2 ABI awaits Owner review.

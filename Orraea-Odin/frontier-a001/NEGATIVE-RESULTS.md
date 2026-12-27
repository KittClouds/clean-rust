# FRONTIER-A001 · Negative Results & Honest Boundaries

All standing `proposed` · Qualification **`HOLD`** · Review: `ai_only_self_audit`.

1. **F1 · Unsupervised Noise & Acyclic/Symmetric Controls Fail Completely (`0/1,000`):**
   - `F1_A1_UNSUPERVISED_NOISE` (unstructured random flashes + local Physis plasticity, zero delayed reward) never discovers a closed cycle (`hot = 0`, `0/1,000`).
   - `F1_A3_OPZO_DAG_LOCKED` proves that even with the exact same delayed scalar reward and OPZO optimizer, locking back-edges yields `0/1,000` — cycle closure is strictly necessary.
   - `F1_A4_SYMMETRIC_CTL` confirms permutation-symmetric moves cannot spontaneously break symmetry (`0/1,000`).
   - *Scope caveat:* `F1_A2`'s delayed scalar reward is computed over all 4 static flash trajectories at `gap = 12` (a black-box episodic scalar reward, not a purely local per-edge synapse rule); purely local neuromodulated cycle invention without global episodic evaluation remains open.
2. **F2 · Rigid-Threshold 2-In Ceiling (`12/16`), 3-Input Parity Ceiling (`7/8`), and Unsolved Multi-Function Targets (`MUX1..MUX3`):**
   - Under rigid 1-bit bias rail (`tau = 1/0` at `A = 64`, forcing `z(11) <= 0` for XOR), OPZO solves `12/16` in `3,200` evals (beating matched random `10/16`) while missing rigid `XOR`/`XNOR`; at the natural threshold (`A = 32, tau = 7`), OPZO solves `XOR` in `2,382` evals (`RAND` fails in `3,200`).
   - On 3-input `3-PARITY (0x96)` on a 9-node 12-edge sheet, both OPZO and Random plateau at **`7/8`** in `6,000` evals (no `8/8` witness found yet on a 3×3 sheet).
   - While `MUX0` (`XOR@32 + AND@128`, 4× proportional) solved cleanly (`2,945` evals, `rank_inverted = true`), `MUX1` (`XOR@32 + OR@64`), `MUX2` (`XOR@64 + XNOR@32`), and `MUX3` (triple `XOR@32 + OR@64 + AND@128`) remained **unsolved** within `6,400` evals (each landing 1–2 integer units from exact separation).
3. **F3 · Classical Stealth Wins in Noiseless Hard-Threshold Gels; Semi-Transparent Surge & Phase Jitter Degrade Zeno:**
   - **`P1a_STEALTH_CLEAN` (`F1 = 1,000, scar = 0, drift = 0`):** When a living gel has a hard deterministic write threshold (`theta_write = 64`) AND readout noise is negligible (`±1`), sub-threshold classical probing achieves zero scar without needing Zeno interferometry. Elitzur Zeno's real domain of superiority is when readout noise swamps sub-threshold probes (`P1b_STEALTH_NOISY` collapses to `F1 = 579` / `522`) or in zero-threshold hair-trigger media.
   - **Semi-Transparent Absorption Surge:** Moving from `RESONANT_BINARY` to `CONTINUOUS_SEMITRANS` degrades `P4_ZENO_N64` from `F1 = 1,000, scar = 0, drift = 0` to **`F1 = 909, scar = 125, drift = 489,982 ppm`** (backed by exact `5.06×` surge in analytical single-shot absorption from `3.78%` at `100%` opacity to `19.12%` at `50%` opacity).
   - **Phase Decoherence Boundary (`P5_ZENO_N64_JITTER6`):** `5.72°` per-cycle cavity phase jitter degrades `P4_ZENO_N64` from `F1 = 1,000 → 819` (`RESONANT_BINARY`) and `909 → 786` (`CONTINUOUS_SEMITRANS`).
   - **Zero-hit Finite-Sample Note:** `P4_ZENO_N64`'s `scar = 0` in `RESONANT_BINARY` reflects `0` absorbed events out of `60` hot seam probes on this seed (`p_boom = 3.7824%`, expected `~2.27` hits), NOT zero analytical absorption probability.

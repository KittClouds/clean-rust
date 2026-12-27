# TEN-TILE-DRIVE-A001 · Negative Results & Discovered Seams

All standing `proposed` · Qualification **`HOLD`** · Review: `ai_only_self_audit`.

1. **Repo-Level Odin Link Seam (`wave2_bedrock` Duplicate Package Collision):**
   - `glasswing-tempest-a002/src` and `phantomwing/src` import top-level `cbwa-v2/src` (`package cbwa_v2`) and `mnemosyne-bc01/src`, whereas `eye_10_quantum_mind` and `orraea-eyes/quantum_mind_ocellus` import vendored copies inside `orraea-eyes/wave2_bedrock/` declaring identical Odin package names (`cbwa_v2`, `mnemosyne_bc01`, `dragonfly_spanner`, `kitsune_trace`).
   - Odin strictly forbids two directories declaring the same package name in one link unit. Therefore, **Glasswing/Phantomwing and Wave-2 Eye tiles currently CANNOT be linked into a single Odin executable** without deduplicating or renaming `orraea-eyes/wave2_bedrock/` (or splitting across an IPC/process boundary as done here).
2. **Phase-Jitter Boundary in `Symphonia × Blastema-A002` (`885 pm` vs. `932 pm`):**
   - Feeding Blastema's own noisy answer-transition pulses (`ay != prev_ans`) directly into Symphonia's phase-cell entrainment only locked `P = 16` on `3/8` lives (`885 pm`), losing by **`-4.7 pp`** to Blastema's native `.MOVED` rate integrator (`932 pm`).
   - *Cause:* Under `20%` `SIGNS` noise, Blastema's response to a key change carries a 1–3 tick variable reaction lag, which smears periodic phase cells. Rate integrators beat rigid phase lockers when the observable event stream has multi-tick reaction-lag jitter. (Symphonia still cleanly held **`0/8` false locks** on aperiodic streams.)
3. **Yggdrasil AEGIS 5-Flip Beyond-Guarantee Stress (`0/64` recovered, `22/64` flagged):**
   - On 5 simultaneous bit-flips inside the 16-bit `RM(1,4)` root block (strictly beyond its guaranteed 3-bit repair radius), recovery drops to `0/64` and `42/64` 5-bit patterns alias onto weight-3 cosets without setting `FLAG_BEYOND_GUARANTEE` (exact expected behavior of a distance-8 Reed–Muller code, where weight-5 errors sit at distance 3 from a rival codeword).
4. **Mimesis Scope on Glasswing-V3:**
   - `Mimesis → Glasswing-V3` reverse-engineered a **frozen 6-input, 2-output slice** of Glasswing-V3's converged `bank_n = 12` circuit (`sure = 2/2, mistakes = 0, 2,864` pokes), not the full 24-bit input space (`2^24` exceeds `Mimesis`'s `TRY_ALL = 14` exhaustive wire cap).

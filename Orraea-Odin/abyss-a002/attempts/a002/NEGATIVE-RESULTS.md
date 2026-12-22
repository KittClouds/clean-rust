# `ABYSS-a002` — Negative Results, Ceilings & Refuted Approaches

Every ceiling, failure, `MIXED`/`SANK` verdict, and honest limitation is preserved verbatim below (`proposed` / `HOLD`, `ai_only_self_audit`):

1. **Triple-Substitution Ceiling on `d_min = 4` Codes (`AB2-02`):** Hollow Crown codes are NOT universally immune. At `r = 1` decoding:
   - `Paley-5` (`177/243` hollow): `360/480` (`75.0%`) 3-error caught, **`120/480` (`25.0%`) silently misidentified**.
   - `Linear [6,2,4]_3` (`612/729` hollow): `1,296/1,440` (`90.0%`) 3-error caught, **`144/1,440` (`10.0%`) silently misidentified**.
   - `Luz [4,2,3]_3` (`0/81` hollow): **`216/216` (`100%`) 2-err** and **`288/288` (`100%`) 3-err** silently misidentified.
   - `Vacated [4,2,3]_3` (`9/81` hollow): **`168/192` (`87.5%`) 2-err** and **`224/256` (`87.5%`) 3-err** silently misidentified.
2. **Emergent Arena `EM1` Refuted (`SANK`, `AB2-Bet-09 = FALSIFIED`):** Conditional `5th`-round confirmation on `syndrome != 0` using fast `[4,2,3]_3` fails silently on **`216/216` (`100%`) double-substitution errors**, because 2-error collisions land on valid wrong codewords (`syndrome == 0`). Unconditional `Paley-5` catches `240/240` (`0` silent wrong).
3. **Model B Uniform-`+1` Silent Swap (`AB2-01`, `H06`):** Uniform `+1` subset shifting returned `delta == 0` (`True`, false pass) on **`3/3` swapped-pair configurations** (including `(3 <-> 11)` on `N = 16`).
4. **Model B Fault-Isolation Loss on Small Layers (`AB2-01`, `H02`):** Signed group bisection on `N = 16, k = 2` swapped wires took **`26` forward passes and `130` `W_touch`**, losing to `16` naive single-wire checks (`16` fwd, `16` `W_touch`). Crossover for `k = 1` swap occurs at `N = 64` (`47 < 64`), not `N = 16`.
5. **Short-Horizon Brownian False Positive (`H04 = MIXED`):** On a 3-step horizon across `4` seeds, `1/4` random Brownian walks happened to move monotonically closer to the target (`conv = 4/4`, `plateau = 0/4`, `forget = 0/4`, `brown = 1/4`). Short trajectories require longer windows or structural curvature invariants to rule out chance drift.
6. **Unweighted vs. Cost-Aware Synthesis Tie (`H05`):** Under a `5×` lane penalty on unit `13`, both unweighted and cost-aware `d = 4, r = 5` solutions landed at cost `28` — cost-aware search did not beat unweighted on this specific 3-unit cliff instance (preserving the honest tie).
7. **Failed Foreign-Anatomy Transports (`AB2-06`, `AB2-Bet-06 = BOUNDED_MIXED`):**
   - `ReLU_FFN_Bias`: `S` and `Shear` fail transport.
   - `SiLU_FFN_Bias` & `SwiGLU_Gated_FFN`: `D+`, `S`, and `Shear` ALL fail transport (`P` only survives).
   - `INT8_Quant_Permuted`: `D+` and `Shear` fail quantization rounding/clipping (`P` and `S` survive).
8. **Missing Historical Binary Checkpoints (`AB2-00`, `AB2-Bet-00 = BOUNDED_MIXED`):** `FF-UB`, `GREENFIELD`, and `TP_BINDING` binary checkpoints were **not found** in scanned non-blocked roots (docs only for `FF-UB`/`GREENFIELD`). Real `LFM3` (`24` files) and `R-GCN` (`1` file) weights were found on disk, yet `AB2-05`/`AB2-06` used clearly labeled synthetic substitutes rather than loading `.pt` / `3.46 GB` `.safetensors`.
9. **Bring-Up Bugs Caught & Fixed:**
   - First compile caught Odin keyword `foreign` and `in` identifiers plus `#align(64)` padding inside `Inheritance_Capsule_128` (reordered fields for exact `128 B`).
   - First run inspection caught `%!(MISSING CLOSE BRACE)` in `ABYSS-A002-HILLCLIMB-LOG.json` (fixed `fmt.sbprintf` `{` emission) and `Cold-H` digest mismatch (`ecf315e5…` vs `1f4dd287…` because `flags`/`lineage_tag` weren't serialized into `hdr` — fixed by expanding `hdr` from `16` to `32` B).
10. **Scope Boundary (`AB2-Bet-10 = BOUNDED_MIXED`):** Multi-billion real checkpoint parsing (`.safetensors` / `.gguf` / `.pt`) and `Age II · FIRMAMENT` remain deferred.

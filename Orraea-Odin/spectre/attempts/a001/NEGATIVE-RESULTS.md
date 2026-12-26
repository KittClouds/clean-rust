# SPECTRE · `spectre-a001` & `Spectre-Ω v2` Negative Results & Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

Every adverse finding, banned control, and scaling limitation is preserved here verbatim.

1. **Cheap-oracle wall-clock CPU loss (`SP-A001-TIMING-SIDECAR.json`):**
   - For `n=4` with a cheap oracle (`0` extra oracle iterations), classical scan finished below `1 ns` timer quantization (`n4_classical_cheap_oracle_ns = 0`) vs `n4_spectre_grover_3it_ns = 662 ns`. Exact software simulation carries full amplitude-vector overhead and does **not** beat classical search on cheap oracles.
   - Only at `1,000` inner iterations per oracle call did query reduction (`3` vs classical scan) flip wall clock: `6,019 ns` (`SPECTRE`) vs `21,607 ns` (classical, `3.59×`).

2. **Charter `n=4` Grover `it4` discrepancy (`61009/1048576` flagged `?` -> true exact `609961/1048576`):**
   - Independent Python `fractions.Fraction` oracle and Odin `spectre-a001` both agree exactly on `781^2 / 2^20 = 609,961 / 1,048,576` (`58.1704%`). The speculative `61009/1048576` (`~5.82%`) figure in the draft charter was off by a factor of `10` (dropped digit `9`).

3. **`M_2` `all_max_d` stays `4` (not `3`) when `src0_max_d` drops `5 -> 3`:**
   - First `sp_test.odin` assertion failed because reporting `src0` alone hides worst-case diameter `4` across other pairs in `M_2` (`24` states, `1312 -> 1169`). Lock #1 dual reporting is mandatory.

4. **Macro Forge saturation halt on `M_3` R3 (`SP-A001-FORGE.csv`):**
   - Round 3 (`gl=4`) reduced `all_pairs` by `9,665` (`171,072 -> 161,407`), yielding `9,665 × 20 = 193,300 <= 4 × 240^2 = 230,400` (`roi_q12 = 171`, `< 205`). Admitting R3 would violate carry-rent `c_gate = 1/20`; halted honestly (`admitted=false`).

5. **Banned Negative Control #1 — `naive_shift` breaks norm conservation:**
   - Rounding `[-2]*7, [22]` (`p2=9`, target `p2=5`, `expected_norm = 32`) half-away-from-zero by `4` yields `[-1]*7, [6]`, `norm_sq = 43` vs `32` (`+34.38%`), `fake_target_num = 36`, `norm_ok = false`.

6. **Banned Negative Control #2 — `stoch_round` inflates expected norm:**
   - Exact analytical expectation on `n=4` Grover `it3` (`15 × (-13), 251`, `norm_sq = 65,536`) quantized to `step = 16` gives `E[q²] = 66,176` (`+97 bp` integer-floored, `+0.9766%` in a single step; compounds across iterations).

7. **Power-of-2 stride aliasing under-dephases (`SP-A001-DEPHASE.csv`):**
   - `pow2_alias` (`64, 128, 64, 128`) at `gamma_q8 = 64` retains `65.3702%` target probability at `it3` vs `36.9136%` for `prime` strides (`37, 73, 19, 101`) — a `+28.46 pp` aliasing artifact. At `gamma_q8 = 128`: `34.3521%` vs `30.3186%` (`+4.03 pp`).

8. **`V2-II` uncompensated carry-overflow phase scrambling (`SP-V2-RECEIPT.json`):**
   - With constant-stride `carry[0] += gamma_q8` (`gamma_q8 ∈ {32, 128}`), `V_Bell^dag` phase parity drops from `1,024/1,024` (`100%` at `gamma_q8 = 0`) to `512/1,024` (`50.00%` — chance level) because deterministic `Z_0` carry-overflow kicks toggle relative phase without compensation, even though `norm_viols = 0` strictly holds.

9. **`V2-I` 3-shot unique-ID ceiling remains low (`29/512`):**
   - Minimax active basis selection cleanly beats `Z_only` (`0/512`) and `random_basis` (`9/512`) and cuts mean survivors (`6.87 -> 4.38 -> 3.12`), yet `3` fresh-copy shots uniquely identify only `5.66%` of the `16` overlapping `n=2` Real-Clifford states (states sharing measurement support across all 5 candidate bases need more shots or adaptive entangled joint probes).

10. **`V2-III` `O(2^n)` exponential CPU wall & timing jitter:**
    - Butterfly time scales ~`4×` per `+2` qubits (`n=8`: `201/217 ns` → `n=16`: `32,870/53,416 ns`). Note the benchmark allocates `[]i32` (`2 × bytes_i16`), reaching `64 KiB` at `n=14` and `256 KiB` at `n=16`. Wall-clock `run1` vs `run2` differed by up to `1.74×` (`n=12`: `2,165 ns` vs `3,778 ns`), justifying strict separation of timing sidecars from deterministic receipts.

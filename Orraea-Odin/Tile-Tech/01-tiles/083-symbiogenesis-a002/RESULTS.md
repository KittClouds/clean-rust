# `SYMBIOGENESIS-a002` — Scientific Synthesis (Exact Cellular Math Upgrade)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-a002` · `a002`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Predecessors Verified Untouched:** `cap-frozen` (`080`), `synaptogenesis-frozen` (`081`), `symbiogenesis-a001` (`082`).
- **Three Mathematical Upgrades (zero floats, zero gradients, zero Transformers, zero hardcoded algorithms):**
  1. **Exact Histogram-LUT4 Projection:** `lut0*[k] = (vote1[k] >= vote0[k])` from strictly observed training episodes (collapses `2^16` truth-table search into 1 exact pass).
  2. **Alternating Boolean EM:** Periodic readout `lut0*` re-projection after mutations to hidden lane `lut1` prevents rejecting valid hidden-state updates.
  3. **Cayley Local Port Labeling:** Generator-oriented `port_l = -1 mod N`, `port_r = +1 mod N`, `port_2 = -s`, `port_3 = +s` fixes `a001`'s wrap-around flip on nodes `0` and `N-1`.
- **Verification:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test src` **`4/4` (`59.1069ms`, zero-shot `N=8 → N=64` `100.00%` exact!)** · `run1 == run2` SHA-256 `dd2ca4d8a333532ac0e20d688166643b64162af35574426119cbfa5dfd90f9c2` (`FINAL_RECEIPT_ROOT=0x4e5cfab5440df94f`, `20.97 s`) · **`S2_ORACLE_OK=True`** (`12/12` checks).

## 1. Full Prediction Scorecard (`a001` → `a002`)

| ID | Prediction | `a001` | **`a002` Verdict** | Headline Proof |
| --- | --- | --- | --- | --- |
| **P1** | Comm helps cross-cell, not scalar parity | SUPPORTED | **SUPPORTED (SCOPED)** | `H0_PARITY`: `INDEPENDENT` hits `100.00%` (`0` msgB). `H5_COMP_BOOLEAN`: `RING` shared **`100.00% / 100.00%`** vs `INDEPENDENT` `62.79% / 1.56%` (**`+37.21 pp` bit / `+98.44 pp` exact!**). |
| **P2** | Geometry matches dependency structure | SUPPORTED | **SUPPORTED (SCOPED)** | Cayley `RING` solves `H5_COMP_BOOLEAN` at **`100.00%` exact at `N = 8, 16, 32, 64`** (`8 B` law!) and zero-shot transfers `N=8 → N=64` identically. |
| **P3** | Shared shrinks law bytes; constrains specialization | *PARTIAL* | **SUPPORTED (SCOPED)** | **Homogeneous `H5`:** `SHARED` (`8 B`) **`100.00% / 100.00%`** vs `DIFF` (`64 B`) `85.35% / 31.25%`. **Heterogeneous `H7_ROLE_PIPELINE` (`XOR → COPY → INVERT`):** `DIFF` (`64 B`) **`94.41% / 75.00%`** vs `SHARED` (`8 B`) `67.01% / 0.00%` (**`+27.40 pp` bit / `+75.00 pp` exact!**). **`H1_DELAYED_PARITY`:** `DIFF` `25.00%` exact vs `SHARED` `0.00%`. |
| **P4** | Unconstrained adaptive hurts; error-gated pruning wins | SUPPORTED | **SUPPORTED (SCOPED)** | `a001` random `ADAPTIVE_G` lost `-0.88..-3.13 pp` (+44..74% `MsgB`). `a002` **`ADAPTIVE_PRUNE_G`** on `EXPANDER` `H5` **halved edges and `MsgB` exactly** (`16→8` @ `N=8`, `64→32` @ `N=32`, `128→64` @ `N=64`, **`-50.0%` `MsgB`**) at **`100.00%` exact**! |
| **P5** | Recurrence alone ≠ continual learning | SUPPORTED | **SUPPORTED (SCOPED)** | `H6_CHANGING_RULE`: `MONOLITHIC` `P1=100% → P2=100%`, **`Ret_A = 0.00%`**; `COMM_FIXED_SHARED` `P1=95.88% → P2=92.25%`, **`Ret_A = 7.75%`**. |
| **P6** | Exact << bit on approximate laws; collapses on exact | SUPPORTED | **SUPPORTED (SCOPED)** | `H5` `RING` `SHARED`: `100.00% / 100.00%` (`0.00 pp` gap) vs `DIFF`: `85.35% / 31.25%` (`54.10 pp` gap) vs `SHUFFLED`: `66.65% / 5.08%` (`61.57 pp` gap). |
| **P7** | Early stopping saves passes/msgs | SUPPORTED | **PARTIAL** *(honest note)* | On `H4` (`EXPANDER`), `EARLY_STOP` cut passes `3,840→3,722` & `MsgB` `30,720→29,776` (`-3.1%`), **but** running `EARLY_STOP` inside training slightly shifted the evolved law (`59.42% → 56.30%`). Frozen-eval-only `EARLY_STOP` in `a001` remained lossless (`-6.1%`). |
| **P8** | Shuffled/delayed comm degrades routing tasks | *INCONCLUSIVE* | **SUPPORTED (SCOPED)** | **`H5` `RING`:** `COMM_SHARED` **`100.00% / 100.00%`** vs **`SHUFFLED_COMM` `66.65% / 5.08%` (`-33.35 pp` bit, `-94.92 pp` exact!)** vs **`DELAYED_COMM` `62.89% / 1.56%` (`-37.11 pp` bit, `-98.44 pp` exact!)**. **`H7` `RING`:** `COMM_DIFF` **`94.41% / 75.00%`** vs `SHUFFLED` `80.85% / 0.00%` vs `DELAYED` `68.16% / 0.00%`. |
| **P9** | **`ASYNC` sweep-order confound test** | *OPEN* | **ORDER-INVARIANT GAIN** | `H4` `GRID` `N=8` (identical `MsgB=23,040`, `Ops=491,520`): `SYNC` `57.52% / 2.73%` vs **`ASYNC_FWD` `85.45% / 23.44%`**, **`ASYNC_REV` `84.81% / 22.27%`**, **`ASYNC_SHUF` `85.21% / 23.83%`** (**`+27.3..27.9 pp` bit, `8.2×–8.7×` exact across ALL orders!**). |
| **P10** | **`H2_BINARY_ADD` lagger lift** | *52.9% / 0.39%* | **MAJOR LIFT** | `MONOLITHIC`: `79.51%/35.16% →` **`95.52% / 79.30%`** (`len 20`: **`89.75% / 62.89%`**). `COMM_SHARED` (`8 B`): `52.94%/0.39% →` **`83.44% / 36.72%`** (**`94×` exact!**; `len 20`: `69.35% / 25.00%`). `INDEPENDENT`: `57.51%/1.56% →` **`77.16% / 15.23%`** (`9.8×` exact). |

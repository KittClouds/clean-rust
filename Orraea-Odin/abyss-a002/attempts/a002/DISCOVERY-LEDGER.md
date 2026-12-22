# `ABYSS-a002` — Discovery Ledger (`Amendment A01 · The Freedom to Discover`)

*Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`*

## 1. Retained Scientific & Methodological Findings

1. **Silent-Swap Cancellation in Model B (`H06`, `AB2-01`):** Applying a uniform `+1` shift across a subset containing a swapped pair `(a <-> b)` cancels identically (`delta == 0` -> silent false pass on `3/3` hidden-cancellation pairs). Signed binary-bit masks (`±1` across `ceil(log2 N)` rounds) break every swap cycle and catch `3/3` (`4 / 6 / 8` forward passes for `N = 16 / 64 / 256`).
2. **Measured Model B Fault-Isolation Crossover (`H02`):** No hard-coded threshold. Signed bisection for `k = 1` swap loses to naive single-wire verification at `N = 16` (`26 > 16` forward passes, `130 > 16` `W_touch`), then **crosses over cleanly at `N = 64`** (`47 < 64`) and **`N = 256`** (`72 < 256`).
3. **Hybrid Erasure + Substitution Contract (`H01`, `AB2-02`):** Under `1` known erasure (BF16 cliff clip) plus `1` unknown substitution, punctured radius-1 decoding produces **`0` silent misidentifications** on both `Paley-5` (`240/240` exact) and `Linear [6,2,4]_3` (`540/540` exact), matching their `100%` 2-substitution refusal and `3`-erasure recovery while preserving honest `3`-substitution silent ceilings (`120/480` and `144/1,440`).
4. **Constrained-Manifold Waking Witness Solver (`H03`, `AB2-04`):** When unconstrained `x* = [+1]^10` violates the balanced-sign manifold (`sum(x) = 0`), computing the exact constrained supremum certifies unit `15` **inactive on that manifold** (`-7,400 <= 0`, not globally dead), while **waking** an unbalanced mixed-weight neuron by flipping its smallest-`|w|` bit to restore `sum(x) = 0`. Both L1-budget (`K = 4`) and L2-ball (`R = 2`) constraints also certify unit `15` inactive.
5. **Alphabet Metamorphosis Round Compression (`H07`):** Exact minimum rounds for `M = 3` active codewords + zero at `d_min = 4`: binary `{0,1}` = `6`, ternary `{-1,0,+1}` = `5`, mixed cliff-constrained `{0,+1} × {-1,0} × {-1,0,+1}` = `5`, quinary `{-2..+2}` = `4`.
6. **Inheritance Break-Even Horizon (`H09`, `AB2-07`):** `4_Question_Seeds` (`120` acq, `16 B`) wins short horizons `T = 1..13` (`3,224` at `T = 16`); `2_Executable_Instrument` (`540` acq, `64 B`) wins `T >= 14` (`3,132` at `T = 16` vs `7,808` Virgin).
7. **Authentic Disk Archaeology (`AB2-00`):** Found `526` repo checkpoints (`24` `LFM3` files incl. `ff-lfm3-00/model/model.safetensors`, `1` `R-GCN` `model.pt`) and `127` external weight files (incl. `LFM2.5-1.2B-Base`, `K2-Horizon-1B-BF16.gguf`), while truthfully recording `FF-UB`, `GREENFIELD`, and `TP_BINDING` binary checkpoints as `unavailable`.

## 2. Refuted Hypothesis (`EM1` — Emergent Arena)

- **Hypothesis (`HC-EM-Adaptive-Confirm-Crown`):** Run fast `4`-round `[4,2,3]_3`, triggering an extra `5th` parity confirmation round *only* when syndrome != 0.
- **Outcome (`SANK`, `AB2-Bet-09 = FALSIFIED`):** Double substitutions on `[4,2,3]_3` land directly on **valid wrong codewords** (`syndrome == 0`), so conditional confirmation never fires -> **`216/216` (`100%`) silent wrong**, versus `0/240` for unconditional `5`-round `Paley-5`. **Decision: reject.**

## 3. Proposed Next Investigations (Unresolved)

1. **Real Checkpoint Loader (`ABYSS-a003`):** Zero-float streaming parser for `ff-lfm3-06/07` `.pt` weights and `K2-Horizon-1B-BF16.gguf` (`D:/phoenix-models/`) to replace `AB2-05`/`AB2-06`'s synthetic substitutes on authentic multi-layer weights.
2. **Multi-Swap Model B Scaling:** Measure `k = 4, 8` clustered swaps on `N = 64, 256, 1024` layers with non-power-of-two widths and adaptive Hadamard-like group schedules.
3. **Polytope Waking-Input Solver:** Extend `AB2-04` beyond balanced-sign / L1 / L2 balls to coupled multi-layer activation cones (linear inequalities across layer `l-1`).
4. **Adaptive `d_min >= 5` Codes:** Test `[8,2,5]_3` or `quinary`-augmented codes when triple-substitution bursts occur with unknown positions.
5. **Age II · `FIRMAMENT` (`THIST` Transfer via the Four Daughters):** Deferred pending separate `OWNER GO`.

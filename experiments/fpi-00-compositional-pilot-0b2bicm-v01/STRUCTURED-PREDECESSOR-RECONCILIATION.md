# FPI-00 Stage 0B.2B-I-CM — Structured Predecessor Technical Reconciliation (`Gate 00`)

Append-only technical reconciliations verified directly from saved artifacts (`gate00_08_receipt.json`, `div_world_bundle.pkl`, `run_0b2bis_gate00_04.py`, `run_0b2bis_gate05_08.py`) with zero historical reruns.

## 1. Governing Stage `0B.2B-I-S` Artifact Verification & Firewall

- Verified SHA-256 digests for all `14` governing `0B.2B-I-S` deliverable files (`STRUCTURED-ACQUISITION-DISPOSITION.json`, `SCIENTIST-HANDOFF.md`, `PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md`, and companions).
- Verified `54` `DEV_CONFIRM_0B2B` rules remain strictly unmaterialized (`confirm_rules_unmaterialized: 54`).

## 2. Reference Population Reconciliation (`B3`: `0.534722` vs `0.539815`)

Reproduced the Stage `0B.2B-I-S` Gate 02 vs Gate 08 rank-4 (`CANONICAL_5[:4]`) discrepancy across `135` `DEV_TRAIN` rules (`2,160` union-disjoint queries per seed):

- **Seed / Sample Differences (`ident_frac` + deterministic tie-break `argmax([1/3,1/3,1/3]) == 0`):**
  - `Gate08_seed20261280`: `639 / 2,160` (`0.295833`) queries are algebraically identifiable; on the `1,521` unresolved queries (`probs = [1/3, 1/3, 1/3]`), `argmax` breaks ties to class `0` (`527 / 1,521 = 0.346483`), yielding exact overall **`(639 + 527) / 2160 = 0.539815`**.
  - `Gate02` (`run_0b2bis_gate00_04.py`): used a separate RNG draw `20261220` (`ident_frac = 0.281944` with matched tie-break `0` hits totaling `0.534722`; reproducing standalone `20261220` without `order_witness` RNG advances gives `0.275926` ident, `0.512037`).
- **Isolation of Known-Coefficient Execution Controls:** Stage `0B.2B-I-S` Gate 08 comparators `7–9` (`Direct_GF3_Dot_KnownOmega`, `Modular_Char_Complex128`, `Modular_Char_Real2D`) achieved `1.0000` on `B3_r4` strictly because they take oracle `(w, b)` rather than public support; they are standalone execution controls, not public-information solvers.

## 3. Constructive Reachability Clarifications (`R3`, `char2d`, Repeated Writes)

- **`R3` Handling on `B1` (`8` support observations):** `run_0b2bis_gate05_08.py` line 367 explicitly iterated over `s_xy[:5]` (the `5` canonical inputs), omitting redundant observations `s_xy[5:8]` so `P_5` stored exact once-written orthogonal slots without non-orthogonal cross-talk or overwriting.
- **`char2d` Angular Warp vs Exact Separability Under `2*tanh(...)`:** Evaluating `atan2` on $2\tanh(1.0 \cdot \text{root}_{2\text{D}}(y))$ vs exact $\frac{2\pi y}{3}$ (`0°, +120°, -120°`):
  - `y = 0`: `0.0° -> 0.0°` (`0.0°` warp), dot margins `[+1.52319, -0.76159, -0.76159]`.
  - `y = 1`: `120.0° -> 123.456°` (`+3.456°` nonlinear warp), dot margins `[-0.92423, +1.67343, -0.74919]`.
  - `y = 2`: `-120.0° -> -123.456°` (`-3.456°` nonlinear warp), dot margins `[-0.92423, -0.74919, +1.67343]`.
  Linear cosine separability (`argmax_root == y`) stays exact, while exact `120°` rotation symmetry is mildly warped by coordinate-wise `tanh` saturation.
- **Repeated-Address Norm Difference (`0.68459`):** Measures $\|\,P_6 e_0 - \text{naive\_once\_written}\,\|_2$ after rewriting column `e_0` (`y_6 != y_0`); the exact contraction recurrence $((1-\beta_0)(1-\lambda_P) P_5 e_0 + \beta_0 u(y_6))$ matches runtime to `1.509e-8` (not an update-law failure).

## 4. Exposure Custody (`D0`/`D1` Joint Episode/Batch Multiset Verification)

Directly checked `div_world_bundle.pkl` across both Stage `0B.2B-I-D` seeds (`s20261204`, `s20261205`):
- `Counter(zip(d0_r.flat, d0_g.flat)) == Counter(zip(d1_r.flat, d1_g.flat))` -> **`true`** (`joint_flat_pair_counter_identical`).
- `Counter(batch_tuples(D0)) == Counter(batch_tuples(D1))` -> **`true`** (`joint_batch_tuple_multiset_identical`), with exact 600-batch permutation match (`exact_600_batch_permutation_match: true`).

## 5. Payload Bytes vs Implementation Memory Distinction

Stage `0B.2B-I-S` figures `R4` (`<= 30 B`) and `Bank-243` (`31 B`) measure minimal mathematical information-payload bits/bytes; actual Python/NumPy/PyTorch tensors carry heap headers, `int64` index arrays (`48–192 B`), and float32 `P` matrices (`1,024 B` active / `2,048 B` allocated per world).

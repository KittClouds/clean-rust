# AE-02 Negative Data, Limitations, and Falsified Mechanisms Ledger

Preserved faithfully per Project Alpine Ettin governance (`Qualification: HOLD`). No negative results or failed controls were suppressed or tuned out post hoc.

## 1. Historical Negative Reproduction (`C0_AE01`)
- **`C0_AE01__FX4` (3 seeds)**: `SELECT L0 C_pair = 0.0000` (`inv = 0.2984..0.3256`), `SELECT L1 = 0.0000`. Confirms additive unkeyed pooling (`sup_fuse` + `ep_gru`) plus 64-bucket hashing destroys contrasting correspondence.

## 2. Unkeyed, Fixed, and Zero Controls
- **Unkeyed Retrieval Ablation (`C2_TYPED_NONLINEAR`)**: Averaging across verb slots instead of keyed verb addressing collapsed `C_pair` from `1.0000` to `0.0620 [0.0310, 0.0930]` (`invariant_prediction_rate = 0.7674`).
- **`C5_KEYED_PLASTIC_FIXED` & `_ZERO`**: Both collapsed to `C_pair = 0.0000` (`inv = 1.0000`).
- **Host Controls (`H2_FPI`, `H3_SEAM`, `H4_PLASTIC_CTM`)**:
  - `FIXED` collapsed to `L0 = 0.3295`, `L1 = 0.0000`, `L2 = 0.3433`, `D5-8 = 0.0000`.
  - `ZERO` collapsed to `0.0000` across all splits.

## 3. Non-Equivariant Slot-Indexed Failure (`C1..C6` Flat vs `C7_EQUIV_EDGE`)
- `TRAIN L1` contained `{1:150, 2:75, 3:75}` at coordinate slot `2` and **zero** instances of `0 (Empty)` (`Clear(2)`), whereas `SELECT L1` required `Clear(2)` (`0`) in `200/200` episodes.
- Because `C1..C5` and `C6_LEARNED_HYP` flattened retrieved verb memory into a single `[4 x 5]` unshared `Linear` head (`coord_head`), row `2` never learned `0 (Empty)` and scored **`0.0000` on `SELECT L1` and `D5-8`**.
- **Repair verified (`C7_EQUIV_EDGE` / `FX1_EQUIV`)**: Factorizing by `(r_out, c_in)` with shared pairwise weights restored `L1 = 1.0000` and `D5-8 = 1.0000` across all 3 seeds.

## 4. Learned Neural Executors (`FX2`, `FX3`) & Direct World Heads (`FX4`)
- **`C2_TYPED_NONLINEAR_FX4` (Gate I)**: `C_pair = 0.3295 / 0.8333 / 0.4302` (`mean = 0.5310`, **FAIL_NOT_ADMITTED**).
- **`FX2_EXACT_LEARNED_EXEC`**: Even when fed exact `C6_EXACT_HYP` functional coordinates, the learned MLP world executor (`learned_exec_mlp`) collapsed on out-of-distribution compositions: **`L1 = 0.0067`**, **`L2 = 0.0000`**, **`D5-8 = 0.0000`**.
- **`FX3_EQUIV_LEARNED_BOTH` & `FX4_EQUIV_DIRECT_WORLD`**: Both reached `L0 = 1.0000` and `MW = 1.0000` yet collapsed on composition (`FX3`: `L1 = 0.0100`, `L2 = 0.0796`, `D5-8 = 0.0000`; `FX4`: `0.0000` across `L1/L2/D5-8`).

## 5. Counterfactual Fragilities & Open Gaps
- **`CT07_withheld_support` / `CT08_shuffled_correspondence` / `CT10_conflicting_support` / `CT13_unfamiliar_syntax`**: On `C2`, accuracies dropped to `0.36`, `0.30`, `0.00` (conflict_abstain_rate = `0.0` vs `1.0` on `C0`), and `0.38` under syntactic/structural disruption.
- **`WITHHELD` `L2` Denominator**: Marginal per-slot coordinate `argmax` on `WITHHELD` ambiguous verbs produces incoherent multi-slot `Empty` guesses (`0/25` on `WITHHELD` `L2` inside `FX0`, `all_exec = 0.7500` vs `identifiable = 1.0000`). Solving ambiguous multi-world execution requires set/posterior decoding rather than independent per-slot argmax.
- **`hash64` Attribution Nuance**: `C2_TYPED_NONLINEAR_HASH64` still reached `1.0000` on `L0` because `RoleAlignedTransitionEncoder` indexes its bank directly by `sup_v` (`verb_map`) rather than token IDs.
- **Unresolved Notebook Record**: `note_fb61480fd6a94d5d` did not exist (`unknown note_id`) when reopening Notebook records; recorded in `contracts/DUAL-SCIENTIST-DESIGN-BINDING.json`.
- **Provisional Timing & Sealed Custody**: Economics benchmarks ran at `19.34%..31.12%` host CPU busy (`>= 15%`), marked `PROVISIONAL_BUSY_HOST`. `AE02-CONFIRM` remains unmaterialized/sealed awaiting independent custodian seed.

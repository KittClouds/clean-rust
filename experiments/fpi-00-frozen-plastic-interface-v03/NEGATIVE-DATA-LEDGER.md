# NEGATIVE-DATA-LEDGER · `fpi-00-frozen-plastic-interface-v03` (`Stage 0A.2R`)

Preserves all verified negative, incomplete, failed, and disproved experimental findings across `v02` and `v03` Stage `0A.2R` without omission or post-outcome suppression.

1. **`v02` Reference `Sensor_L14Q_L15Q` Role-Binding Collapse (Preserved Unchanged):**
   - `DEV_SENSOR_TEST` `roleswap_binding = 0.5000` (`[0.4167, 0.5833]`) in `v02` Stage `0A.2`, clean-host CPU replay (`task-1899`), and `v03` Gate `00`.
   - Localized in Expedition 01: `Per-Class Recall [MATCH, SWAP, MISMATCH] = [0.00, 1.00, 0.50]` on `Sensor_L14Q_L15Q`, `DEV_TUNE = 0.8333 -> DEV_SENSOR_TEST = 0.5000`.
   - Disproved `latent_truth = 0.3359` as a decoder failure hypothesis: existing `observed_value` linear decoders already score `0.9315` (`Sensor_L14Q_L15Q`) and `0.9789` (`Sensor_M_final`) on clean standard visible `DEV_SENSOR_TEST` events (`NO_OBS` = `0.3333`).
2. **Hadamard Within-Split Pair Null (`Expedition 01` & `Expedition 04`):**
   - Raw unnormalized-pair Hadamard `z_a * z_b` scores **`0.5000`** chance (`same_context`, `same_entity`, `same_address_key`) on `Sensor_L14Q_L15Q` (`Expedition 01`), while `abs_diff = |z_a - z_b|` (`0.8011`) and `sq_diff` (`0.7817`) succeed cleanly.
   - Similarly, on `DEV_R_TUNE` counterfactuals, `hadamard (z_O * z_Q)` underperformed `abs_diff` and `surface_concat` (`0.4722–0.5625` on `correspondence_3cls`).
3. **Explicit `Observation`-Span Addition Hypothesis (`H1`) Insufficient (`Expedition 04`):**
   - None of `Sensor_L14O` (`0.5139`), `Sensor_L15O` (`0.5278`), `Sensor_L14O_L14Q` (`0.6806`), `Sensor_L15O_L15Q` (`0.7569`), `Sensor_L14O_L15Q` (`0.7847`), pairwise `abs_diff`/`hadamard`/`hybrid_4096` (`<= 0.7500` `corr3`), `128`-ReLU MLP (`<= 0.7500` `corr3`), nor `6144`-dim `Sensor_L14O_L15O_L15Q` (`0.7431` `corr3`) exceeded `2048`-dim `Sensor_L15Q::surface_concat::lin` (`0.7986` `corr3`, `0.8542` `bin_swap`) on `DEV_R_TUNE`.
4. **`DEV_R_TUNE` Prerequisite Gate Deficit Across All 10 Frozen Surfaces (`Expedition 04`):**
   - All 10 candidate surfaces scored `base_gates_ok = false` simultaneously on `DEV_R_TUNE`:
     - `L14`/`L15` span surfaces failed `relation_role >= 0.90` (`0.7891–0.8750` under `S1_PROSE + S4_KEYVAL`; `Sensor_L14Q` also scored `0.7708` on `observed_value`).
     - `Sensor_M_final` passed `observed_value = 1.0000` and `relation_role = 1.0000`, yet failed `same_ctx` (`0.5660 < 0.60`), `same_ent` (`0.5972 < 0.60`), and `same_key` (`0.5301 < 0.60`).
5. **Syntax-Novelty Role-Swap Breakdown (`Expedition 04` & `Expedition 05` -> `STAGE_0A2R_CONFIRMATION_INCOMPLETE_HOLD`):**
   - On `DEV_R_TUNE` (`bin_role_swap`), unseen-vocabulary prose (`S1_PROSE`) passed cleanly (`Sensor_L15Q = 0.9583`, `Sensor_L14O_L15Q = 1.0000`, `Sensor_L14Q = 1.0000`), whereas single unseen syntax `S4_KEYVAL` degraded `Sensor_L15Q` (`0.6250`) and `Sensor_L14O_L15Q` (`0.6667`).
   - On untouched `DEV_R_CONFIRM` (`100%` unseen lexemes + `100%` unseen syntaxes `R_C1_SLASH`, `R_C2_ARROW`, `R_C3_CROSS`), `Sensor_L15Q::surface_concat::lin` passed `NC_06` (`0.3167`), `observed_value` (`0.9333`), `same_ctx` (`0.7100`), `same_ent` (`0.6800`), and `same_key` (`0.8800`), yet failed `bin_role_swap = 0.4833` (`CI [0.4500, 0.5000]`), `correspondence_3cls = 0.5889` (`CI [0.5333, 0.6333]`, `SWAP recall = 0.00` on `SLASH`/`ARROW`, `0.10` on `CROSS`), and `relation_role = 0.8681 < 0.90`.
   - `v02` reference `Sensor_L14Q_L15Q` also failed on `DEV_R_CONFIRM` (`bin_role_swap = 0.4333`, `correspondence_3cls = 0.5556`).

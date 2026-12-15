# NEGATIVE-DATA-LEDGER · `fpi-00-frozen-plastic-interface-v02` (`Stage 0A.2`)

Every failed gate, unresolved representation limit, overfitting divergence, and resource overrun is retained here verbatim without smoothing or post-hoc threshold adjustment.

---

## 1. Cross-Template Role-Binding Confirmation Failure (`DEV_SENSOR_TEST`)

- **Incident:** `Sensor_L14Q_L15Q` passed all `DEV_TUNE` gates (`RoleSwap_G4 = 0.8333` on prose Template 2) and beat both constituents (`L14Q = 0.8220`, `L15Q = 0.8299`) and width controls, **but failed untouched `DEV_SENSOR_TEST` confirmation on `roleswap_binding` (`0.5000`, `95% CI [0.4167, 0.5833]`, `< 0.60` contracted minimum)**.
- **Root Cause:** `DEV_SENSOR_TEST` isolates unseen slash-delimited Template 3 (`Record {ctx}/{ent}: {rel} is {lbl}.`), where the swapped entity/context tokens reside inside the observation clause rather than the pooled query span (`L14Q`/`L15Q`).
- **Rule Applied:** `DEV_SENSOR_TEST` is strictly **retired after single evaluation**. Thresholds were NOT relaxed, and Stage `0A.2` closes with explicit `ROLE_BINDING_UNRESOLVED` / `HOLD` disposition rather than forcing an unqualified pass.

---

## 2. Final-Position & Mean-Pool Blind Spots (`TUNE` Failures on 8/10 Candidates)

- **`Sensor_M_final` (`mean_pool`):** Failed `same_context` (`0.5583 < 0.60`) and `RoleSwap_G4` (`0.3542`, chance `1/3`) despite `1.0000` `observed_value`. Sequence-wide mean pooling washes out ordered slot bindings `(ctx, ent)` across `Observation` and `Query`.
- **`Sensor_F_final`, `Sensor_L14F`, `Sensor_L15F`:** Reading only the final token after `"Candidates: c0, c1, c2."` failed BOTH `observed_value` (`0.5898–0.7954 < 0.90`) AND `RoleSwap_G4` (`0.3750`).
- **`Sensor_L14F_L15Q` (`0.5208`) & `Sensor_L15F_L15Q` (`0.5000`):** Also failed `RoleSwap_G4` `< 0.60`, proving that `L14` query-span (`L14Q`) paired with `L15` query-span (`L15Q`) is what enabled `0.8333` on Template 2.

---

## 3. Confirmed Unidentifiable & Information Boundaries

- **Raw Generator Slot Assignment (`context_id`, `entity_id`):** On unseen disjoint lexemes (`DEV_SENSOR_TEST`), `raw_context_slot = 0.5231` `[0.5026, 0.5430]` and `raw_entity_slot = 0.4284` `[0.3782, 0.4792]` confirm the theoretical `P_e^* = 0.50` information ceiling (no public bits identify arbitrary permuted generator IDs without in-context anchoring). A transient `0.6777` `DEV_TUNE` raw context score arose from `n_seed_clusters = 2` small-sample variance and vanished on `DEV_SENSOR_TEST`.
- **Latent Current World Truth Without Memory:** Linear `latent_truth` balanced accuracy on single frozen events = `0.3359` (`DEV_SENSOR_TEST`), confirming `1/3` chance floor across `NO_OBS`/switch/poison without sequential plastic state.

---

## 4. Nonlinear Observer Overfitting

- Across held-out `DEV_SENSOR_TEST` cross-template evaluations of `Sensor_L14Q_L15Q`, the `128`-unit ReLU MLP severely underperformed the SVD-Newton linear observer (`observed_value`: `0.7880` vs `0.9306`; `observed_value_or_noobs`: `0.7319` vs `0.9437`; `G0_observed_value`: `0.6059` vs `1.0000`; `same_context`: `0.6883` vs `0.7675`), overfitting `DEV_TRAIN` unique prototypes (`107–137` strings) rather than isolating invariant linear factors.

---

## 5. Limited Cluster Count & CPU Incremental Peak RSS Overrun

- **Cluster Limitation:** Compact `G4` `DEV_TUNE` and `DEV_SENSOR_TEST` partitions each contain only **`2` independent `world_seed` clusters** (`16` paired `(seed, family)` cells, `1` template per split), enforcing **`LIMITED_DEVELOPMENTAL_DISPOSITION`**.
- **Resource Overrun (`RESOURCE-LEDGER.jsonl`):** While GPU pilot (`3.26 GiB` reserved) and GPU main extraction (`3.26 GiB` reserved, `91.462 s`) stayed well inside caps, the CPU probe evaluation script (`fpi_v02_sensor_eval.py`) peaked at **`3,151.01 MiB` (`2,673.19 MiB` incremental RSS above `477.82 MiB` start)**, exceeding the `2,048 MiB` (`2 GiB`) incremental RSS target because `(3072, 4096)` + `(1200, 4096)` float64 arrays and PyTorch `linalg.svd` buffers coexisted across 16 surfaces (`2511.891 CPU s`, `4467.65 MiB` host RAM still free).
- **LBFGS Precision Defect Caught Before Reporting:** Standard LBFGS (`1e-7` grad tol) left `1.5e-3` duplicate-width drift on `NC_07`; replaced cleanly by deduplicated `float64` SVD-reduced `Newton-CG` (`< 1e-13` grad norm), achieving `0.0` probability parity across all 6 controls.

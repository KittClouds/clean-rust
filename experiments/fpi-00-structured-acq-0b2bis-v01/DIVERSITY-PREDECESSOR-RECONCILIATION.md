# FPI-00 Stage 0B.2B-I-S — Diversity Predecessor Reconciliation (`Gate 00`)

Verified without modifying or rerunning any predecessor checkpoint or training fit (`retroactive_reruns_executed: 0`).

## 1. Custody & Checkpoint Verification

- Verified SHA-256 checksums for all `13` governing `0B.2B-I-D` deliverable files under [fpi-00-rule-diversity-0b2bid-v01](file:///c:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/SCIENTIST-HANDOFF.md).
- Verified all **`30/30`** Stage `0B.2B-I-D` milestone `.pt` checkpoints (`D0/D1/D2 x 2 seeds x {u120, u240, u360, u480, u600}`) bit-for-bit against [MILESTONE-CHECKPOINT-INTEGRITY.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/MILESTONE-CHECKPOINT-INTEGRITY.json).
- Verified `PROSPECTIVE-ACQUISITION-POPULATION-SPEC.json` disjointness: `27` PREFLIGHT, `135` TRAIN, `27` TUNE, and **`54` `DEV_CONFIRM_0B2B` rules unmaterialized (`confirmation_materialized: false`)**.

## 2. Corrected Interpretations Preserved

### 2.1 Query Preservation (`Q0–Q4` on `L4`)
Reopened directly from `gate00_04_div_receipt.json` (`P0` vs `P1` best `L4` checkpoints, no refit):

| Model / Seed | `Q0_native_seq` | `Q1_M_readonly` | `Q2_h_reset` | `Q3_both_preserved` | `Q4_indep_ref` |
|---|---:|---:|---:|---:|---:|
| `P0_s20261204` | `0.66927` (`0.61647`) | `0.62934` (`0.61072`) | **`0.92708`** (`0.40737`) | `0.76823` (`0.50407`) | `0.91580` (`0.41216`) |
| `P0_s20261205` | `0.56250` (`0.67999`) | `0.57812` (`0.68133`) | **`0.68316`** (`0.53175`) | `0.69010` (`0.54586`) | `0.66753` (`0.52522`) |
| `P1_s20261204` | `0.99913` (`0.00330`) | `0.99479` (`0.01640`) | `0.99392` (`0.02328`) | `0.98611` (`0.05122`) | `0.99392` (`0.02245`) |
| `P1_s20261205` | `1.00000` (`0.00074`) | `0.99653` (`0.00700`) | `1.00000` (`0.00489`) | `0.97309` (`0.06495`) | `1.00000` (`0.00501`) |

- **Interpretation:** Disabling `M` writes alone (`Q1`) fails to rescue `P0`, whereas recurrent state reset (`Q2_h_reset`) substantially recovers `P0` sequential execution. Current-step memory blending (`0.5*M + 0.5*obs_v`), recurrent evolution (`h`), and persistent memory mutation (`M`, `P`) are distinct computational responsibilities; the failure is **not** pure `M` erosion.

### 2.2 Fast-Weight `P` Geometry (`num_rank_P = 8` Boundary)
Reopened from [RULE-DIVERSITY-MATCHED-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/RULE-DIVERSITY-MATCHED-RESULTS.json) (`u600` `S135` span audits):
- `D0`: `rank_P = 8` (`s20261204`: `eff_rank_2 = 2.1452`; `s20261205`: `2.1206`)
- `D1`: `rank_P = 8` (`s20261204`: `eff_rank_2 = 2.3655`; `s20261205`: `2.3289`)
- `D2`: `rank_P = 8 / 7` (`s20261204`: `eff_rank_2 = 1.7584`; `s20261205`: `1.5723`)
- Because each episode starts at $P_0 = 0$ and performs exactly $8$ rank-one updates in ambient $\mathbb{R}^{16\times 16}$, $\mathrm{rank}(P_8) \le 8$ is the exact rank ceiling of $8$ updates—not full rank $16$, and higher effective rank did not produce novel acquisition.

### 2.3 Curriculum Multiset & Confounding Structure
- Verified `Counter(D0.rules) == Counter(D1.rules)` and `Counter(D0.geoms) == Counter(D1.geoms)` across all `21,600` training presentations per seed.
- Ordering contrast `D0 - D1` accuracy `95% CI`s cross zero on `S135` and `TUNE`, while `s20261205` shows modest proper-loss shifts (`TUNE_orig_r5 CLL diff = -0.03717`, `TUNE_fr CLL diff = -0.01927`).
- `D0` (`S2` rules `{81, 83}` appear `3,223–3,255` times; tail rules `16–18` times) vs `D2` (`123–196` uniform across `135` rules) differs in both rule-frequency distribution and schedule ordering, so it is **not** a pure frequency intervention.

### 2.4 Population Pooling & Predecessor Resource Audit
Audited directly from `div_world_bundle.pkl` and [RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-rule-diversity-0b2bid-v01/RESOURCE-LEDGER.jsonl):
- **Pool capacity & template reuse:** `geom_pool` contains exactly `4,000` unique rank-`5`, `k_supp=8` support geometries paired with disjoint `16`-query sets (`unique_supp_sets = 4,000`, `unique_full_tuples = 4,000`). Across `21,600` presentations per fit, `D0/D1` used `3,976` (`s20261204`) and `3,986` (`s20261205`) templates (mean reuse `5.42–5.43x`, max `14–15x`); `D2` used `3,982` and `3,980` templates (mean reuse `5.42–5.43x`, max `16x`).
- **TRAIN/Diagnostic overlap:** **Zero (`0`)** exact support-set or `(support, query)`-tuple overlaps exist between the `4,000`-template training pool and any diagnostic dataset (`diag_s135`: `270` eps / `4,320` q; `diag_l4`: `72` eps / `1,152` q; `diag_tune_fr`: `108` eps / `1,728` q; `diag_tune_orig`: `240` eps / `3,840` q).
- **Construction dependencies:** `diag_l4` pairs `36` shared-geometry `pair_id` twins across `{r81, r83}`; bootstrap contrasts cluster-resample by rule identity (`n_rules = 135` or `27`) rather than independent queries.
- **Predecessor resource bill preserved:** Killed `task-3582` (`306.02 CPU-s` measured, `320.0 CPU-s` conservatively billed) + `1,607.485 CPU-s` clean = **`1,927.485 / 2,400.0 CPU-s`** total.

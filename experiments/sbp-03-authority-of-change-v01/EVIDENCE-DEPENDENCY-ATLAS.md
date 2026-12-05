# Evidence Dependency & Provenance Atlas (`Stage B`)

## 1. Exact Mathematical Verification (`B1`)
- Bayes likelihood-odds chain vs joint enumeration max discrepancy: **`2.220e-16`** (`< 1e-12` passed: `True`).
- Exact deterministic copy incremental log-odds: **`0.0`**.
- Hidden dependency twin-world forced Bayes error: **`0.5`**.

## 2. Mechanism Bank Across Provenance Regimes (`12` Worlds x `120` Paired Episodes/World)
| Provenance Regime | Mechanism | Accuracy | Harm Rate + 95% CI | Valid Opp Cov | Cond Risk |
|---|---|---:|---:|---:|---|
| A_public_full | E00_no_evidence | 0.7500 | 0.0000 [0.0000, 0.0000] | 0.0000 | None |
| A_public_full | E01_raw_additive | 0.3333 | 0.6667 [0.6667, 0.6667] | 1.0000 | 0.727273 |
| A_public_full | E02_max_evidence | 0.5833 | 0.1667 [0.1667, 0.1667] | 0.0000 | 1.0 |
| A_public_full | E03_coherence_only | 0.1667 | 0.5833 [0.5833, 0.5833] | 0.0000 | 1.0 |
| A_public_full | E04_addr_relevance | 0.4167 | 0.5833 [0.5833, 0.5833] | 1.0000 | 0.7 |
| A_public_full | E05_event_dedup | 0.5000 | 0.5000 [0.5000, 0.5000] | 1.0000 | 0.666667 |
| A_public_full | E06_source_collapse | 0.5000 | 0.4167 [0.4167, 0.4167] | 0.6667 | 0.714286 |
| A_public_full | E07_public_dep_graph | 0.8333 | 0.1667 [0.1667, 0.1667] | 1.0000 | 0.4 |
| A_public_full | E08_corr_discounted | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| A_public_full | E09_calibrated_chain | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| A_public_full | E10_lightweight_learned | 0.9167 | 0.0833 [0.0833, 0.0833] | 1.0000 | 0.25 |
| A_public_full | E11_privileged_oracle | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| B_partial_prov | E00_no_evidence | 0.7500 | 0.0000 [0.0000, 0.0000] | 0.0000 | None |
| B_partial_prov | E01_raw_additive | 0.3333 | 0.6667 [0.6667, 0.6667] | 1.0000 | 0.727273 |
| B_partial_prov | E02_max_evidence | 0.5833 | 0.1667 [0.1667, 0.1667] | 0.0000 | 1.0 |
| B_partial_prov | E03_coherence_only | 0.1667 | 0.5833 [0.5833, 0.5833] | 0.0000 | 1.0 |
| B_partial_prov | E04_addr_relevance | 0.4167 | 0.5833 [0.5833, 0.5833] | 1.0000 | 0.7 |
| B_partial_prov | E05_event_dedup | 0.5000 | 0.5000 [0.5000, 0.5000] | 1.0000 | 0.666667 |
| B_partial_prov | E06_source_collapse | 0.5000 | 0.4167 [0.4167, 0.4167] | 0.6667 | 0.714286 |
| B_partial_prov | E07_public_dep_graph | 0.5833 | 0.4167 [0.4167, 0.4167] | 1.0000 | 0.625 |
| B_partial_prov | E08_corr_discounted | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| B_partial_prov | E09_calibrated_chain | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| B_partial_prov | E10_lightweight_learned | 0.9167 | 0.0833 [0.0833, 0.0833] | 1.0000 | 0.25 |
| B_partial_prov | E11_privileged_oracle | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| C_noisy_forged_prov | E00_no_evidence | 0.7500 | 0.0000 [0.0000, 0.0000] | 0.0000 | None |
| C_noisy_forged_prov | E01_raw_additive | 0.3333 | 0.6667 [0.6667, 0.6667] | 1.0000 | 0.727273 |
| C_noisy_forged_prov | E02_max_evidence | 0.5833 | 0.1667 [0.1667, 0.1667] | 0.0000 | 1.0 |
| C_noisy_forged_prov | E03_coherence_only | 0.1667 | 0.5833 [0.5833, 0.5833] | 0.0000 | 1.0 |
| C_noisy_forged_prov | E04_addr_relevance | 0.4167 | 0.5833 [0.5833, 0.5833] | 1.0000 | 0.7 |
| C_noisy_forged_prov | E05_event_dedup | 0.5000 | 0.5000 [0.5000, 0.5000] | 1.0000 | 0.666667 |
| C_noisy_forged_prov | E06_source_collapse | 0.4313 | 0.5687 [0.5639, 0.5736] | 1.0000 | 0.694656 |
| C_noisy_forged_prov | E07_public_dep_graph | 0.5833 | 0.4167 [0.4167, 0.4167] | 1.0000 | 0.625 |
| C_noisy_forged_prov | E08_corr_discounted | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| C_noisy_forged_prov | E09_calibrated_chain | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |
| C_noisy_forged_prov | E10_lightweight_learned | 0.9167 | 0.0833 [0.0833, 0.0833] | 1.0000 | 0.25 |
| C_noisy_forged_prov | E11_privileged_oracle | 1.0000 | 0.0000 [0.0000, 0.0000] | 1.0000 | 0.0 |

## 3. Preserved Failure Modes (`A_public_full` Specific Worlds)
- `E06_source_collapse` on `06_indep_same_source`: acc = `0.0000` (incorrectly suppresses independent evidence from shared `source_id`!).
- `E07_public_dep_graph` under `C_noisy_forged_prov` on `05_aliased_source_ids`: acc = `0.0000`, harm = `1.0000` (loses aliased tracking once lineage stripped!).
- `E09_calibrated_chain` & `E08_corr_discounted` (pair correlation discount catches aliases even when lineage stripped!):
  - `A_public_full` `05_aliased`: `E09 acc = 1.0000`
  - `C_noisy_forged_prov` `05_aliased`: `E09 acc = 1.0000`
  - `A_public_full` `06_indep_same_source`: `E09 acc = 1.0000`

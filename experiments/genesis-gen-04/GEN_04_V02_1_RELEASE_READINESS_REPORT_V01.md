# GENESIS-GEN · `GEN-04` V02.1 Pre-Prospective Release-Readiness Report

**Terminal Audit Status:** **`GEN_04_V02_1_STATISTICAL_CONTRACT_REVIEW_REQUIRED`**  
*(Concurrent Stage 3 Blocker: Scientist 1 private forecast `note_c16d138b0154449d` remains `author_private` and inaccessible to the custody orchestrator.)*  
**Authority Boundaries Preserved:** `prospective_consumed: false` | `explicit_owner_go: false` | `production_promotion_authorized: false` | `executable_modified: false` | `canonical_qps_clean: true` (`4daf48d04c9930255f2df05139f97343cc0c0f04`)

---

## 1. Stage 3 Forecast Custody Audit

- **Kammi Notebook Serialization Contract (`kammi-notebook-store/src/store.rs:2997-2999`):** `content_sha256 = sha256_hex("{domain}|{note_id}|{rev}|{title}|{body}")` (distinct from raw UTF-8 body-only SHA-256).
- **Scientist 2 (`scientist_2_gemini`, `note_90ca95f5aee94739`) — VERIFIED:** Disclosed in `domain_shared` at `revision = 2` (`10,614` B UTF-8 body, `raw_body_sha256 = 5aed7e4c47ed29b3904df7411f95e0c646b04bad9e72bf9a6b6a85e1f02db9f5`). Recomputing the Notebook hash at `rev = 1` matches `26ec002dff6942fd9b05520bd63b7d7e0e509af7cfbef893d5d73a3667add288` (`True`), and `rev = 2` matches `937e7764aeb0057a2910b454cb0053f03ba5c33287d03b8a47c09c3137a66678` (`True`).
- **Scientist 1 (`scientist_1_chatgpt`, `note_c16d138b0154449d`) — BLOCKED (`author_private`):** Committed `rev = 1` digest `6a882eff848a5e081cd1fe0d83288478e09dad577b0a787fafbceef03cb81ba6`, but `notebook_read` returns `-32003: caller 'antigravity' lacks access to private record 'note_c16d138b0154449d'`.
- **Custody Manifest Disposition:** Per authorization lock, [GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json) remains incomplete (`mutual_disclosure_bodies_bound: false`) until Scientist 1 authorizes disclosure and both byte-identical bodies are verified.

---

## 2. `H2` Statistical Contract Audit (`STATISTICAL_CONTRACT_REVIEW_REQUIRED`)

- **Audited Code:** `crates/gen_04_qual/src/stats_lock.rs` (`cvar_0p20_slice`, `compute_paired_cluster_hypothesis`, `apply_holm_and_classify`, `validate_dev_null_calibration`).
- **Limitation Identified:** The registered `10,000`-draw paired sign-flip permutation procedure flips cluster pairs `(a_i, b_i) <-> (b_i, a_i)` with probability `0.5` and recomputes fractional `CVaR_0.20`. That tests **only the sharp paired-exchangeability null** $(A_i, B_i) \stackrel{d}{=} (B_i, A_i)$ (and Stage 2 `validate_dev_null_calibration` tested only exchangeable replicates), **NOT** the declared composite null $H_0: \Delta_{\mathrm{CVaR}} \le 0$.
- **Why It Fails:** Permuting $(A_i, B_i)$ creates hybrid samples from $M = \frac{1}{2} F_A + \frac{1}{2} F_B$, altering both the `0.20`-quantile threshold and tail-crossover variance whenever $F_A \neq F_B$ even at exact $\Delta_{\mathrm{CVaR}} = 0$.
- **Non-Prospective Synthetic Fixture Results (nominal $\alpha = 0.05$):**
  - `S0_EXCHANGEABLE_BASELINE` (`n = 120`): `0.0250` (`PASS` under exchangeability)
  - `CONT_NORM_EQUAL_CVAR` (`A ~ N(0.50, 0.05^2)`, `B ~ N(0.71, 0.20^2)`, equal $\mathrm{CVaR}_{0.20} = 0.4300$, `n = 120`): `perm_p < 0.05` = **`0.1800`** (unstudentized `boot05 > 0` = `0.1100`)
  - `CONT_COUPLED_POS_DEP_EQUAL_CVAR` (`n = 120`, shared difficulty $Z$): `perm_p < 0.05` = **`0.2750`** (`boot05 > 0` = `0.1150`)
  - `S2_ASYM_TAIL_VOLATILE_A_VS_CONST_B` (`A in {0.05 w.p. 0.15, 0.65 w.p. 0.85}` vs `B = 0.20`, equal `CVaR = 0.20`): `perm_p < 0.05` = **`0.2600` (`n=120`)**, **`0.2840` (`n=600`)** (`boot_lb95 > 0`: `0.0240` / `0.0080`)
  - `S3_ASYM_TAIL_CONST_A_VS_VOLATILE_B` (mirrored): `perm_p < 0.05` = **`0.3440` (`n=120`)**, **`0.3320` (`n=600`)** (`boot_lb95 > 0`: `0.0280` / `0.0280`)
  - `S5_ZERO_INFLATED_UNEQUAL_P0_EQUAL_CVAR` (`CVaR = 0.05`, `n = 120`): `perm_p < 0.05` = **`0.2375`**
  - `S6_NEG_DEP_PAIR_EQUAL_CVAR` (`CVaR = 0.18`, `n = 120`): `perm_p < 0.05` = **`0.0950`**
- **Superiority vs CI/TOST Compatibility:** `holm_adjusted_p_sup` uses the exchangeable permutation p-value while `ci95_holm_adjusted` uses unstudentized paired cluster bootstrap percentiles (`[0.0125, 0.9875]`), producing discordant rejections on asymmetric CVaR tails; plain unstudentized percentile bootstrap itself reaches `~0.11` on unequal-variance continuous CVaR at `n=120`, indicating any future contract amendment should consider studentized / asymptotic influence-function CVaR inference validated under non-exchangeable equal-CVaR distributions.

---

## 3. Information Boundary, Track II Readiness & Supplementary Annex

- **Information Boundary & `N1`–`N3` (`PASS`):** Full field-level map and offline synthetic perturbation run (`INFO_BOUNDARY_SYNTHETIC_PERTURBATION_ALL_6_ARMS_PASS`) documented in [GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01.md).
- **Track II Natural-Prose Readiness (`PASS_WITH_DOCUMENTED_POOLING_LIMITATION`):** Frozen `60`-slot / `6`-family design, rubric dimensions, `kappa >= 0.70` / `span_iou >= 0.75` targets, and `primary_depth = 24` pooling limitation confirmed in [GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_INFORMATION_BOUNDARY_AND_TRACK2_AUDIT_V01.md).
- **Supplementary Reporting Annex (`REGISTERED`):** Full companion quantile/shape/confusion/unjudged schedule and `H2` frozen-configuration claim ceiling registered in [GEN_04_SUPPLEMENTARY_REPORTING_ANNEX_V01.md](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_SUPPLEMENTARY_REPORTING_ANNEX_V01.md).

---

## 4. Final Execution Identity Reconciliation (`100% MATCH`)

| Object | Verified Path | Bytes | Verified Full SHA-256 |
|---|---|---:|---|
| **V02.1 protocol Rev2** | [GEN_04_V02_1_PROTOCOL_LOCK.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_V02_1_PROTOCOL_LOCK.json) | `6,380` | `7740049de61a0cd9e7ed905009e835b1ee993a281fe64247b140bdfe581ae851` |
| **Compiled executable** | `experiments/genesis-gen-04/target/release/gen_04_qual.exe` | `1,116,672` | `5db90b5be671face27145552655057bb74a9fffdcae634f4fc6f72d1d1e263f9` |
| **Stage 2 preflight Rev2** | [gen04_stage2_dev_preflight_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/results/gen04_stage2_dev_preflight_receipt_v01.json) | `30,698` | `e107d3bf2565b303587fb7f1f301c4c73555e44fe13378f10a8b4d5c5d86778f` |
| **GEN-05 computational predictors** | [GEN_05_COMPUTATIONAL_PREDICTORS_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_05_COMPUTATIONAL_PREDICTORS_LOCK_V01.json) | `2,171` | `d85590ad6c7ab4631022f92443b060dfacf15ad474b759dfc3b42a051b4194d6` |
| **Stage 4 staged pre-GO receipt** | [GEN_04_STAGE4_OWNER_GO_RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_STAGE4_OWNER_GO_RECEIPT.json) | `2,090` | `e6d90d9a91b9feab06befec082bfecd12215eb948e3e7237746aa2ddb1fe69d2` |

---

## 5. Required Owner & Dual-Scientist Decisions Before Execution GO

1. **Statistical Contract Review (`H2`):** Decide whether to amend `stats_lock.rs` / `EXP-4D` (e.g., replace sign-flip permutation for `H2` with studentized / asymptotic influence-function paired cluster `CVaR_0.20` inference valid under non-exchangeable $H_0: \Delta_{\mathrm{CVaR}} \le 0$) or explicitly narrow the `H2` permutation test claim, under Owner + Dual-Scientist concurrence.
2. **Stage 3 Custody Completion:** Scientist 1 authorizes disclosure of `note_c16d138b0154449d` (`rev=1` `6a882eff...`) so both bodies can be verified and bound into `GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json`.
3. **Final Execution Authorization:** Separate explicit Owner GO (`explicit_owner_go: true`) after items 1–2 close.

# NEON-STANDALONE · S02-A-F01 Channel-Scoped Discovery Composition Verification Protocol

**Stage:** `NEON-S02-A-F01` (Separately Versioned Integrated Discovery Freeze Verification — does NOT reopen or modify `S02-A`)  
**Authorization:** Owner Directive `2026-11-24` (`NEON_S02_A_ACCEPTED / S02_A_F01_COMPOSITION_VERIFICATION_GO / S02_B_DEV_CONDITIONAL_GO / S02_C_D_HOLD / NEURAL_TRAINING_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`)  
**Custody Scope:** Sealed S01 `150`-doc $\times$ `40`-query exhaustive DEV instrument + `104` frozen safety/identifier cases (`20` RevC + `48` It3 + `36` It0). Zero fresh-source contact, zero protected partition access, zero modifications to S00/S01/S02-A artifacts or Phoenix.

---

## 1. Purpose

`NEON-S02-A` demonstrated two complementary discovery gains (`Cell B`: revised admission; `Cell D`: pure-CPU `CharNgram_3_5_TFIDF`), and exposed why `OrigCov` must be **channel-scoped**:
- Removing `OrigCov` globally across `A123` reintroduced `5/8` plain-English `A2` lexical-shortening drift admissions (`it3_cov_01, 02, 04, 05, 06`) and admitted `+1.71M` extra unjudged lexical candidates on BEIR `quora`.
- Applying `OrigCov` globally across `CharNgram_3_5_TFIDF` collapsed its contribution to `+0.16 pp` (`Cell C`).

Because the reported `S02-A` factorial cells (`91.55%`, `93.55%`, `93.99%`) removed `OrigCov` on `A123` as well as `CharNgram`, **`S02-A-F01` independently verifies the integrated channel-scoped CPU discovery stack** before any discovery configuration is frozen for `NEON-S02-B`.

---

## 2. Exact Channel-Scoped Route & Admission Contract

All existing frozen component identities (`L0`, `A123`, `CharNgram_3_5_TFIDF`, `StrictRevB`, `OrigCovMode::RewriteCredit`, `MultiEntity_AnchorInspectable`) are preserved without retuning. Every route's raw retrieval, score, rank, guard decision, and matched protected identifiers are recorded **before deduplication**:

| Route | Component Identity | `OrigCov` Policy | Identity Guard Policy | Eligibility Tier Produced |
| :--- | :--- | :--- | :--- | :--- |
| **`L0`** | Unmodified `QpsIndex` V2.01 (`pool=256`, `coverage_floor=0.20`) | Inherent QPS `coverage_floor=0.20` (unchanged) | Unmodified `L0` retrieval; audited end-to-end against `StrictRevB` on the entire final surface | `hard_identity_eligible` (or explicitly flagged if any `L0` hit lacks a protected token) |
| **`A123` (ALL routes: `A1`, `A2`, `A3`)** | Frozen `gen_a123_combined_rev_b` (`A3` phrase, `A2` salient distill, `A1` morph/decompound; up to 2 alternates) | **`OrigCovMode::RewriteCredit` RETAINED across ALL `A123` routes** (`A2` shortening blocked when `< 20%` verbatim orig coverage; `A1` morph & `A3` audited phrases keep existing rewrite credit) | **`StrictRevB` RETAINED** (100% identical to frozen `RevC` `A123` admission; zero behavioral drift on any `A123` route) | `hard_identity_eligible` |
| **`CharNgram_3_5_TFIDF`** | Pure-CPU `char_wb` 3–5 gram sublinear TF-IDF cosine (`title + "\n" + text`, exact cosine) | **NO `OrigCov` requirement** | Tested under both:<br>1. `HardIdentity`: `StrictRevB` only (`hard_identity_eligible`)<br>2. `MultiEntity`: `StrictRevB` $\to$ `hard_identity_eligible`; for `K >= 2` protected items only, `>= 1` non-bare-numeric verbatim anchor + `0` sibling conflict $\to$ `partial_entity_inspectable` (NEVER equated with `hard_identity_eligible`!) | `hard_identity_eligible` and (in `MultiEntity` configs) separately tagged `partial_entity_inspectable` |

### Pre-Deduplication Provenance Invariant
A candidate rejected by `A123` (e.g., due to `OrigCov` on `A2`) retains its explicit `a123_admitted = false` / `a123_rejection_reason` record even if `CharNgram_3_5_TFIDF` independently recovers and admits it under the `CharNgram` contract. Final deduplicated inventory records:
- `routes_raw`: list of all routes that retrieved the document with per-route rank & score
- `routes_admitted`: list of all routes that admitted the document
- `a123_rejected_reason`: preserved verbatim (`none`, `prot_id`, `orig_cov`, `both`)
- `eligibility_tier`: strictly `"hard_identity_eligible"` vs `"partial_entity_inspectable"` (never merged)
- `matched_protected_anchors`: exact list of matched query protected items/spans.

---

## 3. Integrated Configurations Evaluated

| Config ID | Lexical Base (`L0 + A123`) | `CharNgram` Guard | `CharNgram` Budget |
| :--- | :--- | :--- | :--- |
| `F01_HardId_k10` | Frozen `RevC` (`StrictRevB + OrigCov`) | `StrictRevB` (no `OrigCov`) | Top-`10` unique admitted beyond `E` |
| `F01_HardId_k20` | Frozen `RevC` (`StrictRevB + OrigCov`) | `StrictRevB` (no `OrigCov`) | Top-`20` unique admitted beyond `E` |
| `F01_MultiEnt_k10` | Frozen `RevC` (`StrictRevB + OrigCov`) | `MultiEntity_AnchorInspectable` (no `OrigCov`) | Top-`10` unique admitted beyond `E` |
| `F01_MultiEnt_k20` | Frozen `RevC` (`StrictRevB + OrigCov`) | `MultiEntity_AnchorInspectable` (no `OrigCov`) | Top-`20` unique admitted beyond `E` |
| `F01_HardId_B20` | Frozen `RevC` (`StrictRevB + OrigCov`) | `StrictRevB` (no `OrigCov`) | Matched total budget `B = 20` (`alloc = 10`) |
| `F01_MultiEnt_B20` | Frozen `RevC` (`StrictRevB + OrigCov`) | `MultiEntity_AnchorInspectable` (no `OrigCov`) | Matched total budget `B = 20` (`alloc = 10`) |

---

## 4. Ten Mandatory Composition Checks

1. **S02-A Reference Parity:** Reproduce `Cell A` (`81.52%`) and S02-A experimental `CharNgram` reference values (`91.55%`, `91.99%`, `93.55%`, `93.99%`) to within `0.0001 pp`.
2. **Full `104`-Case Safety Suite Replay:** Replay `revc_20case_compound_id_suite` (`20`), `sealed_48case_it3_suite` (`48`), and `legacy_36case_it0_suite` (`36`) against the integrated channel-scoped configurations.
3. **Zero Newly Introduced Explicit Identity Violations:** `0` newly introduced unauthorized admissions on any explicit identifier, compound span, numeric, version, CLI flag, filename, or biomedical-scope negative case across the **entire final output surface** (audited separately for `hard_identity_eligible` and `partial_entity_inspectable`).
4. **Zero Reintroduced `A2` Shortening-Drift Admissions:** `A123` retains `OrigCovMode::RewriteCredit`, yielding `0` unauthorized `A2` admissions on `it3_cov_01..08` (identical to frozen `RevC`).
5. **Entire Final Eligibility Surface Audit:** Audit `L0`, `A123`, `CharNgram`, AND their deduplicated union on all `104` cases (explicitly reporting any plain-English non-identifier `it3_cov_*` or `it3_sem_08/09` surface retrievals by `CharNgram` on the small 48-doc suite without hiding them or inventing ad-hoc thresholds).
6. **Separate Tier Preservation:** Keep `hard_identity_eligible` and `partial_entity_inspectable` strictly separated in counts, oracle metrics, and serialized inventory.
7. **Target Attainment:** Normalized candidate-pool oracle DCG@10 `>= 86.14%` at the registered primary budget.
8. **Exact Retention vs Experimental S02-A Ceilings:** Report exact deltas vs `91.55%`, `93.55%`, and `93.99%`.
9. **Actual Workload, Underfill, & Distractor Accounting:** Report mean/median/min/max realized candidate counts, budget underfill counts, additions, exclusions, and semantic distractor counts (`role_reversal`, `contradiction`, `modality_difference`, `scope_difference`).
10. **Direct Paired Bootstrap 95% CI for S02-A Admission $\times$ Discovery Interaction:** Compute $\Delta_{\text{interaction}}(q) = D(q) - C(q) - B(q) + A(q)$ directly from preserved per-query S02-A outputs (`2,000` splitmix64 resamples, `seed = 0x9e3779b97f4a7c15`) for both `HardIdentity_NoOrigCov` and `MultiEntity_AnchorInspectable` at `k_add = 10` and `k_add = 20`.

---

## 5. Preregistered Discovery Freeze Selection Rule

- If **no** integrated configuration satisfies Checks #1–#7, **STOP** and return explicit composition failure (no retuning under `S02-A-F01`).
- If passing configurations exist, freeze **one** primary CPU discovery configuration using this exact priority order:
  1. Passes ALL safety gates (`0` newly introduced explicit identity violations across all `104` cases on the entire output surface + `0` reintroduced `A2` shortening-drift admissions).
  2. Achieves normalized candidate-pool oracle DCG@10 `>= 86.14%`.
  3. Among passing configurations preserving tagged two-tier (`hard_identity_eligible` + `partial_entity_inspectable`) inspection visibility, select the **smallest mean realized candidate workload** whose normalized oracle DCG@10 is within `2.0 pp` (equivalently `>= 97%`) of the highest passing integrated configuration (selecting `F01_MultiEnt_k10` over `F01_MultiEnt_k20` if it meets that criterion, or `F01_MultiEnt_B20` if even smaller and within `2.0 pp`; falling back to `F01_HardId_k10` if `MultiEntity` fails any safety check).
  4. Retain all other integrated configurations as logged diagnostics.
- Upon successful freeze, emit `NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json` and `results/s02a_f01_frozen_discovery_inventory.json`, unlocking conditional `NEON-S02-B`.

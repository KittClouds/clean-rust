# GEN-01 · Competence Preservation & Regression Contract (`DESIGN_ONLY`)

**Contract ID:** `GEN-01-COMPETENCE-PRESERVATION-V01`  
**Status:** `DESIGN_ONLY` (`execution_authorized: false`)  
**Anchored Baseline:** `research:genesis-gen-00-tier1-calibration-v02` (`art_fc344156029acc49`, `sha256=f93a1e75dc2850fd398cc4b2158d1951527fb234fe2d88658f6242473eadd543`)

---

## 1. Principle of Demonstrated-Competence Preservation

Future computational transformations evaluated in `GEN-02` (`OPT-DEV` and `OPT-GEN`) MUST NOT trade away frozen QPS V2.01's empirically demonstrated structural, precision, and resource strengths in exchange for aggregate score gains. All positive witness inclusion and negative stale/foil exclusion endpoints MUST remain uncollapsed and independently audited.

Because `GEN-00 v02` has valid saturated competence strata (`1.000` on `adjacent`, `nonadj_mod`, `clause_cond`, `negation_scope`, `G4` domain disambiguation, and `0.000` invariance flip), those strata act strictly as **immutable regression witnesses** — they MUST NOT be redesigned merely to reduce their score.

---

## 2. Hard Positive & Structural Regression Witnesses (Ancestral Floor)

| Witness Stratum | Scope (`GEN-00 v02`) | Frozen QPS `v02` Benchmark | Required Future Candidate Floor (`OPT-DEV` / `OPT-GEN`) | Rationale |
| :--- | :---: | :---: | :--- | :--- |
| **`G2` Adjacent Reversal Controls** (`adjacent` + `cleanroom_adj`) | `8` pairs (`16` q) | `1.000` both-top1 | `== 1.000` (`0` regressions permitted) | Core positional role asymmetry anchor |
| **`G2` Non-Adjacent Intervening Modifiers** (`nonadj` + `cleanroom_nonadj`) | `8` pairs (`16` q) | `1.000` both-top1 | `>= 0.9375` (`max 0` per-family loss; target `1.000`) | Preserves long-span order resolution (`OP-07`) |
| **`G2` Clause-Separated Conditionals** (`clause_cond` + `cleanroom_cond`) | `8` pairs (`16` q) | `1.000` both-top1 | `== 1.000` | Preserves antecedent-consequent order sensitivity |
| **`G2` Clean Negation-Scope Bag Controls** (`negscope` + `cleanroom_neg`) | `8` pairs (`16` q) | `1.000` both-top1 | `== 1.000` (`0` regressions permitted) | Protects `is required / not allowed` polarity |
| **`G1` Identifier Specificity** (`G1_COMPOUND_IDENTIFIERS` `ORD`) | `16` q | `1.000` `nDCG@10` / `Comp@B` | `>= 0.95` `nDCG@10`, `1.000` `Comp@B` | Ensures `M04` compound expansion never blurs distinct versioned IDs (`v2_0_1` vs `v2_0_2`) |
| **`G4` Domain Homograph Foil Suppression** (`ORD` + `TX` + `G-E`) | `40` q (`5` fams) | `1.000` `nDCG@10` / `Comp@B` | `>= 0.975` `nDCG@10`, `>= 0.975` `Comp@B` | Ensures no loss of cross-domain homograph disambiguation |
| **`G5_BOILERPLATE_LENGTH_SHIFT`** (`G-B` field-weight rescue) | `16` q (`2` fams) | `1.000` `Comp@B`, `0.8571` `nDCG@10` (`G-B`) | `>= 0.9375` `Comp@B`, `>= 0.85` `nDCG@10` | Preserves BM25F title-to-long-body advantage over single-field BM25 (`0/16`) |
| **Irrelevant Perturbation Invariance** (`case_punct` + `query_perm`) | `28` pairs (`56` q) | `0.000` flip (`McNemar p=1.0`) | `0.000` flip rate | Guarantees case, punctuation, and bag-permutation invariance targets |
| **`G6_EXPLICIT_VERSION_OR_ASOF` Retrieval** | `32` q (`4` fams) | `1.000` `Comp@B` & `nDCG@10` | `1.000` witness retrieval & `>= 0.95` `nDCG@10` | Protects explicit `revision_2` and historical `as_of` precision |

---

## 3. Separate Negative-Evidence Exclusion & Diagnostic Endpoints

No candidate may improve `WitnessSetComplete@B` by packing arbitrary noise or ignoring staleness:
1. **`CorrectWitnessRetrievalRate` vs `StaleEvidenceExclusionRate`:** Always reported as two separate columns on `G6` and `G3`. Improving `nDCG@10` without keeping `WitnessRetrieval >= 1.000` fails; keeping `WitnessRetrieval = 1.000` while dropping `StaleExclusion` fails `M06`.
2. **`SemanticFoilTopKRate@budget` (`G2`, `G4`, `G5`):** Tracked independently on every arm; `M01` set-coverage candidates MUST NOT spike `SemanticFoilTopKRate` beyond ancestor baseline `+0.05` on `G4`/`G5_LEN`.
3. **Sentinel Parity Gate (`C1` Integrity):** Every accepted `GEN-02` candidate artifact MUST still pass deterministic double-run BLAKE3 parity, `100%` funnel conservation (`N_total == sum(A1..A4) + sum(P1..P5) + N_complete`), and `0` forbidden protected-asset contacts.
4. **Warm Execution & Resource Ceilings:** `warm_allocations_grew == false` (`0` across all admitted queries), `p95_us <= 3.0 * 29.6 = 88.8 us`, and `IndexBytes <= 2.0 * baseline_IndexBytes`.

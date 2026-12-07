# Competing-Binding & Experience Integrity Atlas (`IE01..IE16` · `DV-WM-01C` Stage C2)

- **Suite Disposition:** `17/17` PASS (`16/16` mandatory integrity experiments + `1/1` real `DVRVGEN2` end-to-end positive control).
- **Unit Tests (`cargo test --lib integrity`):** All integrity library invariants verified under `PhysicalOccurrenceGroup`, `ContainmentRelation`, `ScopeRetentionPolicy`, `register_state_sha256`, and `LifecycleViolation`.

## 1. Mandatory Integrity Experiment Matrix (`IE01..IE16` + `PC01`)
| ID | Experiment | Status | Measured Outcome | Positive Control |
|---|---|---|---|---|
| **IE01** | Duplicate witness amplification | **PASS** | 4x duplicate -> 1 group, indep_corr=1.00, g=0.000; 2x disjoint -> 2 groups, g=0.606 | 2 disjoint mentions [0..5] & [30..35] yield indep_corr=2.0 and rescue g=0.606. |
| **IE02** | Cross-class overlapping witness dependence | **PASS** | Title-alias raw=1.567->eff=0.807 (<=1.0, abstained=true); Partial raw=1.458->eff=0.756 (<=1.0, abstained=true) | Single uncontested mention retains exact unattenuated weight. |
| **IE03** | Genuine nested entity preservation | **PASS** | New York [4..12] inside New York Times [4..18]: StrictContainment, title_alias=false, both preserved; real DVRVGEN2 nested_rels=1 | Recurring deferred 'New York Times' rescued to Org and 'New York' rescued to Place without cross-class interference. |
| **IE04** | Incorrect high-confidence anchor | **PASS** | Confident target: SP1 g=0.900 (corrupts) vs SP7_PROV g=0.000 (preserved, D_prop=0); Deferred target: honest D_prop=1 (g=0.900) | SP1 baseline confirms wrong anchor has sufficient logit power to overwrite if unprotected. |
| **IE05** | Repeated incorrect anchor | **PASS** | 3x wrong on confident target -> preserved (g=0.000); 2x wrong + 2x right on deferred -> conflict abstention (abstained=true, g=0.000) | 3x genuine unanimous anchors rescue deferred target cleanly. |
| **IE06** | Conflicting same-surface identities | **PASS** | R=2 CompetingPreserving+SP7 abstained=true (g=0.000) vs MOST_RECENT+SP1 overwrote (g=0.794); 3-vs-1 weak outlier positive control g=1.000 | Strong 3-vs-1 weak outlier (ratio < 0.42) resolves cleanly (g=1.000, non-vacuous abstention). |
| **IE07** | Long-distance legitimate recurrence | **PASS** | Distance=26 sents: DR1_W3 read=0 (deferred) vs DR7_PROV read=1 -> Person (g=0.249) | Local window W=3 confirms span is beyond local contextual reach. |
| **IE08** | Unrelated intervening observations | **PASS** | Slot invariant across 30 unrelated writes: exact match=true; recency_w(dist=1)=0.952 vs recency_w(dist=31)=0.392 | Same-distance no-write vs 30-unrelated-writes yields identical WitnessReadBundle. |
| **IE09** | Structural section transition | **PASS** | PersistentExact rescued CERN across sec 0->2 (g=0.701) vs GlobalResetOnSection lost anchor (g=0.000) | GlobalResetOnSection confirms section boundary triggered hard reset. |
| **IE10** | Scope change without identity change | **PASS** | Persistent g=0.797 (Org), ScopeConditioned g=0.574 (Org), GlobalReset g=0.000 (missed) | ScopeConditioned attenuates cross-section weight cleanly without dropping legitimate rescue. |
| **IE11** | Identity change without scope change | **PASS** | Same sec=0 shift (Place->Person): CompetingBinding abstained=true (g=0.000); GlobalReset fired 0 resets (naive SP1 g=0.797) | Both Place and Person witnesses are retrieved simultaneously in target bundle. |
| **IE12** | Eviction under capacity pressure | **PASS** | R=2: len=2, evictions=6, distinct_classes=2, sha_det=true; R=4: len=4, evictions=4, distinct_classes=3, sha_det=true | Repeated runs yield bitwise identical state SHA-256 hashes. |
| **IE13** | Repeated reads without writes | **PASS** | 100 reads: SHA-256 invariant (2c4aca73b753..), accounting invariant (bytes=5316, allocs=10) | All 100 read deltas matched bitwise. |
| **IE14** | Document reset and reuse | **PASS** | Pre-reset keys=1, post-reset keys=0, witnesses=0, DocB bundle_len=0, g=0.000 | Doc A had active 'vance' anchor before reset. |
| **IE15** | Generation change and state invalidation | **PASS** | Wrong generation_id -> Err(GenerationMismatch); 1-nibble flipped SHA-256 -> Err(GenerationMismatch); Pinned DVRVGEN2 -> Ok | Matching pinned DVRVGEN2 ID + SHA-256 succeeds. |
| **IE16** | Corrected-output feedback prohibition | **PASS** | Pass-2 rescued c0->Org, yet c2 witness_count_read=1 (only frozen c1); strict min_agree=2 blocked feedback cascade (g=0.000) | Under standard SP7, c0 and c2 are both legitimately rescued from frozen c1 alone without feeding back into each other. |
| **PC01** | Real DVRVGEN2 end-to-end positive control | **PASS** | Real DVRVGEN2 cands=65, nonempty_bundles=9, active_interventions=4, disp_flips=2, unit_weight_ok=true | Verified on real frozen DVRVGEN2 scores with zero violations (plus full 486-doc natural corpus rescue audit). |

## 2. Detailed Experiment Findings
### IE01 — Duplicate witness amplification (`PASS`)
- **Result:** 4x duplicate -> 1 group, indep_corr=1.00, g=0.000; 2x disjoint -> 2 groups, g=0.606
- **Mechanism:** 4 duplicate copies at [0..5] collapse to 1 PhysicalOccurrenceGroup (weight <= 1.0, count=1.0 < 2), blocking manufactured corroboration.
- **Positive Control:** 2 disjoint mentions [0..5] & [30..35] yield indep_corr=2.0 and rescue g=0.606.

### IE02 — Cross-class overlapping witness dependence (`PASS`)
- **Result:** Title-alias raw=1.567->eff=0.807 (<=1.0, abstained=true); Partial raw=1.458->eff=0.756 (<=1.0, abstained=true)
- **Mechanism:** Phase B allowed raw cross-class sum > 1.0 from one physical occurrence; Phase C PhysicalOccurrenceGroup caps total weight <= 1.0 across all classes while preserving both competing hypotheses for abstention.
- **Positive Control:** Single uncontested mention retains exact unattenuated weight.

### IE03 — Genuine nested entity preservation (`PASS`)
- **Result:** New York [4..12] inside New York Times [4..18]: StrictContainment, title_alias=false, both preserved; real DVRVGEN2 nested_rels=1
- **Mechanism:** Strict byte containment recorded in ContainmentRelation; neither entity merged into PhysicalOccurrenceGroup nor suppressed by BC1.
- **Positive Control:** Recurring deferred 'New York Times' rescued to Org and 'New York' rescued to Place without cross-class interference.

### IE04 — Incorrect high-confidence anchor (`PASS`)
- **Result:** Confident target: SP1 g=0.900 (corrupts) vs SP7_PROV g=0.000 (preserved, D_prop=0); Deferred target: honest D_prop=1 (g=0.900)
- **Mechanism:** SP7 selective preservation completely shields frozen confident decisions from a single high-confidence wrong anchor; honestly measures propagation to uncorroborated deferred spans.
- **Positive Control:** SP1 baseline confirms wrong anchor has sufficient logit power to overwrite if unprotected.

### IE05 — Repeated incorrect anchor (`PASS`)
- **Result:** 3x wrong on confident target -> preserved (g=0.000); 2x wrong + 2x right on deferred -> conflict abstention (abstained=true, g=0.000)
- **Mechanism:** Repeated wrong anchors cannot override confident frozen predictions under SP7, and trigger abstention when balanced by genuine witnesses.
- **Positive Control:** 3x genuine unanimous anchors rescue deferred target cleanly.

### IE06 — Conflicting same-surface identities (`PASS`)
- **Result:** R=2 CompetingPreserving+SP7 abstained=true (g=0.000) vs MOST_RECENT+SP1 overwrote (g=0.794); 3-vs-1 weak outlier positive control g=1.000
- **Mechanism:** CompetingPreserving preserves both Person and Place under R=2 and abstains cleanly; naive MostRecent+SP1 drops Person and blindly overwrites.
- **Positive Control:** Strong 3-vs-1 weak outlier (ratio < 0.42) resolves cleanly (g=1.000, non-vacuous abstention).

### IE07 — Long-distance legitimate recurrence (`PASS`)
- **Result:** Distance=26 sents: DR1_W3 read=0 (deferred) vs DR7_PROV read=1 -> Person (g=0.249)
- **Mechanism:** Exact witness register carries 'Dr. Elena Vance' across 25 intervening sentences via AQ2_SURNAME_TO_FULLNAME and rescues deferred 'Vance'.
- **Positive Control:** Local window W=3 confirms span is beyond local contextual reach.

### IE08 — Unrelated intervening observations (`PASS`)
- **Result:** Slot invariant across 30 unrelated writes: exact match=true; recency_w(dist=1)=0.952 vs recency_w(dist=31)=0.392
- **Mechanism:** Exact key bucket 'vance' suffers zero associative interference or decay from 30 unrelated entity writes; recency weight is purely a deterministic function of sentence distance.
- **Positive Control:** Same-distance no-write vs 30-unrelated-writes yields identical WitnessReadBundle.

### IE09 — Structural section transition (`PASS`)
- **Result:** PersistentExact rescued CERN across sec 0->2 (g=0.701) vs GlobalResetOnSection lost anchor (g=0.000)
- **Mechanism:** Irrelevant section break does not break entity persistence under exact witness retention.
- **Positive Control:** GlobalResetOnSection confirms section boundary triggered hard reset.

### IE10 — Scope change without identity change (`PASS`)
- **Result:** Persistent g=0.797 (Org), ScopeConditioned g=0.574 (Org), GlobalReset g=0.000 (missed)
- **Mechanism:** Persistent and ScopeConditioned retention strictly dominate GlobalResetOnSection when scope shifts without identity change.
- **Positive Control:** ScopeConditioned attenuates cross-section weight cleanly without dropping legitimate rescue.

### IE11 — Identity change without scope change (`PASS`)
- **Result:** Same sec=0 shift (Place->Person): CompetingBinding abstained=true (g=0.000); GlobalReset fired 0 resets (naive SP1 g=0.797)
- **Mechanism:** Section-reset heuristics fail completely when identity shifts within a single section; CompetingBindingRetention retains both hypotheses and abstains.
- **Positive Control:** Both Place and Person witnesses are retrieved simultaneously in target bundle.

### IE12 — Eviction under capacity pressure (`PASS`)
- **Result:** R=2: len=2, evictions=6, distinct_classes=2, sha_det=true; R=4: len=4, evictions=4, distinct_classes=3, sha_det=true
- **Mechanism:** Under 8 writes to key 'mercury', R=2 and R=4 enforce exact capacity bounds, deterministic SHA-256 state, and minority-class preservation under CompetingPreserving.
- **Positive Control:** Repeated runs yield bitwise identical state SHA-256 hashes.

### IE13 — Repeated reads without writes (`PASS`)
- **Result:** 100 reads: SHA-256 invariant (2c4aca73b753..), accounting invariant (bytes=5316, allocs=10)
- **Mechanism:** Immutable &self reads produce zero register mutations, zero allocations, and bitwise identical state SHA-256 across 100 consecutive queries.
- **Positive Control:** All 100 read deltas matched bitwise.

### IE14 — Document reset and reuse (`PASS`)
- **Result:** Pre-reset keys=1, post-reset keys=0, witnesses=0, DocB bundle_len=0, g=0.000
- **Mechanism:** Clearing and reusing ExactWitnessRegister across documents guarantees zero residual cross-document contamination.
- **Positive Control:** Doc A had active 'vance' anchor before reset.

### IE15 — Generation change and state invalidation (`PASS`)
- **Result:** Wrong generation_id -> Err(GenerationMismatch); 1-nibble flipped SHA-256 -> Err(GenerationMismatch); Pinned DVRVGEN2 -> Ok
- **Mechanism:** Both DocumentMemorySession and execute_document_with_integrity fail closed on any generation ID or SHA-256 mismatch.
- **Positive Control:** Matching pinned DVRVGEN2 ID + SHA-256 succeeds.

### IE16 — Corrected-output feedback prohibition (`PASS`)
- **Result:** Pass-2 rescued c0->Org, yet c2 witness_count_read=1 (only frozen c1); strict min_agree=2 blocked feedback cascade (g=0.000)
- **Mechanism:** ExactWitnessRegister accepts ONLY immutable frozen Pass-1 OperationalCandidate observations; Pass-2 PostCorrectionCandidate outputs cannot re-enter memory.
- **Positive Control:** Under standard SP7, c0 and c2 are both legitimately rescued from frozen c1 alone without feeding back into each other.

### PC01 — Real DVRVGEN2 end-to-end positive control (`PASS`)
- **Result:** Real DVRVGEN2 cands=65, nonempty_bundles=9, active_interventions=4, disp_flips=2, unit_weight_ok=true
- **Mechanism:** Full frozen DVRVGEN2 frontend -> AQ0..AQ7 -> ExactWitnessRegister -> PhysicalOccurrenceGroup executes cleanly with real non-vacuous witness retrieval.
- **Positive Control:** Verified on real frozen DVRVGEN2 scores with zero violations (plus full 486-doc natural corpus rescue audit).


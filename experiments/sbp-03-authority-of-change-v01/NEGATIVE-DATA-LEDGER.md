# Negative Data Ledger (`sbp-03-authority-of-change-v01`)

1. **`H07` Falsifier Triggered (Physical Separation Not Inherently Superior to Calibrated Unified Policy):**
   - Under identical bilinear public features and `[511..514]` training exposure in Stage C, `C5_unified_calibrated` matched `C8_indep_IVF_feasibility` cleanly on harm (`0.0000`), expected utility (`+0.2167` symmetric, `+0.1833` asymmetric), and coverage (`0.2167`, `0.1833`), while beating `C8`'s Brier probability calibration (`0.0058` vs `0.0465`, and `0.0060` vs `0.0392`). Meanwhile linear-only `C5` without conjunction features collapsed to `0.0` coverage, and `C6`/`C7` without feasibility `F` suffered `0.2417 / 0.2667` harm. Thus **functional awareness** of `I, V, F` is essential, NOT physical modularity.
2. **`H10` Scoped Learning Negative (`E10_lightweight_learned` vs `E09_calibrated_chain`):**
   - Across all 3 provenance regimes (`A/B/C`) on fixed evidence features, deterministic `E09_calibrated_chain` achieved `1.0000` accuracy (`0.0000` harm), outperforming `E10_lightweight_learned` (`0.9167` acc, `0.0833` harm) trained on seeds `[511, 522]`. Learned scoring showed zero necessity where explicit provenance/correlation structure suffices.
3. **`H02` Raw Commit-Coverage Gate Defect Exposed:**
   - Under raw commit coverage, `V02_packet_freshness` committed `0.9167` (because it erroneously accepted invalid future/stale claims, `0.4167` harm), whereas `V06` rejected invalid claims (`0.8333` raw coverage, `0.0000` harm, `1.0000` valid-opportunity coverage -> `-0.0833 < -0.02` failing raw coverage gate even at `100%` valid coverage!).
4. **`V05` Unretracted Identity Anchor Harm (`1.0000`):**
   - Adding historical identity anchors without `RETRACT`-aware invalidation (`V05`) recovered `03_hist_valid_id_useful` (`0.0 -> 1.0`) at the direct cost of `1.0000` stale overwrite harm on `04_id_reassignment_invalidates_anchor`.
5. **Proxy & Metadata Failures Preserved (`Stages B & D`):**
   - `E06_source_collapse`: `0.0000` acc on `06_indep_same_source`.
   - `E07_public_dep_graph`: dropped `0.8333 -> 0.5833` (`harm = 0.4167`) when provenance became partial/noisy.
   - `C9_bounded_evidence_req` (`q=0.08`): boosted symmetric utility (`+0.2167 -> +0.4007`) yet reduced asymmetric utility (`+0.1833 -> +0.0997`) when `p_chain < 0.75`.
   - `S3_wb_eviction_flush`: fixed post-eviction stale resurrection (`0.0`) yet suffered `1.0000` stale return on delayed `v1` and post-retraction (`376 B` without watermarks/tombstones).
   - `D3` Information Lower Bound: `< N` bits of authority metadata makes simultaneous `0%` stale return and `100%` valid `v1` recovery impossible across `2^N` patterns.

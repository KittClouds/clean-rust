# Parent Reconciliation & Append-Only Errata (`DV-00A.2R` & `DV-00A.3a`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01`  
**Scope:** Stage `M0.4` narrow append-only clarification of parent discrepancies recorded in `note_0e06a0b9b1864f48` and commission Section 5.4, without modifying parent workspaces (`dv-00a-v01`, `dv-00a-02-contextual-field-v01`, `dv-00a-02r-anatomy-of-admission-v01`, `dv-00a-03a-accessibility-ridge-v01`).

## 1. Five Resolved Parent Discrepancies (Verified Directly Against Frozen Code)

1. **`R5_EXPOSED` Gold-Oracle (`304/320`) vs. Frozen `T01` (`320/320` exact TP):**
   - **Code cause:** In `DV-00A.2R`, `GOLD_ORACLE` used standard 5-class `argmax_{c in 0..5} logits[c]` over `Entity + NonEntity`, which rejects `16` entities whose probability mass splits across entity classes so `p_NE > max_{k in 0..3} p_k` (`304/320` admitted). In `DV-00A.3a` `frontier_and_eval.rs` (`evaluate_treatment_on_docs`, line 1342), admission used binary existence mass **`p_exist = 1.0 - p_NE >= 0.50`** and chose best entity type over `0..4`, admitting **`320/320`** (`T01`). Both numbers are mathematically consistent under their respective decision rules (`stage_m0.rs` verifies this numerically).
2. **Derived-Negative Cap Discrepancy (`4` vs `5` vs `10`):**
   - **Code cause:** In `discriminators.rs` line 151 (`P0` training), non-exact negatives per seeded Acquisition doc are capped at **`4`** (`if neg_added >= 4 { break; }`), producing `592` negatives at `S32`. In `frontier_and_eval.rs` line 1271 (`P6` union `T11` training), non-exact negatives are capped at **`5`** (`if neg_here >= 5 { break; }`), producing `789` negatives. In `controls_ar.rs` line 99 (`NC16`), the text label says `"capped at <=10 per seeded Acquisition doc"`, which strictly holds (`4 <= 10` and `5 <= 10`) while slightly overstating the realized cap (`<= 5`). Append-only precision: actual caps are `4` (`P0`) and `5` (`P6`).
3. **Strength & Scope of Parent Negative Controls (`NC01`, `NC05`, `NC12`, `NC13`, `NC15`):**
   - `NC01` (`perm_hits=0, real_hits=1`) checked only **1** `Eval` document (`Split::Eval[0]`). `DV-00A.3b-M` replaces single-doc smoke checks with full-split permutation verification (`960` docs).
   - `NC13_shuffled_geometry_control` reported `g2_cands=0, g_sham_cands=0` on a single short fixture (`doc 0` had no triggers). Full-panel `AR_FRESH` evaluation confirmed `G_SHAM = 8.33% > G2 = 4.17%`.
   - `NC15` checked feature count (`feat_cnt=32`) rather than permutation/masking invariance; `NC12` checked raw zero-argmax index (`0`) rather than ensuring uncertain ties emit `ENTITY_TYPE_UNKNOWN`. `DV-00A.3b-M` strengthens every control directly.
4. **Scope of `DV-00A.3a` Independent Replay (`INDEPENDENT-REPLAY-RECEIPT.json`):**
   - Parent `NC18` verified deterministic two-run `BF5` SHA-256 identity (`81a0ed90...`) plus independent enumerator span recall (`960/960`), NOT end-to-end scalar vs optimized logistic scoring replay across all models. `DV-00A.3b-M` adds full independent `f64` scalar + finite-difference gradient + `K0..K4` replay.
5. **Original `W7` Run-On Workload (~`25,000` tokens) vs. Revised `W7_long_sent_delimiter`:**
   - During `DV-00A.3a` development, an un-delimited ~`25k`-token single-sentence run-on caused quadratic `C3`/`C4` / sentence-loop stall, and `bench_stage_g.rs` (lines 121-124) replaced `W7` with repeated multi-sentence long-clause text (~`257 B` sentences repeated to `159,398 B`). In `DV-00A.3b-M` Stage M10, **both** are retained: revised `W7_long_sent_delimiter` AND the original adversarial single-sentence ~`25k`-token **`W7_ORIG_RUNON_25K`** executed separately under an explicit bounded iteration/time guard, reported honestly without masking!

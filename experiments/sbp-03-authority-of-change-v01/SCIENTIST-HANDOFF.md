# Scientist Handoff (`SBP-03 · The Authority of Change`)

- **Campaign:** `sbp-03-authority-of-change-v01` (`INDEPENDENT_EXPLORATORY_RESEARCH`, `Qualification: HOLD`)
- **Parent:** `research:run:sbp-02r:firefly4:20261202T0007Z` (preserved untouched along with `SBP-00..SBP-02`).
- **Stage 0 Hygiene:** Immutable streams, deep-copied initial state, reversed execution order, `AttributeError` oracle guard, safe `UNKNOWN` decoding, undefined zero-coverage risk, TOCTOU precondition commit, and `HISTORICAL-SCIENTIFIC-ADDENDUM.md` all verified (`STAGE_0_OK`).

---

## Direct Answers to All 23 Section 18 Scientist Handoff Questions

1. **Can identity remain useful when another field of the same observation is invalid?**
   Only with field-conditioned separation and bounded safety checks (`V06` & `V05` reach `1.0000` on `03_hist_valid_id_useful` vs `V04` `0.0000`); when relation fields are stale (`01_valid_id_stale_rel`), valid identity assists lookup without authorizing relation overwrites (`V06` `0.0000` harm).
2. **When does historical identity information become harmful?**
   Upon **identity reassignment or anchor revocation** without invalidation: `V05` (using unrevoked historical anchors) suffered **`1.0000` stale overwrite harm** on `04_id_reassignment_invalidates_anchor`, whereas retraction-aware `V06` achieved **`0.0000` harm / `1.0000` accuracy**.
3. **Did field-conditioned validity outperform packet-level freshness?**
   Yes in validity accuracy & harm (`V06`: `1.0000` acc / `0.0000` harm vs `V02_packet_freshness`: `0.5833` acc / `0.4167` harm, `noisy_id`), with one explicit caveat: raw commit coverage (`0.8333`) sits below `V02` (`0.9167`) purely because `V02` wrongfully commits invalid future/stale packets (`V06` valid-opportunity coverage = `1.0000`).
4. **Can relevance be separated from coherence?**
   Decisively yes (`Stage B`): on `01_coherent_irrelevant`, `E03_coherence_only` had `harm = 1.0`, `acc = 0.0`, while on `02_orthogonal_valid` it suppressed all valid items (`acc = 0.0`). Target-aligned `E04`/`E09` resolved both (`acc = 1.0000`).
5. **Can dependence be inferred without privileged lineage labels?**
   Partially via content digests and pairwise correlation discounting (`E08`/`E09` achieved `1.0000` acc / `0.0000` harm across `A_public_full`, `B_partial_prov`, and `C_noisy_forged_prov`), YET **NOT unconditionally**: genuine twin histories sharing identical public streams (`TV = 0`) still force `0.50` Bayes error regardless of mechanism (`B1`).
6. **Did source-level deduplication suppress legitimate independent observations?**
   Yes: `E06_source_collapse` scored **`0.0000` accuracy** on `06_indep_same_source` (collapsing 4 independent orthogonal claims from `src_hub` into one vote).
7. **Which evidence representations best preserved dependencies?**
   Combining explicit `public_parent_refs` DAG dedup with pairwise correlation discounting and retraction handling (`E09_calibrated_chain`: `1.0000` across `A/B/C`), whereas provenance-only `E07` fell `0.8333 -> 0.5833` once parent links degraded (`B/C`).
8. **How did late defeaters change justified commitment?**
   On `12_late_defeater` (strong +3 initial stack followed by `RETRACT`), additive/dedup accumulators (`E01`, `E05`) committed harmfully (`1.0000`), while defeater-sensitive `E09` withdrew prior belief (`0.0000` harm).
9. **Did independent arbitration improve risk at matched coverage?**
   Relative to naive/partial baselines (`C3`, `C4`, `C6`), gating all three `I, V, F` jointly (`C8`) eliminated harm (`0.2417 -> 0.0000`). However, **at matched information and bilinear capacity, separated `C8` did NOT beat unified `C5` (`Stage C`)**.
10. **Did calibrated unified policies match or exceed separated mechanisms?**
    **Yes (`H07` falsified on modularity):** Bilinear `C5_unified_calibrated` tied `C8_indep_IVF_feasibility` cleanly on harm (`0.0000`), utility (`+0.2167` / `+0.1833`), and coverage (`0.2167` / `0.1833`), while achieving **`~7-8x` lower Brier calibration error (`0.0058` vs `0.0465` at `p*=0.50`; `0.0060` vs `0.0392` at `p*=0.75`)**.
11. **What role did geometric feasibility play in operational commitment?**
    Indispensable as a **functional gate**, independent of epistemic truth: ignoring `F` (`C6`/`C7`) yielded `0.2417 / 0.2667` harm (`0.0` acc on `IVF_2_valid_infeasible`), while blind feasibility (`IVF_3`) pushed invalid updates with **`1.0000` harm**.
12. **Could a valid proposal become unjustified before execution?**
    Yes: across all 5 `TOCTOU` conditions (`T1..T5`, `600` trials), blind execution caused `1.0000` stale harm, whereas `atomic_commit_if_valid` verifying `(version_preconditions, retractions, feasibility)` caught **`1.0000`** with `0.0000` mutation.
13. **When did abstention reflect genuine uncertainty rather than excessive conservatism?**
    Genuine uncertainty: `TV=0` twin-history pairs (`0.50` forced Bayes error) and `B4`/`C4` ambiguous/overlap infeasibles (`DEFER` until `C9` probe resolves margin). Excessive conservatism: linear-only `C5` without conjunction terms (`0.0` coverage despite `+0.2167` realizable utility) and metadata-starved `D3` `SOUND` abstention when capacity `< N`.
14. **Did bounded evidence acquisition improve commitment sufficiently to justify its cost?**
    **Conditionally on utility ratio `(B, C)` vs `q`:** At symmetric `p*=0.50` (`q=0.08`), `C9_bounded_evidence_req` nearly doubled expected utility (`+0.2167 -> +0.4007`) and coverage (`0.2167 -> 0.4167`) at `0.0000` harm; at stricter `p*=0.75`, thresholding hurt net coverage (`0.1083`, utility `+0.0997`).
15. **Which operations required explicit version authority?**
    Delayed/out-of-order packets (`05_valid_current_arriving_late`, `D1 step 6`), identity anchor reassignment (`04_id_reassignment`), `TOCTOU` pre-commit checks (`C5`), distinguishing same-value reissue (`v4` in `D1 step 8`) from stale replay (`v1`), and safe unreplaced retractions (`12`, `D1 step 7`).
16. **Could supersession integrity survive payload eviction?**
    Yes if lightweight **version watermarks + tombstones** remain retained (`S4` `616 B`, `S5` `628 B`: `0.0000` stale return after payload eviction); note write-back flush alone (`S3`, `376 B`) stops eviction resurrection (`0.0`) yet fails delayed `v1` & post-retraction (`1.0000` stale)!
17. **What happened when authority metadata itself was evicted?**
    Across all `256 = 2^8` binary supersession states (`D3`), retaining `cap < N` authority bits forced an unavoidable dichotomy: optimistic fallback suffered `0.5000..0.1250` stale resurrection, whereas sound fallback cut valid `v1` recovery coverage linearly (`cap / N`).
18. **What is the minimum demonstrated computational machinery required to avoid stale resurrection?**
    `S4`/`S5`: per-key monotonic `version_watermark` (`8 B/key`, `+1 bit` tombstone if distinguishing unreplaced retraction cleanly) + explicit `UNKNOWN_SUPERSEDED` response when `backing_ver < watermark`, bounded by the `>= N` bit lower bound across `2^N` independent eviction configurations.
19. **Which mechanisms required learning, if any?**
    Zero necessity in `Stage B` (`E09` `1.0000` > `E10_learned` `0.9167`) or deterministic `Stage A/D`. In `Stage C`, calibrated nonlinear conjunction weights (`C5` bilinear logistic) were needed ONLY if implementing unified scoring instead of factored rules (`C8`), highlighting functional conjunction vs hand-coding tradeoff.
20. **Which findings were mathematical, computational, epistemic, or resource limitations?**
    - *Mathematical:* Likelihood-odds chain (`2.22e-16`), deterministic copy `LLR=0`, Bayes utility `p >= C/(B+C)`.
    - *Epistemic:* `TV=0` hidden twins (`0.50` Bayes error), `C9` `EVSI` boundary.
    - *Resource:* `2^N` authority metadata lower bound (`D3`), `+252 B` metadata cost (`S5` vs `S1`).
    - *Computational:* Conjunction non-separability defeating naive linear unified `C5`.
21. **Which hypotheses survived, failed, or require reformulation?**
    - *Survived / Supported:* `H02` (valid-opportunity caveat), `H03` (with correlation discounting), `H12` (bounded by `2^N`), `C2-05` (as functional separation).
    - *Falsified on Modular Premise:* `H07` (bilinear unified `C5` matches utility/harm & beats Brier `0.0058 < 0.0465`).
    - *Scoped No-Need:* `H10` (deterministic structured rules match/beat tested small learners).
22. **What unexpected discoveries emerged?**
    (a) Flush-on-eviction `S3` stops eviction resurrection (`0.0`) yet still breaks `100%` under delayed packets and unreplaced retractions without version watermarks/tombstones; (b) linear `C5` collapsed to `0.0` coverage on `IVF` conjunction until given bilinear interaction features, upon which unified `C5` tied `C8` cleanly with `8x` lower Brier; (c) raw commit coverage can invert gate checks when baselines illegally over-commit!
23. **What should FIREFLY investigate next?**
    Within Camp II boundaries (subject to separate owner GO): compressed sound monotone invalidation summaries under tight authority memory budgets (`< N` slots sacrificing partial coverage gracefully without stale return), or moving carefully toward `EVSI`-optimal evidence acquisition & bounded adaptive memory/composition experiments.

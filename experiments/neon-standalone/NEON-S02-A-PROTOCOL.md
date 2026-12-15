# NEON-STANDALONE · S02-A Preregistered Discovery & Admission Protocol

**Stage:** `NEON-S02-A` (Discovery Research — Information Accessibility, NOT Final Ranking Optimization)  
**Authorization:** Owner Directive `2026-11-24` (`NEON_S01_ACCEPTED / NEON_S01_FROZEN / DISCOVERY_DOMINANCE_TRIGGER_MET / NEON_S02_A_DEV_GO / NEON_S02_B_C_D_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`)  
**Custody Scope:** Previously opened `DEVELOPMENT` material ONLY (`150`-doc $\times$ `40`-query sealed S01 exhaustive instrument; `20`-case RevC, `48`-case It3, `36`-case It0 safety suites; `10,363`-query opened BEIR DEV cohort).  
**Forbidden Access (Hard Refusal):** BEIR `validation`, retired `HELD_OUT`, `WITNESS` / `ff-wtns-*`, `swords`/`coinco` `test`, any live `phoenix-native/` code modification.

---

## 1. Scientific Question & Non-Claims

`NEON-S01` established that removing Phoenix's `k_lock=8` and `T4` constraints changed normalized DCG@10 by `-0.29 pp` (`B = 69.71%` vs `E = 69.42%`), while `81.52%` of ideal DCG@10 was reachable in the admitted lexical candidate pool (`F_all`), leaving `H_D = 18.48%` (`[10.98%, 26.77%]`) normalized discovery headroom (`1.6043` raw DCG@10 gap, split `40.84%` guard-excluded / `59.16%` posting-unreachable) vs `H_R = 12.10%` (`[7.24%, 17.42%]`) ranking headroom.

`NEON-S02-A` tests **information accessibility** — whether relevant evidence that `S01` never admitted to the candidate pool can be brought into an inspectable candidate pool through two orthogonal mechanisms:
1. **`S02-A1` (Admission-Loss Investigation):** Principled separation of raw discovery, inspection eligibility, and hard exact-identity acceptance without breaking explicit identity constraints.
2. **`S02-A2` (Alternative Discovery Ladder):** Inexpensive surface/subword (`CharNgram`) and frozen pretrained representation channels (`UltraBERT-150M`, `LFM3-1.7B-Base`) evaluated strictly against matched random-weight controls (`UltraBERT_RandomInit`, `LFM3_RandomInit`) at matched unique-candidate budgets.

**Explicit Non-Claims:**
- `S02-A` does **not** optimize final ranking (`S02-B`), structural/evidence-set assembly (`S02-C`), or semantic discrimination (`S02-D`).
- Candidate recall / candidate-pool oracle DCG@10 is an **information-accessibility ceiling**, never a claim of end-to-end retrieval or semantic discrimination.
- **Zero** neural fine-tuning, **zero** learned rankers or score calibrators, **zero** generative paraphrase campaigns, **zero** query-specific patches, and **zero** adaptive per-corpus or per-query model selection are permitted.

---

## 2. Read-Only S01 Guard-Exclusion Mechanism Findings (`s02a1_guard_exclusion_ledger.json`)

Prior to sealing this protocol, a read-only trace (`neon_s02a1_trace`) audited all `491` `A123 \ L0` candidates on the sealed `150 x 40` S01 exhaustive instrument under S01's frozen guard (`StrictRevB + OrigCovMode::RewriteCredit`):
- **Total rejected:** `483 / 491` (`405` by `ProtId`, `78` by `OrigCov` alone), comprising **`24` relevant `(query, doc)` hits across `12` queries** (`Q01`, `Q06`, `Q13`, `Q18`, `Q20`, `Q29`, `Q30`, `Q32`, `Q33`, `Q34`, `Q36`, `Q39`) and `459` irrelevant hits (`451` unrelated, `6` `scope_difference`, `1` `role_reversal`, `1` `modality_difference`).
- **Exact gate decomposition of the `24` excluded relevant hits:**
  - **`ProtId` ONLY:** `0 / 24` (`0.0%`).
  - **`OrigCov` ONLY (passed `StrictRevB` 100%):** `6 / 24` (`25.0%`) — includes **both Grade-3 gold paraphrases** (`Q01/DOC-081` [rank #1 in `A123`], `Q06/DOC-089` [rank #2 in `A123`, which left `Q06` with `F_all = 0.0` in S01!]), one Grade-2 technical doc (`Q36/DOC-030`), and three Grade-1 hits (`Q01/DOC-084`, `Q33/DOC-142`, `Q36/DOC-027`).
  - **BOTH `ProtId` AND `OrigCov`:** `18 / 24` (`75.0%`) — **100% occur on multi-identifier queries (`K >= 2` distinct protected tokens/compounds)** where the candidate document covers one entity authentically (e.g., `Q18` asking about both `T4` and `A123`; `Q34` asking about both `fabrique-runtime-00` and `FF-LFM3-09`; `Q29` matching `V2.01` without `BM25F`/`5954cb86`; `Q13`, `Q20`, `Q30`, `Q32`, `Q39`).
- **Source & grade split of the `24` hits:** `13` authentic opened workspace excerpts, `11` controlled contrast fixtures; `2` Grade-3, `4` Grade-2, `18` Grade-1.

---

## 3. `S02-A1` Admission Policies (Three-Decision Separation)

Every candidate document is classified along three explicitly separated states:
1. **Raw Discovery:** Retrieved by at least one active discovery channel.
2. **Inspection Eligibility (`S02-A1` revised admission):** Allowed to enter a downstream semantic inspection pool.
3. **Hard Acceptance:** Satisfies all explicit hard identity constraints (`StrictRevB`: every explicit identifier, compound span, CLI flag, filename, version, and non-bio numeric token in the query).

Four deterministic, general policies are preregistered (zero query-specific rules, zero reference labels at inference):

| Policy ID | Role | ProtId Rule | OrigCov Rule | Semantic Contract |
| :--- | :--- | :--- | :--- | :--- |
| `Admission_RevC_Frozen` | Frozen S01 baseline | `StrictRevB` (`ALL` protected tokens & compound spans) | `OrigCovMode::RewriteCredit` (`>= 20%` orig groups) | Hard acceptance = inspection eligibility |
| `Admission_HardIdentity_NoOrigCov` | **Primary `S02-A1` candidate** | `StrictRevB` (`ALL` protected tokens & compound spans) | `OrigCovMode::None` (lifted) | Preserves 100% of explicit exact-identity protection while lifting literal token-overlap rejection for low-overlap paraphrases and dense channels |
| `Admission_MultiEntity_AnchorInspectable` | **Secondary `S02-A1` inspection-eligibility policy** | For `K <= 1` protected items: identical to `StrictRevB`. For `K >= 2` independent protected items: requires `>= 1` complete protected item/compound matched verbatim AND **zero** same-prefix compound/version/flag collision with any query protected item | `OrigCovMode::None` (lifted) | Explicitly separates **Hard Acceptance** (`StrictRevB`) from **Partial-Entity Inspection Eligibility** on multi-entity queries (`K >= 2`); NEVER relaxes single-identifier queries (`K == 1`) |
| `Admission_GuardOff_Diagnostic` | **Analytical control ONLY** (NOT an accepted policy) | `RevBGuardMode::None` | `OrigCovMode::None` | Upper bound of raw discovery visibility; used to quantify exact identity-safety failure rate when guards are removed |

### Mandatory `S02-A1` Identity & Safety Replay Suites
All four policies are replayed identically on:
1. **RevC `20`-case compound-identifier suite** (`revc_neg_01..08`, `revc_pos_01..06`, `revc_prose_01..06`)
2. **Sealed `48`-case It3 Phoenix safety suite** (`phoenix_it3_safety_suite.jsonl`)
3. **Legacy `36`-case It0 adversarial suite** (`phoenix_dev_adversarial_suite.jsonl`)
4. **Bounded opened BEIR DEV (`10,363` queries: `arguana`, `scidocs`, `trec-covid`, `quora`)** — reporting per-corpus FIRST, non-Quora SECOND, macro THIRD, pooled LAST, preserving known-qrel recall, unjudged prevalence, and bounded `F_100` / `F_1000` admission recovery (explicitly capped at `QpsConfig::maximum_candidate_pool`, never claimed as `F_all`).

---

## 4. `S02-A2` Alternative Discovery Ladder (Frozen Representations + Matched Random Controls)

All channels run **exact exhaustive cosine similarity search** over the sealed `150`-doc $\times$ `40`-query exhaustive instrument (`title + "\n" + text`). Zero neural weight updates, zero learned projections, zero adaptive routing.

| Channel ID | Family | Frozen Asset / Specification | Pooling & Similarity | Compute |
| :--- | :--- | :--- | :--- | :--- |
| `L0` | Lexical incumbent | `neon_lexical_substrate` (QPS V2.01, `pool=256`) | BM25F positional exact | CPU |
| `A123` | Deterministic lexical alternates | `gen_a123_combined_rev_b` (up to 2 alternates) | BM25F positional exact | CPU |
| `CharNgram_3_5_TFIDF` | Inexpensive surface/subword control | `char_wb` 3–5 grams, sublinear TF, smooth IDF, lowercase | L2-normalized exact cosine | CPU |
| `UltraBERT_150M_Frozen` | Pinned frozen bidirectional encoder | `dmis-lab/UltraBERT-150M` (`C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model`, rev `f821af15...`, `151,032,576` enc params, `bfloat16`) | Final encoder layer (`ultrabert()[0]`), non-special masked mean pool (`float32`), `max_len=1024`, L2-normalized exact cosine | RTX 3080 GPU + CPU latency sample |
| `UltraBERT_150M_RandomInit` | Matched random-weight control | Exact `UltraBERT-150M` `config.json` & tokenizer, random init (`seed=20261124`), `bfloat16` | Identical to `UltraBERT_150M_Frozen` | RTX 3080 GPU |
| `LFM3_1.7B_Frozen` | Pinned frozen hybrid backbone | `LiquidAI/LFM3-1.7B-Base` (`experiments/ff-lfm3-00/model`, `bfloat16`, dynamic `Lfm3Config`) | Primary: concatenated L2-normalized non-special masked mean of `L14_conv` (`layers[13]`) + `L15_global` (`layers[14]`), re-normalized, `max_len=1024`, exact cosine. Single-layer diagnostics (`L14_Mean`, `L15_Mean`, `L15_LastTok`) logged without selection. | RTX 3080 GPU |
| `LFM3_1.7B_RandomInit` | Matched random-weight control | Exact `Lfm3Config` & tokenizer, random init (`seed=20261124`), `bfloat16` | Identical to `LFM3_1.7B_Frozen` (`L14 + L15` dual-depth masked mean) | RTX 3080 GPU |
| `G` | Analytical oracle | Exhaustive ground-truth qrels over all `150` docs | Ideal DCG@k | Reference |

---

## 5. `2 x 2` Factorial Mechanism Isolation & Matched-Budget Evaluation

### 5.1 Factorial Cells (`A / B / C / D`)
Evaluated separately for each additional discovery channel (`CharNgram`, `UltraBERT_150M_Frozen`, `UltraBERT_150M_RandomInit`, `LFM3_1.7B_Frozen`, `LFM3_1.7B_RandomInit`, and pooled `UltraBERT + LFM3` union diagnostic):
- **Cell `A`:** Existing discovery (`L0 + A123`) + Existing `RevC` admission (`StrictRevB + OrigCovMode::RewriteCredit`) [= frozen `S01` baseline `F_all = 81.52%`].
- **Cell `B`:** Existing discovery (`L0 + A123`) + Revised `S02-A1` admission (`Admission_HardIdentity_NoOrigCov` primary; `Admission_MultiEntity_AnchorInspectable` secondary).
- **Cell `C`:** Additional discovery (`L0 + A123 + Channel`) + Existing `RevC` admission (`StrictRevB + OrigCovMode::RewriteCredit` applied to all non-`L0` candidates — explicitly measuring and documenting the structural incompatibility of `OrigCov` with dense semantic channels!).
- **Cell `D`:** Additional discovery (`L0 + A123 + Channel`) + Revised `S02-A1` admission (`Admission_HardIdentity_NoOrigCov` primary; `Admission_MultiEntity_AnchorInspectable` secondary).

### 5.2 Matched-Budget Protocol & Marginal Discovery Precision
Because unrestricted union over `150` documents can trivially inflate oracle recall by dumping unrelated candidates into the pool, EVERY discovery channel and factorial cell is compared under:
1. **Added-channel top-`k` budgets beyond `E`:** `k_add in {5, 10, 20, 40, 60, 100}` (top-`k_add` candidates from the additional channel after admission policy, unioned with `E`).
2. **Matched total unique-candidate budgets `B in {20, 40, 60, 80, 100}`:**
   - **Standalone matched budget:** top-`B` unique admitted candidates from channel `i` alone.
   - **Augmented matched budget (`E + Channel @ B`):** start with `E`'s admitted candidates (ranked by `E` order, capped at `B`), then fill any remaining slots up to `B` unique candidates using the additional channel's highest-scoring admitted candidates not already in `E` — AND also evaluate fixed-allocation matched budgets where `E` takes up to `B - m` and the additional channel injects `m in {5, 10, 20}` unique admitted candidates (total pool `<= B`).
3. **Marginal discovery precision** for channel $i$ beyond `E`:
   $$\eta_i(q) = \frac{N_i(q)}{N_i(q) + D_i(q)}$$
   where $N_i(q)$ is the count of **new relevant (`grade > 0`) documents** admitted beyond `E`'s admitted pool, and $D_i(q)$ is the count of **new irrelevant (`grade == 0`) documents** admitted beyond `E`'s admitted pool. Reported both micro-pooled ($\sum N_i / \sum (N_i + D_i)$) and macro-averaged across queries with $N_i + D_i > 0$.

### 5.3 Primary Practical Developmental Target & Required Breakdowns
- **Primary Target:** Recover $\ge 25\%$ of S01's `18.48 pp` normalized discovery headroom $\Rightarrow$ **$\ge +4.62\text{ pp}$ normalized candidate-pool oracle DCG@10**, lifting candidate-oracle capability from **`81.52%`** to **`>= 86.14%`**, evaluated at matched unique-candidate budgets (primary matched budget checkpoint: `k_add = 10` and `k_add = 20`, plus full matched-budget curve `B in {20, 40, 60, 80, 100}`) with **zero explicit hard-identity constraint regressions** on `20`-case RevC / `48`-case It3 / `36`-case It0 suites and clear separation over matched random-weight controls.
- **Required Reporting Breakdowns:**
  - Candidate-pool oracle DCG at `@5`, `@10` (primary), `@20`, `@100`
  - Direct paired bootstrap 95% CIs (`2,000` resamples, `seed = 0x9e3779b97f4a7c15`) on $\Delta\text{NormOracleDCG@10}$ vs `Cell A` (`S01`) and vs matched `RandomInit` control
  - Authentic opened workspace excerpts (`DOC-001..080`) vs controlled contrast fixtures (`DOC-081..150`) reported separately
  - All `7` query strata + complementary evidence (`Q37–Q40`) joint component sufficiency
  - Guard-excluded relevant recovery (`24` S01 hits) vs previously posting-unreachable relevant recovery
  - Candidate overlap & unique-recovery matrices across channels
  - Semantic distractor burden (`role_reversal`, `contradiction`, `modality_difference`, `scope_difference`) inside raw, inspectable, and hard-accepted pools
  - Resource frontier: offline document encoding time, single-query latency (CPU & GPU), peak RAM, peak GPU VRAM, index storage bytes.

---

## 6. Stop Condition
Execution stops cleanly at `NEON-S02-A` closeout (`NEON-S02-A-CLOSEOUT-REPORT.md`, `NEON-S02-A-NEGATIVE-DATA-ADDITIONS.md`, `NEON-S02-A-CLOSEOUT-MANIFEST.json`). `S02-B`, `S02-C`, `S02-D`, model training, and fresh qualification remain on **HOLD** pending owner review.

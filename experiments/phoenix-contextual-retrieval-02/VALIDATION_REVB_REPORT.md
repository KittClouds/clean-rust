# Phoenix / QPS Iteration 2 — `RevB` Single-Shot `VALIDATION` Report

**Primary Qualification Verdict (`RevB_Strict_OrigCov_RewriteCredit` vs `L0_literal`):** **`POSITIVE REPLICATION (5 / 5 Pre-Registered Criteria Passed)`**  
**Execution Mode & Stop Rule:** Executed **exactly once** on the previously unopened `VALIDATION` partition (`3,554` judged queries across 4 corpora; buckets `60..79`). **Zero parameters or safety rules were modified before or after execution. `HELD_OUT` remains completely unopened. `phoenix-native/` (`phoenix-lexical-qps` V2.01) is unmodified.** Both V1 (`22/22` hashes) and `RevB` (`27/27` hashes) frozen lineages were cryptographically verified unchanged before and after execution.

- **Pre-Registration Record:** [VALIDATION_PREREGISTRATION.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/VALIDATION_PREREGISTRATION.json) (`SHA-256: a6302d3e694d55a7c14aaa1f2e69ae42dd7371b10838c52329f46d830be1c551`)
- **Archived Execution Receipt:** [VALIDATION_EXECUTION_RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/VALIDATION_EXECUTION_RECEIPT.json) (`SHA-256: 240830480dd2bad0eabdb769259dad84e6b855b9adea7fc266e87697437b91e2`)
- **Full Raw Validation Results:** [rev_b_validation_eval.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/results/rev_b_validation_eval.json) (`SHA-256: 7bc16eb3cc01d0887fe8e9e4e6499f6bc4ccebc6953a6636b1cbde95edd1eadb`)

---

## 1. Pre-Registered Primary Qualification Verdict (`RevB_Strict_OrigCov_RewriteCredit`)

| Criterion | Pre-Registered Rule | Observed on `VALIDATION` (`3,554` Queries) | Status |
| --- | --- | --- | :---: |
| **C1** | Positive aggregate net relevant `@10` | **`+74`** (`+80` recovered / `-6` displaced; `3,298 -> 3,372`) | **PASS** |
| **C2** | Positive aggregate net relevant `@100` | **`+111`** (`+118` recovered / `-7` displaced; `4,612 -> 4,723`) | **PASS** |
| **C3** | Positive aggregate `Hit@10` improvement | **`+0.015476`** (`0.748171 -> 0.763647`, `+1.55 pp`) | **PASS** |
| **C4** | Non-negative combined net `@10` and `@100` across non-Quora corpora (`arguana + trec-covid + scidocs`, `495` queries) | **`+2` net `@10`** (`+3 / -1`) and **`+10` net `@100`** (`+14 / -4`) | **PASS** |
| **C5** | Zero newly introduced protected-ID or original-coverage adversarial failures on existing safety suite | `8 / 8` positive retained, **`0 / 28`** negative adversarial pulls (`0 / 7` exact-ID, `0 / 4` reversed roles incl. `phx_dev_16`), **`0 / 12`** negative targeted counterexample admissions | **PASS** |

**Explicit Quora-Dominance Disclosure:** The favorable pooled micro outcome is **strongly dominated by `quora`**, which represents **`86.07%` (`3,059 / 3,554`)** of the `VALIDATION` queries and accounts for **`97.30%` (`72 / 74`) of aggregate net relevant `@10` gain** and **`90.99%` (`101 / 111`) of aggregate net relevant `@100` gain**. Across the 3 non-Quora corpora combined (`495` queries), `Hit@10` remained flat (`0.488889 -> 0.488889`), while net relevant counts were strictly non-negative on every corpus (`arguana +0/+0`, `trec-covid +1/+10`, `scidocs +1/+0`).

---

## 2. Retrieval Quality: Pooled Micro, Macro Across 4 Corpora, Non-Quora Combined, and Per-Corpus

### 2.1 Aggregate Micro, Non-Quora Combined, and Unweighted Macro Comparison

| Slice / Aggregation | Arm (`Role`) | Queries (`Trig`, `Rate`) | Rel `@10` (`+Rec / -Disp = Net`) | Rel `@100` (`+Rec / -Disp = Net`) | `qnp@10` (`/q`, `/rec`) | `qnp@100` (`/q`, `/rec`) | `Hit@10` | `Rec@10` | `Rec@32` | `Rec@100` | `MRR@10` |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Pooled Micro** (`all 4 corpora`) | `L0_literal` *(Incumbent)* | `3,554` (`0`, `0.00%`) | `3,298` (`+0 / -0 = +0`) | `4,612` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.748171 | 0.680679 | 0.763788 | 0.830231 | 0.579319 |
| **Pooled Micro** (`all 4 corpora`) | **`RevB_Strict`** *(Primary)* | `3,554` (`1,747`, `49.16%`) | **`3,372` (`+80 / -6 = +74`)** | **`4,723` (`+118 / -7 = +111`)** | **`273` (`0.0768`, `3.413`)** | **`3,557` (`1.0008`, `30.144`)** | **0.763647** | **0.696760** | **0.784816** | **0.848303** | **0.581014** |
| **Pooled Micro** (`all 4 corpora`) | `RevB_Bio` *(Diagnostic)* | `3,554` (`1,747`, `49.16%`) | `3,372` (`+80 / -6 = +74`) | `4,726` (`+123 / -9 = +114`) | `273` (`0.0768`, `3.413`) | `3,563` (`1.0025`, `28.967`) | 0.763647 | 0.696760 | 0.784818 | 0.848305 | 0.581014 |
| **Non-Quora Combined** (`arguana+covid+scidocs`) | `L0_literal` *(Incumbent)* | `495` (`0`, `0.00%`) | `337` (`+0 / -0 = +0`) | `821` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.488889 | 0.361167 | 0.515195 | 0.611199 | 0.201118 |
| **Non-Quora Combined** (`arguana+covid+scidocs`) | **`RevB_Strict`** *(Primary)* | `495` (`175`, `35.35%`) | **`339` (`+3 / -1 = +2`)** | **`831` (`+14 / -4 = +10`)** | **`17` (`0.0343`, `5.667`)** | **`207` (`0.4182`, `14.786`)** | **0.488889** | **0.361573** | **0.516009** | **0.611222** | **0.201141** |
| **Non-Quora Combined** (`arguana+covid+scidocs`) | `RevB_Bio` *(Diagnostic)* | `495` (`175`, `35.35%`) | `339` (`+3 / -1 = +2`) | `834` (`+19 / -6 = +13`) | `17` (`0.0343`, `5.667`) | `213` (`0.4303`, `11.211`) | 0.488889 | 0.361573 | 0.516018 | 0.611236 | 0.201141 |
| **Macro Avg** (`unweighted mean, 4 corpora`) | `L0_literal` *(Incumbent)* | mean trig `0.00%` | mean net `+0.00` | mean net `+0.00` | mean `0.0000/q` | mean `0.0000/q` | 0.656359 | 0.350794 | 0.445039 | 0.519531 | 0.425577 |
| **Macro Avg** (`unweighted mean, 4 corpora`) | **`RevB_Strict`** *(Primary)* | mean trig `59.58%` | **mean net `+18.50`** | **mean net `+27.75`** | **mean `0.0696/q`** | **mean `0.6771/q`** | **0.660854** | **0.355739** | **0.451718** | **0.525091** | **0.426082** |
| **Macro Avg** (`unweighted mean, 4 corpora`) | `RevB_Bio` *(Diagnostic)* | mean trig `59.58%` | mean net `+18.50` | mean net `+28.50` | mean `0.0696/q` | mean `0.8437/q` | 0.660854 | 0.355739 | 0.451845 | 0.525276 | 0.426082 |

*(Note on `qnp` metrics: BEIR qrels are incomplete; `qnp` admissions measure unjudged or non-positive candidate pulls per query and per recovered relevant document and do NOT establish a universal precision guarantee.)*

### 2.2 Per-Corpus Breakdown (`arguana`, `quora`, `trec-covid`, `scidocs`)

| Corpus (`Queries`, `Trig`, `Rate`) | Arm | Rel `@10` (`+Rec / -Disp = Net`) | Rel `@100` (`+Rec / -Disp = Net`) | `qnp@10` (`/q`, `/rec`) | `qnp@100` (`/q`, `/rec`) | `Hit@10` | `Rec@100` | `MRR@10` | Guard Checked / Rej (`Prot` / `OrigCov`, `Q_rej`) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **`arguana`** (`295`, `0`, `0.00%`) | `L0` / `RevB_Strict` / `RevB_Bio` | `151` (`+0 / -0 = +0`) | `243` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.511864 | 0.823729 | 0.164177 | `0 / 0` (`0 / 0`, `0`) |
| **`quora`** (`3,059`, `1,572`, `51.39%`) | `L0_literal` | `2,961` (`+0 / -0 = +0`) | `3,791` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.790127 | 0.865674 | 0.640519 | `0 / 0` (`0 / 0`, `0`) |
| | **`RevB_Strict`** *(Primary)* | **`3,033` (`+77 / -5 = +72`)** | **`3,892` (`+104 / -3 = +101`)** | **`256` (`0.0837`, `3.325`)** | **`3,350` (`1.0951`, `32.212`)** | **0.808107** | **0.886667** | **0.642484** | **`127,521 / 28,001` (`6,370 / 21,631`, `871`)** |
| | `RevB_Bio` *(Diagnostic)* | `3,033` (`+77 / -5 = +72`) | `3,892` (`+104 / -3 = +101`) | `256` (`0.0837`, `3.325`) | `3,350` (`1.0951`, `32.212`) | 0.808107 | 0.886667 | 0.642484 | `127,521 / 28,001` (`6,370 / 21,631`, `871`) |
| **`trec-covid`** (`9`, `9`, `100.00%`) | `L0_literal` | `49` (`+0 / -0 = +0`) | `288` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.888889 | 0.080781 | 0.661111 | `0 / 0` (`0 / 0`, `0`) |
| | **`RevB_Strict`** *(Primary)* | **`50` (`+1 / -0 = +1`)** | **`298` (`+13 / -3 = +10`)** | **`1` (`0.1111`, `1.000`)** | **`5` (`0.5556`, `0.385`)** | **0.888889** | **0.082027** | **0.661111** | **`849 / 141` (`141 / 0`, `8`)** |
| | `RevB_Bio` *(Diagnostic)* | `50` (`+1 / -0 = +1`) | `301` (`+18 / -5 = +13`) | `1` (`0.1111`, `1.000`) | `11` (`1.2222`, `0.611`) | 0.888889 | 0.082768 | 0.661111 | `849 / 0` (`0 / 0`, `0`) |
| **`scidocs`** (`191`, `166`, `86.91%`) | `L0_literal` | `137` (`+0 / -0 = +0`) | `290` (`+0 / -0 = +0`) | `0` (`0.000`, `—`) | `0` (`0.000`, `—`) | 0.434555 | 0.307941 | 0.236500 | `0 / 0` (`0 / 0`, `0`) |
| | **`RevB_Strict`** *(Primary)* | **`138` (`+2 / -1 = +1`)** | **`290` (`+1 / -1 = +0`)** | **`16` (`0.0838`, `8.000`)** | **`202` (`1.0576`, `202.000`)** | **0.434555** | **0.307941** | **0.236558** | **`13,468 / 657` (`632 / 25`, `15`)** |
| | `RevB_Bio` *(Diagnostic)* | `138` (`+2 / -1 = +1`) | `290` (`+1 / -1 = +0`) | `16` (`0.0838`, `8.000`) | `202` (`1.0576`, `202.000`) | 0.434555 | 0.307941 | 0.236558 | `13,468 / 657` (`632 / 25`, `15`) |

- **Diagnostic Companion Observation (`RevB_Bio`):** `RevB_Bio` is strictly identical to `RevB_Strict` on `arguana`, `quora`, and `scidocs`, and identical at `@10` on `trec-covid` (`+1`). On `trec-covid` `@100` (`9` queries), `RevB_Bio` admitted `+3` additional net relevant documents (`+13` vs `+10`) alongside `+6` `qnp@100` admissions (`11` vs `5`). Per pre-registration, `RevB_Bio` is a diagnostic only and is not selected post-hoc.

---

## 3. True End-to-End & Stage 3 Latency (Including `SciDocs` Long-Document Regression)

Measured sequentially in Rust (`rev_b_validation_eval.exe --release`, `index_build_seconds = 14.67s`):

### 3.1 Pooled & Per-Corpus End-to-End Amortized Latency (`us`)

| Scope (`Queries`) | `L0_literal` (`med / p95 / p99 / mean us`) | **`RevB_Strict` Primary** (`med / p95 / p99 / mean us`) | `RevB_Bio` Diagnostic (`med / p95 / p99 / mean us`) | `RevB_Strict` Median Delta vs `L0` |
| --- | --- | --- | --- | ---: |
| **Pooled All** (`3,554`) | `13,827.1 / 25,808.4 / 31,202.6 / 13,833.2` | **`14,734.2 / 27,615.2 / 37,630.9 / 15,079.6`** | `14,718.3 / 27,608.3 / 37,630.9 / 15,056.7` | **`+907.1 us` (`+0.91 ms`)** |
| `arguana` (`295`, `0` trig) | `5,236.4 / 6,222.7 / 6,589.8 / 5,161.1` | `5,236.4 / 6,222.7 / 6,589.8 / 5,161.1` | `5,236.4 / 6,222.7 / 6,589.8 / 5,161.1` | `+0.0 us` |
| `quora` (`3,059`, `1,572` trig) | `15,134.0 / 26,381.5 / 31,964.3 / 15,460.1` | **`16,187.8 / 28,248.3 / 38,395.4 / 16,641.2`** | `16,165.1 / 28,248.3 / 38,380.1 / 16,616.6` | **`+1,053.8 us` (`+1.05 ms`)** |
| **`scidocs`** (`191`, `166` trig) | `1,194.1 / 1,982.8 / 2,202.2 / 1,179.7` | **`5,295.9 / 7,670.2 / 9,380.2 / 4,752.5`** | `5,306.2 / 7,344.6 / 10,439.2 / 4,703.4` | **`+4,101.8 us` (`+4.10 ms`, `4.44x`)** |
| **`trec-covid`** (`9`, `9` trig) | `13,136.7 / 22,940.1 / 22,940.1 / 13,657.0` | **`27,140.1 / 36,210.9 / 36,210.9 / 28,593.7`** | `27,520.2 / 36,825.7 / 36,825.7 / 28,941.3` | **`+14,003.4 us` (`+14.00 ms`, `2.07x`)** |

### 3.2 Stage-by-Stage & Stage 3 (`ProtGuard + OrigCov + Merge`) Latency Separately (`us`)

| Stage / Scope | Count | Median (`us`) | p95 (`us`) | p99 (`us`) | Mean (`us`) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pooled Triggered Total (`RevB_Strict`) | 1,747 | 15,870.5 | 30,009.1 | 42,484.3 | 16,466.5 |
| — Pooled Triggered Stage 1: Gen + Profile | 1,747 | **90.5** | **176.3** | **246.0** | 100.6 |
| — Pooled Triggered Stage 2: Conditional Alt Search (`<= 2`) | 1,747 | **1,104.7** | **4,225.9** | **19,722.9** | 1,807.9 |
| — Pooled Triggered Stage 3 (`RevB_Strict` Guard + Merge) | 1,747 | **318.2** | **3,672.2** | **4,867.5** | 627.0 |
| — Pooled Triggered Stage 3 (`RevB_Bio` Guard + Merge) | 1,747 | **264.0** | **3,619.7** | **4,746.0** | 580.5 |
| **Per-Corpus Triggered Stage 3 (`RevB_Strict`):** `arguana` | 0 | 0.0 | 0.0 | 0.0 | 0.0 |
| **Per-Corpus Triggered Stage 3 (`RevB_Strict`):** `quora` | 1,572 | **307.0** | **520.3** | **633.7** | 301.0 |
| **Per-Corpus Triggered Stage 3 (`RevB_Strict`):** **`scidocs`** | 166 | **3,629.3** (`3.63 ms`) | **5,261.1** (`5.26 ms`) | **7,425.9** (`7.43 ms`) | 3,482.5 |
| **Per-Corpus Triggered Stage 3 (`RevB_Strict`):** **`trec-covid`** | 9 | **4,393.7** (`4.39 ms`) | **8,096.3** (`8.10 ms`) | **8,096.3** (`8.10 ms`) | 4,904.5 |
| **Per-Corpus Triggered Stage 3 (`RevB_Bio`):** `quora` | 1,572 | 253.5 | 451.6 | 577.2 | 253.2 |
| **Per-Corpus Triggered Stage 3 (`RevB_Bio`):** **`scidocs`** | 166 | **3,580.7** (`3.58 ms`) | **5,054.2** (`5.05 ms`) | **8,484.9** (`8.48 ms`) | 3,426.1 |
| **Per-Corpus Triggered Stage 3 (`RevB_Bio`):** **`trec-covid`** | 9 | **4,746.0** (`4.75 ms`) | **8,299.2** (`8.30 ms`) | **8,299.2** (`8.30 ms`) | 5,252.1 |

**Explicit Long-Document Stage 3 Regression Finding:**
- On short-document `quora`, triggered Stage 3 takes only `307.0 us` median (`633.7 us` p99).
- On **`scidocs`** (`86.91%` triggered) and **`trec-covid`** (`100.00%` triggered), Stage 3 re-tokenizes up to ~100 full scientific abstracts per triggered query to evaluate `doc_covers_protected_from_tokens` and `doc_meets_orig_coverage_floor`, adding **`3.63 ms` median / `5.26 ms` p95 / `7.43 ms` p99** on `scidocs` (`4.44x` total query latency vs `1.19 ms` `L0_literal`, for `+1` `@10` / `+0` `@100` gain) and **`4.39 ms` median / `8.10 ms` p95** on `trec-covid`. This confirms that Stage 3's uncached string-scanning implementation is **not production-latency-ready for long-document corpora**.

---

## 4. Explicit Claim Limitations & Stop-Rule Compliance

Even though all 5 pre-registered primary retrieval criteria passed on `VALIDATION`, this evaluation **does NOT establish**:
1. Cross-domain improvement on long queries (`arguana` had `0 / 295` triggered queries).
2. Scale-invariant trigger behavior (`30.522` triggered `0.00%` on `arguana`, `51.39%` on `quora`, `86.91%` on `scidocs`, `100.00%` on `trec-covid`).
3. Production latency suitability for long documents (`scidocs` Stage 3 median `3.63 ms` / p99 `7.43 ms`, total median `1.19 ms -> 5.30 ms`; `trec-covid` Stage 3 median `4.39 ms` / p99 `8.10 ms`).
4. General semantic role, polarity, or contradiction safety.
5. Governed factual correctness.
6. Authorization to modify `phoenix-native/`.

**Stop-Rule Verification ([VALIDATION_EXECUTION_RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/phoenix-contextual-retrieval-02/VALIDATION_EXECUTION_RECEIPT.json)):**
- Single-shot execution count: `1`.
- Zero post-validation parameter edits or reruns.
- `HELD_OUT` remains strictly unopened (`held_out_opened: false`).
- `phoenix-native/` and all sibling protected directories have empty `git diff`.
- Archived SHA-256 hashes:
  - `FROZEN_CANDIDATE_MANIFEST.json` *(Immutable V1)*: `317c25501bd65652e30d808bd12f2fa3e66f86297a16891c1927e07845c21bdf`
  - `FROZEN_CANDIDATE_REVB_MANIFEST.json` *(Immutable RevB)*: `372564b51074dd0b7c493bea6bcebbb383a66021113e5314e104298b1c0d67b7`
  - `VALIDATION_PREREGISTRATION.json`: `a6302d3e694d55a7c14aaa1f2e69ae42dd7371b10838c52329f46d830be1c551`
  - `qps_alt_eval/src/lib.rs`: `e99b9dbb60df89ef3736f307c6713a77d2c9b540b81b27347f7de942d80f7653`
  - `qps_alt_eval/src/rev_b_safety.rs`: `a91974fc0d2db4c4417f43d8d63b1932163388312755ddddc93354addf7bcc4e`
  - `qps_alt_eval/src/bin/rev_b_validation_eval.rs`: `ac5aa41c9d7ee02f6cd99ddb492d88b2842f5b1e82747d3f084c86934e25f122`
  - `cache/corpus_lexicon.json`: `fbc5250ea8a9051ed816731f456842dc46eac08712cfc6e453f1dcc3334de9cc`
  - `cache/validation_queries_and_qrels.json`: `f057faebfe6d7e62cc8bdcce0c52f6900ac58b8debdcae03b1fc46ff1975d7d3`
  - `results/rev_b_validation_eval.json`: `7bc16eb3cc01d0887fe8e9e4e6499f6bc4ccebc6953a6636b1cbde95edd1eadb`
  - `VALIDATION_EXECUTION_RECEIPT.json`: `240830480dd2bad0eabdb769259dad84e6b855b9adea7fc266e87697437b91e2`

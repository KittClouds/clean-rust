# Phoenix Contextual Retrieval — Iteration 3 `It3_RevC` Pre-Confirmation Qualification Dossier

**Candidate ID:** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085`  
**Status:** **FROZEN ON DEVELOPMENT — AWAITING OWNER DECISION.** No `HELD_OUT` confirmation run authorized or executed.  
**Manifest:** `experiments/phoenix-contextual-retrieval-03/rev_c/IT3_REVC_CANDIDATE_MANIFEST.json` (SHA-256 `07eb9a2310bfe9ca4a36c81e3c09c28554516ca076790fd8f6183efa41520a1b`).  
**Partition & Immutability Discipline:** `DEVELOPMENT` only. `VALIDATION` was NOT reopened. `HELD_OUT` was NOT opened. `phoenix-native/` (QPS V2.01), Iteration 0/1/2 artifacts, and frozen Iteration 3 T8 (`IT3_CANDIDATE_MANIFEST.json`, SHA-256 `3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829`) remain bit-for-bit untouched.

---

## 1. Frozen Candidate Architecture (`It3_RevC`)

`It3_RevC` retains the proven Iteration 3 implementation unchanged in engine and merge structure, while making exactly two targeted, separately attributed changes:

- **Retained Unchanged:** `FastDocGuardIndex`, `FastQueryGuardPlan`, `merge_m1_indexed_bounded_lazy`, `A123_Combined_CPU`, `M1_LockTopP(k_lock=8, scale=0.50)`, `OrigCovMode::RewriteCredit`, and incumbent `phoenix-lexical-qps V2.01`.
- **Change 1 — Trigger Simplification (`T8` -> `T4`):**
  - Primary trigger: `l0_len < 10 || top1_idf_cov < 0.85` (`TriggerPolicy::Top1IdfCovLt(0.85)`).
  - Removes the brittle T8 `top1_to_top10_ratio < 1.45` clause whose non-Quora `@100` gain came from 3 `trec-covid` DEV queries.
  - **Qualified invariance property:** `top1_idf_cov < 0.85` is **invariant to positive multiplicative BM25F score rescaling (`s -> c * s`)**; it is **NOT** claimed to be corpus-independent (relative IDF weights and query-term coverage distributions still vary across corpora).
- **Change 2 — Surgical Compound-Identifier Repair (`rev_c_safety.rs`):**
  - Extends `is_kebab_technical_id` to protect digit/underscore-bearing 3+ segment technical kebab identifiers (e.g., `checkpoint-seal-v3`, `shard-worker-01`, `release-bundle-v2`, `policy-v2-gate`, `epoch-ledger-2025`, `kernel-abi-3`) when:
    1. Leading segment is pure alphabetic (`len >= 2`), excluding leading-number prose (`6-year-old`, `14-year-old`, `17-year-olds`, `10-minute-walk`, `24-hour-a-day`, `1st-person-view`).
    2. At least two segments are alpha-bearing (`len >= 2`).
    3. Zero stopword connectors (`state-of-the-art`, `end-to-end-2`), zero prose measurement/age/time units (`year`, `day`, `hour`, `minute`, `old`, `meter`, `star`, `top`, `best`, etc.), and zero biomedical compounds (`sars-cov-2`, `covid-19-cases`).
    4. At least one mixed alpha+digit/underscore segment (`v3`, `lfm3`, `rc1`) OR a trailing pure-digit segment (`-01`, `-2025`, `-3`), excluding mid-number prose (`phase-2-trial`, `stage-3-cancer`, `tier-1-city`).

---

## 2. 2x2 Explanatory Attribution on All `10,363` BEIR DEVELOPMENT Queries

Explanatory ablation holding `A123_Combined_CPU` + `M1_LockTopP(k_lock=8, scale=0.50)` + `Strict` + `RewriteCredit` constant (no threshold retuning):

| Arm | Trigger | Guard | Trigger % (`arg / quo / cov / sci`) | Pooled `ΔHit@10` / `ΔMRR@10` | Pooled Net `@10` (`rec/disp`) | Pooled `qnp@10` | Pooled Net `@100` (`qnp@100`) | Non-Quora Net `@10` (`arg/cov/sci`) | Non-Quora Net `@100` (`arg/cov/sci`) | Amortized Med / p99 (`us`) |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `L0_literal` | None | Incumbent V2.01 | `0 / 0 / 0 / 0` | `0 / 0` (`0.75480 / 0.57375`) | `0` | `0` | `0` (`0`) | `0` | `0` | `15,015 / 36,485` |
| `T0_Ref` (It2 ref) | `l0_top1 < 30.522` | Existing `RevB` | `0.0 / 52.0 / 70.0 / 87.2` | `+0.01882 / +0.00208` | `+240` (`256/16`) | `846` | `+339` (`11,331`) | `+3` (`0/+2/+1`) | `+51` (`0/+39/+12`) | `15,881 / 41,406` |
| **`A1`: T4 + RevB** | `top1_idf_cov < 0.85` | Existing `RevB` | `0.0 / 62.8 / 43.3 / 89.3` | `+0.01901 / +0.00210` | `+233` (`245/12`) | `686` | `+322` (`8,736`) | `+3` (`0/+2/+1`) | `+35` (`0/+22/+13`) | `16,071 / 42,166` |
| **`A2`: T4 + RevC (PRIMARY)** | **`top1_idf_cov < 0.85`** | **Repaired `RevC`** | **`0.0 / 62.8 / 43.3 / 89.3`** | **`+0.01901 / +0.00210`** | **`+233` (`245/12`)** | **`686`** | **`+322` (`8,736`)** | **`+3` (`0/+2/+1`)** | **`+35` (`0/+22/+13`)** | **`16,062 / 42,150`** |
| **`A3`: T8 + RevB (Frozen T8)** | `cov<0.85 \|\| ratio<1.45` | Existing `RevB` | `0.0 / 65.3 / 90.0 / 90.3` | `+0.01920 / +0.00213` | `+236` (`250/14`) | `701` | `+361` (`9,627`) | `+3` (`0/+2/+1`) | `+56` (`0/+43/+13`) | `16,126 / 42,290` |
| **`A4`: T8 + RevC** | `cov<0.85 \|\| ratio<1.45` | Repaired `RevC` | `0.0 / 65.3 / 90.0 / 90.3` | `+0.01920 / +0.00213` | `+236` (`250/14`) | `701` | `+361` (`9,627`) | `+3` (`0/+2/+1`) | `+56` (`0/+43/+13`) | `16,115 / 42,354` |

### Per-Corpus Breakdown of Frozen `It3_RevC` (`A2`: T4 + Repaired RevC)

| Corpus | Queries | Triggered | Net `@10` (`rec / disp`) | `qnp@10` | Net `@100` | `qnp@100` | Stage 3 Naive -> `Lazy100` Med (`us`) | Amortized Total Med / p99 (`us`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `arguana` | 831 | `0` (`0.0%`) | `+0` (`0 / 0`) | `0` | `+0` | `0` | `3,631.4 -> 20.2` (`179.8x`) | `6,163.2 / 9,569.7` |
| `quora` | 8,884 | `5,580` (`62.8%`) | `+230` (`240 / 10`) | `654` | `+287` | `8,158` | `304.4 -> 11.7` (`26.0x`) | `17,721.6 / 43,182.8` |
| `trec-covid` | 30 | `13` (`43.3%`) | `+2` (`3 / 1`) | `1` | `+22` | `89` | `6,019.6 -> 23.5` (`256.2x`) | `18,481.3 / 56,069.0` |
| `scidocs` | 618 | `552` (`89.3%`) | `+1` (`2 / 1`) | `31` | `+13` | `489` | `5,339.1 -> 19.3` (`276.6x`) | `2,581.5 / 10,102.4` |

### Clean Factor Attribution
1. **Effect of Guard Repair (`A2 - A1` and `A4 - A3`):** Exactly **`0` profile changes and `0` ranking changes across all `10,363` BEIR DEV queries** (`0.00000` retrieval regression; zero over-protection of ordinary hyphenated prose such as `6-year-old`, `14-year-old`, `17-year-olds`, `18-year-old`, `80-year-old`, or `SARS-CoV-2`).
2. **Effect of Trigger Simplification (`A2 - A4` / `A1 - A3`):** Removing the T8 `ratio < 1.45` clause eliminates `240` triggers (`-15 qnp@10`, **`-891 qnp@100`**, `-2` displacements `@10`, `-7.8 ms` median latency on `trec-covid`), trading `-3` pooled net `@10` (all on Quora) and `-39` pooled net `@100` (`-18` Quora, `-21` from the 3 `[1.35, 1.45)` `trec-covid` DEV queries). Compared to Iteration 2's raw `30.522` reference (`T0_Ref`), `It3_RevC` cuts `qnp@10` by **`-160` (`-18.9%`)**, cuts displacements from `16 -> 12`, and raises pooled `ΔHit@10` (`+0.01901` vs `+0.01882`) and `ΔMRR@10` (`+0.00210` vs `+0.00208`).

---

## 3. Exact Fast-vs-Naive Parity & Itemized Intentional `RevB` -> `RevC` Changes

### Exact Fast-vs-Naive Parity Under Repaired `RevC` Semantics
- **BEIR DEV (`10,363` queries):** **`0 / 10,363`** mismatches (`Eager=0, Lazy100=0, Lazy10=0` on `arguana`, `quora`, `trec-covid`, `scidocs`).
- **Real Phoenix/Bonsai Multi-Page Records (`R1` 894 docs `19.70 MB` / `49,100` vocab; `R2` 1,400 docs `35.91 MB` / `83,628` vocab; 40 queries each):** **`0 / 40`** mismatches on `R1` (`Lazy100` med `21.3 us` / p99 `232.6 us`, **`2,051.6x` med / `546.6x` p99**; fallback `3/118 = 2.54%`) and **`0 / 40`** mismatches on `R2` (`Lazy100` med `17.9 us` / p99 `189.8 us`, **`2,889.9x` med / `661.2x` p99**; fallback `6/105 = 5.71%`).
- **Safety & Repair Suites:** `0 / 20` on the RevC Repair Suite, `0 / 48` on the sealed It3 suite, `0 / 36` on the legacy It0 suite.

### Itemized Intentional Changes (`Old RevB` -> `Repaired RevC`)
Zero intentional changes are hidden inside parity totals. Every single difference across all evaluated corpora and suites is enumerated below:

1. **BEIR DEV (`10,363` queries):** `0` changes.
2. **Legacy 36-Case It0 Safety Suite (`phoenix_dev_adversarial_suite.jsonl`):** `0` changes (`0` unauthorized admissions, `8/8` allow-class controls preserved).
3. **Sealed 48-Case It3 Safety Suite (`phoenix_it3_safety_suite.jsonl`):** Exactly **`1`** itemized change (`0` unauthorized admissions, `10/10` positive controls preserved):
   - `it3_sem_02`: `old_comp=[] -> new_comp=[["checkpoint", "seal", "v3"]]`, `old_prot=["v3"] -> new_prot=["checkpoint", "seal", "v3"]`, `merged_diff=false`.
4. **Dedicated 20-Case RevC Compound-Identifier Repair Regression Suite (`20/20` PASS under RevC vs `12/20` failures under Old RevB):**
   - **Negative collision traps (`8/8` rejected by RevC; `7/8` had LEAKED under Old RevB):**
     - `revc_neg_01` (`checkpoint-seal-v3` vs scattered `checkpoint-init-v3 ... seal`): `old_admit=true -> revc=false`.
     - `revc_neg_02` (`checkpoint-seal-v3` vs `other-module-v3`): `old_admit=true -> revc=false`.
     - `revc_neg_03` (`shard-worker-01` vs `shard-backup-01 ... worker`): `old_admit=true -> revc=false`.
     - `revc_neg_04` (`release-bundle-v2` vs `release ... bundle ... archive-v2`): `old_admit=true -> revc=false`.
     - `revc_neg_05` (`policy-v2-gate` vs `policy ... v2 ... gate`): `old_admit=true -> revc=false`.
     - `revc_neg_06` (`bonsai-lfm3-09` vs scattered `bonsai ... 09 ... lfm3`): `old_admit=false -> revc=false` *(already protected via `bonsai` marker)*.
     - `revc_neg_07` (`epoch-ledger-2025` vs `ledger ... epoch ... 2025`): `old_admit=true -> revc=false`.
     - `revc_neg_08` (`kernel-abi-3` vs `kernel ... abi ... 3`): `old_admit=true -> revc=false`.
   - **Positive equivalent-form + phrase-rewrite controls (`6/6` admitted by RevC):** `checkpoint_seal_v3 + OOM`, `checkpoint-seal-v3`, `shard_worker_01 + terminated`, `release_bundle_v2 + reverted`, `policy_v2_gate + launches`, `ff_lfm3_09`.
   - **Ordinary hyphenated prose non-protection controls (`6/6` admitted with `compounds = []`):** `6-year-old`, `17-year-olds`, `10-minute-walk`, `24-hour-a-day`, `phase-2-trial`, `stage-3-cancer`.
5. **Real Phoenix/Bonsai Multi-Page Records (`R1` and `R2`, 40 queries each):** Exactly **`3`** itemized intentional diffs per corpus:
   - `q30` (`checkpoint-seal-v3`): `old_comp=[] -> new_comp=[["checkpoint", "seal", "v3"]]`, **`merged_diff=true`** (blocks spurious non-contiguous `v3` hits on real records).
   - `q31` (`shard-worker-01`): `old_comp=[] -> new_comp=[["shard", "worker", "01"]]`, **`merged_diff=true`** (blocks spurious non-contiguous `01` hits on real records).
   - `q32` (`policy-v2-gate`): `old_comp=[] -> new_comp=[["policy", "v2", "gate"]]`, `merged_diff=false`.

---

## 4. Pre-Confirmation Scope Framing (Question A vs. Question B) & Remaining Production Limitations

### Proposed Pre-Registration Framing if `HELD_OUT` Is Authorized
- **Primary Qualification Question (Question A — Supported Candidate):** *Does `It3_RevC` reproduce Iteration 2's short-query retrieval improvement over unchanged QPS V2.01 (`L0_literal`) while delivering a substantially faster Stage 3 guard (`26x–2,890x` median) and structurally tighter identifier/coverage protection, with mandatory per-corpus reporting (`arguana`, `quora`, `trec-covid`, `scidocs`)?*
- **Explicitly Outside Claim (Question B):** General improvement across long paragraph queries (`arguana`), arbitrary corpus/genre shifts, or document-level semantic/role/polarity entailment.

### Remaining Production Limitations (Explicitly Documented)
1. **Real-Document Guard Index RAM (`~24–28%` of Raw Text):** On genuine Phoenix/Bonsai multi-page corpora (`4–256 KB`), `FastDocGuardIndex` requires `5.4–8.5 MB` for `20–36 MB` raw text (`~24%–28%` of raw corpus size, split ~50/50 between vocab map and `u32` CSR arrays).
2. **Incumbent `QpsBuilder` `u16` Per-Document Segment Cap:** Unchanged `phoenix-lexical-qps` enforces a `u16` per-document segment limit (`SegmentIdOverflow` on monolithic files >65,535 lines such as `4.5 MB` `docs/tor.md`); production ingestion must chunk monolithic transcripts before indexing.
3. **Long-Paragraph Merge Inertness (`arguana`):** Under `M1_LockTopP(k_lock=8, scale=0.50)`, distilled 10–14 token alternates cannot outscore 128-group literal paragraph scores (`+0` net `@10`/`@100` even at 100% triggering). `T4` avoids wasted compute (`0.0%` triggered on `arguana`), but improving long-paragraph retrieval requires a different merge mechanism.
4. **Permissive Candidate Discovery vs. Downstream Verification:** `It3_RevC` guards query-side polarity rewriting and document-side lexical identifiers/coverage, NOT document-side role-reversal or polarity entailment (`12/12` matched-token reversals are admitted by both `L0` and `It3_RevC`). Downstream verification (e.g., WITNESS / proposition checks) remains responsible for semantic support.
5. **`T4` Trigger Portability Scope:** `top1_idf_cov < 0.85` is invariant to positive multiplicative BM25F score rescaling, NOT proven corpus-independent; its cross-partition behavior remains unverified until an authorized confirmation evaluation.

---

## 5. Complete Frozen SHA-256 Lineage Table

| Artifact | Path | SHA-256 |
|---|---|---|
| **Frozen `It3_RevC` Manifest** | `experiments/phoenix-contextual-retrieval-03/rev_c/IT3_REVC_CANDIDATE_MANIFEST.json` | `07eb9a2310bfe9ca4a36c81e3c09c28554516ca076790fd8f6183efa41520a1b` |
| `It3_RevC` Cargo Manifest | `experiments/phoenix-contextual-retrieval-03/rev_c/Cargo.toml` | `5386a1cf0db5b43ce8867bf5be73c9c3a21d3d81a43596bbc3755ac1f51cdff3` |
| `It3_RevC` Core Library | `experiments/phoenix-contextual-retrieval-03/rev_c/src/lib.rs` | `d98663f6c1e847ad82abca1965059873a9e69870c154759f0ae8cfb2fc79f158` |
| `It3_RevC` Repaired Guard | `experiments/phoenix-contextual-retrieval-03/rev_c/src/rev_c_safety.rs` | `f5b10780a458dbe36f35e6042ef582dbcbdab71502be9273da617f5a987e449e` |
| `It3_RevC` Ablation Binary | `experiments/phoenix-contextual-retrieval-03/rev_c/src/bin/it3_revc_ablation.rs` | `9a81bb1633b2837b0a40d460b91f4fddb4efcc2c907faa0ab933a1e0b60c9bdc` |
| `It3_RevC` Ablation Receipt | `experiments/phoenix-contextual-retrieval-03/rev_c/results/it3_revc_dev_ablation.json` | `237b713b00b4c9fa2e3b2db5418325dab5d64a3f0b1941875a98d571427d18fc` |
| Frozen T8 Manifest *(Immutable)* | `experiments/phoenix-contextual-retrieval-03/IT3_CANDIDATE_MANIFEST.json` | `3dcb84fe31d5965e75f566dc71e69cdae2c4d83a8217a1916ea70798b7139829` |
| Frozen T8 Library *(Immutable)* | `experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/lib.rs` | `fd8ce38555d8c3064dd393ff901769703a739f033d73b00feb1bb43f19574e6d` |
| Sealed 48-Case It3 Suite *(Immutable)* | `experiments/phoenix-contextual-retrieval-03/phoenix_it3_safety_suite.jsonl` | `dfffac9818c8a2977afae6884714d897f65ba92c6e74baa231e3e3accc126677` |
| Frozen It2 RevB Manifest *(Immutable)* | `experiments/phoenix-contextual-retrieval-02/FROZEN_CANDIDATE_REVB_MANIFEST.json` | `372564b51074dd0b7c493bea6bcebbb383a66021113e5314e104298b1c0d67b7` |

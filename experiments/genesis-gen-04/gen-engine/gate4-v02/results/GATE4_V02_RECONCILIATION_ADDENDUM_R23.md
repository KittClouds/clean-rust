# Gate 4 V02 — reconciliation addendum (append-only; Scientist 1 closeout)

**Scope.** This addendum corrects and extends `GATE4_V02_SCIENTIFIC_REPORT_R23.md`. The original report is kept unchanged. No retrieval run, parameter change or rescoring was performed. Figures come from `GATE4_V02_RUN_R23_RAW.json` and `GATE4_V02_SCORES_R23.json`, read through `RECONCILE_R23.py` (output `GATE4_V02_RECONCILIATION_DATA_R23.json`, sha256 `bb7043ad…`). The report is sha256 `86cc1ceb…`.

## 0. Corrections to the original report

- **C-1 (boundary attribution).** The report said posting-visibility losses showed the engine never touched those documents. That is wrong. All four posting-visibility documents (G4V2-DOC-033 to 036) are the four strong-relevance documents of **Q43**, the question refused by every engine profile. The label is an artefact of the refusal, not lexical invisibility (§1).
- **C-2 (structural-depth and additive contrasts).** The report said C1 and C4 showed that the mechanisms "did not change any delivered set". That holds for C4 only. For C1 the recall difference is zero, but V3-A and V3-AB deliver different sets on 59 of 60 questions (§5).
- **C-3 (corpus-absent nDCG).** The report said corpus-absent questions do not enter recall or nDCG. The scores file does define nDCG for them, using grade-1 contextual gains (§4).

## 1. Boundary atlas, corrected

| Boundary (strong-relevance, undelivered) | Engine profiles | Source |
|---|---|---|
| Posting visibility | 4 each | Q43 only; all 4 strong documents of a refused question |
| Eligibility or acquisition capacity | GEN 7, GEN-ACQ v02 9, V3-0 10, V3-A 7, V3-AB 5, E3b 5, V3-ABC-RN 5 | Not refusal-related; touched but not admitted, not separable |
| Ranking or menu | GEN 2 | Non-refused |
| Structural depth / adaptive selection | V3-ABC-RN 6 adaptive selection | Non-refused |
| Physical packing | V3-AB 1, E3b 1 | Non-refused |
| Reference profiles (FTS5, QPS) | unobservable | No internal stages exposed |

Classification: **Q43 is a native query-capacity refusal** (`MAX_QUERY_GROUPS = 32`, Q43 has 33 tokens). It is not evidence that any document was lexically invisible. Excluding Q43, no engine profile shows posting-visibility losses.

## 2. Secondary nDCG contrasts (exploratory)

| Contrast | n | Mean nDCG difference | 95% paired bootstrap CI | Wins / losses / ties |
|---|---:|---:|---|---|
| C3 accessibility, V3-A − V3-0 (low-overlap answerable) | 6 | +0.072 | [+0.005, +0.160] | 5 / 0 / 1 |
| C2 frontier, V3-AB − GEN-ACQ v02 (all questions) | 60 | +0.011 | [+0.002, +0.021] | 31 / 11 / 18 |

These are **exploratory**. They are secondary metrics, not the pre-registered primary metric (delivered recall, strong). Seven contrasts across three metrics were examined, so no multiplicity correction is applied and none of these results should be read as confirmatory. C3's interval lower bound is 0.005 on six questions, and C2's point estimate is about 1 percentage point.

## 3. Delivered totals and the V3-A versus V3-AB comparison

| Profile | Items delivered (total / mean per question) | Bytes delivered (corpus measure, total) | Admitted candidates (mean) | Median p95 latency (µs, single host) |
|---|---|---|---|---|
| SQLite FTS5 | 1,375 / 22.9 | 582,913 | — | 2,950 |
| Canonical QPS V2.01 | 1,222 / 20.4 | 554,775 | — | 1,097 |
| GEN | 1,210 / 20.2 | 535,109 | 62.0 | 249 |
| GEN-ACQ v02 | 659 / 11.0 | 307,945 | 11.2 | 106 |
| V3-0 | 590 / 9.8 | 273,971 | 10.0 | 110 |
| **V3-A** | **590 / 9.8** | **260,719** | **10.0** | **106** |
| **V3-AB** | **1,325 / 22.1** | **562,547** | **24.0** | **133** |
| E3b ADD-MEAN | 1,325 / 22.1 | 562,547 | 24.0 | 133 |
| V3-ABC-RN | 738 / 12.3 | 324,448 | 24.0 | 175 |

- **Tokens: unavailable.** The engine does not export its token accounting, and the reference packer's token count is not exported. Byte totals use the corpus measure, title plus text in UTF-8, which is not the engine's internal accounting.
- **Admitted candidates** are counts of candidates with a tier assignment, taken from the frozen run. Touched terms have the same mean (174.8) for V3-A and V3-AB, so the difference in delivery comes after candidate generation.

**Quality–resource comparison, V3-A versus V3-AB.** Quality is essentially equal, while V3-AB delivers about 2.2 times the items and bytes. Per stratum:

| Stratum | Recall (strong), V3-A / V3-AB | nDCG@10, V3-A / V3-AB | Items, V3-A / V3-AB |
|---|---|---|---|
| Answerable (18) | 0.889 / 0.889 | 0.796 / 0.773 | 180 / 404 |
| Directional (10) | 0.980 / 1.000 | 0.901 / 0.893 | 100 / 222 |
| Identifier (8) | 1.000 / 1.000 | 0.914 / 0.934 | 80 / 187 |
| Complementary (12) | 0.847 / 0.847 | 0.790 / 0.789 | 110 / 243 |
| Ambiguous (8) | 0.969 / 0.969 | 0.757 / 0.758 | 80 / 180 |

V3-A matches V3-AB on strong recall across strata, is marginally higher on answerable nDCG, and delivers roughly half the items and bytes. V3-AB is higher only on directional recall (one question) and on identifier nDCG. This is the resource-quality trade-off the protocol's depth comparison was designed to measure, and it favours V3-A on this corpus. It rests on one run and on the caveats in §7.

## 4. Corpus-absent scoring, reconciled

Final corpus-absent questions: **Q24, Q27, Q52, Q53** (four; Q25, Q26, Q51 and Q54 are answerable under the owner rule).

| Question | Strong-relevance docs (g ≥ 2), denominator | Contextual docs (g = 1), nDCG denominator |
|---|---:|---:|
| Q24 | 0 | 1 |
| Q27 | 0 | 3 |
| Q52 | 0 | 1 |
| Q53 | 0 | 1 |

- **Strong-relevance recall and hit are undefined** (denominator 0). They are excluded from all recall and hit averages. The corpus-absent recall fields are null by design.
- **nDCG@10 is defined here only through grade-1 contextual gains** (2^1 − 1 = 1). These values measure whether contextual material ranks first. They are not answer retrieval.

| Profile | Q24 | Q27 | Q52 | Q53 | Mean (contextual) |
|---|---:|---:|---:|---:|---:|
| SQLite FTS5 | 1.000 | 0.463 | 0.500 | 0.631 | 0.649 |
| Canonical QPS | 1.000 | 0.651 | 0.431 | 1.000 | 0.770 |
| GEN | 1.000 | 0.651 | 0.431 | 1.000 | 0.770 |
| GEN-ACQ v02 | 1.000 | 0.671 | 0.631 | 1.000 | 0.826 |
| V3-0 | 1.000 | 0.671 | 0.631 | 1.000 | 0.826 |
| V3-A | 1.000 | 0.636 | 0.631 | 1.000 | 0.817 |
| V3-AB | 1.000 | 0.636 | 0.631 | 1.000 | 0.817 |
| E3b ADD-MEAN | 1.000 | 0.636 | 0.631 | 1.000 | 0.817 |
| V3-ABC-RN | 1.000 | 0.636 | 0.631 | 1.000 | 0.817 |

Those means sit in the scores file's descriptive block. They are not comparable to answerable nDCG and are not used in any contrast.

## 5. Equal recall does not mean identical membership

Equal delivered recall does not show that two profiles delivered the same documents. Identical-membership counts over the 60 questions:

| Pair | Identical delivered member sets |
|---|---:|
| E3b vs V3-AB | 60 |
| V3-A vs V3-0 | 19 |
| V3-ABC-RN vs V3-AB | 5 |
| V3-A vs V3-AB | 1 (Q43; both empty, refused) |
| GEN vs GEN-ACQ v02 | 1 (Q43; both empty, refused) |
| FTS5 vs QPS | 0 |

Two conclusions follow. First, C4 (E3b − V3-AB, additive) is a genuine membership null: the additive term changed no delivered set on this corpus. Second, C1 (V3-AB − V3-A) is a recall null only: on 59 questions the delivered sets differ, and their recall happens to coincide.

## 6. Reference implementation identity (QPS)

- **Crate:** `phoenix-native/crates/phoenix-lexical-qps`. Its library documentation describes the "V2.01" serving path. The reference calls `search_into`, the V2 path, not `search_v3_into`.
- **Canonical identity.** The GEN-00 provenance contract names commit `4daf48d0` as the canonical HEAD for the crate. The crate has **no commits after `4daf48d0`**, and git reports **no content change** in the working tree. Working-tree byte hashes differ from the commit blobs (line endings), so the equality is at the git-content level.
- **Not verified in this closeout:** the compiled executable hash, the lockfile hash and the toolchain identity that the GEN-00 contract also requires. The reference is therefore identified at source level only.
- **Configuration.** The reference uses the same configuration as the registered S01 bench: maximum query groups 128, maximum candidate pool 256, title weight 2.0 and body weight 1.0 with their field parameters, and all other parameters at crate defaults.
- **Label:** *Canonical Phoenix QPS V2.01, source-identity verified at git level, executable identity not hash-verified.* It is not an approximation of the crate and was not substituted or rerun.

## 7. Near-tie, directional and identifier diagnostics

- **Near-tie subset (R2.1 §4.1): unavailable.** The frozen run records candidate tiers but not structural scores, so the relative margin cannot be recomputed. Computing it would require a new run, which this closeout does not perform.
- **Directional and identifier diagnostics: category-level only.** Per-category means are in the scores file. No notation-level or direction-level diagnostics were computed, and none are claimed.

## 8. Closure

The Gate 4 V02 scored evaluation under R2.3 is reconciled. The developmental lexical arc is closed. The findings are descriptive and exploratory where marked. The next step is any further experiment that the owner authorises separately.

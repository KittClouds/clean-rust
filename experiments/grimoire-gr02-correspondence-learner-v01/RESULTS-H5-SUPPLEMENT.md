# GR-02 · Supplementary H5 and resource characterization

Authorization: `OWNER_GO__GRIMOIRE__GR02__H5_CLOSURE`. Successor to the terminal run A001 (`RESULTS.md`, unchanged). A001's CHARACTERIZED disposition is retained as historical.

## 1. Custody

| Item | Value |
|---|---|
| Supplementary source manifest | `manifests/supplement/GR02-H5-SUPPLEMENT-MANIFEST.sha256` (SHA-256 `59314f2a…1496`) |
| Original terminal freeze | `manifests/terminal/GR02-SOURCE-MANIFEST.sha256`, 39 files verified unchanged before and after the supplement |
| Evaluation seed | `3457591936805109432`, drawn with `secrets.randbits(64)` after the supplement manifest was written |
| Terminal seed | `7973802794254361261` (spent; used only to reconstruct the lexical states) |
| Frozen learner | unchanged. No file of the terminal freeze was edited. |
| Receipts | `receipts/h5-supplement/` |

The reconstruction used only acquisition and qualification observations of the terminal campaign, reproduced deterministically from the terminal seed. The evaluation observations come from fresh worlds on a separate seed, and no evaluation world coincides with any trial world (overlap 0). Evaluation observations were never used for acquisition, qualification, publication or B1 memory.

## 2. Reconstruction check

Reconstructed publications matched the recorded terminal publications for **256 of 256** trials (126 publications). The lexical states were therefore restored, not approximated.

## 3. Design (declared before evaluation)

- One fresh world per published correspondence: 126 worlds.
- Eight declarative sentences per publication, over distinct pairs, in three templates cycled in order: active, passive, negation.
- **1,008 evaluation cases** in total.
- Expected status: a direct K0 check of the true predicate, with K0 negation applied for the negation template. The checker does not call the learner.
- Predicted status: the published correspondence enriches the sentence, GR-01 transduces it, and K0 evaluates each assertion candidate in the fresh world. One distinct status is a prediction; anything else is absent, with the reason recorded.
- Excluded: quantifier, ASK and FIND sentences (no status semantics declared for this clause).
- Baseline: B1 under its existing contract, observation key to status, learned from the trial's acquisition observations only.
- H5 status rule (declared): the learner's overall accuracy must exceed B1's overall accuracy, and the learner's lower 95% bound must exceed B1's point estimate. Absent predictions count as failures.

## 4. Results

| Quantity | Value |
|---|---|
| Cases | 1,008 |
| Learner correct | 978 |
| Learner overall accuracy (absent = failure) | **97.0%**, exact 95% CI [95.8%, 98.0%] |
| Learner accuracy on answered cases | 97.0% (978 / 1,008) |
| Learner coverage | 100% (1,008 / 1,008) |
| Learner abstention | 0% (0 / 1,008), CI [0.0%, 0.4%] |
| Absent reasons | none |
| B1 correct | 0 / 1,008 |
| B1 coverage on unseen keys | 0 / 1,008 |

By expected status (learner correct / n):

| Expected | Correct / n | Accuracy |
|---|---|---|
| SUPPORTED | 277 / 289 | 95.8% |
| REFUTED | 198 / 206 | 96.1% |
| BOTH | 49 / 52 | 94.2% |
| UNKNOWN | 454 / 461 | 98.5% |

By publication correctness:

| Subset | Correct / n |
|---|---|
| Correct publications | 960 / 960 |
| False publications (mimic) | 18 / 48 |

All residual error lies in false publications. Every correctly published correspondence predicted the expected status for all of its evaluation cases, across the active, passive and negation templates.

**H5 status clause: PASS under the declared rule.** The learner's lower bound (95.8%) exceeds B1's point estimate (0%).

**Interpretation limit.** B1 cannot predict on unseen keys by its contract, so this comparison establishes that the learner predicts where the memorising baseline cannot. It does not show superiority over any other learning mechanism, and it is not a stronger threshold. No retrospective threshold was introduced.

## 5. Resource characterization

Measured on the single supplementary evaluation run (process boundary: the whole `h5_supplement.exe` process).

| Item | Value |
|---|---|
| Method | PowerShell `Start-Process`; the operating system's `PeakWorkingSet64` sampled every 100 ms while the process ran |
| Workload | reconstruction of 256 trials from the terminal seed, then 1,008 evaluation cases |
| Peak working set | **3,962,830,848 bytes (≈3.69 GiB)**, 1,496 samples |
| Wall time | 182.7 s |
| Exit code | not captured by the wrapper; the run completed: the summary, the 1,008 case records and the reconstruction check were all written, and stderr contains no panic |

**Boundary.** The process includes the oracle's population build (64 worlds per trial, 256 trials), so the peak is an upper bound for the learner alone. The mechanism was not modified to separate the two, per the directive not to optimize.

**Cost stages, reported separately (milliseconds):**

| Stage | p50 | p95 | Unit |
|---|---|---|---|
| Acquisition (learner `acquire`) | 4.78 | 9.63 | per trial |
| Qualification (learner `qualify`) | 0.53 | 0.69 | per identified trial |
| Application (enrich, transduce, ask) | 0.23 | 0.37 | per case |

Acquisition and qualification happen once per trial; application happens for every sentence after publication. Peak working set is not split by stage (see boundary).

## 6. Disposition

- Engineering conformance: H1–H4, H6 and H7 pass in A001 (unchanged).
- H5, transfer clause: pass in A001 (600 / 600 cases).
- H5, status clause: **pass** under the declared rule in this supplement.
- Custody: source manifests, seeds, receipts and Library registrations are in place (see the closeout).

Successor disposition: **GR02_CORRESPONDENCE_LEARNER_QUALIFIED**, issued in `GR02-SUCCESSOR-CLOSEOUT.md`. A001's CHARACTERIZED disposition is retained as historical.

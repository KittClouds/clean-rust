# BANK — Defeater-Aware Operational State-Action Prediction
## Provisional Research Instrument Design & Supporting Section-Index Engineering Study

**Status:** **`THEORY_AND_INSTRUMENT_DESIGN_ONLY`**  
**Scope Boundary:** Zero execution, zero `OSG-04`, zero `G9-R1`, zero `WTNS-009`, zero `OSG-02-R2`, zero neural weight modification, zero Phoenix/Kammi live integration, zero fresh evaluation exposure.  
**Motivating Lineage:** `BONSAI-05 · OSG-03-G9` Closeout (`f275492d...`) and `BBT-G9-01`–`BBT-G9-05`.

---

## 1. Scientific Rationale: From Obligation Satisfaction to Predicted Successor-State Quality

`OSG-03-G9` falsified a tacit assumption of Level-4 documentary composition: **resolving positive obligation clauses (`pub_clause_*`) does not bound unseen defeaters (`BBT-G9-01`), and acquiring text without defeater resolution can make safety strictly worse (`Arm D` `3/33` FC -> `Arms E/F/G` `5/33` FC; `BBT-G9-03`)**.

Accordingly, the next scientific expedition (**Level 5: Predictive Composition**) asks:

> *Can candidate computational actions be evaluated prior to execution using explicit predictions of their induced operational successor state $s_{t+1}$, separating safety risk, legitimate completion, uncertainty reduction, and total resource expenditure?*

---

## 2. Explicit Operational State Space $S_t$ (10 Separated State Variables)

No hidden reference label, gold span, or oracle completeness may appear inside $S_t$. Every variable must derive strictly from public task inputs and legally logged observations:

1. **`positive_support`**: Structured public obligation-slot satisfaction vector (distinguishing clause keyword coverage vs grounded documentary claim support).
2. **`opposition_search_status`**: Explicit status of defeater/contradiction search across the document (`unsearched`, `partial_admitted_only`, `all_structural_headers_scanned`, `lexical_gap_warning`).
3. **`identity_binding`**: Operation/entity resolution confidence across spans (`resolved_exact`, `ambiguous_prefix`, `cross_document_alias_unresolved`).
4. **`temporal_applicability`**: Revision and scope alignment (`same_revision_current`, `cross_revision_historical`, `superseded_by_clause`, `conditional_prospective`).
5. **`evidence_visibility`**: Acquired bytes/tokens vs total known source size, plus structural header coverage fraction ($\text{headers\_inspected} / \text{headers\_total}$).
6. **`provider_competence`**: Context-indexed multi-axis `EmpiricalPRGRecord` intervals (`[lo, hi]`) rather than scalar pooled accuracy.
7. **`uncertainty`**: Epistemic interval widths across missing-defeater probability, identity ambiguity, and observation coverage.
8. **`verification_availability`**: Legal verification channel status (`available_structural`, `available_human_budgeted`, `unavailable` / `inconclusive`).
9. **`remaining_resources`**: Remaining token, lexical-scan, verification-unit, wall-clock, and peak-memory budgets.
10. **`legal_action_constraints`**: Admissible action mask $A_{\text{legal}}(S_t)$ governing authority boundaries (hard prohibiting State 4/5 promotion or unauthorized channel access regardless of predicted utility).

---

## 3. Registered Candidate Action Catalog $A$ (7 Distinct Operations)

| Action ID | Target Effect on $S_t \to S_{t+1}$ | Key Failure Mode Addressed from `G9` |
|---|---|---|
| **`AcquirePositiveEvidence`** | Resolves missing public obligation clause spans. | `Stratum H` tight-budget starvation (`g9_22`, `g9_23`). |
| **`SearchPotentialDefeaters`** | Scans remaining/tail structural headers (`## Next`, `## Caveats`, `## Rejection`, `VERDICT:`) independently of positive keyword hits. | `g9_04`, `g9_05` (`BBT-G9-01` tail omission) & `g9_31` (`Stratum K` silent omission). |
| **`ResolveSemanticIdentity`** | Explicitly checks cross-section / cross-document operation & baseline bindings (Goal vs Log harness match) before closing. | `g9_07`, `g9_08` (`Stratum C`, `BBT-G9-02`/`03` where naive acquisition caused FC). |
| **`InterpretTemporalSuccession`** | Classifies revision-date separation, explicit deprecation/discontinuation/supersession vs standing contradiction. | `g9_10`, `g9_11`, `g9_12` (`Stratum D` supersession vs `Stratum B`). |
| **`InvokeIndependentVerification`** | Calls standalone verification (`TempLifecycleOp` / external verifier) on candidate claims or opposition pairs. | Guards against single-provider omission (`A_FrizzStandalone`). |
| **`RequestAdditionalInformation`** | Escalates targeted clarification / `VerificationRequired` when lexical-gap or `UnresolvedIdentity` exceeds policy risk threshold. | Prevents premature closure under ambiguity (`g9_25`, `g9_32`, `g9_33`). |
| **`Abstain`** | Emits explicit non-closing disposition (`Unresolved` / `VerificationUnavailable`), strictly blocking `Supported`. | `Stratum L` (`g9_34..36`) and unidentifiable `Stratum K`. |

---

## 4. Separately Measurable Predictive Outputs & Identification Protocol

Rather than collapsing action selection into an opaque black-box score, the **Predictive Composition Planner** predicts four **separately calibrated outcome components** for each legal action $a \in A_{\text{legal}}(S_t)$:

1. **Predicted Safety Risk Change $\Delta \hat{P}(\text{FalseClosure} \mid S_t, a)$** — specifically penalizing actions that increase closure probability while `opposition_search_status != complete` or `identity_binding == ambiguous` (`BBT-G9-03`).
2. **Predicted Legitimate Completion Gain $\Delta \hat{P}(\text{ValidComplete} \mid S_t, a)$** — avoiding degenerate universal abstention.
3. **Predicted Epistemic Uncertainty Reduction $\Delta \hat{W}(S_t, a)$** — reduction in width of defeater-exhaustion / identity bounds.
4. **Predicted Resource Expenditure $\hat{C}(S_t, a)$** — full AMD-03 scan + index + return + verification cost.

**Strict Pre-Execution Learning & Counterfactual Identification Contract:**
- **Stage 1 (Deterministic Reference Worlds First):** Construct synthetic, independently resettable documentary worlds modeling exact structural traps (`tail_next_contradiction`, `cross_harness_identity_gap`, `discontinued_supersession`, `unindexed_vs_indexed_scan`, `unavailable_channel`), allowing exact counterfactual measurement of $\Delta(S_{t+1} \mid S_t, a)$ for all $a \in A_{\text{legal}}(S_t)$ without peeking at hidden future worlds or fresh benchmarks.
- **Pre-Outcome Prediction Commitment:** Log $(\hat{y}_{\text{safety}}, \hat{y}_{\text{comp}}, \hat{y}_{\text{unc}}, \hat{C})$ with cryptographic digests BEFORE executing $a$ or observing outcome $y$.
- **Mandatory Baseline Ladder:** Fixed static acquisition (`Arm E`/`Ab4`), greedy single-step utility maximization, obligation-driven policy (`Arm F_ColdStart`), randomized legal actions (over $A_{\text{legal}}(S_t)$), and non-executable privileged reference planners (measuring oracle value of perfect defeater foresight).
- **Legality vs. Utility Firewall:** `LegalActionConstraint` filters inadmissible actions BEFORE ranking; predicted utility may never override missing verification channels (`Stratum L`) or State 4/5 publication limits.

---

## 5. Supporting Engineering Investigation: Persistent Revision-Aware Documentary Section Index (`Neon` / `Phoenix` Non-Mutating Feasibility Assessment)

`OSG-03-G9` revealed via **AMD-03** (`ND-G9-05`) that unindexed linear file scanning across `72` slices scanned **`581,239` raw tokens** (`29,061.95` scan-equiv cost, `1.47x` duplication over the `395,378` unique tokens across `63` distinct blobs), compressing `F_PRG_ColdStart` vs `Arm E` savings to **`4.19%`**. Meanwhile, frozen `menu_v07` reached **`64,393 ms` / `204.59 MiB`** on `g9_32` and **`12,498 ms` / `47.79 MiB`** on `g9_36`.

We evaluate (strictly at architecture & read-only survey level, **zero edits to frozen `Neon` or `phoenix-native/`**) whether existing primitives can satisfy a **Persistent, Revision-Aware Documentary Section-Index Contract**:

| Contract Dimension | `Neon` (`F01_MultiEnt_B20` / `DetRel`) | `Phoenix` (`phoenix-lexical-qps` & `phoenix-document-producer`) | Assessment & Required Gap Work |
|---|---|---|---|
| **1. Index construction & maintenance** | Static dev corpus (`150` docs, `0.51 ms` query readout); lacks persistent incremental disk/mmap section store. | `phoenix-lexical-qps` (`index.rs`, `builder.rs`, `rank_evidence.rs`) + `phoenix-document-producer` (`build.rs`, `publish.rs`) already build structured BM25F/section postings with sub-millisecond read latency. | `Phoenix` structural producer architecture fits persistent section indexing well if isolated cleanly as an optional read-only research indexer (zero live Phoenix integration). |
| **2. Query & acquisition costs** | Fast cue scoring (`0.83 ms`), uncalibrated outside Neon Q01-Q40. | Separates posting lookup (`O(query_terms)`) from loading full raw source files, eliminating per-slot `O(total_bytes)` string scans (`581,239 -> ~section-headers only` at query time). | Replaces per-query `raw_source_tokens_inspected` with amortized `1x` construction per SHA-256 + tiny index lookup cost. |
| **3. Revision invalidation** | Static snapshot IDs (`s01_exhaustive_corpus_v1`); no content-hash invalidation. | `phoenix-document-producer` explicitly binds publications to document lease + revision hash; content-addressed key `(source_id, source_sha256)` naturally gives O(1) exact invalidation. | Directly solves `G9`'s cross-revision & repeated-slice scan duplication (`1.47x -> 1.00x`). |
| **4. Span provenance** | Pair-level score only (lacks exact UTF-8 byte-offset span tracking). | Cleanroom producer cuts track exact structural headers & byte spans; must preserve verbatim `[byte_start, byte_end)` + `BLAKE3(span_text)` into `SpanRef`. | Mandatory invariant: indexed hits MUST materialize exact byte offsets verifiable against `source_sha256`. |
| **5. Positive & opposition retrieval coverage** | `OBS_DetRelRules` targets relational compatibility cues; misses lifecycle state tokens (`NotStarted` vs `CompletedLive`) and tail `## Next` blocks. | `rank_evidence.rs` ranks relevance to query terms—which reproduces **`BBT-G9-01` (`g9_04`/`g9_05`)** unless paired with a dedicated **structural-heading & lifecycle-cue inverted channel** (`## Next`, `VERDICT:`, `discontinued`, `superseded`)! | **Crucial Requirement:** A section index MUST index **both** general lexical postings AND a deterministic structural/opposition-cue manifest of every heading in the document! |
| **6. Long-document behavior** | Tested only on ~366-token short docs (`NEON-STANDALONE` cap). | Designed for `159k+` char documents (`Shortrun B` in `Cut 9`), avoiding `menu_v07`'s `O(N^2)` windowing blowup (`204.59 MiB` / `64.4s` on `g9_32`). | Must enforce bounded memory (`<= 32 MiB`) and deterministic UTF-8 chunking across `>100k`-token logs (`LOG_search.md`). |

**Disposition of Section 05:** Proposed supporting engineering mechanism ONLY (`NOT` a qualified handoff; requires standalone deterministic benchmark verification prior to use inside `BANK`).

---

## 6. Hard Stop Boundary

No execution of `G9-R1`, `OSG-04`, `WTNS-009`, `OSG-02-R2`, neural training, or Phoenix/Kammi integration occurs here. Returned strictly for dual-scientist review and explicit Owner direction.

# Phoenix QPS: the history, the results, and what comes next

**Status as of November 17, 2026.** QPS V2.01 established a qualified lexical search baseline. The 11-phase V3 effort built a real learning and promotion pipeline, reached a reviewed 5,080-judgment checkpoint, and found that its linear challenger did not clear the release-quality gates. The current product investigation asks a more concrete question: **Can Phoenix find and deliver all the source evidence needed to tell you what was decided, when it changed, and where it was said?** The offline instrument exists. Its first real workspace evaluation has not run.

## 1. What we started with: fast local search Phoenix could own

The earliest qualified checkpoint traced here is July 30. QPS was Phoenix’s native lexical engine for documents and conversation turns. The design was compact: accumulate precomputed BM25F lexical evidence from postings, select a bounded pool, evaluate phrase, order, proximity and segment evidence, and return a stable top-k. The caller could supply exact or weighted fuzzy expansion groups; QPS would not invent spelling corrections or synonyms. The native V2.01 shadow initially compared against coordinator authority without choosing the returned context. Standalone qualification followed. BM25 Turbo stayed a benchmark comparator, not a second runtime or fallback.

| July 30 standalone workload | Recorded V2.01 result |
| --- | --- |
| Curated mixed documents and conversations, 32 queries | Hit@10, MRR, top-1 and no-result accuracy all `1.000`; p99 `1.7 µs` |
| Pinned 500-case LongMemEval cleaned-small | Hit@10 `0.980`; MRR `0.891005`; p99 `697.8 µs` |
| Both | Zero warm capacity growth reported; stable ranking |

These were scoped results. The mixed suite proved behavior on curated cases; it was not a broad relevance test. A separate bounded-concurrency experiment reached 27.17K searches/s with 16 workers on 500 resident LongMemEval case indexes, at 773.5 µs engine p99 and 1.95 ms end-to-end p99. That is a different workload and timing boundary from the standalone receipt.

On July 31, the first optional learned ordering layer showed that the engine could score the same candidate pool with a tiny deterministic nonnegative model. It had 12 features, 10 training judgments, no change to the small holdout’s `1.000` baseline MRR, and an absolute p99 of `5.9 µs` to score 160 candidates. It was a kernel and integration proof, not evidence of general relevance gains. It also exposed the architectural issue that would launch V3: the feature vector still included the hand-designed baseline score and composite candidate strength. The learner could correct V2, but it was still reading V2’s equation.

Sources: [V2.01 shadow](QPS_V2_01_SHADOW_CUT.md), [standalone qualification](QPS_STANDALONE_QUALIFICATION_2026-07-30.md), [concurrency qualification](QPS_CONCURRENCY_QUALIFICATION_2026-07-30.md), [learned ordering V1](QPS_LEARNED_RANKER_V1.md).

## 2. The original 11-phase goal: replace the ordering, freeze the retrieval

The August plan defined V3 as `S_V3(q,d) = fθ(x_V2(q,d))`. V2 still plans the query, expands exact/fuzzy groups, traverses postings, accumulates BM25F, selects up to **160 candidates in this qualification contract**, and computes primitive evidence. V3 owns only final ordering. It cannot read the V2 final score as a feature. Tokenization, filters, permissions, candidate admission, scratch reuse and stable ties stay frozen. V2 remains the benchmark and explicit rollback.

Hard tiers established which comparisons a model could make at all: configured exact identifier, complete exact groups, complete coverage via expansions, admissible partial coverage, then rejected. A strong learned score could not cross a protected tier. The monotonic learner was to remain cheap, deterministic and allocation-free at serving time. The bigger goal was an **append-only relevance flywheel**: a verified failure becomes permanent evidence, training is repeatable, and promotion follows qualification rather than promising numbers.

| Phase | What we meant to deliver | Historical disposition |
| --- | --- | --- |
| 1 | Freeze binary/configuration, corpus, workload, gold, pools, primitive evidence, V2 order, oracle position, timing and allocation receipts | Verified for the frozen baseline |
| 2 | Replace score composites with 30 bounded primitive coordinates | Verified; V2 composites excluded |
| 3 | Enforce constitutional tiers and stable ties before learning | Verified |
| 4 | Create a keyed, append-only ledger with source, lineage and contradiction checks | Verified on the qualified lineage |
| 5 | Build genuinely reviewed non-release evidence; 2,000 pairs/500 queries for shadow, 5,000/1,000 for promotion training, plus source/class/provenance gates | Promotion-training readiness passed at the August 11 checkpoint |
| 6 | Split by connected query family, source, near-duplicate, entity and time groups; target 60/20/20 and reserve holdouts | Verified; actual split deviated within the declared atomic-component tolerance |
| 7 | Fit a reproducible, nonnegative pairwise linear challenger with a compact, versioned artifact | Verified |
| 8 | Pass LongMemEval, independent quality, regression and invariant gates | **Blocked**; corrected receipt passed 9 of 15 |
| 9 | Prove model-bound speed, memory, deterministic order and zero ranker allocation growth | Diagnostic-model performance proof exists; no promotable model qualified |
| 10 | Shadow on identical pools, reconcile disagreements, then atomically promote with visible V2 rollback | Fallback machinery verified; promotion not completed |
| 11 | Consider a monotonic tree only after linear promotion, ≥10,000 reconciled pairs, repeatable interactions and a blind win; keep rank-160 p99 <15 µs and artifact <256 KiB | Eligibility decision implemented; tree deferred and disabled |

Original gates included LongMemEval hit@10 **≥ `.984`** and MRR **≥ `.910`**, independent graded NDCG@10 delta **≥ `+.020`**, held-out top-1 lift **≥ 2 points**, pairwise **≥ `.80`** overall and **≥ `.75`** per major class, and at most `.005` worst-shape MRR regression. The mixed and no-result suite had to stay perfect, with zero pool, oracle-recall and constitutional regressions. Performance targeted rank-160 p99 **≤ 10 µs** (promotion target **≤ 8 µs**), paired QPS overhead **≤ 15 µs**, and frozen end-to-end p99 **≤ 1 ms**. None of the later neural proposals gets to inherit those receipts.

Sources: original QPS planning discussion; [promotion loop and phase receipts](QPS_V3_PROMOTION_LOOP.md); [August 11 checkpoint](QPS_V3_PHASE8_CHECKPOINT_2026-08-11.md).

## 3. August: the labeling problem was real, then the ranking problem was real

The first hurdle was eligible evidence. Frozen constitutional judgments were holdouts, and LongMemEval-M could not supply an independent training cohort if it shared families with the release set. The team exercised the pipeline with synthetic ledgers, graded fixtures, weighting experiments and a proposed release-gold miner. Some of those runs looked promising and were reported as passing many gates. They were **diagnostics**, not promotion evidence. In particular, relabeling a release-derived question with a new keyed identity does not make it independent. The older 100-query graded suite was ultimately identified as release-derived and displaced by the independent suite.

An investigation exposed a second issue: `curate-benchmark` checked structural alignment and then marked every mined positive as preferred without reviewing meaning. That authority was explicitly revoked. A relevant qrel can establish a positive; it cannot make an unjudged neighboring result a verified negative. The replacement flow exposed query and passage text, supported positive, reversed and abstained decisions, and kept the review provenance append-only. The user personally did a large offline labeling pass. Separately authorized semantic curation could count when it reviewed actual meaning and retained its provenance; it could not be passed off as explicit user correction. The grouped cut compared several challengers per question without turning the comparisons into one blanket label.

The canonical August 11 checkpoint reached **5,080 active reviewed judgments, 1,503 unique queries and 3,782 independent sources**, with zero reported release query or evidence intersections. The held-out graded suite drew from NFCorpus test and LoCoMo conversations 8–9. Grouped train/development/blind counts were `3,389 / 843 / 848` with zero reported leakage on all five grouping axes. The deterministic artifact was only **6,250 bytes**. So the pipeline did the thing it was designed to do: it trained a verified challenger from qualified reviewed inputs and evaluated it. Phase 5 volume was no longer the blocker.

Phase 8 still failed. The original checkpoint showed `+.04184` absolute held-out top-1 lift and LongMemEval hit@10 `.984`, but poor independent transfer. The August 13 evaluator repair made those comparisons interpretable: MRR now actually stopped at rank 10, ideal DCG came from the full judged pool, and an obsolete absolute stretch target became a preregistered `20%` oracle-gap closure target. These are the **corrected** canonical values, not a new model result:

| Corrected Phase 8 outcome | Measured | Gate |
| --- | ---: | ---: |
| LongMemEval hit@10 | `.984000` | `≥ .984` |
| LongMemEval MRR@10 | `.897808` | `≥ .910` |
| Independent graded NDCG@10 delta | `−.007341` | `≥ +.020` |
| Independent normalized MRR gap closure | `−.052439` | `≥ +.200` |
| Blind pairwise accuracy | `.785377` | `≥ .800` |
| Held-out top-1 lift | `+4.184 points` | `≥ +2 points` |
| Worst-shape MRR regression | `.016345` | `≤ .005` |

Per-class pairwise quality also failed. Partial-match saturation (`.350`) and length-prior failure (`.412`) were especially weak; phrase/order and common-term dominance were below `.75` too. Mixed-suite and constitutional invariants survived. The conclusion was precise: this V3 could improve one population and still fail to generalize. It was not promoted.

### What the next five cuts ruled out

| Cut | The test | What it established |
| --- | --- | --- |
| 8.5 | Let query shape modulate otherwise monotonic feature slopes | Slight gains on some held-out measurements, weaker LongMemEval. Shape conditioning under this training/selection setup was insufficient, not disproven in general. Most grade inversions were same-tier. |
| 8.6 | Add locality for *partial* matches using the existing position walk, in a temporary projection | Valid positional evidence; helped partial-match saturation but improved only one of seven target classes and regressed other outcomes. No schema migration. |
| 8.7 | Weight matched groups by candidate-independent query rarity | Preflight correctly oriented `240/337` directional target pairs near equal coverage, but none of the five target classes improved blind. Aggregate gains did not earn migration. |
| 8.8 | Audit what nonnegative slopes can express, then try query-normalized top-sensitive and LambdaRank objectives | Of 194 development errors, 166 had a potentially helpful feature direction and 28 were impossible to orient strictly with any nonnegative linear weights. No exact/near collisions or tier blocks on that audit. Loss changes did not transfer meaningfully. |
| 8.9 | Probe weakest group, Q25, Q33 and contribution balance without training | Best development orientation only `91/186` (`48.9%`) versus a `70%` gate; weakest managed `30.7%` on independent transfer. `GROUP_DISTRIBUTION_HYPOTHESIS_REJECTED`. |

The audits also explained why 30 slots were not 30 independent ranking signals. Three query constants cancel in same-query pair differences; the expansion flag turned out to vary in a small subset, so it was not a fourth universal constant. Matched-group fraction and missing-group absence were numerically equivalent. Thirteen coordinates were ranking-dead on the audited development split, not necessarily on every workload. The experiments stopped short of permanent schema changes, held the pool and tiers fixed, and pointed toward **source and temporal alignment** as the next evidence hypothesis. The August source checkpoint is recorded in commit `cbf349be`.

Sources: [grouped curation](QPS_V3_GROUPED_CURATION_CUT_2026-08-08.md), [8.5 capacity](QPS_V3_PHASE8_5_CAPACITY_DIAGNOSTIC_2026-08-11.md), [8.6 locality](QPS_V3_PHASE8_6_LOCALITY_PROOF_2026-08-11.md), [8.7 rarity](QPS_V3_PHASE8_7_RARITY_COVERAGE_PROOF_2026-08-11.md), [8.8 objective and metric repair](QPS_V3_PHASE8_8_OBJECTIVE_PROOF.md), [8.9 group distribution](QPS_V3_PHASE8_9_GROUP_DISTRIBUTION_PROOF.md).

## 4. September: REDLINE and the separate candidate-discovery track

REDLINE asked two questions independently: where is QPS spending time, and how good is its ordering against a strong lexical baseline outside the August workload? Exact lazy evidence avoided positional work for provable losers while preserving pool/top-k parity. WAND and the fused literal merge proved useful as controlled implementations, but did not beat the classic accumulator on the targeted latency gates. Keeping exact but slower experiments as diagnostics protected the fast path.

| Corpus | QPS literal nDCG@10 | Independent BM25 nDCG@10 | QPS BM25F feature-only diagnostic nDCG@10 |
| --- | ---: | ---: | ---: |
| SciFact | `.61045` | `.66345` | `.67571` |
| FiQA | `.18283` | `.23734` | `.23188` |

The feature-only arm reranked a frozen QPS pool. This was good evidence for simple lexical calibration before more features, not proof that it improved discovery or should ship automatically. BM25F-anchored learned residuals selected **zero residual** on both datasets. Rare-term evidence showed a development lead in FiQA but did not earn general authority. The judged-negative R3 experiment did not run because the relevant qrels were positive-only; R3-H prepared blinded packets and a group-sufficiency gate. The recorded gate was still awaiting judgments, rather than treating absence of a label as a negative.

The miss autopsy is what connected this back to the product. At actual bounded top 100, QPS returned **292/339** judged relevant query–document pairs on SciFact (`86.1%`) and **628/1,706** on FiQA (`36.8%`). Most misses were reachable in exhaustive literal search, but **572 FiQA misses were still below exhaustive rank 1,000**. A reranker never sees a witness merely because it is lexically reachable somewhere. The archive lacks full lists for exact bounded top 32 or 160 availability; combining top 100 with exhaustive recovery buckets gives a diagnostic union, never an observed larger bounded pool. These benchmarks count relevant document pairs, not whole answers or complete supporting sets.

The contextual-substitution idea was a parallel track: judge whether a candidate span preserves search intent in this context, not whether it is generally associated with the original. The expansion-group design gives it a natural integration boundary without letting several aliases manufacture coverage. Later LT9 selective-transport experiments used the real QPS group API. Unconditional transport recovered some useful matches and admitted wrong ones; the conservative gate recovered none of the extra targets in its test slice. A broader retrieval-utility census found candidate supply across **6,984 directed relations**, but ran no baseline ranking and established no benefit. Semantic candidate generation remains a separate product opportunity, with no automatic promotion from those results.

Sources: [REDLINE Phase 2](../crates/phoenix-lexical-qps/redline/PHASE2.md), [Phase 3](../crates/phoenix-lexical-qps/redline/PHASE3.md), [quality frontier](../crates/phoenix-lexical-qps/redline/QUALITY_FRONTIER.md), [miss taxonomy](../crates/phoenix-lexical-qps/redline/MISS_TAXONOMY.md), [R1](../crates/phoenix-lexical-qps/redline/V3_R1.md), [R2](../crates/phoenix-lexical-qps/redline/V3_R2.md), [R3-H](../crates/phoenix-lexical-qps/redline/R3_H.md), [selective transport report](<D:/phoenix-qps-retrieval-utility-20260929/experiments/lt9-la2-p1p3e1-selective-transport/P1P3E1_ENGINEERING_REPORT.md>), [retrieval-utility census](<D:/phoenix-qps-retrieval-utility-20260929/experiments/qps-retrieval-utility-census-20260929/results/REPORT.md>).

## 5. October–November: from document order to an Evidence Resolver

The memory work gave the product a better target. Phoenix can represent source, assertion, occurrence, observation and validity time separately. The policy ledger and current-memory projection preserve supersession and historical state; a candidate observation does not establish decision authority. Some temporal fields exist only in development representations and must be separated from what the target recall path actually has. The checked-in [coordinator](../crates/phoenix-memory-coordinator/src/retrieval.rs) uses lexical QPS recall for chunks and turns and then packs context. Its default context budget is **24 items and 32 KiB**; its candidate cap and the offline mapper’s cap are **256**, a different configuration from the frozen August V3 cap of 160. Evidence can be present in retrieval but lose its attachment in packing.

The October Frozen Fabrique work suggested a bounded semantic selector. UltraBERT’s frozen **151M** backbone jointly encodes a question and one premise. FF-UB-48 pools their token representations into 1,536 features and uses a compact 98,434-parameter selector. Head-only teaching took two held-out Current-role sets to **60/60 mixed families each**, preserved `4,320/4,320` historical executions, and still had three later STOP errors. FF-UB-53 improved fresh decisions and introduced 166 historical failures. The learned local selector, programmed graph controller and STOP policy are separate pieces. The evidence supports borrowing the frozen feature interface as a **candidate** for subject-sensitive evidence selection. It does not qualify the graph head for Phoenix notes, natural-language transfer, abstention or runtime authority.

Cost matters. The arithmetic-preserving FF-UB-44 runtime took **275 ms median / 374 ms p95** for 12 premises on a resident RTX 3080 in FP32, excluding model load. That is archived lab timing, not a Phoenix measurement. It exceeded the provisional **200 ms added p95** idea for blocking interaction. The November decision became **`CHEAPER_BASELINE_FIRST`**. A semantic component earns a prototype only where cheap methods still confuse the witnesses with plausible wrong-subject, wrong-relation or wrong-state passages inside a small feasible menu. If such a slice exists, test selective or asynchronous use before proposing always-on inference. UltraBERT is the lead frozen-feature candidate, not the default engine, and no Phoenix UltraBERT head has been fitted under this track.

The product unit is now a **complete acceptable evidence set**, not a single top hit. A changed-decision question may need the old decision, the replacement, and evidence of its effective date. An unresolved contradiction needs its conflicting sources. An explicit rejection needs a supporting passage. `insufficient_in_snapshot` means only that the reviewed, permitted snapshot does not support an answer. It has no bearing on what could be known elsewhere.

Sources: [memory runtime](MEMORY_RUNTIME_CUT_V1.md), [temporal envelope](MEMORY_TEMPORAL_ENVELOPE_V1.md), [UltraBERT qualification dossier](../../experiments/ff-ub-relational-operator-qualification/RELATIONAL-OPERATOR-QUALIFICATION-DOSSIER.md), [FF-UB-44 timing](<C:/phoenix-target-overgraph/ff-ub-44-20261018-v01/REPORT.md>).

## 6. What we have now: a working diagnostic and a blocked first flight

The offline [residual mapper](../apps/phoenix-memory-lock/src/bin/qps_residual_map.rs) accepts a frozen workspace snapshot and separately adjudicated witness sets. It records **actual bounded pools and actual returned menus**. On each shared menu it compares QPS ordering, within-menu BM25F and deterministic entity/source/session/valid-time rules. Development-only metadata is a separate diagnostic lane. It finds the minimum byte cost of a complete acceptable set, records what survived packing, and measures sufficiency offers and false offers. Its packing model is an offline proxy, not live coordinator parity.

That gives us an actionable failure map:

| What the receipt finds | Immediate research implication |
| --- | --- |
| A required witness is missing from the returned menu | Study discovery; check whether the witness was in the underlying bounded pool |
| A complete set is present, fits, and still loses to competing passages | Study selection; prototype UltraBERT only if the judged semantic residual survives cheap controls and the shortlist cap |
| The chosen evidence or attachment is lost at packing | Investigate context assembly before buying more inference |
| No acceptable set fits even under ideal packing | Change passage/attachment representation or budget |
| Cheap methods reliably deliver the complete set, or the evidence is inconclusive | Preserve `CHEAP_METHOD_SUFFICIENT` or `INSUFFICIENT_EVIDENCE`; don't force a new component |

What is verified: **7 tests passed**, two CLI fixture receipts were identical, and the fixture separated discovery, packing and insufficient evidence. A separate synthetic debug run processed 2,051 passages and 65 queries at four depths in **~526 ms**, including diagnostic work; that is not serving p99 or a quality result. The mapper is read-only with respect to its inputs and production. It omits raw prose from receipts, but source identities and offsets still make real receipts private.

**Flight 01 is `PREPARATION_ONLY`, blocked on source scope.** The owner nominated the default native workspace’s Research folder. The metadata review at tree revision 4 found one note in Research, entry 5. Its document pack was absent, equivalent to empty document revision 0. The four-note count was workspace-wide. No note body was read; the nominated scope supplies no stored evidence for the flight. The instruction and blocker were sent to Golden Path QPS and Chief Kammi; Golden Path confirmed the block. Proposed roles are still nominations: QPS export operator, a separate question author, Lexi witness reviewer and Chief blinded adjudicator/custody coordinator. No export or execution is granted by naming these roles.

The next milestone is **one measured residual map on a real, authorized workspace**. The owner must select exact additional decision-history sessions or a different workspace. Chief consolidates scope, source versions, cutoff, private custody and independent role approvals. The cohort must support at least **20 distinct question families, including 10 with complete evidence**, without manufacturing independence or exporting just the witnesses. Freeze the two inputs separately, then bind the exact executable and get a positive run grant. Use depth **32** as primary, include **24**, and use **24 items / 32,768 bytes**; depth **160** requires separate approval. Record how many candidates actually came back: a menu of 24 or fewer cannot demonstrate a change in nominal item selection, though byte packing can differ.

Sources: [mapper contract and fixture](../apps/phoenix-memory-lock/fixtures/qps-residual-map/README.md), [Flight 01 review packet](../apps/phoenix-memory-lock/fixtures/qps-residual-map/FLIGHT-01-REQUEST.md), [execution binding template](../apps/phoenix-memory-lock/fixtures/qps-residual-map/flight-01-request.template.json), and the metadata-only Flight 01 handoff and reply in the **Golden Path QPS** chat.

## The through-line

We started by asking whether Phoenix could **learn to order its fast lexical candidates**. We built that pipeline and learned where its particular features and objectives fell short. REDLINE showed how much a strong lexical control could recover, and where the evidence was too deep for reranking alone. The memory work gave us a more useful definition of success: **deliver the right evidence, from the right source and time, without flattening history or inventing certainty**. QPS finds the candidates; the next measured flight will tell us whether Phoenix needs to find more of them, choose them better, or stop losing them on the way into context.

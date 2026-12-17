# Evidence span / UNKNOWN: exploratory protocol design v01

**Status:** proposed design; not a sealed protocol, construction grant, model grant, or evaluation authorization.  
**Parent:** [span screen desk review](<C:/code land/clean-rust/docs/frozen-fabrique-span-screen-desk-review-20261112-v01.md>).  
**Boundary:** applicability v1 remains closed; E4-01 and reserved evidence remain closed; E4-0 spent inputs and RP02 restricted history are excluded. Same-backbone generated-answer comparison is a separate future question.

## Research decision

Can a compact frozen-feature readout locate a query-relevant explicit evidence span, or return UNKNOWN, better enough than cheaper extraction baselines to justify a separately powered follow-up? This exploratory screen is not a callable qualification or a causal attribution of the contribution of pretraining.

## Source unit, rights, and split

Use **60 independent source-document clusters**, split before model exposure: 30 FIT, 10 DEV and 20 held-out. Each cluster supplies one answer-present and one matched answer-absent document/query variant: 120 inputs total, 40 held-out. The absent variant removes or masks the supplying statement without introducing a false statement; the same query remains meaningful and any remaining indirect mention or duplicate is independently adjudicated. Edits, passages, paraphrases, queries, near-duplicate documents, syndicated copies, shared templates and common upstream source belong to the same cluster. If no defensible independence boundary exists, merge them and stop if the required counts are unavailable. Hold out clusters and their derivatives as complete units; grouping names or edits as independent sources is prohibited.

Before collection, bind an enumerated source pool, selection algorithm, source snapshots, provenance and license/permission for reading, transforming, storage and research evaluation, including redistribution limits for any outputs. Use only material explicitly permitted for this purpose; unclear rights are exclusions, not implied permission. Record source lineage, exact/near-duplicate and template-grouping rules, split assignment, exclusions and version identities before fitting. Freeze a document/query length ceiling and the frozen model's tokenizer before collection; reject overlength documents before exposure rather than truncate away evidence or use different inputs per arm. Reserve enough documents only within a fixed precontact rule, and do not replace any case after model exposure. Sampling from a curated convenience pool supports claims only for that pool; no population inference follows merely from 20 different files.

## Labels and independent annotation

Each case consists of immutable original UTF-8 document bytes, a query for a single explicitly stated field, and separately held reference annotation. A source author prepares the matched variants and independently proposes labels and offsets. A blinded annotator, independent of the author, annotates both variants from their source bytes and query without seeing the author's labels. Lock both annotations before comparison. A third independent adjudicator resolves disagreements and checks that all equally valid minimal contiguous supporting spans are included; unresolvable or unsupported cases are rejected before model contact under fixed rules. Record annotator roles, time, disagreements, adjudications and exclusions. Neither oracle annotations nor post-hoc applicability hints enter any arm.

All arms return `SPAN(start_byte, end_byte)` or `UNKNOWN`. Byte offsets are zero-based, half-open UTF-8 offsets into the exact immutable input bytes; require `0 ≤ start < end ≤ byte_length`, and both endpoints on code-point boundaries. A span succeeds only if its exact offset pair equals an independently accepted minimal span. Identical text at a wrong occurrence, partial intervals, invalid offsets, unsupported inference, malformed output and timeout are errors. UNKNOWN is correct only when no explicit statement in the document establishes the requested field for the queried entity; it is not a claim that the field is false in the world. The scorer validates source-byte hashes and offsets. All conversion from token/character offsets back to original bytes belongs to the arm and is included in its cost and error count.

## Arms and equal information

Each arm receives the same document bytes and query, no gold spans or typed oracle metadata. Predeclare and version one candidate per arm before held-out predictions:

1. **Literal/regex:** a finite, documented rule set developed on FIT/DEV; an unparsed case returns UNKNOWN or failure according to the frozen rule.
2. **Lexical:** token/character overlap span ranking with query/field and entity proximity, a generic public entity detector if used, and an explicit no-answer rule. Tune only on FIT/DEV; charge candidate enumeration, detector and engineering effort.
3. **Small task-trained reference:** a span-plus-no-answer model capped at 5 million trainable parameters.
4. **Frozen-feature candidate:** a fixed pretrained encoder and tokenizer with a train-only-fitted span/no-answer readout capped at 100,000 trainable parameters; backbone weights stay frozen.

All fitted arms use the same FIT labels, at most 1,000 optimizer updates per candidate and one fixed initialization seed. DEV selects a single frozen configuration per arm from no more than four prospectively defined settings; log all attempted settings and acquisition costs. Literal/regex and lexical approaches must not receive an intentionally restricted parser to manufacture a neural advantage. Freeze models, thresholds, offset adapters, runtime and all decisions before held-out scoring. A pretrained-versus-random attribution claim requires a separately designed source control; this screen compares named systems only.

## Endpoints and decision rules

The primary outcome is **paired cluster success**: exact byte-span match on answer-present and correct UNKNOWN on the matched absent variant. Each arm has a denominator of 20 independent held-out clusters. Report present exact-match, absent UNKNOWN recall, false extractions, wrong-entity selections, invalid offsets, timeouts, and both directions of paired disagreement. Each variant's denominator is 20. No primary additional abstention option exists: UNKNOWN is one of the two legitimate outputs, and an invalid or missing output is an error.

The following numerical criteria are proposed now for approval before any construction, not inferred after results:

- **Minimum screening floor:** at least 18/20 paired successes, 19/20 present exact spans, 19/20 absent UNKNOWN decisions, and zero invalid byte-offset outputs. Report every false extraction and unsupported span.
- **Cheap-baseline stop:** if either literal/regex or lexical satisfies the same floor, scores within **one cluster (5 percentage points)** of or above the frozen candidate on paired success, and has lower measured end-to-end cold median latency, stop neural engineering for this declared source region. The one-cluster tolerance is an operational screening rule, not a statistical equivalence finding.
- **Candidate for separate follow-up:** if no cheap-baseline stop applies, the frozen candidate meets the floor and exceeds **each** cheaper baseline by at least three paired clusters (15 percentage points), request a separately powered and authorized comparison. Report performance against the small trained model even if it is not cheaper. This result is exploratory; do not claim a statistically established population advantage, callable qualification, or a pretraining mechanism.
- **Otherwise:** `INCONCLUSIVE / STOP THIS IDENTITY`; do not expand the panel, change thresholds or train a repair on held-out findings under this identity. If required source, annotation, provenance or runtime integrity is missing, report `NOT EVALUABLE`.

Record the 20 cluster-level success vector and paired `frozen-only` / `baseline-only` disagreements. Report the one-sided exact binomial 95% upper bound for the absent-case false-extraction rate **only if** the independent clusters are sampled under a justified common sampling frame; at zero errors it is 13.91%. For curated sources report raw counts and describe the frame rather than implying a population bound. Twenty clusters cannot establish low operational risk or reliably detect modest differences.

## Matched cost and bounded resources

Fix one device, resident model policy, thread count, precision, tokenizer versions and synchronization boundaries before DEV timing. Measure both candidate and baseline end-to-end cold latency from original bytes/query through a validated output; include loading separately, plus memory, model/tokenizer acquisition, annotation hours, engineering hours, training compute, storage, and output conversion. A baseline is cheaper only if its cold median is lower on the same inputs and hardware; a tie is not cheaper. Freeze cheap-arm eligibility on an input-only timing selection from DEV, then confirm the ordering on held-out inputs without changing eligibility. If the ordering reverses, mark the cost-based verdict inconclusive.

For held-out cost, use all 40 inputs, one fixed warmup per arm and three counterbalanced measured repetitions, with cache cleared and no output reuse for cold measurements; report median and p95, peak RAM/GPU allocation, plus separately labeled warm repeated-request latency. If cache or process reset semantics cannot be made equivalent, report the measured distinction and mark the economic gate inconclusive. Model loading is reported separately and amortized at 1, 100 and 10,000 calls; do not pretend human engineering hours and device time have a single conversion without an agreed rate.

Proposed ceilings: 12 author-hours, 12 independent annotator-hours and 4 adjudicator-hours; 5 million trainable parameters for the small model and 100,000 for the head; 1,000 updates per selected configuration and four DEV settings per arm; **2 GPU-hours total** for all fitting/DEV, **30 GPU-minutes** for held-out inference and timing, peak 8 GiB GPU allocation and 16 GiB process RAM. Predeclare the backbone, model-loading strategy, token ceiling and actual sharing assumptions. These are ceilings, not demonstrated feasibility. If a role, source right, cluster count or resource budget cannot be bound, stop before contact and request a prospective amendment.

## Custody and separate future interface test

Chief and the originating lab must approve the scientific trigger, rights, source/split freeze, independent annotation and exact grants for any construction, fitting, resource use and terminal exposure. Commit all predictions before the separate scoring worker accesses held-out reference annotations. Preserve exclusions, failures, source versions and completed outputs under existing custody. This document does not create data or grant access.

Only a later separately authorized experiment may compare this compact readout with generated answers from the **same** frozen backbone. It must supply the same source and query, score exact source occurrence or UNKNOWN, and charge generated-output parsing and alignment. Match quality and disclose differing supervision before comparing cost. Such a comparison cannot establish why the backbone acquired its computation.

# GEN-04 Descriptive Protocol V02

**Status:** Isolated campaign-runner candidate prepared for dual-scientist review. This is not a release lock or execution authorization.

**Authority boundary:** Development-only synthetic verification is permitted. Prospective inputs must not be opened, generated for evaluation, scored, or consumed until a separate Owner release grant binds this exact protocol, source manifest, executable, Track I and Track II input identities, forecast-custody receipt, and preflight receipt.

## Scientific disposition

Adopt the intended descriptive Branch C, subject to final Scientist 2 concurrence:

- H1 remains paired family-macro completeness, `POOLED - ORD`.
- H2 remains fractional lower-tail `CVaR_0.20` of frozen family active utility, `GEN - POOLED`.
- Retain 120 independent world clusters and the original sampling design.
- Proposed target weights are equal across N1-N3 and G1-G6, with equal weight across the six G axes and `1/18` mass per crossed cell. Equal novelty weights remain subject to Scientist 2 concurrence.
- Preserve original MID and equivalence margins only as descriptive reference points: H1 `+0.05` and `±0.025`; H2 `+0.03` and `±0.015`.
- Emit no confirmatory superiority, significance, MID qualification, equivalence, or population-winner classification.
- Do not conduct more inference-method research, enlarge the population, replace either estimand, or rewrite any forecast.

The descriptive estimator is the append-only `descriptive-v01` crate, imported as a local dependency. Its formulas and historical estimator comparison are unchanged. V02.1, its source, binary, locks, historical receipts, statistical failures, and forecasts remain unchanged.

## Target population and estimators

For world `w` in crossed cell `c`, with `n_c` worlds and `|F_w|` independently defined families, each family receives target mass:

`a_wf = (1/18) × (1/n_c) × (1/|F_w|)`.

All 18 cells must be present. With 120 worlds, cell sizes may differ by at most one; G1-G6 marginals must each equal 20 worlds and N1-N3 marginals must each equal 40. The report preserves both the target-cell-weighted estimator and the earlier family-uniform estimator; neither silently replaces the other.

H1 is the target-weighted average of family completeness differences `POOLED - ORD`; the metadata bracket is reported separately as `POOLED+META - ORD+META`. H2 is the difference of arm-specific target-weighted fractional lower-tail CVaR values at `α=0.20`, using the unchanged frozen family-active-utility function; it is not CVaR of paired differences. The historical unweighted values remain separately reported. All family, world, and crossed-cell outcomes remain inspectable. Per-cell CVaR is a diagnostic decomposition, not the aggregate estimand.

## Frozen arms and execution

The runner imports and verifies the six configurations and deterministic identities in `GEN_04_V02_1_PROTOCOL_LOCK.json`. It does not retrain, retune, adapt, or substitute arms. The original naked lexical/positional and observability-boundary metadata brackets remain separate. All arms execute through `DirectDenseScratch`.

The Track I bundle must contain 120 unique world IDs and generator-template IDs, exactly 20 worlds per G axis, exactly 40 per N stratum, all 18 crossed cells balanced within one world, no passive enrichment, and disjointness attestations from GEN-00 through GEN-03. Each world retains primary depth 24, declared depth 32 for secondary comparison, and the nominal 24-item / 32,768-byte / 1,500-token budget. Query IDs must be unique within each world and each query must be bound to its world axis. The exact source-manifest/input hashes and independent construction receipts remain mandatory release bindings; runtime structure checks are not a substitute for those attestations.

Track II remains a separate, fresh 60-slot natural-prose evaluation, six families of ten slots, with depth 24 and the nominal budget. Its pooling contract must cover all six frozen arms plus `independent_dense` and `source_discovery`, be fresh and disjoint from Track I and GEN-00, and be frozen before outcome disclosure. At least two distinct human annotators and independent blinded human adjudication are required; disagreements require a distinct third reviewer and adjudicated label. The executable reports agreement, span overlap, judged-only bpref, and pessimistic/optimistic nDCG bounds for unjudged returned candidates. Synthetic or AI-only judgments cannot satisfy this contract. Track II never enters Track I estimands.

Both packet types require exact schema, depth, budget, independent-construction, human-review, candidate-pool, passage-ID, query-ID, label, and UTF-8 span validation before evaluation. The private Track II primary package and adjudication receipt remain subject to their existing custody boundary.

## Resource-conditioned evaluation

The six frozen resource regimes are retained:

| Regime | Item budget | Byte budget | Token budget | Effective menu cap |
| --- | ---: | ---: | ---: | ---: |
| NominalPrimary | 24 | 32,768 | 1,500 | 24 |
| Loose | 32 | 65,536 | 3,000 | 24 |
| Tight | 8 | 8,192 | 600 | 8 |
| ByteStress | 24 | 16,384 | 1,500 | 24 |
| TokenStress | 24 | 32,768 | 600 | 24 |
| ItemStress | 6 | 32,768 | 1,500 | 6 |

For every arm, bracket, regime, world, and Track II packet, retain total and feasible completeness denominators. Attribute the first observed loss to query admission, corpus availability, acquisition/candidate recall, returned-menu selection, budget infeasibility, or final packing. An unavailable witness is not reported as an acquired-but-undelivered witness.

Physical measurements preserve the frozen absolute p95 ceiling of 88.8 microseconds, the same-bracket baseline scale-ratio ceiling of 3.0, the frozen GEN-00 index-memory ceiling of 2.0, zero warm scratch growth, zero direct-packing allocations, and full-operation allocation telemetry. Index memory is additionally compared with the within-bracket baseline. Latency uses one full-packet warmup followed by eleven cyclic interleaved sweeps; the per-query median across sweeps is the sampling unit, and p95 is computed across those query medians. The report also preserves world-level p95 and scale-ratio distributions, including maxima. Synthetic timings and resource gates are plumbing tests only and are not Phoenix or deployment qualification.

The original non-agentive `by` false-inversion guard remains reported with its exact denominator and Wilson 95% interval against the frozen `0.02` reference gate. Meta-policy false-demotion telemetry remains separate. No semantic guard threshold is tuned in this revision.

## Primary report, freeze, and residual atlas

The primary descriptive package contains:

- Original and target-weighted H1/H2 values, the original descriptive-only margins, and every family/world/cell result.
- All six arms, both information brackets, and all six resource regimes.
- Track II agreement, judgment coverage, rankings, and unjudged sensitivity.
- Candidate, menu, feasible-budget, and delivered witness-set measurements with full residual-level identifiers.
- Latency, memory, allocation, warm-growth, and semantic-guard telemetry.
- No inferential classifications.

Freeze the exact primary report and its SHA-256 before EXP-4E. The residual-atlas command must require a `PRIMARY_PACKAGE_FROZEN` receipt that binds the unchanged primary-report hash and private custody root before reading the primary report. Both report input and atlas output must be inside the receipt-bound private root. The atlas only describes the first observed failing boundary, missing/competing witness IDs, resource limits, and whether available observations could in principle permit the solution. Mechanistic explanations remain `UNRESOLVED` unless independently established; a failed current mechanism is not evidence by itself that a new mechanism is required. No contender, threshold, query, label, estimator, or budget may change after primary outcomes are observed.

The freeze receipt is a custody attestation, not a cryptographic signature or independent proof that no mutation occurred. The owner/reviewer process must preserve and verify the frozen package separately.

## Forecast custody and GEN-05

Preserve both original Scientist 1 and Scientist 2 forecast commitments, original revision identities, exact body bytes, commitment hashes, computational predictor identities, and scoring contracts. Do not synthesize, rewrite, or retrospectively adjust any forecast. The previous custody manifest reports both original bodies as author-private and not mutually bound; the agents must not open those bodies or bypass access controls. Exact original bodies and revision-aware hashes must be author-authorized and bound in a separate custody receipt before release readiness can be claimed.

After authorized GEN-04 outcomes are frozen, score only demonstrably applicable original targets. Report forecast errors, interval hits/misses, direction errors, and structural explanatory failures. If the target-cell estimator amendment makes an original forecast noncomparable, mark it noncomparable without credit or penalty based on the amended target. Preserve scientist disagreement and computational predictor differences.

## Release gate and explicit stop

This package is a candidate for review, not an execution-ready lock. Final readiness requires all of the following, separately evidenced:

1. Scientist 2 concurrence on this exact protocol and equal N1-N3 target weights; Scientist 1 concurrence is likewise bound to this revision.
2. Author-authorized mutual custody binding of both original forecast bodies, revision identities, and hashes, plus an applicability map and the unchanged computational-predictor lock identity.
3. Exact independently constructed Track I and Track II input identities, labels, source spans, independence and human-adjudication receipts, preserved in their authorized custody locations.
4. A release-build source/executable manifest and development preflight/integrity receipts bound to the final source, protocol, and executable; all historical hashes verified unchanged.
5. A separately recorded Owner release grant against those exact hashes and a verified private output destination.

The local runner checks exact hashes and a grant document before opening inputs. That check is not a signature scheme; an authorized custodian must control and attest the grant file and private output ACL. Missing or mismatched bindings fail closed.

Until a final lock and separate explicit Owner release grant both match, no prospective input may be opened, generated for evaluation, scored, or consumed. The current development-only synthetic fixture is not prospective evaluation data. No GEN-04 or GEN-05 outcome, scientific closeout, forecast score, production integration, or GEN-06 continuation is authorized by this protocol.

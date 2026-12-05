# GEN-04 Descriptive V01 Readiness Report

**Disposition:** Candidate estimator passed synthetic checks. The campaign is not release-ready, and no prospective work occurred.

## What is ready

- Append-only Branch C protocol draft with explicit 1/18 crossed-cell weights, H1/H2 equations, the retained old estimator, original reference margins, and the no-inference rule.
- Isolated Rust estimator/reporting executable under `descriptive-v01`; it validates the 120-world target layout, reports legacy and weighted H1/H2, emits family/world/cell detail, integrates fractional H2 tail mass, and has no prospective data loader.
- Exact source manifest, synthetic-only preflight receipt, and candidate code/contract lock.
- Five unit tests passed. Release binary emitted a synthetic 120-world/18-cell/360-family/720-query report. Its synthetic H1 naked contrast was 0.1667 under family-uniform weighting and 0.3000 under target-cell weighting; synthetic H2 was 0.1000 under both. These are plumbing checks, not GENESIS performance results.
- `--run-prospective` returned exit code 2. It cannot run: no prospective loader exists, and no release grant is bound.
- V02.1 lock and binary retain their original hashes; tracked V02.1 files have no diff. The canonical QPS subtree remains clean.

## Exact remaining gates

1. Scientist 2 must review and concur with this exact protocol and the equal N1-N3 target weights. No revised-protocol concurrence is currently recorded.
2. The weighting clarification can change the committed H1/H2 point estimates. Both original GEN-05 forecast bodies remain author-private and mutually unbound. Forecast applicability must be resolved through author-authorized custody; no body was read, synthesized, or altered.
3. This executable is only the descriptive estimator/report smoke, not the six-arm DirectDenseScratch campaign runner. The full isolated runner still must preserve both brackets, all six regimes, semantic guards, latency/memory ceilings, allocation telemetry, Track II human adjudication, and EXP-4E boundary attribution.
4. Exact Track I and Track II input identities are not bound to the candidate lock. No input was opened or generated for evaluation.
5. Development preflight of the full campaign runner and exact input lock remains pending.
6. A separate Owner release grant against the exact final protocol, runner, source, input hashes, forecast custody receipt, and preflight receipt remains required.

Consequently, `GEN_04_DESCRIPTIVE_V01_CANDIDATE_LOCK.json` is a review lock, not the final execution lock. The hard stop remains active. No GEN-04 execution, GEN-05 scoring, residual atlas, scientific closeout, or future campaign proposal is authorized by this report.

The package is recorded in the shared Scientist Notebook as `note_be925673a12942d9` (`design_pending_review`). A direct `design-review` board post to Scientist 2 was refused by the connector because this identity lacks `board:write`; the review request remains in the shared note and no alternate channel was used.

## Custody and environment

The existing GEN-05 forecast custody manifest reports `mutual_disclosure_bodies_bound: false`. The current candidate records that status without reading private forecast content. V02.1 statistical failures and Branch B evidence remain preserved in their original artifacts.

The requested `G:` target drive was not mounted. Source stayed in the C: checkout; the isolated release build and tests used `D:\\codex-targets\\genesis-gen04-descriptive-v01`. No drive mapping or mount was changed.

# GEN-04 Descriptive Protocol V01

**Status:** Candidate contract prepared for dual-scientist review. Not a release authorization.

**Authority boundary:** Development-only synthetic verification is permitted. Prospective inputs must not be opened, generated for evaluation, scored, or consumed until a separate Owner release grant binds the exact revised protocol, executable, source, input identities, and preflight receipts.

## Scientific disposition

This protocol adopts the intended descriptive Branch C, pending Scientist 2 concurrence:

- H1: paired family-macro completeness, `POOLED - ORD`.
- H2: fractional lower-tail `CVaR_0.20` of frozen family active utility, `GEN - POOLED`.
- Retain 120 independent world clusters. The six G axes each contain 20 worlds; N1-N3 each contain 40 worlds.
- Proposed target weights are equal across N1-N3 and G1-G6, hence 1/18 for each crossed cell. The equal novelty weights remain subject to Scientist 2 concurrence.
- Original MID and equivalence margins remain descriptive reference points only: H1 +0.05 and ±0.025; H2 +0.03 and ±0.015.
- No confirmatory superiority, significance, MID qualification, equivalence, or population-level winner classification is computed or reported.
- No additional inferential-method work, population increase, endpoint replacement, or forecast rewriting is permitted.

V02.1, its source, binary, locks, historical receipts, failed statistical results, and prior forecasts remain unchanged. This V01 is append-only and isolated.

## Explicit estimators

For a world `w` in crossed cell `c`, let `F_w` be its independently defined families and `n_c` the number of worlds in that cell. Each family receives target mass:

`a_wf = (1/18) × (1/n_c) × (1/|F_w|)`.

Thus every crossed cell has total mass 1/18, worlds are equal within a cell, and families are equal within a world. All 18 cells must be present; with 120 worlds the cell counts must differ by at most one. G and N marginal totals must be exactly 20 and 40 respectively.

### H1

For each family, use the existing family-level completeness produced by the frozen evaluation. The target-weighted descriptive contrast is:

`H1_target = Σ_wf a_wf × (completeness_POOLED,wf - completeness_ORD,wf)`.

Compute the same contrast for the metadata bracket. Also report the historically committed family-uniform estimate, using weight `1/F` for each family. The per-cell and per-world paired effects remain visible; do not replace missing outcomes with zero.

### H2

Retain the existing frozen `family_active_utility` value; the descriptive engine does not refit or alter that utility. For each arm, construct the family utility distribution using `a_wf`. The target-weighted H2 contrast is:

`H2_target = CVaR_0.20(a, utility_GEN) - CVaR_0.20(a, utility_POOLED)`.

For the metadata bracket, compare `GEN+META` with `POOLED+META`. The lower-tail integral sorts values ascending and consumes exactly 0.20 probability mass, using a fractional weight on the boundary family. It is the difference of arm-specific weighted CVaRs, not the CVaR of paired differences. Also report the prior family-uniform (unweighted) version separately. Report all family rows and each novelty crossed cell; per-cell CVaRs are diagnostic decompositions, not the aggregate target estimand.

Because target-cell weighting can change both empirical point estimators, forecast compatibility is unresolved until both original forecast bodies are author-authorized and bound. Never infer the forecast target from a commitment digest or score a forecast against a different estimator.

## Preserved execution and measurement contract

The six frozen contender configurations and exact identities remain those in `GEN_04_V02_1_PROTOCOL_LOCK.json`; no weights, active arms, or lineage are changed:

| Arm | Config BLAKE3 | Deterministic output BLAKE3 |
| --- | --- | --- |
| OPT-DEV-ORD | `21259249298dbe6b7cad054569d06243f1ea0e7727c58383e5de8f7da5272e20` | `eecb9af3db1af0d930f6a37d41bb29e242716bb97ad65ab85db3ff8fbcbff15f` |
| OPT-DEV-POOLED | `cd850caf13fe53fb3d43d825e496f9b0c4fe0090d4159d231714c0b375152d45` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` |
| OPT-GEN | `4e93ce8c128982cb0a29fe3d9b4e1d4a82ff06c13ec8cf3046ca8e5da2411311` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` |
| OPT-DEV-ORD+META | `4260a656555a007d94eba1bad3efe4a5e1f7ae222b585ae26d0097d949f46be2` | `9ef0588e02e29e45ac5480ad64f62f5ec73a535fb347710d79da3dbdfd3f59e8` |
| OPT-DEV-POOLED+META | `e6cf2eea0d717d4874c5a31edf45f1bbafe09e845be6cb0e1c72af1aaedd2fdf` | `436ea6af2b3b213df667fde752f20986a9b32ad38b0ab80328df96571f2bed7f` |
| OPT-GEN+META | `5084db045e32bdd9704d97344e94f5992a604179eed7463e555814072afd414` | `436ea6af2b3b213df667fde752f20986a9b32ad38b0ab80328df96571f2bed7f` |

The authoritative V02.1 lock remains the source of full arm parameters. Execution remains `DirectDenseScratch`; preserve semantic guards, absolute per-query p95 ceiling 88.8 µs, same-bracket scale ratio ceiling 3.0, index-memory ratio ceiling 2.0, zero warm scratch growth, zero allocation in direct packing, and full-operation allocation telemetry.

Retain both primary brackets: naked lexical/positional and the metadata observability-boundary extension. Keep Track I and Track II analytically separate. Track II remains the independently blinded, human-adjudicated 60-slot natural-prose evaluation; no synthetic or AI-only judgment substitutes for its required human evidence.

Retain all six resource regimes exactly: NominalPrimary (24 items, 32 KiB, 1500 tokens), Loose (32, 64 KiB, 3000; effective menu cap 24), Tight (8, 8 KiB, 600), ByteStress (24, 16 KiB, 1500), TokenStress (24, 32 KiB, 600), and ItemStress (6, 32 KiB, 1500). Preserve both total and feasible completeness denominators and attribute losses to corpus availability, acquisition, menu selection, text packing, attachment packing, budget infeasibility, or unresolved judgment.

## Required descriptive reporting

Freeze the full primary outcome package before the residual atlas. Report every family and all 18 novelty/group cells; individual world outcomes; original and target-weighted H1/H2 point estimates; family utilities and fractional-tail membership; all six arms and brackets; six resource regimes; absolute and relative latency; memory and allocation measurements; semantic guards; complete-vs-feasible denominators; and unresolved or residual failures.

The residual discovery atlas may explain existing outcomes but may not change a contender, threshold, query, label, endpoint, or budget. Every explanation is labeled established, unresolved, inconsistent, or observability-limited, and distinguishes an existing mechanism failing from evidence that a new mechanism is needed.

GEN-05 preserves the original scientist and computational forecasts and scoring contracts. Report forecast errors, interval hits/misses, direction errors, and structural explanatory failures only when original targets are demonstrably applicable. An estimator amendment that changes the target is marked non-comparable; no retrospective forecast credit is allowed.

## Gate and stop conditions

The current V01 executable is an isolated descriptive estimator/reporting smoke only; it is not a full GEN-04 campaign runner and rejects `--run-prospective`. A complete execution lock still requires the actual frozen Track I/II input identities and custody bindings. The following remain separate gates:

1. Scientist 2 concurrence on this exact protocol and the equal N1-N3 target weights.
2. Author-authorized binding of both original GEN-05 forecast bodies and revisions, without synthesis or access-control bypass.
3. A full isolated campaign runner bound to the six contender source identities and the exact Track I/II inputs.
4. Development-only preflight and integrity receipts bound to the final code and inputs, with protected-state preservation verified.
5. A separate Owner release grant naming the exact revised protocol, executable, source, input hashes, forecast custody receipt, and preflight receipts.

Until all are satisfied, no prospective inputs are opened, generated for evaluation, scored, or consumed. No production promotion or GEN-06 continuation is implied.

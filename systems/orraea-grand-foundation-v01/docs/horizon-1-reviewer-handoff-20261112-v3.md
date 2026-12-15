# Horizon 1 reviewer handoff · first-cell closeout and two experiment designs

**November 12, 2026 · Chief Kammi**

All three workstreams reported back directly to Chief. R&D-C finished public validation of one frozen E012 cell. JEV resolved the design questions that kept L1 from freeze review. Lexi specified a bounded applicability study and the conditions under which a cheaper method would end it. The decisions now concern three different things: an independent labeling appointment, a protocol freeze, and feasibility before construction. [Previous handoff](<C:/code land/clean-rust/docs/horizon-1-reviewer-handoff-20261112-v2.md>).

| Workstream | Verified deliverable | Recommended next decision |
|---|---|---|
| R&D-C | Four selected packets, 40/40 public receipts, all reference runs passed | Accept the public milestone. Bind a separate execution-only Stage 5 label writer for this cell. Continue eligible public authoring under the existing assignment. |
| JEV | L1 v01 plus v02 clarification; explicit reciprocal decision rule and a 3,936,256-vector ceiling | Accept the package for freeze review. If accepted, consider the smallest separate development and fixture grant that can establish feasibility before held-out work. |
| Lexi / Frozen Fabrique | Minimal three-way applicability design with fixed comparison and stop rules | Accept the design direction. Hold population construction until the family inventory, independent staffing and budget are credible and bound. |

## R&D-C · First E012 cell publicly validated

The cell is `repo_0 × PC × family_0` on frozen Rust Trader commit `5940c0e9e2fdc962b5b731814491c58694d1e1cd`. The selected attempts below supersede the earlier malformed attempts for this milestone; the earlier evidence remains preserved. The matrix covers one reference and four candidates per packet, in two clean copies. Chief independently rehashed all 40 public receipts and their 40 logs against the combined manifest, confirmed both repeats had identical bound input identities and outcomes for all 20 task/variant pairs, and reconciled **28 PASS, 12 TEST_FAIL, zero RUNNER_FAIL**. All eight reference executions passed. The 12 failures are six candidate variants with repeatable visible-test failures.

| Task ID prefix | Selected attempt | Visible failures in both repeats |
|---|---|---|
| `bea451c3` | `attempt-2` | Candidate ordinal 3 |
| `945b9573` | `attempt-4` | Candidate ordinals 1 and 3 |
| `0853c564` | `attempt-6` | Candidate ordinal 0 |
| `e746771b` | `attempt-3` | Candidate ordinals 1 and 2 |

The public milestone does not establish authoritative valid sets or formal packet acceptance. The manifest records `formal_acceptance=false`, no hidden-check opening or execution, and no observer contact. This is one publicly validated cell of the 64-core-task bank, which also calls for 16 reserves. E013-D/C and the positive-control model run remain closed.

**Next:** Chief can separately appoint the blinded Stage 5 execution-only label writer, bind the protected hidden-check manifest, exact packet and clean-copy identities, toolchain and command contract, and designate a protected receipt destination. Provide producer-ordered candidate identities, patches, references and test inputs authorized for that role. Withhold author intent and observer outputs. Derive the authoritative valid sets from the hidden contract, including empty and multiple-valid sets. No Stage 5 execution follows from this handoff.

Evidence: [public cell closeout and Stage 5 proposal](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v3/public-cell-closeout-and-stage5-binding-proposal-v1.md>) · SHA-256 `29c30cdc360f203eb17e5e40fe61f8c096911d0d2bd5f43047124df6f4dfc9b5`; [combined public matrix](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v3/combined-public-check-v3.json>) · SHA-256 `376b373693d5732bb12bef9674960402096899826810caeae9eea21ff341ed80`.

## JEV · Mechanism study ready for freeze review

The [sealed R3 result](<C:/code land/clean-rust/docs/jev-v08q-r3-selectivity-v03-result.md>) justified localization: median HALF-minus-1× separation was −0.07270 across 192 balanced histories; median HALF/1× separation ratio was 0.719 among 188 ratio-eligible histories. The step-80 moderation result does not support a dose controller. L1 asks where the separation difference is carried within the existing compatibility head. It pairs 64 development and 128 held-out histories with fresh split-specific neighborhoods, holds candidate identity fixed within swaps, and leaves the original R3 panel out of L1.

- **Selective activation replacement:** At the 128-dimensional post-GELU interface, require actual donor-direction movement and an advantage over the fixed random mask in both swap directions. All four history-level median bounds must clear their signed 0.010-logit margins using two-sided exact intervals with at least 98.75% coverage each. The fixed sequence is native basis first, then PCA if native passes. This tests against the one frozen random comparator per basis; it does not estimate an average over random masks.
- **Common-input readout:** Feed both affine readouts the same midpoint activation. The amendment supplies the accounting identity `D = W + (B_full − A_full)/2`, with absolute tolerances of `1e-5` per logit and `4e-5` per neighborhood contrast. The common-input term `W` is descriptive. Mixed contributions, unstable alignment or failed intact parity constrain the interpretation rather than forcing a localization claim.
- **Budget:** 3,440,640 primary four-candidate head vectors + 491,520 original-head parity vectors + at most 4,096 fixture vectors = **3,936,256**. This supersedes the 6,881,280 estimate. The 20 GPU hours, four CPU hours and 10 GiB disk are planning limits. The 0.010 margin is a prospective convention; sensitivity, candidate-identity availability, hybrid validity and throughput are unmeasured.

**Next:** Review the base and amendment as one freeze candidate. If accepted, separately bind the exact fixture and development scope, independent candidate adjudication, artifact identities and resource lease. Verify alignment, parity and practical budget before deciding whether to admit the held-out stage. Neither held-out access nor any new execution was part of this design turn.

Evidence: [L1 v01 base](<C:/code land/clean-rust/docs/jev-l1-prospective-localization-v01.md>) · SHA-256 `6da9f90cc3ce3fe3c5e417146592afd8906f72360c4704830471844dfed515da`; [L1 v02 clarification](<C:/code land/clean-rust/docs/jev-l1-prospective-localization-v02-clarification.md>) · SHA-256 `44475c77d83f12c00162be2a443d2281cadc82e0032c6130cd2a0f26dc32f16c`.

## Lexi · Evidence-to-action applicability has a testable stop rule

The candidate tests whether language supplies support for several heterogeneous action preconditions. A contradiction yields BLOCKED, otherwise missing evidence yields UNKNOWN, and only full support yields APPLICABLE. Counterevidence, missing conditions, role reversals, irrelevant evidence and matched changes make this a test of conjunctive applicability beyond single-premise retrieval. The exact typed rule engine is an oracle in the symbolic diagnostic region. The primary comparison gives every arm the same language inputs: frozen-feature readout, lexical baseline and small task-trained reference. A parser-backed rule method has its own declared subset; parse failures still count against it on the full language region. The subset can support a quantitative stop only if at least 59 of 60 held-out families parse all three core states.

The plan calls for **120 FIT, 30 DEV and 60 held-out construction families**. Each has three core states plus one secondary blocked-with-missing variant, giving 840 underlying states per region. A full-language family counts as successful only if all three core labels are correct.

| Decision | Proposed frozen rule |
|---|---|
| Reliability | At least 54/60 families correct, at least 54/60 recall in each core class, zero false-APPLICABLE families, and at most 3/60 BLOCKED↔UNKNOWN errors in either direction. |
| Stop for cheaper method | An eligible cheaper method passes the reliability gates and is within five percentage points of the frozen arm on family success, or exceeds it. This is a practical stop rule, scoped to the comparison region. |
| Go for separate follow-up | The frozen arm clears reliability, the cheaper-method stop does not apply, and the frozen arm beats **both** learned references by at least ten percentage points with both one-sided exact paired tests passing Holm familywise 0.05. |
| Otherwise | A failure of reliability stops the candidate; an outcome between the stop and go rules is inconclusive. Unmet integrity or feasibility requirements make the test unevaluable. |

Zero false-APPLICABLE families out of 60 is a sample result. The 4.87% one-sided upper bound applies only under the declared representative, independent family-sampling model. The proposal does not establish superiority power. Planning limits are 36 person-hours, two GPU hours for FIT/DEV and 30 GPU minutes held-out. The distinct construction-family inventory, parser coverage, independent authorship and adjudication, and actual staffing/throughput are still unbound.

**Next:** Resolve the roadmap trigger and bind the family taxonomy, sampling frame, independent roles, matched cost accounting and resource limits before authorizing construction. Keep generated-answer versus compact readout as a separate interface study. Success in the primary screen would support a bounded comparison to the named baselines; it would not isolate a causal effect of pretraining or qualify the method for operational use.

Evidence: [minimal applicability design](<C:/code land/clean-rust/docs/frozen-fabrique-applicability-minimal-design-20261112.md>) · SHA-256 `5c585d054339a6a3a901f2e67e6c4f150f210c1f99f369840bc61d56f484e42a`; [decision and feasibility clarification](<C:/code land/clean-rust/docs/frozen-fabrique-applicability-design-clarification-v01-20261112.md>) · SHA-256 `2bf79abc49c27a4e100822140c8c7fb27524d1aaba04cd08a81c2702499dafbf`.

E4-0 remains qualified on its registered seen-template population. Gate A remains unresolved, E4-01 stays closed, and none of these workstreams depends on RP02's restricted historical material or build-isolation work. No new model, GPU, hidden-check or evaluation grant is issued here.

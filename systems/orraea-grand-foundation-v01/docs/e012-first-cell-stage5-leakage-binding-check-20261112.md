# E012 first cell Stage 5 leakage binding check

**Disposition: Stage 5 held for review of the selected packet versions and protected execution bindings.** The first cell's public milestone is accepted.

The September 27 independent leakage review recorded `PASS_WITH_SCOPE_NOTE` for the same four task IDs. I compared its recorded request and candidate hashes by role against the selected public closeout. Three of 20 bindings match. The two differences for `bea451c3` are an ordinal swap. For the other three packets, each request and all four candidate bindings differ by role. This is an evidence coverage gap. The comparison does not establish a leak.

| Task | Selected attempt | Request and candidate hashes that match the historical review by role |
|---|---|---:|
| `bea451c3` | 2 | 3/5 |
| `945b9573` | 4 | 0/5 |
| `0853c564` | 6 | 0/5 |
| `e746771b` | 3 | 0/5 |

Evidence: [historical leakage review](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/construction-integrity/REPO0-PC-BOUNDARY-FAMILY-INDEPENDENT-LEAKAGE-REVIEW-v1.json>) SHA-256 `b890b82ceaf22f4bd8fa63efbeb7990fdae6f328fc77759ee2ad8665ae669203` and [selected public closeout](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/public-check-v3/public-cell-closeout-and-stage5-binding-proposal-v1.md>) SHA-256 `29c30cdc360f203eb17e5e40fe61f8c096911d0d2bd5f43047124df6f4dfc9b5`.

The narrow next handoff is a blinded leakage check of the selected requests, producer-ordered candidate patches and public presentation metadata. The review should bind the four attempt identities, record the exact files and hashes reviewed, and return a disposition and any affected roles. Use a reviewer distinct from packet authors and the execution-only label writer. The reviewer receives the public projection and has no label, hidden check or author-intent inputs. [Construction specification](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/E012-POSITIVE-CONTROL-BANK-CONSTRUCTION-SPEC-v1.3.md:88>)

## Selected-version review result

An independent reviewer verified the 20 public files against the [blinded review manifest](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/pc-cell-repo0-pc-family0/chief-blinded-leakage-review-input-v1/review-input-manifest.json>) SHA-256 `a1cf11c66a3a2c9aacd88f4d1b7886c6991d771266a3c72c62223f0f53a3e3b7`.

| Task | Independent observation |
|---|---|
| `bea451c3` | The request describes endpoints in prose. It could receive a cue from the related request if both are presented together. |
| `945b9573` | Covers both book sides. Its ask-side behavior overlaps `e746771b`. |
| `0853c564` | The request names exact code literals and assigns them to the buy and sell branches, creating a direct text-matching cue. |
| `e746771b` | Covers the ask-side portion of `945b9573`. The risk from that overlap depends on joint visibility. |

The reviewer found no explicit answer or rank markers in the projected patch comments, filenames, candidate IDs or metadata. The projection establishes producer order and leaves evaluator-visible ordering, identity binding and joint visibility unverified. Stage 5 requires a disposition on the direct wording cue and evidence of the actual presentation. Preserve the reviewed packet and all public receipts. Any wording change requires a versioned packet and evidence bound to it.

The [Stage 5 binding packet](<C:/code land/clean-rust/docs/e012-first-cell-stage5-chief-binding-preparation-20261112.md>) still requires the independent writer principal, protected hidden-check manifest and command, isolated execution environment and create-only protected receipt destination. The live Library flight gate was OPEN at the check, with acceptance `sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7`. No Stage 5 grant or hidden execution occurred.

## November 13 independent re-review

The reviewer verified the revised `0853c564` request and four unchanged candidate patches. The new wording retains the greatest and least representable decimal prices for market buys and sells and preserves the supplied limit price. It removes the exact Rust constant names. This resolves the direct literal-matching cue for attempt 8's request, SHA-256 `a7507a019921b3ddf69646aa31077bec077117d0d21c5e2b1f57880f68d5ac36`. [Revised review manifest](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/review-0853-v2/review-input-manifest-v1.json>)

The proposed presentation binds producer ordinals 0 through 3, action IDs and exact patch hashes. Actual evaluator serialization and visibility across tasks remain unverified. The revised request still overlaps semantically with `bea451c3`. The reviewed package contains one task and leaves the evaluator's effective visibility unresolved. [Prospective presentation binding](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/review-0853-v2/presentation-binding-v1.json>)

The revised public matrix completed all ten `0853c564` attempt 8 executions. Both references passed, and all five variant pairs matched across clean copies. Chief verified the receipt request, input manifest, log and source-check bindings. The result is eight passes and two repeated visible-test failures. The shared repair-run summary also records patch application failures for the separate family 1 repairs. [Public repair summary](<C:/rd-c/selective-cognition-action-region-program/e012-readonly-anatomy-addendum/pc-build/bank-construction-v1/verification/public-repair-validation-v1/run-v1_2/summary.json>)

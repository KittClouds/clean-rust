# CBWA v2.2 Seam Hardening

**Attempt:** `cbwa-v2-a003`  
**Disposition:** completed engineering follow-up; proposed evidence, scientific qualification HOLD  
**Baseline:** `cbwa-v2-a002` preserved unchanged

## Result

The three targeted seams were tightened in the Odin package without editing its sibling packages or the frozen Rust trees.

### T10 rent routing

Lifetime net remains an audit ledger. Active eviction now uses an eight-observation rolling marginal-net window, so positive historical credit cannot shelter a recently stale law. Dormant laws receive a cheap rent probe every eight observations and require two consecutive positive probe results before re-admission. Probe and re-admission costs are charged to lifetime net; logical `Law_Status` is untouched by routing.

The 500-task synthetic T10 run produced:

| Regime | Fixed core | Equal budget | Always-on learner | Rent-gated CBWA | Evicted | Readmitted | Stale active | Useful active | Truth mismatches |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Stationary | 2,000 | 780 | -43,012 | **13,588** | 40 | 0 | 0 | 4 | 0 |
| Shift at task 250 | 2,000 | 780 | -43,012 | **12,988** | 44 | 4 | 0 | 4 | 0 |

The shifted 44 consists of 40 low-value candidates and the four laws that became stale at task 250. Four previously archived laws are readmitted after the environment’s two positive probes. This is a deterministic synthetic control; the probe receives the scenario’s known savings value and therefore does not establish that a live proposer can estimate future rent.

**Correction to the sealed a002 interpretation:** its equal `evicted=40` counts did not demonstrate that the four laws made stale at task 250 were evicted. The a002 receipt and negative-results file remain untouched. This addendum supersedes that interpretation only.

### Spillover epoch compaction

`poset_epoch_compact` validates the finalized prefix as a down-set, checks registered active anchors, resets the per-epoch spill budget, and leaves event histories and globally unique spill IDs intact. The regression test reaches a cap of two, observes deterministic refusal, compacts, retries the pending spill, and verifies:

- old anchor ordering and overlapping-query results are unchanged;
- a declared parent remains ordered across the cut;
- an unrelated pre-cut event remains concurrent with the post-cut event;
- cross-cut incomparable queries retain meet-form semantics;
- invalid anchors are refused.

This is spill-budget epoch rotation, not history-memory reclamation. Event records and exact ancestry remain available for active queries.

### Layer 2 induction intake

Added a narrow `servois_feed_layer2` bridge from real Dragonfly-Spanner scan matches and Kitsune-Trace diamond reports into `law_admit_empirical`. The integration test creates two overlapping Layer 2 matches, carries a real `Output_Divergence` report as provenance, rejects a non-terminating candidate, admits the other as `Empirical`, then exercises refutation. Confluence is not treated as semantic truth, and the bridge cannot discharge or promote a law.

This is an intake seam test, not a complete Servois inductive learner or a validation against production `kitsune-trace` / `dragonfly-spanner` corpora.

## Verification

- Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:cbwa_v2`; bounds checks left enabled.
- `build.ps1`: **17/17 tests passed**, including the full prior suite and new rent, epoch-cut, and Layer 2 bridge tests; tracking test runner reported no leaks.
- Rent benchmark rerun: outputs above; `truth_mismatches=0` in both regimes.
- Test/benchmark artifacts compile on `G:\cbwa-v2-target`; `C:\cbwa-v2-target` is a junction to that G: directory.
- No observer/model contact, no commits/pushes, and no edits to `rust/`, `rust-native/`, `systems/`, `kitsune-trace/`, `kitsune-fst/`, or `dragonfly-spanner/`.

## Remaining boundary

The rent probe estimate needs a real, independently measured predictor before operational routing. Epoch rotation preserves exact ancestry but does not reclaim event-history storage. The proposer integration is a narrow deterministic adapter test; broader messy-candidate evaluation remains future work.

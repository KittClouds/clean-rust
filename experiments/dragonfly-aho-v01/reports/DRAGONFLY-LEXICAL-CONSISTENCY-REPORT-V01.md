# DRAGONFLY-LEXICAL-CONSISTENCY-REPORT-V01

DA-04 report: lexical consistency, generation publication, and the economics of the Chrysalis integration. AI-only engineering review; no human review has occurred.

Machine evidence: `receipts/DRAGONFLY-PUBLICATION-RECEIPTS-V01.json`. Measurements: `benchmarks/DA04-CHRYSALIS-SCALE-V01.json` and the superseded attempts in `benchmarks/DA04-CHRYSALIS-SCALE-ATTEMPT-01-SUPERSEDED.json`.

## 1. Result in brief

- All 58 tests in `dragonfly-aho`, `dragonfly-alex` and `dragonfly-chrysalis` pass. Clippy with `-D warnings` is clean for all three crates. The 60-second acceptance run passes in release.
- Publication validation at 200,000 surfaces is about 0.10 s after the verifier change. Before it, the exhaustive structural verifier made the 200,000-surface capture-compile-publish path about 2.5 s, which missed the 2.0 s bound. That failure is recorded in the superseded attempts and is closed by the change.
- One real defect was found by the independent recognizer check and fixed: entity identifiers were reported in bucket order, not sorted, against contract H-9.
- Two gates are not cleanly met: the digest-share bound in T-REUSE is borderline (4.9 to 5.6 percent against 5 percent), and T-CONC does not perform the generation-digest cross-check its wording requires. Neither is hidden here; both are in section 6.
- Mutation and bulk-load cost grow with the live dictionary. These are measured residuals for the DA-05 delta decision, not gate failures (section 7).

## 2. What was verified

| Area | Evidence | Result |
| --- | --- | --- |
| Random store sequences | `random_sequences.rs`: 3 seeds, 250 steps of upsert, removal, replacement and bulk batches | Store equals the from-scratch derivation after every step. Surviving surfaces keep identifiers. New identifiers exceed all observed. Pass. |
| Independent recognition on frozen snapshots | `random_sequences.rs`: every 10th step a snapshot is compiled and probed with 8 texts under 3 scopes (1,800 comparisons), then all later mutations are applied and each frozen snapshot is re-probed | Kernel scan equals a naive leftmost-longest recognizer with no automaton, on every probe, and frozen snapshots do not change. The check asserts matches occur and that multi-entity matches occur, so it cannot pass vacuously. Pass after the H-9 fix. |
| Lexical consistency | `lexical_consistency.rs`: 14 tests (pending insert and removal; stable ids; alias change; replacement with scope change reusing the automaton; casing change leaves bundle unchanged; redundant mutations; refusals reported; empty id refused; reconstruction; bulk commit; bulk limit; duplicate identity; compile during evolution; shared-surface source) | Pass. |
| Cancelled mutation | `cancelled_mutation.rs`: injected rebuild failure on the second map insert of one upsert | The applied first insert is rolled back. Nothing is live, the revision is unchanged, the snapshot is empty and coherent, and a retry succeeds. Pass. |
| Physical reconstruction and arena reclamation | `arena_and_metrics.rs`: 600 entries, 300 removed, reconstruct | Persisted base shrinks; rebuild counter advances; logical state equals the reference. Pass. |
| Bulk insertion and finish | `lexical_consistency.rs` and `bulk_finish_failure.rs` | Bulk commit visible and equal to the reference. Failed finish keeps the batch committed and visible, reports `deferred_rebuild`, and `reconstruct` clears it. Pass. |
| Failed snapshot capture | `store/tests.rs`: poisoned store | Snapshot, revision and upsert return `Poisoned` without changing state. Pass. |
| Tampered snapshots | `store/tests.rs` | Lost surface, identifier disagreement and missing references each return `Incoherent`, and no generation is built. Pass. |
| Failed automaton construction | `publication.rs`: kernel state limit of one | Previous generation keeps serving with the same publication identifier. Pass. |
| Resource refusal | `publication.rs`: `max_surfaces = 3` | `ResourceRefused`, nothing published. Pass. |
| Failed generation validation | `publication.rs`: tampered inventory; automaton from another inventory | `Invalid` with the stated reason; current generation kept. Pass. |
| Out-of-order completion | `publication.rs` | The later generation is kept; the earlier builder's expectation is refused as `ExpectationMismatch`. Pass. |
| Stale candidate | `publication.rs` | `Stale`; nothing installed. Pass. |
| Redundant candidate | `publication.rs` | `Redundant`; nothing installed. Pass. |
| Retained previous generation | `publication.rs` and the concurrency test | Readers keep their `Arc`. Pass. |
| Concurrent readers during publication | `concurrency.rs`: 8 readers, 1 writer, 1 publisher, 60 s release run | Pass. See section 6 for what is not cross-checked. |
| Lag reporting | `publication.rs`: status behind by two | `behind_by() == 2`, and the serving generation keeps its identifier. Pass. |
| Verifier agreement | `dragonfly-aho` unit test over 300 random automata | The recurrence verifier and the exhaustive reference both accept each built automaton, and both reject a damaged failure link. Pass. |

Not exercised: an injected interrupted publication. The installation is one assignment under a write lock, so no partial state exists to inject. This is a modelling statement, not a tested fault (R-DA04-06).

## 3. Defects found and fixed during DA-04

1. **Entity identifier order (contract H-9).** The first implementation of `scan` reported entity identifiers in bucket order. The contract says sorted. The independent recognizer check caught the mismatch because the naive recognizer sorts. Fixed by sorting in `scan`. The random-sequence check now asserts that multi-entity matches occur, so the sorted path is exercised.
2. **Surface identifiers lost when a surface emptied.** A surface emptied by a removal was dropped immediately, so a replacement reallocated its identifier. Fixed by collecting garbage once at the end of each change set.
3. **Structural verification cost.** The exhaustive verifier materializes every state's string and does quadratic suffix lookups. At 200,000 surfaces it took 1.1 to 1.6 s of the 1.6 to 1.7 s publication validation. Replacing the hash function reduced it by about 27 percent and was not enough. The recurrence-based `verify_structure` checks the same properties in linear time and takes 46 to 58 ms. The exhaustive version is kept as the reference, and a unit test requires the two to agree.
4. **Digest cost.** Digests hashed each field separately. The digest stream is now collected and hashed once. Output is unchanged, by construction: a streaming hash of the same bytes gives the same digest.
5. **Formatting.** `cargo fmt` was applied to the three crates. One write initially failed on a Windows file lock (os error 1224); a direct `rustfmt` on that file succeeded on retry. The formatted tree is what was tested.

## 4. Economics at 25,000, 100,000 and 200,000 surfaces

Release build, one surface per entry, median of the stated repetitions (`benchmarks/DA04-CHRYSALIS-SCALE-V01.json`):

| Quantity | 25,000 | 100,000 | 200,000 |
| --- | --- | --- | --- |
| Bulk load (total) | 434 ms | 4,164 ms | 18,743 ms |
| Reconstruct | 22 ms | 107 ms | 221 ms |
| Snapshot acquisition (median of 41) | 0.0001 ms | 0.0001 ms | 0.0001 ms |
| Retained bytes of a held snapshot | 0 | 0 | 0 |
| Generation build, full (median of 3) | 72 ms | 398 ms | 744 ms |
| Generation build, reused automaton (median of 3) | 42 ms | 280 ms | 484 ms |
| Renewal: one relabel, upsert | 49 ms | 291 ms | 488 ms |
| Renewal: build after the relabel | 62 ms | 604 ms | 758 ms |
| Publication validation (total) | 9 ms | 55 ms | 103 ms |
| of which: inventory digest | 0.7 ms | 6.2 ms | 9.2 ms |
| of which: bundle digest | 1.9 ms | 17.6 ms | 32.3 ms |
| of which: structural verification | 5.5 ms | 29.1 ms | 58.2 ms |
| Retained bytes of one generation | 18.6 MB | 73.4 MB | 146.9 MB |
| Persisted base bytes | 239 KB | 568 KB | 1.10 MB |

The reused-build column is not "free": it still derives the inventory from the snapshot and computes both digests. It skips only compilation.

Retained generation bytes are about 735 bytes per surface at 200,000. This figure is the whole generation (inventory, automaton, digests). It is not split between automaton and inventory, and it is not compared with Daachorse here. T-MEM is not assessed at this layer (section 6).

## 5. Gate outcomes for DA-04 (operating envelope)

| Gate | Bound | Measured | Outcome |
| --- | --- | --- | --- |
| T-BUILD | 200,000 surfaces, release, construction <= 2.0 s | 744 ms (final run); 672 ms in an earlier run with the same verifier | Pass |
| T-LIFE | capture, compile, publish at 200,000 <= 2.0 s | 0.0001 + 744 + 103 ms, about 0.85 s | Pass |
| T-REUSE (recompilation) | 0 recompilations for no-change batches | Reuse asserted in the harness and in `publication.rs` and `lexical_consistency.rs` | Pass |
| T-REUSE (digest) | digest <= 5 percent of build | 41.5 ms / 744 ms = 5.6 percent (final); 33 ms / 672 ms = 4.9 percent (earlier run) | Not cleanly met. Borderline. Owner decision, see the contract, section 9. |
| T-CONC | 8 readers, 1 publisher, 60 s, 0 panics, 0 inconsistent reads, cross-checked by generation digest | 60 s, 0 failures, 1,484,320 mutations, 60.7 million reader scans, 12,834 publications. The digest cross-check is not implemented. | Partial |
| T-REF | a specific typed error for each limit | Tested: resource refusal, bulk limit, kernel state limit, duplicate identity, empty identifier, poisoned store. Not tested: the live-key `KeyLimit` (R-DA04-05). | Partial |
| T-ORD | stream order, stable identifiers, source spans | Stable identifiers pass in random sequences; the recognizer check compares source spans. | Pass for DA-04 scope |
| T-MEM | retained memory against Daachorse 0.4.1 | Not assessed at this layer; the DA-03 kernel bench already measured the automaton. | Deferred to DA-06 |
| T-CONSUMER | standalone and Chrysalis-integrated examples match the transcript | Not built yet. | Pending (DA-06) |

The earlier structural verifier missed T-LIFE. The attempts are kept in `benchmarks/DA04-CHRYSALIS-SCALE-ATTEMPT-01-SUPERSEDED.json`, and the miss is not presented as a pass.

## 6. What is not clean

- **T-REUSE digest bound.** The digest share is 4.9 to 5.6 percent across two runs of the same verifier, against a 5 percent bound. The bundle digest is a single linear pass over every entry with its scope, which is inherent to the design. Reducing it further would need a cheaper bundle encoding. I did not change the encoding for this report, because it would change the bundle identity.
- **T-CONC digest cross-check.** The concurrency test checks reader and publisher invariants, and no reader sees an inconsistent generation. It does not compare the digest a reader computes with the publisher's record. The wording of T-CONC asks for that, so this is reported as partial.
- **T-MEM.** Not assessed here. Generation memory is larger than the automaton alone, and the comparison needs the same accounting the DA-03 treatments used.

## 7. Residuals for the DA-05 delta decision

- **R-DA04-01: mutation cost grows with the dictionary.** One relabel takes 49, 291 and 488 ms at 25,000, 100,000 and 200,000 surfaces. The cause is that each change set copies the whole catalog and runs a garbage-collection pass over all surfaces, to keep rollback simple. The cost is linear in the live dictionary. This is the single largest economics issue for consumers who update a few entries at a time.
- **R-DA04-02: bulk load grows faster than linearly.** Loading 200,000 entries in 4,096-key batches takes 18.7 s, against 4.2 s for 100,000 and 0.43 s for 25,000. Each batch is a change set, so the same whole-catalog copy is paid once per batch. This is inferred from the code and is not profiled.
- **R-DA04-03: digest share** (section 6).
- **R-DA04-04: retained footprint.** 735 bytes per surface at 200,000. Not split between automaton and inventory.
- **R-DA04-05: live-key refusal untested.** `KeyLimit` is enforced before any write but no test reaches 200,000 keys in the test profile.
- **R-DA04-06: interrupted publication modelled, not injected.** Installation is one assignment.
- **R-DA04-07: authority split** (contract section 3). A judgment for owner review.

R-DA04-01 and R-DA04-02 are the case for either a copy-on-write catalog or a per-change-set overlay. Either would change the rollback path, so it is a DA-05 decision, not a DA-04 patch.

## 8. Method notes

- Timings are one host, Windows 11, release builds, single run per harness invocation, with the median taken over the repetitions in section 4. Between runs, the generation build at 200,000 varied from 672 to 744 ms, so the margins above are real but not wide.
- Memory is measured with a counting global allocator over a single-threaded window: net live heap bytes before and after the operation, with the operation's result held. Allocations by other threads are not in the window.
- Snapshot acquisition is measured as wall time for `snapshot()`. It is not a cost of reading a snapshot, which is a shared reference.
- AI-only review. No independent human has reviewed these results.

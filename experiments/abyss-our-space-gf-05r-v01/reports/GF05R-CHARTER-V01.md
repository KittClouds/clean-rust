# GF-05R · The Continuity Reckoning

**Execution authority:** Owner GO, 2026-12-12  
**Scientific qualification:** HOLD  
**Scope:** Synthetic ranking-frontier and lifecycle reconciliation only. Stop before GF-06.

GF-05R is a new, bounded run. It does not replace or rewrite `gf05-native-fresh-v01-a005`. The inherited GF-05 implementation and V03 ranking fixtures are regression inputs. Fresh GF-05R DEV, SELECT and STRESS candidate vectors and mutation schedules are frozen in `data/gf05r-populations/` before candidate comparison.

## Questions

1. Does capacity-triggered raising preserve the exact current top-k under complete insert, update and delete delivery with a fixed score/query/pool identity and a strict `(score descending, id ascending)` total order?
2. How do fixed-boundary unbounded retention, exact scan, fixed-capacity full-rebase and RisingBoundaryFrontier compare when complete construction, update, trim/refill, output and acquisition costs are counted?
3. How often does a high-score burst followed by deletion force future reacquisition, and how does that change with capacity and horizon?
4. Which lifecycle guarantees survive competing processes, each publication visibility boundary, recovery, corruption and conservative reclamation?
5. Does a lock-held synthetic final-disclosure gate serialize concurrent revocation and output?

## Frozen comparators and contracts

- `FullScan`: exact scalar-rescored candidate path, SIMD score arithmetic, and independent scalar Python/Rust controls.
- `FixedUnbounded`: every current key at or above its reserve-derived initial total-key boundary; no cap.
- `FixedCapacityRescan`: on capacity overflow or insufficient frontier coverage, full-rescore and rebase the exact top `M` keys.
- `RisingBoundary`: on overflow, trim only the exact current frontier to `M` and raise its boundary; when fewer than `k` frontier entries remain, exact full rescore/refill/rebase.
- Inherited GF-05 dirty-count reserve and anchored-frontier logic, run unchanged on its V03 fixtures as a regression comparator.

Every emitted answer is the exact current top `min(k, active_count)` by score descending and candidate ID ascending. A ranking decision is separate from evidence delivery. Mutation actions are complete and ordered; incomplete actions refuse. No approximate result is permitted.

## Frozen Agora inheritance

Exact current ORRÆNIX revisions and source payload digests are pinned in `sources/orraenix-agora/SOURCE-PINS-V01.json`: the raised-boundary proposal, the `k=2, M=3` burst/deletion counterexample, the unrestricted continuation lower-bound note and the deletion-horizon lemma. The proposal's invariant is tested separately from its economic premise. The finite-horizon formula is evaluated only under its stated deletion-only action language.

## Controls and resource admission

- DEV, SELECT and STRESS are fresh deterministic synthetic populations of 128, 1,024 and 16,384 identities, dimension 64, each with 64 pre-frozen mutation actions.
- Two 12-item insertion bursts and 11-item deletion batches are included before random updates; the six-object `k=2, M=3` micro-control gives a readable canonical counterexample.
- Capacity sweep is frozen as `k`, `k+8`, `k+reserve`, and `min(n,64/256/4096)`, with duplicates removed and `M>=k` enforced.
- Guard: at most 16,384 identities, dimension 128, 256 actions and 64 MiB per fixture. The harness is CPU-only and synthetic. Builds go to `D:\abyss-gf05r-target-20261212`; G: is reserved and must not be touched.
- Input bytes are read through a read-only memory map, hashed, then decoded into typed vectors. The mmap is zero-copy byte acquisition; serde materializes candidate vectors. `wide::i32x8` provides exact SIMD products for i8-bounded operands; all other values use checked i128 scalar arithmetic.

## Lifecycle and access controls

- Two real child processes race against a common expected head behind a file barrier. Exactly one may publish; the other must be stale or refused.
- Process-exit hooks interrupt at payload staging, manifest staging, payload rename, manifest rename, immediately before commit visibility, and immediately after commit visibility. This is process-exit injection, not an OS crash or power-loss test.
- Reclamation must preserve the committed ancestry, a pinned generation and a restored generation; only uncommitted payload files are reclaimed. Existing behavior conservatively leaves committed history and orphan manifest/staging files.
- Synthetic disclosure delivery holds a read epoch across the final sink call. Revocation-before-delivery refuses; revocation during delivery cannot pass the read lock. This does not establish ORRÆNIX source permissions or external TOCTOU safety.

## Measurements and gates

Measure mapped source bytes and parse time; initial state construction; mutation validation; score/index updates; capacity trim/rebase/refill; exact output; independent oracle time; per-run total; score evaluations and coordinate products; source-vector bytes and frontier-map lower bound; output evidence size. Report five warm repetitions with min/median/p90/max. Timings are host-local observations, not cold-cache or physical-I/O claims.

Stop an affected arm on any malformed action, invalid total order, score mismatch, frontier coverage mismatch, mixed generation, publication ambiguity, failed closed disclosure or guarded allocation refusal. No semantic encoder, archive traversal, sealed holdout, production integration or GF-06 work is in scope. The real ORRÆNIX archive census remains separate and unresolved.

## Terminal claim boundary

GF-05R can reconcile the named synthetic controls and inherited implementation behavior. It cannot lift scientific qualification, prove archive completeness, model OS crash durability, establish true process peak memory or justify a production admission. No representation is required to win.

# PULSE-TRIGGER-SEMANTICS-V01

Campaign: `LEXICON-CHRYSALIS-PULSE-V01` · Work package: PU-00 · Date: 2026-12-05
Source: `rust/incremental-fst/src/core.rs` at `f0009cca`, with the `pulse` instrument. Every predicate below is quoted from source. The controls that check them are listed in section 8 and run in PU-01.

## 1. Trigger predicates

Evaluated in `rebuild_if_due(force)`, `core.rs` lines 747–811.

| Name | Predicate (exact) | Default | Inclusive? |
|---|---|---|---|
| adds | `live >= adds_threshold(persisted_len)` | `adds_count = 10_000` (`types.rs:55`) | yes (`>=`) |
| deletes | `persisted_len > 0 && tombstones > 0 && (tombstones as f32 / persisted_len as f32) >= dels_ratio` | `dels_ratio = 0.3` (`types.rs:57`) | yes (`>=`) |
| overdue | `rebuild_overdue` flag | false | n/a |
| forced | `force` argument (`force_rebuild` only) | false | n/a |

Definitions:
- `live` is `buffer.live_len()`: buffered live spans, after the triggering mutation has been applied.
- `tombstones` is `buffer.raw_len() − live`: buffered tombstones.
- `persisted_len` is the base key count before the rebuild.

A rebuild runs when `adds ∨ deletes ∨ overdue ∨ forced`. Evaluation order: threshold test, then minimum-interval gate, then rebuild.

**Consequence of the definitions.** A tombstone is created only when a base key is removed (`plan_remove`, base-present branch). So `tombstones` counts base removals and the deletes ratio is `base removals since last rebuild / base size`. A buffered live key that is then removed before rebuild is cancelled, not tombstoned, and does not count toward deletes.

## 2. Minimum-interval gate

`min_rebuild_interval_ms` is `None` by default. When set, a rebuild that is due but inside the window is deferred: `rebuild_overdue` is set, and the call returns `Deferred`. The gate uses `Instant` (wall clock), so it is non-deterministic. **The campaign sets it to `None` in every cell.** Its behaviour is therefore excluded from the campaign's claims. The `overdue` path it feeds is exercised only through failure injection.

## 3. Overdue and failure (fail-closed)

- A failed rebuild (`Err` from `rebuild`) sets `rebuild_overdue = true`, increments `failed_rebuilds`, and returns the error. The triggering mutation is undone (`mutate`, the `Err` arm).
- While `rebuild_overdue` is set, every later mutation that reaches `rebuild_if_due` attempts a rebuild, because `overdue` is part of the due test. Each attempt that fails returns an error and undoes that mutation. Reads are unaffected.
- A successful rebuild clears `rebuild_overdue`.
- `finish_bulk_operations_and_rebuild_if_needed` treats `rebuild_overdue` as pending, so it also retries.

So after a single injected failure the set is fail-closed for writes until a rebuild succeeds. This is the behaviour the N9 repair pinned. It is not a bug, but a caller that treats write errors as transient will see every write fail until a retry or `force_rebuild` succeeds.

## 4. Forced rebuild

`force_rebuild` runs `rebuild_if_due(true)`. The force flag bypasses the adds and deletes tests and the overdue test. The minimum-interval gate still applies (section 2). A forced rebuild with nothing buffered still runs: `rebuild` with an empty buffer rewrites the base as an identical FST, and the caller sees `FstRebuilt`. The campaign records forced rebuilds separately because they are not policy-driven.

## 5. Bulk path

- `bulk_insert` never evaluates triggers. It returns `BuffersModified` when anything changed and `NoChange` otherwise.
- `finish_bulk_operations_and_rebuild_if_needed` evaluates `rebuild_if_due(false)` only when something is pending: `buffer_touched ∨ buffer has data ∨ rebuild_overdue`. Its result is `FstRebuilt` if a rebuild ran, otherwise `BuffersModified`, even if every pending change has since cancelled. `NoChange` is returned only when nothing was pending.
- On `Err` from finish, the base and buffer are unchanged by that call. Earlier committed bulk calls stay committed.

## 6. Adds threshold under the instrument

Production: `adds_threshold(n) = adds_count` (constant). Under `pulse` with a proportional rule set: `adds_threshold(n) = clamp(floor(n × num / den), min, max)`, where the multiplication is checked (`usize::MAX` on overflow, which then clamps to `max`). The campaign's P3 is `num = 3, den = 40, min = 2500, max = 20000`, i.e. `clamp(floor(0.075 × n), 2500, 20000)`.

## 7. Compaction predicate and PF-01 (retracted)

Compaction runs after a commit (`compact_buffer`). Predicate `CompactionRule::is_due(len, dead)`:

```
len >= min_bytes  &&  dead × dead_den > len × dead_num
```

Production: `min_bytes = 4096`, `dead_num = 1`, `dead_den = 2`. So dead bytes must be **strictly more than half** of an arena of at least 4 KiB. Both doc comments (`set/arena.rs:291–292`, `map/arena.rs:308–309`) say "strictly more than half", matching the code.

**PF-01 retracted.** The PU-00 plan recorded a mismatch in which a doc comment said "at least half" while the code was strict. Reading the current source, no such comment exists. The comments match the code. This finding is withdrawn, and the name PF-01 is not reused.

### Behaviour preservation of the refactor

The instrument moved the adds test into `adds_threshold` and parameterised the compaction predicate as `CompactionRule`. Under production values:
- `adds_threshold(n) = DEFAULT`/configured `adds_count` for every `n`, so `live >= adds_threshold(n)` is the original `live >= adds_count`.
- `is_due(len, dead)` is the original predicate. Overflow cannot occur on 64-bit `usize` because arena length is bounded by `ARENA_LIMIT = u32::MAX`.

Evidence: `pu00-after-edit-test-*-release.log` (70, 70 and 61 passing tests under all-features, default and no-default-features) against the baseline `pu00-baseline-test-all-features-release.log` (70 passing). Equivalence by inspection and by the existing test suite. A differential test under `pulse` against the production rule is planned as control C8 in PU-01.

## 8. Floating-point note (deletes ratio)

The deletes test is computed in `f32`. Integers up to 2²⁴ are exact in `f32`, but the quotient is rounded, and the threshold `0.3f32` is itself not exactly 0.3.

Two regimes, separated at `n = 2²⁴ = 16,777,216`.

- **Below 2²⁴.** Both `t` and `n` are exact in `f32`, so the quotient is correctly rounded. The exact ratio differs from 0.3 by at least `1/(10n)` unless it equals 0.3, and for `n` this small that gap exceeds the half-ulp window around `f32(0.3)`. The control scan (C-F32, below) found no disagreement at any `n < 16,777,217`.
- **Above 2²⁴.** `n as f32` itself rounds, so the denominator is no longer exact and the comparison can disagree with the exact rational. The first disagreement found by the scan is at `n = 16,777,217` (`t = 5,033,165`: exact `false`, `f32` `true`).

**Correction.** An earlier draft of this section estimated the first disagreement at `n ≈ 6.7 × 10⁶` and then at `3.36 × 10⁷`. Both were wrong. The scan shows the boundary is the exactness limit of `f32` integers, 2²⁴.

The campaign's bases are at most 200,000 keys, far below 2²⁴. The f32 rounding does not affect any campaign cell. It is a production envelope note for bases above 16,777,216 keys (`PULSE-PRODUCTION-ENVELOPE-V01.md`).

## 9. Boundary controls to run (PU-01)

| Control | Setup | Expected |
|---|---|---|
| C-ADD-LO | `adds = 10000`, base 0, insert 9999 distinct keys | no rebuild (`rebuild_attempts == 0`) |
| C-ADD-HI | same, insert 10000 | exactly one rebuild, trigger `adds` |
| C-DEL-LO | base 10000, remove 2999 base keys | no deletes rebuild |
| C-DEL-HI | base 10000, remove 3000 base keys | one rebuild, trigger `deletes` |
| C-CMP-LO | 256 keys of 16 bytes (arena 4096 B), remove 128 | no compaction |
| C-CMP-HI | same, remove 129 | one compaction (dead 2064 > 2048) |
| C-FAIL | inject one rebuild failure during an insert that crosses `adds` | insert returns `Err`, state equal to pre-call, `failed_rebuilds == 1`, next write also fails until success |
| C-F32 | exact rational check of `t/n ≥ 0.3` vs `f32` for `n` in `1..=40,000,000`, at the two counts adjacent to the threshold | no disagreement below 2²⁴; first disagreement at `n = 16,777,217`. Result recorded as a control FAIL against the superseded expectation (`3.3e7–3.4e7`), then the expectation was corrected. The receipt keeps both. |

Each control's receipt records the observed counters from `PulseCounters` and `FstMetricsSnapshot`, so a control that passes for the wrong reason is visible.

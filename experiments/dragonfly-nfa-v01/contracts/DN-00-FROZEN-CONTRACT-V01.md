# DN-00 · Frozen contract: Dragonfly II, `dragonfly-nfa` v0.1.0

**Directive:** DRAGONFLY-II-DN-01-V01 · **Campaign:** dragonfly-nfa-v01 · **Predecessor:** Dragonfly I v0.1.0 (`4906b5a`, `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`)
**Status:** frozen before implementation and before any timed measurement. Thresholds in section 6 may not be relaxed. A change requires an owner decision recorded in the qualification report.

## 1. Architecture

Thompson NFA, packed contiguous instruction program, active-configuration simulation, tagged capture registers, caller-owned reusable scratch, immutable compiled program, safe Rust (`#![forbid(unsafe_code)]`), zero runtime dependencies. Recognition output is candidate evidence only. No Chrysalis or Dragonfly I code is used.

## 2. Structural language

Typed pattern builder. No textual parser.

| Operator | Meaning |
|---|---|
| `Literal(u32)` | One token whose identifier equals the value |
| `Class(ClassId)` | One token whose class bitset contains the class (`ClassId` in 0..64) |
| `Any` | One token, any identifier and class set |
| `Seq(Vec<Pattern>)` | Ordered concatenation (an empty sequence is zero-width) |
| `Alt(Vec<Pattern>)` | One branch, all branches explored (non-empty) |
| `Optional(Box<Pattern>)` | Zero or one occurrence |
| `Repeat{body,min,max}` | Between `min` and `max` occurrences, `min <= max`, `max <= 64` |
| `Gap{min,max}` | Between `min` and `max` arbitrary tokens, `min <= max`, `max <= 64` |
| `Capture{id,body}` | Records the token span of `body`; `id` in 0..8 |
| `Boundary(RegionStart \| RegionEnd)` | Zero-width assertion at the start or end of the current region |

There is no unbounded repetition, no backreference and no semantic entity inference.

## 3. Match identity and output

A match is identified by `(rule_id, token_start, token_end, captures)`. Token interval is half-open. Byte interval is `[tokens[token_start].start, tokens[token_end-1].end)`. Every match records its region index, normalization identifier and generation.

- Identical complete tuples are merged. Distinct captures over the same interval are kept.
- Overlapping recognition: every start position is considered. No leftmost-longest policy.
- Matches never cross a region boundary.
- Result order: `token_start` ascending, then `token_end` ascending, then `rule_id` ascending, then captures lexicographically (`None` before `Some`; `Some` ordered by token start, token end, byte start, byte end).

## 4. Capture semantics (V01)

- Each capture id has one slot per rule. Slots are reported per rule as `slots = highest used id + 1`. Unused ids within that range are `None`.
- A slot is set when its capture body completes. A repeated capture keeps the last completed occurrence (not a history).
- Nested captures with different ids are allowed. A capture id may not nest inside itself (compile refusal).
- An unmatched optional capture is `None`.
- An empty capture (body consumed zero tokens) is the token interval `[p, p)`. Its byte interval is `[b, b)` where `b = tokens[p].start` if `p` is inside the region and `b = tokens[p-1].end` otherwise.
- Two threads at the same program location with different open or closed capture registers are distinct configurations, and are never merged.

## 5. Input and compile contract

- Input tokens are ordered and non-overlapping: `start <= end` and `tokens[i].end <= tokens[i+1].start`.
- Regions are non-empty, contiguous and partition all tokens (`regions[0].first = 0`, each region starts where the previous ends, last region ends at `tokens.len()`). Zero tokens means zero regions.
- Each token carries `id: u32`, `start`, `end`, `classes: u64`. Classes are caller-supplied bits; the kernel infers nothing.
- Rule identifiers are unique. Rules that can match the empty token sequence are refused. Every rule's maximum match length must be at most 64 tokens.

### Limits (frozen)

| Scope | Limit |
|---|---:|
| Compiled rules | 256 |
| Compiled instructions | 16,384 |
| Maximum consumed tokens per match | 64 |
| Repetition count (`Repeat` and `Gap`) | 64 |
| Pattern depth | 64 |
| Capture ids per rule | 8 (ids 0..7) |
| Class ids | 64 (0..63) |
| Prepared input tokens per scan | 1,000,000 |
| Active configurations per position | 65,536 |
| Execution work per scan | 2,000,000,000 instruction dispatches |
| Materialized matches per scan | 1,000,000 |

Exhausting any scan limit returns `Status::Incomplete(limit)` and keeps the matches already materialized. The status is never silently discarded. Compile limits return a typed error.

## 6. Performance and resource criteria (frozen before measurement)

Workload W1 (the P64 shortrun analogue): 64 rules, each a structural pattern of 3 to 5 operators; 200,000 prepared tokens over a 64-identifier alphabet, one region; release build; single thread; Windows x86-64 MSVC host.

| ID | Criterion | Threshold |
|---|---|---|
| PF-1 | Heap allocations during steady-state scan (after one warm-up with the same scratch and output) | 0 |
| PF-2 | Compile time of 256 rules totalling about 15,000 instructions, median of 7 | at most 100 ms |
| PF-3 | Throughput on W1, median of 7 after 3 warm-ups | at least 2.0 million prepared tokens per second |
| PF-4 | Sustained W1 scanning for 10 seconds with one scratch | scratch capacity unchanged after warm-up; throughput at least 2.0 million tokens per second over the run |
| PF-5 | Comparison with the Discovery Virus variable-slot matcher | only over an output-equivalent subset; if exercised, at most 2.0 times the matcher's time; otherwise disclosed as not comparable and not claimed |

## 7. Experimental budget

- **Total timed experimental wall time: 15 minutes**, measured with a monotonic clock. Timed runs are W1 screening, PF-4 sustained run and any single correction re-measurement. Setup inside those runs counts.
- Compilation, unit tests, oracle parity, fault sensitivity, clippy, formatting, packaging and clean-checkout reproduction are verification and are not timed experiments.
- The budget is not extended automatically. Exhausting it means reporting the remaining limitation.
- No exhaustive benchmark matrix. No new sweep without owner authorization.

## 8. Verification scope (DN-01 and DN-03)

- Independent oracle (an AST interpreter in `tests/`, sharing no compiler, executor, closure, merge or optimized transition code) must agree on complete tuples, including captures and byte intervals.
- Hand-calculated fixtures before randomized parity: exact sequences, alternatives, optionals, min and max repetitions, zero-width optionals, bounded gaps, nested captures, repeated captures, ambiguous captures, overlapping matches, multiple rules over one interval, region boundaries, nullable-rule refusal, UTF-8 byte intervals, invalid input and resource refusal.
- Randomized parity: deterministic generator, fixed seed, modest case count over small patterns and inputs.
- Fault sensitivity: eight targeted faults (missing branch, incorrect repetition boundary, missing capture, incorrect capture endpoint, missing overlapping result, incorrect configuration merge, boundary violation, incorrect rule identifier). Each must be detected by the parity suite.

## 9. Release shape

- `dragonfly-nfa` v0.1.0 at `rust/dragonfly/crates/dragonfly-nfa`, a workspace member with `publish = false` inherited from the workspace (no crates.io publication).
- Production guide at `rust/dragonfly/DRAGONFLY-II-PRODUCTION-GUIDE.md` (contract and consumer guide together).
- Standalone example and a Pharos-oriented example (prepared tokens, supplied annotations, source-bound evidence, no live integration).
- Tag `dragonfly-ii-v0.1.0`, local only. No remote push, publication or deployment.
- Dragonfly I, Chrysalis, Alex and Discovery Virus source is not modified.

## 10. Gates

| Gate | Responsibility |
|---|---|
| DN-G00 | Protected inheritance (Dragonfly I release, Chrysalis, Discovery Virus untouched) |
| DN-G01 | Frozen structural contract (this document) |
| DN-G02 | Packed compiler integrity |
| DN-G03 | Independent oracle parity |
| DN-G04 | Capture correctness |
| DN-G05 | Source intervals and boundaries |
| DN-G06 | Determinism and ordering |
| DN-G07 | Resource refusal and explicit completion |
| DN-G08 | Operational performance (PF-1 to PF-5) |
| DN-G09 | Immutable concurrent execution |
| DN-G10 | Consumer readiness |
| DN-G11 | Reproduction, packaging and identity |

Statuses: `PASS`, `PASS_SCOPED`, `PARTIAL`, `FAIL`, `NOT_APPLICABLE`. An unresolved correctness defect cannot be waived. A performance limitation may support `PASS_SCOPED` when the operating contract remains practically usable. Frozen thresholds are not changed to produce a pass.

## 11. Exclusions

No general-purpose regex engine, no unbounded repetition, no backreferences, no full DFA research, no representation tournament, no Discovery Virus, Alex, Chrysalis or Dragonfly I modification or requalification, no double-array Aho, no Levenshtein, no exhaustive benchmark matrix, no remote push, no public publication, no downstream deployment. Double Wing remains deferred until all three eyes are complete.

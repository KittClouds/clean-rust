# Dragonfly II · `dragonfly-nfa` v0.1.0 · Contract and consumer guide

**Directive:** DRAGONFLY-II-DN-01-V01 · **Campaign:** dragonfly-nfa-v01 · **Frozen contract:** `experiments/dragonfly-nfa-v01/contracts/DN-00-FROZEN-CONTRACT-V01.md` (committed `bb9021c9`, before implementation and before any timed measurement).
**Crate:** `rust/dragonfly/crates/dragonfly-nfa` · **Local tag:** `dragonfly-ii-v0.1.0` · **Publication:** none (`publish = false`).

`dragonfly-nfa` is a bounded structural recogniser. A consumer builds typed patterns, compiles them once into an immutable packed program, and scans prepared tokens. It is a Thompson NFA with active-configuration simulation and tagged capture registers. It uses safe Rust only (`#![forbid(unsafe_code)]`) and has no runtime dependencies.

Output is **candidate structural evidence only**. The crate infers nothing about meaning, entities or identity. Token identifiers and class bits are supplied by the caller.

## 1. Quick start

```rust
use dragonfly_nfa::{
    CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule, ScanLimits, Scratch, Token,
};

const DAY: u32 = 1;
const DASH: u32 = 2;

// Compile once. The program is immutable and may be shared across threads.
let rules = [Rule::new(
    1,
    Pattern::seq(vec![
        Pattern::capture(0, Pattern::literal(DAY)),
        Pattern::literal(DASH),
        Pattern::capture(1, Pattern::literal(DAY)),
    ]),
)];
let program = Program::compile(&rules, &CompileLimits::default())?;

// Scan prepared tokens. Scratch and output are reusable and caller-owned.
let tokens = [
    Token { id: DAY, start: 0, end: 2, classes: 0 },
    Token { id: DASH, start: 2, end: 3, classes: 0 },
    Token { id: DAY, start: 3, end: 5, classes: 0 },
];
let regions = [Region { first: 0, end: 3 }];
let input = PreparedInput { tokens: &tokens, regions: &regions, normalization: 1, generation: 1 };

let mut scratch = Scratch::new();
let mut out = Matches::new();
program.scan(&input, &mut scratch, &ScanLimits::default(), &mut out)?;

for m in out.iter() {
    println!("rule {:?} tokens [{}, {}) bytes [{}, {})", m.rule, m.token_start, m.token_end, m.byte_start, m.byte_end);
}
assert_eq!(out.status(), dragonfly_nfa::Status::Complete);
```

The `?` operator needs a function returning `Result<_, Box<dyn std::error::Error>>` or an equivalent. `CompileError` and `ScanError` implement `Error`.

The two examples in `examples/` are the executable consumer references:

- `standalone_consumer`: five rules, two regions, seven hand-calculated matches asserted in contract order, an explicit `Incomplete(Matches)` under a cap, and a refused nullable rule.
- `pharos_consumer`: person and organisation class bits and a verb literal over prepared tokens. It asserts four candidate spans and prints that they are structural candidates only.

## 2. Pattern language

Typed builders only. There is no textual parser.

| Builder | Meaning |
|---|---|
| `Pattern::literal(u32)` | One token whose identifier equals the value |
| `Pattern::class(u8)` | One token whose class bitset contains the class (`0..64`) |
| `Pattern::any()` | One token, any identifier and class set |
| `Pattern::seq(Vec<Pattern>)` | Ordered concatenation. An empty sequence is zero-width |
| `Pattern::alt(Vec<Pattern>)` | One branch; all branches are explored. Must be non-empty |
| `Pattern::optional(Pattern)` | Zero or one occurrence |
| `Pattern::repeat(Pattern, min, max)` | Between `min` and `max` occurrences; `min <= max <= 64` |
| `Pattern::gap(min, max)` | Between `min` and `max` arbitrary tokens; `min <= max <= 64` |
| `Pattern::capture(id, Pattern)` | Records the token span of the body; `id` in `0..8` |
| `Pattern::boundary(Boundary::RegionStart \| Boundary::RegionEnd)` | Zero-width assertion at the start or end of the current region |

There is no unbounded repetition, no backreference and no semantic entity inference. A `Rule` is `Rule::new(id, pattern)`; rule identifiers are `RuleId(u32)` and must be unique within a compile.

## 3. Input contract

- Tokens are ordered and non-overlapping: `start <= end` and `tokens[i].end <= tokens[i + 1].start`. Byte offsets are the caller's `u32` offsets into its own source text.
- Each `Token` carries `id: u32`, `start: u32`, `end: u32`, `classes: u64`. Class bits are caller-supplied.
- Regions are non-empty, contiguous and partition all tokens: `regions[0].first == 0`, each region starts where the previous one ends, and the last ends at `tokens.len()`. Zero tokens means zero regions.
- Matches never cross a region boundary.
- Invalid input is refused with a typed `ScanError`: `TooManyTokens`, `InvalidToken`, `TokensOutOfOrder` or `RegionsNotPartition`. Nothing is silently dropped.

## 4. Output

A match is identified by `(rule, token_start, token_end, captures)`. The token interval is half-open. The byte interval is `[tokens[token_start].start, tokens[token_end - 1].end)`.

- Identical complete tuples are merged. Distinct captures over the same interval are kept.
- Every start position is considered. There is no leftmost-longest policy.
- Results are sorted by `token_start`, then `token_end`, then `rule`, then captures. Captures compare slot by slot, with `None` before `Some`.
- Each scan replaces the contents of the output buffer.
- `Matches::normalization()` and `Matches::generation()` return the tags of the scan. They sit on the buffer rather than on each `MatchView`, because one scan has one input. This is a deliberate wording difference from the frozen contract's "every match records" phrasing. The tags are still carried with every result the consumer reads.

`MatchView` exposes `rule`, `region`, `token_start`, `token_end`, `byte_start`, `byte_end` and `captures: &[Option<CaptureSpan>]`. A rule's capture slice has length *highest used capture id + 1*. Unused ids inside that range are `None`.

## 5. Capture semantics

- A capture slot is set when its body completes. A repeated capture keeps its **last** completed occurrence, not a history.
- Nested captures with different ids are allowed. A capture id may not nest inside itself; that is a compile refusal (`NestedCapture`).
- An unmatched optional capture is `None`.
- An empty capture is the token interval `[p, p)`. Its byte interval is `[b, b)`, where `b = tokens[p].start` if `p` lies inside the region, and `b = tokens[p - 1].end` otherwise.
- Two configurations at the same program location with different capture registers are distinct and are never merged.

## 6. Limits and refusals

**Compile limits** (`CompileLimits`, defaults in brackets; lowering them is allowed, raising them is a new contract):

| Field | Default | Refusal |
|---|---:|---|
| `max_rules` | 256 | `TooManyRules` |
| `max_instructions` | 16,384 | `ProgramTooLarge` |
| `max_match_tokens` | 64 | `MatchTooLong` |
| `max_repetition` | 64 | `RepetitionTooLarge` |
| `max_depth` | 64 | `PatternTooDeep` |

Other compile refusals: `DuplicateRule`, `ClassOutOfRange` (class ids `0..64`), `CaptureOutOfRange` (ids `0..8`), `NestedCapture`, `EmptyAlternation`, `InvertedBounds` and `NullableRule` (a rule that can match the empty token sequence). `Internal` marks a compiler invariant failure and should never occur; it is reported, not hidden.

**Scan limits** (`ScanLimits`, defaults in brackets):

| Field | Default | Meaning |
|---|---:|---|
| `max_input_tokens` | 1,000,000 | Refused up front with `TooManyTokens` |
| `max_active` | 65,536 | Active configurations per position |
| `max_work` | 2,000,000,000 | Instruction dispatches per scan |
| `max_matches` | 1,000,000 | Materialised matches per scan |

Exhausting a scan limit returns `Ok` with `Status::Incomplete(Limit)`, where `Limit` is `ActiveConfigurations`, `Work` or `Matches`. The matches already materialised are kept, sorted, and remain in the buffer. **Treat `Incomplete` output as not a complete set.** Check `out.status()` on every scan.

The two capture-slot and class-id constants, `CAPTURE_SLOTS = 8` and `CLASS_IDS = 64`, are fixed by the contract.

## 7. Concurrency and reuse

- `Program` is immutable after compilation. Share one program across threads and scan concurrently; the test `immutable_program_serves_concurrent_scans` exercises this.
- `Scratch` and `Matches` are caller-owned and reusable. Keep one per thread. Reusing them gives the same output as fresh buffers; `scratch_reuse_matches_fresh_scratch_on_random_cases` checks this.
- After one warm-up scan with the same scratch and output, a steady-state scan performs zero heap allocations (PF-1), and sustained scanning keeps scratch capacity fixed (PF-4).

## 8. Performance

Frozen thresholds are in DN-00 section 6. Workload W1 is 64 rules of three to five operators over 200,000 prepared tokens with a 64-identifier alphabet, one region, release build, single thread, Windows x86-64 MSVC. Figures are from screen A2 (`experiments/dragonfly-nfa-v01/receipts/DN-PERF-SCREEN-A2-V01.log.txt`).

| ID | Criterion | Threshold | Screen A2 result |
|---|---|---|---|
| PF-1 | Steady-state heap allocations | 0 | **0** |
| PF-2 | Compile 256 rules (14,848 instructions), median of 7 | ≤ 100 ms | **0.922 ms** |
| PF-3 | W1 throughput, median of 7 after 3 warm-ups | ≥ 2.0 M tokens/s | **6.20 M tokens/s** (median 32.3 ms per 200,000 tokens) |
| PF-4 | Sustained W1 for 10 s, one scratch | ≥ 2.0 M tokens/s; capacity unchanged | **5.47 M tokens/s** over 10.01 s, 274 scans, 0 allocations during the run |
| PF-5 | Comparison with the Discovery Virus matcher | Only over an output-equivalent subset; otherwise disclosed | **Not exercised.** Not comparable and not claimed |

The first screen (A1) failed PF-3 and PF-4 at about 0.67 M and 0.54 M tokens/s. Its cause was seeding every rule at every position. The correction is described in section 9. A1 is kept as the baseline record and is not overwritten.

**Known limitation: common-anchor workloads.** A diagnostic stress test (W2) gives every rule the same leading token, which occurs in 30% of tokens. Token dispatch cannot prune those rules, and throughput falls to about 0.47 M tokens/s (median 424 ms per 200,000 tokens). Output is still exact (63,803 matches, status Complete). Consumers whose rules share a frequent first token should expect roughly this rate. W2 is diagnostic and carries no frozen threshold.

## 9. Implementation notes

- Packed program: three `u32` words per instruction (opcode, operand, successor). Emission runs right to left, so successors always exist. Repetition and gap expand as bounded splits, so the program is acyclic and epsilon closure terminates.
- Execution: active configurations are merged only on equal `(program counter, start, capture registers)` at the same position. Epsilon closure uses an explicit stack.
- **First-token dispatch (exact, optimisation only).** At compile time each rule's first consuming instructions are analysed. A rule whose first consumers are all literals is seeded only at positions whose token identifier equals one of those literals. A rule that can begin with a class, wildcard or accept is seeded everywhere. The analysis is conservative. Output is unchanged, and the oracle parity suite and the fault suite run against the dispatching engine.
- Resource refusals are checked at the point of work, so exhausted limits are explicit, never silent.

## 10. Verification

Run from `rust/dragonfly`:

```powershell
cargo test -p dragonfly-nfa --locked
cargo clippy -p dragonfly-nfa --all-targets --locked -- -D warnings
cargo fmt -p dragonfly-nfa -- --check
cargo run -p dragonfly-nfa --example standalone_consumer --locked
cargo run -p dragonfly-nfa --example pharos_consumer --locked
```

- **Unit tests:** 27, plus one documentation test, all passing. They cover hand-calculated fixtures (exact sequences, alternatives, optionals, repetition bounds, zero-width optionals, bounded gaps, nested and repeated captures, ambiguous captures, overlapping rules, region boundaries, UTF-8 byte intervals, class predicates, empty input), compiler and scan refusals, explicit incompletion, scratch determinism and concurrent immutable use.
- **Independent oracle:** a test-only AST interpreter enumerates every derivation with ordered sets and shares no compiler, executor, closure, merge or dispatch code. It is in `src/oracle.rs` under `cfg(test)` rather than a top-level `tests/` directory, as the frozen contract's wording suggested. It is not shipped.
- **Randomised parity:** 3,000 deterministic cases, fixed seed `0x9E37_79B9_7F4A_7C15`, compared against the oracle on complete tuples, captures and byte intervals.
- **Fault sensitivity:** eight targeted faults (missing branch, wrong repetition boundary, dropped capture close, off-by-one capture endpoint, missing overlapping result, capture-ignoring merge, boundary violation, wrong rule identifier). Each must be detected by the parity suite. Test-only faults are compiled to `false` outside `cfg(test)`.
- **Lint and format:** clippy with `-D warnings` and rustfmt are clean.
- **Examples:** both pass.

## 11. Exclusions and deferred work

Not included, by contract: a general regular-expression engine, unbounded repetition, backreferences, full DFA research, a representation tournament, any Discovery Virus, Alex, Chrysalis or Dragonfly I modification, double-array Aho, Levenshtein matching, an exhaustive benchmark matrix, remote push, public publication and downstream deployment. **Double Wing remains deferred** until all three eyes are complete.

The PF-5 comparison with the Discovery Virus matcher was not exercised, so no relative speed is claimed.

## 12. Release identity

- Crate: `rust/dragonfly/crates/dragonfly-nfa`, version `0.1.0`, workspace member, `publish = false`.
- Tag: `dragonfly-ii-v0.1.0`, local only.
- Packaging, a clean-export reproduction and the source manifest are recorded in `experiments/dragonfly-nfa-v01/`. They are not published.

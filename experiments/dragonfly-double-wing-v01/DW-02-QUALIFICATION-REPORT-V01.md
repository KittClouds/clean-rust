# DRAGONFLY I · Double Wing II · DW-02 qualification report

Directive `DRAGONFLY-I-DW-02-V01` (Amendment A1, Hot-State Conservation) · predecessor commit `bb10ad48` · branch
`dragonfly-double-wing-v01` · contract `contracts/DW-02-AMENDMENT-A1-FROZEN-V01.md` (frozen before any DW-02
measurement) · recorded 2026-12-06.

## 1. Disposition

**`DRAGONFLY_DOUBLE_WING_II_TARGET_NOT_MET`.**

The candidate is correct on every check, but it fails the W2 gate at 25,000 patterns (1.91 against a limit of
1.50). The protocol therefore stopped at the combined 25K measurement:
- the 200,000-pattern confirmation was not run;
- the Chrysalis adapter was not built.

The candidate is kept under the research identity `dragonfly-aho-dw-research-v0.3.0` (crate `dragonfly-aho-dw`
0.3.0), with the local tag `dragonfly-i-v0.3.0-double-wing-ii-research`. R2 remains the qualified production
incumbent. No further correction cycle is authorised. No gate was changed after its result was seen.

DW-01's evidence is unchanged: its disposition `DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET`, its tag
`dragonfly-i-v0.2.0-double-wing-research`, its receipts and its Library records (including the failed and
interrupted attempts).

## 2. Gates (combined paired run, 25,000 patterns)

Receipt: `receipts/dw02/DW02-COMBINED-25000.json`. Settings: 8 MiB text, 3 warm-ups, 7 rotated observations.
Ratios compare medians.

| Responsibility | Required | Result | Verdict |
|---|---|---|---|
| W0 at 25K, DW / Daachorse 0.4.1 | ≤ 1.50 | 1.462 | pass |
| W2 at 25K, DW / Daachorse 0.4.1 | ≤ 1.50 | **1.908** | **fail** |
| W1 at 25K, DW / R2 | ≤ 1.20 | 1.041 | pass |
| W2 at 200K, DW / Daachorse 0.4.1 | ≤ 1.50 | not run (protocol: 25K gates failed) | not measured |
| Construction at 200K | ≤ 2 s | not run (protocol) | not measured |
| Total retained memory / Daachorse 0.4.1 (25K) | ≤ 2.00 | 1.295 | pass at 25K; 200K not measured |
| Steady-state scan allocations | 0 | 0 for every engine and workload | pass |
| Recognition mismatches | 0 | 0; all four engines agree; R2 reproduces DA-06 on W0 and W2 | pass |

Daachorse 5.1.0 comparisons, reported only:

| Workload | DW / Daachorse 5.1.0 |
|---|---|
| W0 | 1.309 |
| W1 | 3.021 |
| W2 | 1.711 |

Retained memory against Daachorse 5.1.0 is 1.203.

Median seconds per 8 MiB scan in the combined run:

| Workload | R2 | DW | Daachorse 0.4.1 | Daachorse 5.1.0 |
|---|---|---|---|---|
| W0 | 0.2014 | 0.1542 | 0.1055 | 0.1178 |
| W1 | 0.0314 | 0.0327 | 0.0639 | 0.0108 |
| W2 | 0.2952 | 0.1920 | 0.1006 | 0.1122 |

## 3. C3 · Packed hot record

- **Encoding.** One `u64` per physical slot: CHECK in bits 0–7, FAIL in bits 8–35, BASE in bits 36–63. This
  replaces the 16-byte interleaved record.
- **Vacancy.** Vacant slots carry FAIL = `2^28 − 1`, a value that is never an address. The root's CHECK is 1, so a
  leaf probe on byte 0 cannot accept it.
- **Cold metadata.** Kept separately: `head: u32`, `depth: u16`, and a one-bit has-output bitset per slot. The
  pattern table is unchanged.
- **Address capacity.** `SLOT_LIMIT = 2^27 + 256` is preserved exactly (largest address `2^27 + 255`, 28 bits).
  `MAX_STATES = 2^26` is the declared bound. A larger caller limit is clamped to it, and exceeding it is refused
  with `StateLimitExceeded`. This disclosure is recorded in the contract, section 2.
- **Unchanged.** C1 (lazy pattern id) and C2 (cursor reset on block open) are kept, along with the placement
  (`OPEN_PROBES = 16`), unique bases, whole blocks, safe Rust and checked indexing.

C3 alone, measured first (W0 and W2 at 25K; receipt `receipts/dw02/DW02-C3-W0W2-25000.json`):

| | DW-01 screen 03 | C3 alone |
|---|---|---|
| W0 DW / Daachorse 0.4.1 | 1.374 | 1.327 |
| W2 DW / Daachorse 0.4.1 | 1.702 | 1.697 |
| Retained / Daachorse 0.4.1 | 1.392 | 1.243 |

Halving the hot record left W2 essentially unchanged.

## 4. C4 · Shallow dense rows

- **Population.** D = 2. Every state of depth ≤ 2 gets a fully resolved 256-entry row of tagged next states,
  computed in breadth-first order from the trie: `delta(q,c) = goto(q,c)`, otherwise `delta(fail(q),c)`.
- **Tagging.** Shallow states are tagged `SLOT_LIMIT + dense id`, and the root is dense id 0. Deep failure targets
  keep their slot address in FAIL, while shallow ones carry the tag.
- **Scanning.** A deep failure walk finishes with one row lookup once it reaches a shallow state. The root check
  disappears from the transition.
- **Double array retained.** Every state, base, check and failure relation stays in the double array.
- **Fallback not used.** The memory check showed D = 2 fits well inside the 2.00× gate, so the declared fallback
  to D = 1 was not needed.

| Measure (25K) | Value |
|---|---|
| Accelerated (dense) states | 109 of 162,141 |
| Additional retained bytes | 112,706 (rows 111,616 + dense head, depth, slot) |
| Row-resolved transitions per input byte (transition-only walk) | W0 0.759, W1 0.999, W2 0.416 |
| W1 DW / R2, C4 measured alone | 1.084 (DW-01: 2.450) |
| W1 DW / R2, combined run | 1.041 |
| Effect on W0 (C3 alone → combined) | 1.327 → 1.462 |
| Effect on W2 (C3 alone → combined) | 1.697 → 1.908 |

The rows fix W1, where the scan sits at the root almost all the time. On W0 and W2 the combined run is slower than
C3 alone (W2 DW median 0.1746 s → 0.1920 s). The two runs are separate processes, so part of that difference may be
run-to-run variation. One structural cost is real: every transition and every output lookup now tests the dense
tag.

The transition-only walk (`receipts/dw02/DW02-DIAG-ACCEL-25000.json`) still shows these per-byte costs on W2:

| Measure | Per byte |
|---|---|
| Double-array probes | 0.843 |
| Failure hops | 0.258 |
| Output heads | 0.653 |

## 5. Retained memory (25K, bytes)

| Component | Bytes |
|---|---|
| Hot words (172,288 slots × 8) | 1,378,304 |
| Cold head, depth and bitset | 1,055,264 |
| Dense rows and dense metadata | 112,706 |
| Pattern table and header | 250,296 |
| **Total retained** | **2,796,570** (1.295× Daachorse 0.4.1 at 2,159,944; 1.203× Daachorse 5.1.0 at 2,325,472) |

For comparison, R2 retains 4,165,304. Construction at 25K takes 0.045 s for DW (median of five builds), against
0.074 s for Daachorse 0.4.1.

## 6. Verification

All checks pass on the final source. The kernel tests run `cargo test -p dragonfly-aho-dw`, from `rust/dragonfly`.

- **Unit tests (23).** Representation invariants I1–I8, rewritten for the packed layout, plus new checks for:
  - packed round trips at the field boundaries (0, 255, 256, `2^24 − 1`, `SLOT_LIMIT − 2`, `SLOT_LIMIT − 1`);
  - the reserved vacant value, including vacant refusal for all 256 bytes on both the reserved word and built
    automata;
  - the address capacity (`SLOT_LIMIT` fits 28 bits, `VACANT ≥ SLOT_LIMIT`, dense tags below `VACANT`);
  - the root never being accepted as a child, and leaf probes on all 256 bytes;
  - hot/cold correspondence (cold arrays cover every slot, the bitset agrees with the head, and depth equals
    parent depth plus one);
  - the clamping of the state bound;
  - the dense population and its metadata.
- **Dense-row equivalence.** On every automaton built in the unit tests (fixtures plus 120 seeded inventories over
  two-letter, mixed and full-byte alphabets), every row entry and the production step from every state, for all
  256 bytes, equal the ordinary double-array failure traversal. The tests also check that a result is tagged
  exactly when its state is shallow.
- **Parity (4 seeded corpora).** Overlapping and leftmost-longest, compared on complete `(start, end, id)` tuples in
  order against the independent reference. The corpora cover the full byte alphabet, long repeats and non-UTF-8
  input.
- **Fault suite.** Run with `--features fault-injection`, 600 cases per mode. Production mode is clean, and all 9
  injected faults are detected:

  | Mode | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
  |---|---|---|---|---|---|---|---|---|---|
  | Detected (of 600) | 320 | 434 | 396 | 395 | 298 | 374 | 287 | 544 | 544 |

  Mode 4 now redirects failure links in both the rows and the packed words.
- **Lint and format.** Clippy with `-D warnings` is clean with default features and with
  `fault-injection diagnostics`. `cargo fmt --check` is clean.
- **Harness parity.** Every scan in every benchmark agreed across all four engines.

## 7. Budget (300 s, separate from DW-01)

Every timed DW-02 measurement-campaign process went through `harness/Invoke-Timed.ps1`, which uses a monotonic
`Stopwatch` and a per-process deadline equal to the smaller of the requested limit and the remaining budget, with
no extension. The ledger is `receipts/dw02/DW02-BUDGET-LEDGER.jsonl`.

| Step | Outcome | Seconds |
|---|---|---|
| setup-release-build-c3 | succeeded | 3.144 |
| c3-w0w2-25k | succeeded | 17.655 |
| setup-release-build-c4 | succeeded | 2.994 |
| c4-w1-25k | succeeded | 3.033 |
| combined-w0w1w2-25k | succeeded | 19.382 |
| setup-release-build-diag | **failed** (wrong feature name; exit 101) | 0.103 |
| setup-release-build-diag-retry | succeeded | 2.042 |
| diag-accel-25k | succeeded | 6.497 |
| **Total** | | **54.850 of 300** |

What the ledger does not cover:
- **Development checks.** Unit, parity and fault tests, clippy and fmt (debug builds) ran during implementation and
  were not wrapped. They measure nothing.
- **Version bump.** After measurement, the crate version was changed from 0.2.0 to 0.3.0 to carry the research
  identity, and the two lockfiles were refreshed with `cargo metadata --offline`. The code is the code that was
  measured; only the version string changed.

## 8. Not done, by rule

- The 200K confirmation of W0, W2, construction and memory was not run (A1 section 6: only if the 25K gates pass).
- The Chrysalis adapter and the generation and publication exercise were not built (only if all competitive scan
  gates pass).
- No further correction cycle was attempted.
- Protected scope was respected:
  - no change to Chrysalis, Thompson, Levenshtein/OSA, Alex production source or Discovery Virus;
  - no push, publication or deployment.

## 9. Review and retention

AI-only review: one AI reviewer (Claude Code, Opus 5.5). There was no human adjudication and no independent
verification. Library registration is metadata-only and proposed research evidence. It grants no authority,
promotion or production use. The registration record is `receipts/dw02/DW02-LIBRARY-REGISTRATION-V01.json`.

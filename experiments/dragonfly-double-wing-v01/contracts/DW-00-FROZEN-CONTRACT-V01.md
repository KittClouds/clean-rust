# DW-00 · Frozen successor contract · Double Wing

Directive: `DRAGONFLY-I-DW-01-V01` · Campaign: `dragonfly-double-wing-v01` · Branch: `dragonfly-double-wing-v01`
Status: frozen before any authoritative measurement. Amendments after this point are recorded as
new documents; no threshold in this file may be lowered after a result is known.

## 1. Inherited identities (protected, unchanged)

| Predecessor | Identity | Role here |
|---|---|---|
| Dragonfly I R2 (packed CSR) | crate `dragonfly-aho` 0.1.0 · commit `4906b5a56aea0cbe99c1bc709138aad7d74a823b` · tag `dragonfly-i-v0.1.0` · `src/lib.rs` blob `f664c80fa6d69213bdc7c74afe074e91b607e297` · `Cargo.toml` blob `bad69c2dcce00520a3c7fbfc080297b8da9b1be1` | Incumbent and fallback. Not modified. Used unchanged as the comparison engine. |
| Dragonfly I DA-06 receipts | `experiments/dragonfly-aho-v01/benchmarks/DA06-SHIPPING-KERNEL-25000-V01.json` (sha256 `a189525a…08`) | Reference timings and reproduction digests (section 8). |
| Chrysalis | release commit `013140cc63aacc4624eff862ea3683a1fea31c8a` · tag `chrysalis-first-flight-v01-scoped` | Production source not modified. Integration is by an adapter (section 9). |
| Dragonfly II | commit `9139f07e7082830b24757995ac8dc0bf0237a4d5` · tag `dragonfly-ii-v0.1.0` | Not modified. Not requalified. |
| Dragonfly III | release commit `aa25cbf0` · tag `dragonfly-iii-v0.1.0` | Not modified. Not reopened. |
| Daachorse | `=0.4.1` (primary, mandatory) · `=5.1.0` (modern reference, mandatory for comparison) | External references only. Never a dependency of the successor kernel. |

## 2. Successor identity

- Package: `dragonfly-aho-dw`, version `0.2.0`, in `rust/dragonfly/crates/dragonfly-aho-dw/`.
- Reason for the package name: the workspace already holds `dragonfly-aho` 0.1.0 (R2). Cargo cannot host two
  packages with one name in one workspace, and R2 must stay available beside the successor for exact
  comparison. The API names are R2's (section 6), so a consumer migrates by changing the crate name.
- Proposed release name `dragonfly-aho` v0.2.0 is retained as the **intended** consumer identity. It is not
  used as a package name in this campaign.
- Release tag: decided at DW-03 by disposition only.
  - `DRAGONFLY_DOUBLE_WING_PRODUCTION_QUALIFIED` or `_SCOPED`: tag `dragonfly-i-v0.2.0-double-wing` (local, annotated).
  - `DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET`: no production tag. Research identity `dragonfly-aho-dw-research-v0.2.0`
    (tag `dragonfly-i-v0.2.0-double-wing-research`, local only), R2 remains the qualified incumbent.
- Toolchain: Rust 1.96.0 (`rust-toolchain.toml` of the dragonfly workspace), Windows x86-64 MSVC.
- Standalone runtime dependencies: zero. `#![forbid(unsafe_code)]`.

## 3. Inherited recognition contract (frozen, unchanged from R2)

The successor keeps every R2 recognition responsibility. A divergence is not permitted in this campaign.

1. Pattern admission: caller-supplied raw bytes (`&[u8]`) with a caller-supplied `u32` identifier.
   Empty patterns are refused (`EmptyPattern`). Duplicate byte strings are refused (`DuplicatePattern`).
   Identifier `u32::MAX` is reserved (`IdentifierReserved`). Length above `Limits::max_pattern_bytes` is refused
   (`PatternTooLong`). Pattern count, total bytes and state count are refused with typed errors.
2. Pattern identifier assignment: exactly the caller's identifier. No renumbering.
3. Exact source byte intervals: a match is `Match { start, end, id }` with `[start, end)` over the input bytes.
4. Overlapping recognition: every occurrence, delivered in contract order: `end` ascending, then length descending.
5. Leftmost-longest recognition (Alex contract section 5, as implemented by R2): head-restart arbitration. Among
   candidates the smallest start is preferred; for equal starts the longest end is preferred. After delivering a
   candidate the scan restarts at its exclusive end. Finalization condition: a candidate is final once
   `position - depth(state) > start`, and at end of input every pending candidate is final.
6. Tie ordering: as in item 5. No equal-length tie can occur for distinct byte strings with one start.
7. Resource limits: `Limits` keeps R2's four fields. `Limits::ENVELOPE` is 200,000 patterns, 256 bytes per pattern,
   64 MiB total pattern bytes and 2^26 states. Input length is capped at 2^30 bytes (`InputTooLarge`).
8. Match budgets and cancellation: `Budget { max_matches }` and a callback returning `Control::Stop`. A scan that stops
   early returns `Completion::Incomplete(StopReason)`. An incomplete report is never presented as complete.
9. Completion reporting: every scan returns `ScanReport { matches, completion }`.
10. Immutable execution: `Automaton` is immutable after `build` and is `Send + Sync`. Scans allocate nothing in steady state.
11. Typed refusal: construction never returns a partially built automaton. Every failure is a `BuildError`.

## 4. Mandatory representation (frozen)

**Architecture:** packed XOR double array with Aho–Corasick failure links, a separate output chain, and deterministic
block-based placement. The double array is mandatory. It is not conditional, it is not a fallback, and no CSR,
binary-search or sparse-trie transition path exists in the production scan.

**Slot record (16 bytes, `#[repr(C)]`, one per physical slot = one per state):**

| Field | Type | Meaning |
|---|---|---|
| `base` | u32 | XOR base of the state's children. A child with byte `c` lives at slot `base ^ c`. `0` for leaves. |
| `fail` | u32 | Slot of the failure state. The root's `fail` is the root. |
| `head` | u32 | Pattern index of the longest terminal among the state and its suffixes, or `NONE`. |
| `depth` | u16 | Depth of the state (root 0). |
| `check` | u8 | The byte labelling the edge into this slot. Meaningful only when `CHILD` is set. |
| `flags` | u8 | `CHILD` (bit 0): occupied by a non-root state. Other bits reserved and zero. |

**Pattern table (structure of arrays, one entry per pattern index):**

| Array | Type | Meaning |
|---|---|---|
| `plen` | u16 | Pattern length in bytes. |
| `pid` | u32 | Caller identifier. |
| `pnext` | u32 | Next pattern in the output chain: the nearest terminal proper suffix of this pattern, or `NONE`. |

The output chain replaces R2's dictionary-link array. Overlapping delivery at a position walks
`head → pnext → pnext …`, which yields exactly the outputs of R2's dictionary chain in contract order.

**Transition (per byte, production path):**
`t = slots[s].base ^ c`. Accept `t` if `slots[t].flags == CHILD && slots[t].check == c`. Otherwise, if `s` is the root
the transition is the root, else `s = slots[s].fail` and repeat.

**Invariants (verified by tests and by the independent verifier):**

- I1 Unique bases: every internal (non-leaf) state has a distinct `base`, and no internal `base` lies in block 0.
- I2 Exact placement: for every trie edge `(u, c, v)`, slot `v = base(u) ^ c`, `check(v) = c`, `flags(v) = CHILD`.
- I3 No false edges: for every byte `c` and every state `s`, the transition path returns the trie transition
  when it exists and never returns a child that does not exist. Leaves hit block 0, whose non-root slots are never `CHILD`.
- I4 Occupancy: the number of `CHILD` slots equals `states - 1`. Every vacant slot has `flags == 0`.
- I5 Root: slot 0 is the root. It is not `CHILD`.
- I6 Fail and head: every `fail` and `head` equals the value recomputed from the logical trie by the independent verifier.
- I7 Byte domain: all 256 byte values are valid labels. No byte is a sentinel.
- I8 Bounds: every `base ^ c` lies below `slots.len()`. Blocks are 256 slots and `slots.len()` is a multiple of 256.

**Leaf sink:** block 0 (slots 0–255) is reserved. Slot 0 is the root. Slots 1–255 are never `CHILD`, so a leaf with
`base = 0` fails its probe without a branch. This removes the leaf-flag test from the hot path.

## 5. Deterministic construction (frozen algorithm)

1. Validate patterns exactly as R2 does (typed errors, same order).
2. Build a temporary trie with sorted edges. The trie is discarded after packing. It is not the shipping representation.
3. Breadth-first order over trie nodes. Each internal node, when processed, places all of its children.
4. Placement of a node with child label set `L`:
   - `|L| = 1`: take the lowest free slot `f` whose base `b = f ^ c` is unused. Set `base = b`.
   - `|L| ≥ 2`: probe up to `PROBE_BLOCKS = 32` blocks starting at the lowest block that has free slots, in ascending
     order. In each block try `low = 0..255` in order: `b = block*256 + low`, unused, with every slot `(low ^ c)`
     free for `c ∈ L`. The first fit wins. If no probe fits, open a new block and place there.
   - Block 0 is never used for children.
5. Failure links, then the head of each state, then the output chain of each pattern (`pnext[p] = head(fail(term(p)))`).
6. Physical slot count is `blocks * 256`. Retained memory counts every slot and every pattern array.
7. Packing refusal: if the block count would exceed `MAX_BLOCKS = (2 * max_states) / 256 + 1`, construction returns
   `BuildError::PackingExhausted`. No fallback to another representation is ever taken.
8. Determinism: the same ordered pattern slice and `Limits` always produce the same bytes in every array.

## 6. Consumer API (R2-compatible names)

`Automaton::build(&[Pattern], Limits) -> Result<Automaton, BuildError>`;
`overlapping(&self, &[u8], Budget, FnMut(Match) -> Control) -> Result<ScanReport, ScanError>`;
`leftmost_longest(&self, &[u8], &mut Scratch, Budget, FnMut(Match) -> Control) -> Result<ScanReport, ScanError>`;
`collect_overlapping`, `collect_leftmost`, `stats`.
Types: `NONE`, `MAX_INPUT_BYTES`, `MAX_PATTERN_BYTES`, `Limits` (`ENVELOPE`, `Default`), `Pattern`, `BuildError`,
`Match`, `Control`, `Budget` (`UNLIMITED`), `StopReason`, `Completion`, `ScanReport`, `ScanError`, `Stats`, `Scratch`.

Additive changes only: `BuildError::PackingExhausted { blocks, max_blocks }`; `Stats` gains `slots`, `blocks`,
`occupied`. A consumer that matches `BuildError` exhaustively must add the new arm; the migration guide says so.

**Migration:** replace `dragonfly-aho` with `dragonfly-aho-dw` in `Cargo.toml` and in `use` paths. No other change is
required for the supported surface. `verify_structure` (an R2 diagnostic) is not carried over; the DW verifier is test
code.

## 7. Performance gates (primary scale: 25,000 patterns, leftmost-longest)

Reference set: R2 (incumbent), Daachorse 0.4.1 (primary reference), Daachorse 5.1.0 (modern reference).
Inputs: identical bytes for all engines (section 8). Output obligation: each engine delivers every match, and the
harness folds `(start, end, id)` into the same order-independent digest and count, outside the timed region for
verification. The timed sink is the same fold for every engine (no engine is timed on a counter-only path).
Daachorse id is `value + 1`, the same mapping DA-06 used. Overlapping is reported, not gated.

| Gate | Responsibility | Threshold (frozen) |
|---|---|---|
| DW-PG1 | W0 ordinary lexical, leftmost-longest | `median(DW) / median(Daachorse 0.4.1) ≤ 1.50` |
| DW-PG2 | W2 dense output, leftmost-longest | `median(DW) / median(Daachorse 0.4.1) ≤ 1.50` |
| DW-PG3 | W1 sparse irrelevant (regression guard) | `median(DW) / median(R2) ≤ 1.20` (short run) |
| DW-PG4 | W4 multilingual (short confirmation) | reported; no gate |
| DW-PG5 | W5 adversarial repeats (bounded diagnostic) | reported; no gate; shortened input |
| DW-PG6 | Modern reference | ratios vs Daachorse 5.1.0 on W0 and W2 reported; a value above 1.50 is recorded, not gated |

Timing protocol (frozen): release build; 3 warm-up observations per engine per workload; 7 measured observations; engine
order rotated per observation; median reported; min–max range retained; host conditions recorded. A rejected
observation is preserved in the receipt. No repeated runs to find a favourable ratio.

No automatic waiver of DW-PG1 or DW-PG2 is authorised.

## 8. Workloads and reproduction

- Inventory: `treatments::workload::inventory(Family::Lexical, 25_000, SEED)`, with `SEED = 20261206`. The generator is
  the DA-03 generator, reused by path. It is not reimplemented.
- Text: `workload_text(W0 | W2, inventory, 8 << 20, SEED)` (8 MiB). W1 and W4 use their DA-03 generators; W5 uses a
  shortened text.
- Reproduction checks (must hold before any timing is accepted): with the same inventory and text, the R2 leftmost
  digest must equal the DA-06 receipt, W0 `8442747678838643336` with `2169691` matches, and W2
  `16125831649034359082` with `1430792` matches. Daachorse 0.4.1 must agree with R2 on these digests.

## 9. Lifecycle, generation and Chrysalis integration

- Chrysalis production source is not modified. Its `Generation` and `Publisher` are typed to the R2 automaton. The
  successor therefore reaches Chrysalis through an adapter crate `dragonfly-aho-dw-chrysalis` (DW-03), which uses only
  Chrysalis's public snapshot, revision, fingerprint and surface records.
- The adapter must preserve: recognition-relevant identity versus physical representation identity; representation
  and configuration binding (a DW automaton is never reused for an R2 identity and the reverse); reader immutability;
  stale-publication refusal; metadata-only reuse; no recompilation on redundant publication.
- Adapter limitation is recorded in the qualification report. The adapter's publisher is an independent implementation of
  the same compare-and-publish rule, not Chrysalis's `Publisher`. It is verified by focused controls (section 11).

## 10. Resource and lifecycle gates

| Gate | Threshold (frozen) |
|---|---|
| Construction, 200,000 patterns (median of 5 builds, release) | ≤ 2.0 s |
| Retained kernel memory vs Daachorse 0.4.1, 25,000 and 200,000 patterns | `retained(DW) / retained(Daachorse 0.4.1) ≤ 2.0` |
| Steady-state scan allocations (W0, W2, leftmost and overlapping) | 0 |
| Initial capture, build and publication, 200,000 keys (adapter) | ≤ 2.0 s |
| Recognition-relevant renewal, 200,000 keys (adapter) | ≤ 2.0 s |
| Independent recognition mismatches | 0 |

Retained memory includes every slot (occupied and vacant), the block bookkeeping that survives construction (none), the
pattern arrays, and the automaton header. Temporary trie and placement bitmaps are measured separately and are not
counted as retained.

## 11. Verification scope (frozen)

- V1 Oracle parity: `dragonfly-oracle` (DA-01, independent of every kernel) on the DA-01 fixtures (21), the seeded suite
  (10,000 cases, seeds 1–10,000) for leftmost and overlapping, plus a DW-specific seeded set of 3,000 mixed cases.
  Complete tuples `(start, end, id)` in order. Both modes.
- V2 Representation controls: BASE collision, CHECK collision, vacant slot, leaf transition, byte 0, byte 255, full byte
  alphabet, block boundary, failure-link remapping, output-chain remapping, long repeats (256 bytes), shared prefixes,
  UTF-8 byte spans, state-limit overflow, packing exhaustion.
- V3 Fault sensitivity: nine injected defects (section 12). An equivalent mutant is not counted.
- V4 Refusal and cancellation: every `BuildError` arm, every `Completion`, no partial automaton after refusal.
- V5 Lifecycle: adapter controls (section 9), focused and deterministic, plus one short concurrent smoke check.

Not repeated (exclusions): Chrysalis qualification, Thompson qualification, Levenshtein qualification, the predecessor's
full parity matrix after every correction, and the historical full W5 overlapping explosion.

## 12. Fault suite (frozen, nine faults, feature `fault-injection` only)

| # | Fault | Required detection |
|---|---|---|
| F1 | BASE reuse (uniqueness check removed) | oracle mismatch or I1 violation |
| F2 | CHECK ignored (any `CHILD` slot accepted) | oracle mismatch |
| F3 | Occupancy not recorded (children overwrite) | I2 or I4 violation |
| F4 | Failure links remapped to root | oracle mismatch (suffix matches lost) |
| F5 | Output chain truncated after the head | overlapping mismatch |
| F6 | Head inherited from own output only | leftmost or overlapping mismatch |
| F7 | Shortest instead of longest for equal start | leftmost mismatch |
| F8 | Match identifier off by one | tuple mismatch |
| F9 | Byte endpoint off by one | tuple mismatch |

Faults are compiled only under `fault-injection`. Production builds never enable it.

## 13. Measurement budget (frozen)

- Aggregate timed experimental expenditure: **900 s** of monotonic wall-clock time, counting bench-process setup and
  teardown. Compilation, unit tests, packaging and documentation are outside the budget and are reported separately.
- Allocation: screen ≤ 120 s; diagnostic and correction ≤ 300 s; final confirmation ≤ 180 s; reserve ≤ 300 s.
- Every timed process appends a row to `receipts/DW-BUDGET-LEDGER-V01.json`, including failed and rejected runs.
- No automatic extension. One focused correction cycle is preferred. A second requires a measured cause and remaining budget.

## 14. Terminal dispositions (frozen)

| Disposition | Condition |
|---|---|
| `DRAGONFLY_DOUBLE_WING_PRODUCTION_QUALIFIED` | All required responsibilities and both primary gates (DW-PG1, DW-PG2) pass, including the resource and integration gates, with no scope restriction. |
| `DRAGONFLY_DOUBLE_WING_PRODUCTION_QUALIFIED_SCOPED` | DW-PG1 and DW-PG2 pass and all responsibilities within the stated scope are demonstrated. |
| `DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET` | Correct implementation, but DW-PG1 or DW-PG2 remains above 1.50 after the authorised correction. Research evidence is preserved, the research identity is used, and R2 stays the incumbent. |
| `DRAGONFLY_DOUBLE_WING_PRODUCTION_BLOCKED` | Unresolved correctness, representation, resource or integration defect. The exact responsibility is named. |

A failed primary gate is never converted to a scoped success.

## 15. Gate matrix (frozen)

DW-G00 protected inheritance · DW-G01 frozen contract (this file) · DW-G02 mandatory XOR double array (section 4) ·
DW-G03 BASE, CHECK and occupancy invariants (I1–I8) · DW-G04 failure and output integrity · DW-G05 independent recognition
parity (section 11 V1) · DW-G06 resource refusal and cancellation · DW-G07 W0 competitive (DW-PG1) · DW-G08 W2 competitive
(DW-PG2) · DW-G09 construction and retained memory · DW-G10 steady-state allocation · DW-G11 production-scale confirmation
(200,000 patterns, construction, memory, W0 and W2 scans, one lifecycle exercise) · DW-G12 generation and publication
compatibility (section 9) · DW-G13 consumer readiness (examples, migration guide) · DW-G14 reproduction, packaging and
release identity.

Status values: `PASS`, `PASS_SCOPED`, `PARTIAL`, `FAIL`, `NOT_APPLICABLE`. An unresolved correctness defect or a missing
mandatory double array cannot be waived.

## 16. Source exposure and provenance

The implementation is an independent construction from the published descriptions of the Aho–Corasick automaton
(Aho and Corasick, 1975), the double-array trie (Aoe, 1989) and the XOR double-array Aho–Corasick engineering of Kanda,
Akabe and Oda (DOI 10.1002/spe.3190). The author has read the R2 source (`dragonfly-aho`) in this campaign, which is
recorded here as exposure. **Formal clean-room separation is not claimed.** Daachorse source is not read for
construction; Daachorse is used only as a timed and output reference.

## 17. Exclusions (frozen)

No new general Aho research campaign. No CSR tournament. No conditional admission of the double array. No hidden
sparse fallback. No unbounded vacancy experiments. No general SIMD. No broad prefilter. No unsafe optimisation. No Discovery
Virus, Alex, Chrysalis, Thompson or Levenshtein modification or requalification. No full Pharos work. No R05 adapter
reconstruction. No exhaustive benchmark matrix. No automatic waiver. No remote push. No public crate publication. No
downstream deployment. No live Phoenix integration. No Library write to custody or Phoenix namespaces.

## 18. Library registration

Registration uses the local V03 CLI (`kammi.exe library register` and `library receipt`) with proposed-research authority
only. Each measured run is a separate run identity. Failed and superseded attempts are registered, never overwritten.
Credentials are not read or stored. Review is labelled AI-only. Sidecars `*.kammi-request.json` are not committed.

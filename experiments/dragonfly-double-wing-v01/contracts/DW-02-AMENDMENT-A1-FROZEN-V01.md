# DW-02 · Amendment A1 · Hot-State Conservation (frozen)

Directive `DRAGONFLY-I-DW-02-V01` · predecessor commit `bb10ad48` · campaign `dragonfly-double-wing-v01`.
Frozen before any DW-02 measurement. It amends `DW-00-FROZEN-CONTRACT-V01.md` for C3 and C4 only. Everything else
in DW-00 stands. DW-01's disposition `DRAGONFLY_DOUBLE_WING_TARGET_NOT_MET`, its tag
`dragonfly-i-v0.2.0-double-wing-research`, its receipts and its Library records are preserved unchanged.

## 1. Accepted predecessor facts

- DW-01 is `TARGET_NOT_MET`. Its failed gates are not modified or reinterpreted. R2 remains the incumbent.
- C2 (cursor reset on block open) is a construction-defect correction, distinct from the C1 performance correction.
- The implemented placement keeps `OPEN_PROBES = 16` with a rotating window; the DW-00 text says `PROBE_BLOCKS = 32`.
  The difference stays documented.
- The corrected harness reproduction check (DA-06 references at 25,000 patterns only) is kept.
- C1 (lazy pattern-id) and C2 are preserved in the DW-02 candidate.

## 2. Address requirements (verified before freezing)

- Envelope: `Limits::ENVELOPE.max_states = 2^26`. The packing bound is `max_blocks = (2·max_states)/256 + 1 =
  2^19 + 1` blocks, so the largest slot address is `(2^19 + 1)·256 − 1 = 2^27 + 255`. That needs 28 bits.
- `SLOT_LIMIT = 2^27 + 256` is the physical slot-address capacity. It is preserved exactly.
- A 28-bit field has `2^28` values. Values `≥ SLOT_LIMIT` never name a slot and are free for reserved meanings.
- Declared state bound: `MAX_STATES = 2^26` (the envelope). Limits above it are refused with the existing typed
  `StateLimitExceeded { max }` naming the effective bound, and the packing bound refuses with `PackingExhausted`.
  The supported envelope is not reduced. Before DW-02 a caller could request more than 2^26 states; that request is
  now refused explicitly rather than accepted. This is disclosed, not silent.

## 3. C3 · Packed hot record

One `u64` per physical slot:

| Bits | Field | Meaning |
|---|---|---|
| 0–7 | CHECK | Label of the incoming edge (all 256 byte values usable). |
| 8–35 | FAIL | Failure target (see encoding below), or `VACANT = 2^28 − 1`. |
| 36–63 | BASE | XOR base of the state's children; 0 for leaves (leaf probes land in reserved block 0). |

- A slot is a child labelled `c` exactly when `CHECK == c` and `FAIL != VACANT`. Vacant slots are all-ones in FAIL
  and are refused for every byte, including byte 255.
- The root (slot 0) is occupied and never a child: its CHECK is 1, while the only probe that can reach slot 0 is a
  leaf probe on byte 0. This is tested.
- Unique bases (I1), whole blocks (I8), checked indexing, root and leaf behaviour are unchanged.
- Cold metadata, stored separately per slot: `head: u32` (output-chain head or `NONE`), `depth: u16`, and a
  has-output bitset (1 bit per slot). Pattern table (`plen`, `pid`, `pnext`) is unchanged.
- Retained memory is reported in full: hot, cold, bitset, pattern table, and (C4) dense rows. The 8-byte hot record
  is not the complete cost per state.

## 4. C4 · Shallow dense rows

- Every state of depth `≤ D` gets a fully resolved row of 256 `u32` next-state values (the complete goto-with-
  failure function), computed in breadth-first order from the trie. `D = 2` initially (R2's shallow population).
- FAIL encoding with C4: a failure target of depth `≤ D` is stored as `SLOT_LIMIT + dense_id`; a deeper one as its
  slot address. Rows store the same encoding. Scanning sits on a row while the state is shallow and on the double
  array otherwise; a failure walk that reaches a shallow state finishes with one row lookup.
- The double array keeps every state, base, check and failure relation. Rows accelerate it; they do not replace it.
- Exactness: every row entry must equal the ordinary double-array failure traversal for all 256 bytes. Tested.
- Smallest sufficient population: if `D = 2` would breach the 2.00× retained-memory gate at 25,000 patterns, the
  single fallback is `D = 1`. No other depth is tried.
- Reported: accelerated states, additional retained bytes, accelerated-transition frequency, W1 time, and effects
  on W0 and W2.

## 5. Gates (unchanged thresholds, one prospective addition)

| Responsibility | Required |
|---|---|
| W0 at 25K, DW / Daachorse 0.4.1 | ≤ 1.50 |
| W2 at 25K, DW / Daachorse 0.4.1 | ≤ 1.50 |
| W1 at 25K, DW / R2 | ≤ 1.20 |
| **W2 at 200K, DW / Daachorse 0.4.1 (new for DW-02)** | ≤ 1.50 |
| Construction at 200K | ≤ 2 s |
| Total retained memory / Daachorse 0.4.1 | ≤ 2.00 |
| Steady-state scan allocations | 0 |
| Recognition mismatches | 0 |

W0 at 200K and all Daachorse 5.1.0 ratios are reported. No gate is relaxed after its result is seen.

## 6. Protocol and budget

- Measurements, in order: C3 on W0 and W2 at 25K; C4 on W1 at 25K; combined paired W0, W1, W2 at 25K; and, only if
  the 25K gates pass, 200K confirmation of construction, memory, W0 and W2. Then the Chrysalis exercise only if all
  competitive scan gates pass.
- Harness: `dw_bench`, 3 warm-ups, 7 rotated observations, 8 MiB text, all four engines verified against R2.
- Budget: **300 s of elapsed wall-clock time**, new and separate from DW-01. Every timed process, including failed
  attempts, construction probes, setup and teardown, is wrapped by `harness/Invoke-Timed.ps1` (monotonic
  `Stopwatch`, explicit per-process deadline) and appended to `receipts/dw02/DW02-BUDGET-LEDGER.jsonl`. No
  automatic extension.

## 7. Terminal dispositions

- `DRAGONFLY_DOUBLE_WING_II_PRODUCTION_QUALIFIED`: every gate in section 5 passes and the conditional Chrysalis
  exercise passes. Release preparation follows; owner acceptance is still required to replace R2.
- `DRAGONFLY_DOUBLE_WING_II_TARGET_NOT_MET`: correct, but a competitive requirement fails. The candidate is kept
  under the research identity `dragonfly-aho-dw-research-v0.3.0`, local tag
  `dragonfly-i-v0.3.0-double-wing-ii-research`. No further correction cycle is authorised.
- `DRAGONFLY_DOUBLE_WING_II_PRODUCTION_BLOCKED`: an unresolved correctness, representation or resource defect.

## 8. Protected scope

No change to Chrysalis, Thompson, Levenshtein/OSA, Alex production source or Discovery Virus. No push, no
publication, no deployment. AI-only review; Library registration metadata-only, failures and retries kept.

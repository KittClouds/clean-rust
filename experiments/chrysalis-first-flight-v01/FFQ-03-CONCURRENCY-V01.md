# FFQ-03 · Concurrency model and contention

Campaign: `LEXICON-CHRYSALIS-FIRST-FLIGHT-V01` · Work package: FFQ-03 · Date: 2026-12-06
Status: decision record and engineering evidence. Not a release decision.
Receipt: `receipts/ff03-concurrency-v01.json`. Tests: `rust/incremental-fst/tests/ff03_concurrency.rs` (8 tests, pass in debug and release).

## 1. How the crate synchronises (verified by reading and by test)

Each container holds one `RwLock<Core>`:

- writes (`insert`, `remove`, `bulk_insert`, `force_rebuild`, finish) take the **write** lock;
- reads (`contains`, `get`, `len`), `search` and `checkpoint` take the **read** lock;
- `stream()` takes the read lock only long enough to clone the persisted FST handle and **the whole mutation buffer**, then holds no lock.

Poisoned locks are read through (`read_lock`, `write_lock`), so a panic does not make the container unusable.

## 2. Decision D-10: concurrency envelope

| Item | Contract (FFQ-00 §5) | Verified behaviour | Decision |
|---|---|---|---|
| Writers | one active writer | Four concurrent writers lose no updates (400 inserts and 200 removes each, with rebuilds racing). The write lock serialises them. | **"One active writer" is an operating recommendation for throughput, not a safety requirement.** The crate is safe with several writers. Owner may keep the envelope as written. |
| Readers | up to four | Four readers with a live writer see only consistent states (test: every snapshot is a prefix of the insert sequence). | Qualified up to four. Contention cost is in §3. |
| Retained snapshots | up to two | Each stream copies the mutation buffer (up to the rebuild threshold, 10,000 live entries by default). Memory is about one buffer per retained stream. | Qualified up to two. Memory accounting is in FFQ-04. |
| Checkpoints | coherent | Taken under the read lock. Every checkpoint taken during writes restores to a prefix state, and revision and generation never go backwards. | Qualified. |
| Streams | non-blocking | A live stream does not block a writer on the same thread or on another thread (watchdog test, 60 s limit). | Qualified. The lifetime parameter on `MergedSetStream` is retained for compatibility and carries no lock. |

## 3. Contention measurement (reported, not asserted)

One writer inserts 20,000 keys. Four readers spin on `contains` while it runs. This is a worst case: real readers do not spin.

| Profile | Debug | Release |
|---|---|---|
| Writes alone | 225,739 /s | 774,036 /s |
| Writes with 4 spinning readers | 24,540 /s | 44,647 /s |

In release, the writer keeps about 6% of its solo rate when four readers spin. The cost is lock contention, not data corruption. FFQ-04 must use this in its absolute targets: if the operating envelope includes concurrent readers, the throughput target must be stated for that envelope.

Not yet measured: `search` holds the read lock for its whole run, so it blocks writers for that time. Its duration on the admitted domain is not measured (carried to FFQ-04). Writer fairness under `std::sync::RwLock` on Windows is not guaranteed by the standard library; the spinning-reader measurement shows the writer is slowed but not starved in the run.

## 4. Atomicity under panic (characterised, and a correction)

The guarantee "either full effect or an error with no change" covers **returned errors**. It does not cover panics. Two cases were examined with a damaged base (an FST body that passes `from_data`'s header check, see FFQ-02):

- **Panic while planning** (`plan_insert` reads the base for the key being changed): nothing is changed. Observed for the test candidate.
- **Panic during the rebuild** that follows a buffer change: the change stays in the buffer. Reproduced: a scan of 378 inserts into damaged bases (126 candidates, three probe keys each) gave:

| Class | Count |
|---|---|
| header rejected by `from_data` | 117 |
| no panic | 48 |
| panic during planning, no change | 180 |
| **panic after a buffer change, change left in place** | **33** |

The crate's own comments said mutations are atomic even on a panic. That was wrong, and `lib.rs` and `core.rs` now say so. Under D-03 a damaged base is excluded from qualified use, so this is a scoped limit, not a defect in the qualified configuration. It is recorded as residual R-PANIC.

## 5. Other findings

- The reader spin test found no torn reads and no prefix violation over 4,384 snapshots (release) and 337 (debug), taken while 1,500 inserts ran.
- Two writers on one map key leave one of the values that were written. No value is torn.

## 6. Residuals carried forward

| ID | Residual | Owner |
|---|---|---|
| R-SEARCH | `search` holds the read lock for its full run. Its duration and its effect on writers are not measured. | FFQ-04 |
| R-CONT | Writer throughput falls to about 6% of solo with four spinning readers. Absolute targets must state the envelope. | FFQ-04 |
| R-PANIC | A panic after a buffer change leaves the change in place. It occurs with damaged bases only (33 of 378 scanned inserts). Excluded by D-03. | FFQ-07 scope statement |
| R-STREAM | A stream copies the whole buffer. Memory per retained stream is not yet measured. | FFQ-04 |
| R-WRITERS | Multiple writers are safe but serialised. The "one active writer" operating recommendation is not enforced by the crate. | Owner decision |

# CHIASMA BCI-00-R · Realized Mutation Bound Reconciliation V01

**Campaign:** `abyss-chiasma-bci-00-r-v01`  
**Disposition:** bounded successor control complete; predecessor bridge unavailable  
**Scientific qualification:** HOLD  
**Contribution:** Myne · @Kammaria · Abyss / Our Space

## Finding

The Living Eye V01 mutation path accepts requested `f32` deltas and bounds their magnitude. That can understate the change actually stored after `f32` rounding. In the frozen scalar control, the old value is `1.0`, the request is `f32(9e-8)`, and the stored result is `1.0000001192092896`. The exact realized change is `1/8,388,608` (`1.1920928955078125e-7`), larger than the requested delta (`9.000000034120603e-8`). A separate `f32(1e-8)` request rounds to no stored change.

The original and corrected LE01 V01 `le05_inhabited_eye.rs` files are byte-identical, SHA-256 `c713d1f9a0b63f2828842b6778628f6a3536ed1f1b31d005470cc92c715081c6`; that correction fork did not close this mutation obligation. Local V02 packet evidence remains unavailable. Exact ORRÆNIX lookups for the two known V02 packet identities returned unavailable/invalid-argument responses. The earlier bounded BCI-00 search is documented in its pinned report. These results establish an evidence gap, not proof that a packet exists nowhere.

## Successor control

This isolated Rust reference candidate binds a complete transition to one source identity and consecutive generations. It checks source shapes and finite stored bits, verifies receipt pre/post row bits against both snapshots, requires canonical sorted unique rows, and refuses any changed row omitted from the receipt. It computes an outward-rounded per-row L1 bound from `new_stored_f32 - old_stored_f32`, then bounds a real-valued query dot-product change by `||q||∞ × realized_L1`. Certificate fields are read-only outside the crate. This is numerical enclosure evidence; source authenticity, mutation authority, publication safety, persistence, and recovery remain external obligations.

The frozen synthetic TSV has 4,103 cases (7 fixed controls and a seeded 4,096-case dyadic sweep; maximum dimension 8), frozen before candidate implementation. The Rust emitter produced 4,103 outputs. A separate Python `Fraction` reference decoded the IEEE bit patterns exactly and checked input identities, exact L1 enclosures, and exact score enclosures:

- Rust unit tests: **12 passed, 0 failed**.
- Exact rational L1 enclosures: **4,103 / 4,103**, zero mismatches.
- Exact rational score enclosures: **4,103 / 4,103**, zero mismatches.
- Requested-delta-underbound controls: **3**; realized-zero control: **1**.
- Valid multirow receipt, omitted changed row, noncanonical row order, stale or skipped generation, generation overflow, source mismatch, nonfinite values, dimensions, subnormal, cancellation, and finite extremes are covered by tests.

The Python reference is not the production implementation. The four thousand synthetic cases establish parity only for this candidate and bounded fixture family. All fixture rows are single-row transitions; a two-row complete transition is covered by a Rust unit test, not by the exact Python sweep. No V02 source was built or tested, and no Living Eye integration was performed.

## Cost observation

The native diagnostic benchmark ran 9 samples of 50,000 in-memory operations for a 64-coordinate transition plus one score bound. The median per-sample average was **1,545 ns/op**, with per-sample averages spanning **1,186–2,404 ns/op**. It includes snapshot/receipt validation, certificate construction and one score-bound calculation; fixture/source loading, receipt construction, authentication, physical I/O, persistence, lifecycle recovery, and downstream ranking are excluded. This one host-specific run has no matched predecessor or alternative baseline, so it supports no speedup or economic-admission claim.

Build and benchmark output went to `D:\abyss-chiasma-bci00r-target`. At the recorded host snapshot, `G:` had 245,760 free bytes, `D:` had about 396.6 GB, and `C:` had about 158.3 GB. No process memory cap was applied; the work stayed within the frozen 4,103-case set and the 64-coordinate diagnostic. Sampled memory is not a peak measurement.

The instrument uses only `std` and `core`. No SIMD, mmap, hash map, or serialization crate was introduced: the measured problem is a small sequential arithmetic certificate, and scalar outward-rounded operations make the numerical argument auditable. This is a scope choice, not a general performance claim.

## Inheritance and admission boundary

The BCI-00 workspace now holds two distinct replay layers:

1. The five pinned CHIASMA mathematical Notebook payloads, exported into the original BCI-00 portable archive.
2. The recovered replay supplement: 10 original Pass II–V and Firefly/FPI script/result artifacts, 24,262-byte ZIP SHA-256 `cfb503045fa41c3a1c74a7f1c1eb579b4992fc124fcd335321c84e06d66a0822`; all 10 member hashes and all 11 ZIP members reverified.

The supplement does not contain a standalone Pass I instrument, the historical Physical Eye/Living Eye archive, or V02. Its scripts were custody-checked, not executed. The BCI-00 addendum manifest V02 is an additive custody snapshot; the original BCI-00 V01 report and V01 manifest are preserved unchanged.

**Safe to inherit for scientific review:** the exact five pinned mathematical records, the supplemental original scripts/results at their verified hashes, the predecessor counterexample and correction requirement, and this independent successor reference as a candidate instrument. Do not call the successor reference a V02 repair.

**Still required before relying on a Living Eye implementation:** recover and pin the complete V02 packet, independently inspect its stored-state mutation code, bridge this control to that exact source revision, test multirow and lifecycle behavior there, and have a scientist review the bridge and reference. BCI-01 execution, production integration, and qualification are outside this reconciliation.

## Preserved failed attempts

The initial Rust test draft had borrowed-temporary errors (E0716); the corrected test setup now passes. The first benchmark draft had an ownership error (E0505); that separate benchmark fix now passes. The first oracle invocation did not recognize the TSV `-` sentinel for absent requested deltas; its parser was corrected, after which all 4,103 exact comparisons passed. Receipts and logs are retained under `results/ATTEMPT-*` and the initial benchmark log.

**BCI-00-R terminal status:** successor arithmetic control verified within the stated synthetic scope; original V02 mutation obligation remains **OPEN / UNAVAILABLE EVIDENCE**. Scientific qualification remains **HOLD**.

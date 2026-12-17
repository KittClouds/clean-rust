# CHIASMA BCI-00-R · Stored-f32 Mutation Repair

**Status:** bounded successor control complete; scientist review pending; qualification HOLD.

This isolated crate evaluates one numerical invariant: mutation bounds must use the difference between the prior and resulting stored `f32` values, not the requested `f32` delta. A receipt binds source identity, exactly consecutive generations, row identities, dimensions, and pre/post stored bits. The transition must account for every changed row. It emits an outward-rounded per-row L1 bound; a query score-change bound is `||q||∞ × realized_L1`.

The certificate is numerical evidence only. It is not source authentication, permission, publication safety, lifecycle recovery, or a Living Eye integration. A later engineer must bind snapshots and generation authority to the admitted V02 source. The result here is successor evidence and does not close the missing V02 packet obligation.

## Reproduce

From this directory, with Rust 1.96 or compatible stable Rust:

```powershell
$env:CARGO_TARGET_DIR = 'D:\abyss-chiasma-bci00r-target'
cargo test --release
cargo run --release --bin emit-fixtures -- data\frozen-fixtures-v01.tsv results\CANDIDATE-TRANSITION-BOUNDS-V01.jsonl
python scripts\independent_reference.py
cargo bench --bench bound-construction
```

The fixture set is frozen in `data/FIXTURE-MANIFEST-V01.json` before candidate implementation. `scripts/independent_reference.py` uses exact rational arithmetic on decoded IEEE bit patterns and does not call the Rust implementation. The benchmark is a host-specific diagnostic for an in-memory 64-coordinate transition plus one score bound; it is not a complete lifecycle comparison or storage-I/O measurement.

## Arithmetic and dependency choice

The Rust crate uses only `std` and `core`, with `#![forbid(unsafe_code)]`. It intentionally avoids SIMD, fast-math, mmap, and serialization crates in this small proof instrument: the bound is formed from scalar IEEE binary64 operations followed by explicit `next_up` steps, while the fixtures and candidate output are small sequential files. No external dependency improved the independent arithmetic argument or the measured bounded task. This is not a general performance-stack recommendation.

The outward-rounding argument assumes ordinary IEEE-754 binary64 round-to-nearest operations and no compiler fast-math transformation. Each exact `f32` input is exactly representable as `f64`; after subtraction, nonnegative accumulation and multiplication are rounded upward by one representable binary64 value. Overflow and nonfinite inputs fail closed. The Python reference independently checks each resulting enclosure as an exact rational inequality.

# Chrysalis · Odin implementation

An Odin implementation of the scoped incremental finite-state-transducer (FST) set/map contract, compared with the accepted Rust `incremental-fst` incumbent. “FST” here means finite-state transducer, not full-text search.

## Implemented

- Sorted byte-key set and `u64` map, including empty keys and arbitrary byte values.
- Acyclic suffix-minimized transducer. Map outputs are pushed through root/arc outputs so equivalent suffixes can share states.
- Incremental base-relative additions, replacements and tombstones; no-op suppression; cancellation back to base; configurable rebuild thresholds and compacting key arena.
- Atomic bounded bulk changes, explicit bulk finish, and rebuild-triggering publication.
- Exact lookup, length, lexicographic prefix, byte-substring, match-all and match-none searches.
- Detached lexicographic streams that retain their base generation and copy the overlay at creation.
- Version-2 little-endian checkpoint serialization, validation, restoration and corruption/overflow refusal. The format is Odin-native and is not Rust `fst`-byte compatible. Its FNV-1a checksum detects accidental changes; it is not authentication.
- Reader/writer locking and a four-reader test while a writer performs repeated rebuilds.

## Build and verify

The reference toolchain is Odin `dev-2026-12` at `C:\Tools\Odin\dev-2026-12\odin.exe`. Outputs and Cargo targets belong on C:.

```powershell
$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
& $odin test 'src' -out:'C:\orraea-odin-target\chrysalis-test.exe' -o:speed -define:ODIN_TEST_RANDOM_SEED=548549781082549
& $odin build 'bench\odin' -collection:chrysalis='src' -out:'C:\orraea-odin-target\chrysalis-odin-bench.exe' -o:speed
$env:CARGO_TARGET_DIR = 'C:\orraea-odin-target\chrysalis-bench-rust'
cargo build --offline --locked --release --manifest-path 'bench\rust\Cargo.toml'
& '.\scripts\Invoke-ChrysalisBakeoff.ps1' -Repetitions 5 -Scale200K
```

The runner feeds the same deterministic traces to each release executable, alternates process order, checks result parity, samples Windows process peak working set, records binary/source hashes and writes an immutable run receipt under `results/`.

## Qualification boundary

The paired bake-off is a bounded engineering comparison, not a replacement qualification for the accepted Rust crate. The repeated matrix uses 50,000 eight-byte keys; `-Scale200K` adds one matched 200,000-key set/map construction pair. A 256-byte key is tested. Generic arbitrary `fst::Automaton` search, Rust-format import/export, mmap/pulse features, platforms other than Windows x64, long-duration concurrency, and production workload qualification are not claimed.

Odin search exposes four named predicates, not Rust’s generic automaton API. Checkpoint timings are excluded from the head-to-head because Rust checkpoints share an in-process FST and clone mutation state, while Odin writes and validates an owned byte serialization. The report keeps those persistence contracts distinct.

See [`CHRY-SCOPE.md`](CHRY-SCOPE.md) for inherited limits and [`BAKEOFF-ANALYSIS.md`](BAKEOFF-ANALYSIS.md) for the final measured comparison.

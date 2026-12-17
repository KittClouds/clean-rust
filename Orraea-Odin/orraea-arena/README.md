# ORRÆA Arena (Odin)

Grand Foundation Block IV integration package for the native Odin memory and recall stack.

## Build and run

From PowerShell:

```powershell
& .\Orraea-Odin\orraea-arena\build.ps1
```

The script builds the CLI, runs the package tests with bounds checks enabled and allocator tracking, then runs the headless in-process integration tours. Outputs go under `C:\orraea-arena-target`:

- `ORRAEA-INTEGRATED-TOURS-RECEIPT.json` and `.sha256`
- `ORRAEA-LIVING-MIND-ARENA-RECEIPT.json` and `.sha256`
- `orraea-arena.exe` and `arena-test.exe`

CLI commands are `tours`, `living-mind`, and `all`; each run requires `--no-gpu`. `--out <path>` selects a receipt path for the single-receipt commands. `compare-rust` is present as an explicit blocked command because the frozen source snapshot has no Cargo workspace manifest. The arena runtime never launches a comparison subprocess. The JSON serializer sorts keys and writes a SHA-256 sidecar.

## Source contract and provenance

The requested `experiments/orraea-grand-foundation-v01/crates/orraea-arena` Rust source tree is not present in this checkout. The port was grounded in the frozen local ORRÆNIX agent snapshot:

- `experiments/orraenix-agent-frozen-clone-v02/snapshots/orraea/orraea-arena/src/tours.rs` — SHA-256 `cea1cf42e0c486fd5400c0738f70fcfa55c86bdc3bfe096672dc65d5b6951897`
- `.../living_mind_tours.rs` — SHA-256 `1aca87c366efffddabfbe9b3710b1b985ca9508264d558df8cc6dc97043394d3`
- `.../lib.rs` — SHA-256 `20a69ab5a2466e3b7c32a6d50c75bf4a8f726466e479c3da059dc708e2d59cf7`

The suite exercises seven tours and Section 42 scenarios A–K plus the eight Section 43 workload IDs. Receipts keep per-tour and per-scenario metrics and the required economics fields. Operation timings are read from native receipt fields where available. `external_model_calls` is zero.

## Runtime boundary and qualification

All tour execution is in process through `orraea-memory`, `orraea-recall`, `syve-weave`, `bionic-quant`, Pharos and the native vault. The CLI deliberately runs without a numerical GPU provider. The current frozen `bionic-jina` crystal loader memory-maps the model, which conflicts with this package's explicit zero-mmap constraint; therefore `--crystal` and a GPU-enabled run are unavailable here. Headless tests do not claim GPU parity. A separate zero-mmap model-loading implementation would need its own qualification before enabling that lane.

There are no arena-owned model files, spawned embedding/gateway processes, named-pipe adapters, BM25 implementation or memory-mapped index path. The arena source does not modify the frozen Ring 1 or Ring 2 packages.

## Narrow upstream contract correction

The exact v1→v5 migration tour exposed one real `orraea-memory` defect: legacy v1 `payload` rows lacked v5 digest/layout fields, so prepared v5 statements failed after the version number changed. `orraea-memory/src/schema_v5.odin` now migrates the payload table transactionally, validates the existing SHA-256, computes the v5 BLAKE3 root, preserves payload bytes, and restores immutable triggers. No other protected package was changed. The integrated v1 migration and populated v5-to-BC0 import tours verify the contract.

## Current evidence boundary

The Odin suite validates the implemented in-process behavior. This is not yet a claim of bit-for-bit behavioral equivalence with the Rust arena: the frozen Rust sources differ in orchestration shape, and the five-repetition Rust/Odin performance comparison has not been run. Scientific qualification remains HOLD until that paired comparison and an independent source-contract review are complete.

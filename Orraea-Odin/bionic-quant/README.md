# BionicQuant

Odin implementation of the First Breath retrieval core. Source lives here;
all test and benchmark executables are written to `C:\bionic-quant-target`.

## Implemented

- 768-dimensional, three-block SIMD (`#simd[8]f32`) signed FWHT transform, fixed
  16-centroid Gaussian codebook with branchless SIMD threshold encoding, reusable
  per-space transform plans with precomputed sign vectors, packed 4-bit vectors
  and inverse reconstruction.
- 32-row transposed slabs, biased `u8 -> u16` 2-slab AVX2 LUT scoring with SIMD
  heap-threshold rejection (`beat_mask`), block ACL rejection, row authorization,
  tombstones, file-local compaction and `BQ1` sign-plane coarse funnel
  (`search_bq1_funnel_top64_exact10`).
- PHXQ1 coarse top-64 selection followed by SIMD `f64` exact top-10 reranking.
- File-scoped Copy-on-Write update directory (`directory.odin`) maintaining
  `file_id -> []Slot_Id` ownership, 1-bit `live_mask` tombstones, automatic
  compaction above 20% dead slots, and O(1) EBR snapshot publication with
  epoch-gated reclamation of retired generations.
- Durable `bq_pending_queue` on BC1 SQLite (`pending_queue.odin`) with
  `pending_queue_enqueue`, `reconcile_pending_against_live`, and batched
  `flush_pending` / `flush_pending_to_vault_and_directory` drain.
- First Breath BLAKE3 cache-key passport, BQEX01 exact-vector payloads,
  bounded BC0 batch commits, pre-resolved direct-read locators and FBTQ01
  checked/bound derived index serialization. FBTQ01 requires 64-byte
  alignment and opens as borrowed zero-copy slab/locator views.

## Build and run

From `Orraea-Odin` in PowerShell:

```powershell
./bionic-quant/build.ps1
C:\bionic-quant-target\bionic-quant-tests.exe
C:\bionic-quant-target\bionic-quant-bench.exe
```

The script pins `C:\Tools\Odin\dev-2026-12\odin.exe`, builds with
`-microarch:native`, and puts every output on C:. To build the scale harness:

```powershell
& C:\Tools\Odin\dev-2026-12\odin.exe build ./bionic-quant/bench `
  -out:C:\bionic-quant-target\bionic-quant-bench-240546.exe `
  -microarch:native -o:speed -define:BQ_BENCH_ROWS=240546
C:\bionic-quant-target\bionic-quant-bench-240546.exe
```

The BC0 smoke runner also exercises the real Kitsune Vault path. It requires a
Windows x64 `sqlite3.lib` on `LIB` (the existing Vault package's SQLite foreign
import). With the Visual Studio x64 environment active and the library staged
under C:, run:

```powershell
& cmd.exe /d /s /c 'call "C:\Program Files\Microsoft Visual Studio\18\Community\Common7\Tools\VsDevCmd.bat" -arch=x64 -host_arch=x64 && set "LIB=C:\bionic-quant-target;%LIB%" && "C:\Tools\Odin\dev-2026-12\odin.exe" build .\bionic-quant\vault-smoke -out:C:\bionic-quant-target\bionic-quant-vault-smoke.exe -microarch:native -o:speed -linker:msvc && C:\bionic-quant-target\bionic-quant-vault-smoke.exe'
```

## Benchmark interpretation

The benchmark generates synthetic normalized 768-D vectors and independent
queries. Its baseline is an Odin port of the current scalar global-max TQ4
quantizer/scorer, not the production Rust binary. Recall@10 is checked against
full f32 ground truth on the same synthetic corpus. Timings are local
microbenchmark observations, not end-to-end First Breath measurements; no live
Foundry corpus or SQLite cache is loaded. On the 240,546-row synthetic run,
the AVX2 path measured 13.15 ms p50 versus 174.24 ms for the scalar Odin port
(13.25x); both had mean Recall@10 1.000 over three independent queries. The
reported transformed-domain MSE ratio was 2.049x versus max/7. These are
synthetic results, not claims about the live corpus or actual Rust executable.
The `fixture_build_ms` field includes data generation, both encoders and MSE
accounting; it is not an index-build-only measurement. Full output is in
`BENCHMARK-SYNTHETIC-2026-12-17.md`.

The FWHT sign diagonal is applied before each Hadamard block (`H*D`) so that
the transform mixes sparse-coordinate outliers. A post-transform sign matrix
would preserve norms but would not spread those outliers. The codebook
thresholds are the adjacent-centroid midpoints, derived from the supplied
centroids; they replace the inconsistent threshold values in the initial
proposal.

## Remaining integration work

- The BC0+BC1 smoke runner (including `bq_pending_queue` enqueue, reconcile,
  and CoW directory drain) and all seven Kitsune Vault test groups passed using
  a local x64 SQLite build. A default test link without a compatible
  `sqlite3.lib` still fails, matching the Vault package's existing
  external-library requirement.
- Wire `bionic-quant` into the live Foundry embedding plug pipe and evaluate
  Recall@10 and end-to-end latency on a frozen live Jina-768 corpus before
  production cutover.

# Orraea-Odin / orraea-recall (`a001`)

> **Status:** `proposed` / **`HOLD`** (experimental engineering candidate, AI-only verified — not production-promoted).

Native Odin (`dev-2026-12`) Grand Foundation **Block II Recall Engine** (`orraea.recall.request/v2` + `orraea.recall.packet/v2`) wired directly in-process over:

- **`Orraea-Odin/orraea-memory`** (`inline_threshold_bytes = 512`, `BC0` + `BC1` SQLite 3.54.1)
- **`Orraea-Odin/syve-weave`** (`a020`, `ZF_BXQ_Plus` + `COV_RIDF_LIN`, zero BM25) via pluggable `Lexical_Organ_VTable`
- **`Orraea-Odin/bionic-jina`** (in-process CUDA `Q8_Row` / `P3_Packed_Cpu` embeddings — zero named pipes)
- **`Orraea-Odin/bionic-quant`** (`Cow_Directory` AVX2 TQ4/BQ1 + exact cosine rerank — zero SQLite vector BLOBs)
- **`Orraea-Odin/dragonfly-x`** (epoch-cached Aho-Corasick `Identity_Cache`)
- **`Orraea-Odin/pharos-graph`**, **`pharos-eyes`**, and optional **`crystallis-ner`**

## Architecture

- **`src/types.odin`**: Full v2 contracts (`Output_Profile` × 7, `Acquisition_Organ` × 12, `Stage_Loss_Metrics`, `Continuation_Token`, `Temporal_Filter`, `Acquisition_Obligation`).
- **`src/workspace.odin`**: Pre-allocated `Recall_Workspace` bump arena + open-addressed `Corresp_Table` (`0` steady-state heap allocations on warm runs).
- **`src/backend.odin`**: `Backend_Registry`, fail-closed `Compatibility_Policy`, rejecting `P6_Pair_Act_Lut` & cross-space/dimension mismatches.
- **`src/lexical_socket.odin`**: Pluggable `Lexical_Organ_VTable` + `Syve_Weave_Adapter` (`u64` ACL bitmask block-skipping, eligibility bitset, tombstone + delta tier).
- **`src/planner.odin`**: Epoch-cached `dragonfly-x` `Identity_Cache`, ISO/`yesterday`/`last week`/`last month` date parsing, soft family cues, fast-path detection.
- **`src/organs.odin`**: Live ACL domain gate, pre-candidate bitset, `Lifeboat_Capsule` & `Direct_Record` fast paths, `Foxglove_Perspective` / temporal, pluggable lexical + bounded raw fallback, in-process `bionic-jina` + `bionic-quant`, bounded graph expansion, and in-process `pharos-eyes`.
- **`src/confluence.odin`**: Deterministic RRF (`10.0 + 1/(k+rank)` direct/capsule boost), strict `(domain, local_id, revision, span)` non-collapse, and `Acquisition_Obligation` evaluation.
- **`src/weaver.odin`**: Lazy ACL + currentness + `KnowledgeView` revalidation, `gap=64` span merging, query-aligned paragraph windowing, strict item/byte/token budgets, and generation-pinned `Continuation_Token`.
- **`src/environment.odin`**: Read-only `Context_Environment` (`env_search`, `env_continue_search`, `env_slice_bytes`, `env_slice_utf8`, `env_inspect_record`, `env_traverse_outgoing`, `env_compare_revisions`).
- **`src/index.odin`**: Multi-resolution slicer (`root` + `\n\n` paragraphs), `build_domain_representations`, watermark-driven `sync_domain_deltas`, `chunk_chapter_regions`, and `ingest_chapter_manuscript`.

## Build, Test, and Benchmark

All outputs target `C:\orraea-recall-target\` (all Rust baselines and sibling Odin crates remain untouched).

```powershell
# Run Gates R1-R5 suite (-vet, bounds checks ON, tracking allocator leak check)
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\orraea-recall\build.ps1" -TestOnly

# Build + execute Gate R6 paired benchmark
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\orraea-recall\build.ps1" -BenchOnly
& "C:\orraea-recall-target\orraea-recall-bench.exe"
```

## Verification & Gate R6 Results

- **Gates R1–R5 (`odin test`, `-o:speed -microarch:native -vet -vet-packages:orraea_recall`, bounds checks ON):** `7/7` passed (`0` warnings, `0` leaks, `0` warm workspace allocations across `1,000` `execute_recall` + `env_slice_utf8` calls, `0` Identity SQLite scans on warm `prepare_query`).
- **Gate R6 (`5` rotated reps, `5,000` docs, `250` Identities, `50` capsules, `1,000` Foxglove records, `PRAGMA synchronous=FULL`, `inline_threshold_bytes=512`):** `parity=true` on all 5 workloads, **`0` leaks**, SQLite `18.69 MB` vs Rust `48.25 MB` (plus `134.22 MB` preallocated `.kpak`). Odin ran live CUDA `bionic-jina` (`jina-v5-c6b-q8v.bjin01`, `VRAM Delta = 122.00 MiB`, `Peak RSS = 475.15 MiB` vs Rust zero-GPU mock pipe responder `110.16 MiB`).

| Workload | Odin p50 (ms) | Rust p50 (ms) | Speedup vs Rust |
|---|---:|---:|---:|
| `B1_plan_and_lexical_recall` (100 queries, 250 Identities) | `1903.786` | `10074.286` | **`5.292x`** |
| `B2_hybrid_lex_plus_vector_recall` (20 hybrid queries) | `1188.203` | `3671.891` | **`3.090x`** |
| `B3_foxglove_and_lifeboat_weave` (100 Foxglove + 50 Lifeboats) | `4611.126` | `7908.587` | **`1.715x`** |
| `B4_incremental_1doc_delta_sync` (1-doc delta vs full rebuild) | `15.285` | `4270.603` | **`279.398x`** |
| `B5_context_env_1000_slices` (1,000 ACL slices) | `150.107` | `353.484` | **`2.355x`** |

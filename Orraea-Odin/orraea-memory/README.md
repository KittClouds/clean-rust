# Orraea-Odin / orraea-memory (`a001`)

> **Status:** `proposed` / **`HOLD`** (experimental engineering candidate, AI-only verified — not production-promoted).

Native Odin (`dev-2026-12`) implementation of ORRÆA Blocks I–III (memory tables, custody/governance, Lifeboats continuity, Foxglove 6-axis perspective, and Living Mind consolidation/epistemic retraction/tasks/maintenance) layered cleanly on top of **`Orraea-Odin/kitsune-vault`** (`BC0` `.kpak`/`.kbao` Bao-verified external payloads + `BC1` SQLite 3.54.1) with **zero `mmap`**, **zero BM25**, and **zero neural/LLM inference**.

## Architecture

- **`src/types.odin`**: 18 record families, mutations, typed change sets, Lifeboat capsule structs, Foxglove query/result contracts, and Living Mind records.
- **`src/schema_v5.odin`**: Exact 25-table ORRÆA v5 schema, 26 immutability triggers, 27 indexes, `PRAGMA user_version = 5`, v1–v4 migrations, consistency validation, and legacy import (`rev_adj_hydrate`).
- **`src/store.odin`**: Domains, capability grants/ACLs, CAS publish, idempotent replay, single-pass UTF-8 byte-range reads/edits over `kitsune-vault`, artifact/relation traversal, and batched maintenance state upserts.
- **`src/lifeboat.odin`**: All 11 continuity capsule operations (`create`, `list`, `read`, `read_current`, `update`, `checkpoint`, `prune`, `resume`, `fork`, `merge`, `archive`) with per-call reference caching and `kitsune-vault` UTF-8 excerpt resolution.
- **`src/foxglove.odin`**: `narrative_as_of` and 6-axis `foxglove_perspective` (`reader_disclosed`, `holder_knowledge`/`holder_belief`, owner/custodian `world_truth`/`author_working`/`external_source` gates, branch isolation, `max_chapter`).
- **`src/mind_consolidate.odin`**: All 10 consolidation outcomes, valid-time disjointness, late-historical `event_valid` protection, and non-destructive withdrawal.
- **`src/mind_evidence.odin`**: Claims, justification groups, retraction cascades, negative-absence checks, memoized `evaluate_claim_internal` DAG revalidation, and full-recompute oracle verification.
- **`src/mind_ops.odin`**: Materialized views, capabilities & procedures, experiences, all 12 task state transitions, continuity recruitment, and crash-recoverable maintenance jobs.
- **`src/json_codec.odin`**: Envelope, family payload, and capsule JSON codecs.
- **`src/memory_test.odin`**: Gates M1–M5 verification suite (`10` tests).
- **`bench/main.odin`**: Gate M6 5-rep paired benchmark driver (`PRAGMA synchronous=FULL`, `inline_threshold_bytes=0`).

## Build, Test, and Benchmark

All build and benchmark artifacts live under `C:\orraea-memory-target\` (Rust incumbents and `kitsune-vault` remain untouched).

```powershell
# Run Gates M1-M5 unit & integration suite (-vet, bounds checks ON, tracking allocator leak check)
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\orraea-memory\build.ps1" -TestOnly

# Build + run both test suite and Gate M6 benchmark executable
powershell -ExecutionPolicy Bypass -File "C:\code land\clean-rust\Orraea-Odin\orraea-memory\build.ps1"
& "C:\orraea-memory-target\orraea-memory-bench.exe"
```

## Gate Verification Results

- **Gates M1–M5 (`odin test`, `-o:speed -microarch:native -vet -vet-packages:orraea_memory`, bounds checks ON):** `10/10` passed in `10.16s`, **`0` warnings**, **`0` tracking-allocator leaks**.
- **Gate M6 (`5` rotated reps, `PRAGMA synchronous=FULL`, `inline_threshold_bytes=0` in Odin):** `parity=true` on all 5 workloads, **`0` leaks**, **Peak RSS `23.99 MiB`** vs Rust **`45.62 MiB`** (`0.526x`).

| Workload | Odin p50 (ms) | Rust p50 (ms) | Speedup vs Rust | Notes |
|---|---:|---:|---:|---|
| `B1_publish_batch` (10,000 records) | `3977.203` | `1765.118` | `0.444x` | Odin pays dual WAL `synchronous=FULL` fsyncs (`bc1.sqlite` + `orraea_memory.sqlite`) & Bao BC0 hashing (`24.59 MB` SQLite vs `35.72 MB` Rust; `134.22 MB` preallocated `.kpak`) |
| `B2_source_span_read` (1,000 spans) | `175.928` | `69.070` | `0.393x` | Odin reads externally via `kitsune-vault` BC0 with Bao cryptographic verification |
| `B3_capsule_resume_and_list` (50 capsules) | `312.345` | `366.820` | **`1.174x`** | Cached reference/head resolution + BC0 excerpts |
| `B4_foxglove_perspective` (100 queries / 1,000 recs) | `2044.943` | `27789.982` | **`13.590x`** | Direct SQLite indexed scope + perspective filtering |
| `B5_retraction_cascade` (200-claim DAG) | `534.208` | `3604.588` | **`6.748x`** | Memoized DAG evaluation + batched `maintained_artifact_state` upsert |

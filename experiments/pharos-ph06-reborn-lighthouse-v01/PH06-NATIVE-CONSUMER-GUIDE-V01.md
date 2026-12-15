# PH-06 · Reborn Lighthouse — Native Consumer Guide & Supported Scope

**Crate:** [`pharos-confluence`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/crates/pharos-confluence/src/lib.rs) (`#![forbid(unsafe_code)]`)  
**Companion Worker:** `worker-fb/target/release/ph05-numerical-worker.exe`  
**Reference Assembly:** [`ph06-assembly`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/harnesses/ph06-assembly/src/main.rs) + [`Run-Ph06AssemblyInWin32Job.ps1`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/harnesses/ph06-assembly/Run-Ph06AssemblyInWin32Job.ps1)

---

## 1. Building & Packaging

```powershell
# 1. Build the isolated blake3=1.8.2 numerical worker binary first:
Set-Location "C:\code land\clean-rust\experiments\pharos-ph06-reborn-lighthouse-v01\worker-fb"
cargo build --release --offline

# 2. Build & verify host workspace + representative Win32-Job-enforced assembly:
Set-Location "C:\code land\clean-rust\experiments\pharos-ph06-reborn-lighthouse-v01\workspace"
cargo build --release --offline -p ph06-assembly
.\harnesses\ph06-assembly\Run-Ph06AssemblyInWin32Job.ps1
```

Override worker binary resolution if packaging out-of-tree by setting `PH06_NUMERICAL_WORKER` (falls back cleanly to `PH05_NUMERICAL_WORKER` or `worker-fb/target/{release,debug}/ph05-numerical-worker.exe`).

---

## 2. Production Consumer Checklist (PH-06 Guarantees)

1. **Always Call `.with_live_organ_pins(...)` for Strict Cross-Organ Revalidation:**
   - Construct [`ConfluenceEnvironment::pin(...)`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/crates/pharos-confluence/src/env.rs#L40) with live numerical pins (`space_id`, `generation_id`, `representation_id`), then chain `.with_live_organ_pins(&bc102_db, &universe, &denied_set, &overlay)` so `strict_organ_pins = true`, `genesis_universe_digest`, `graph_topology_digest`, and `graph_authority_digest` are populated and checked live under `ReadPolicy::RequireCurrent`.
2. **Final Read-Set & Stage-Preserving Permission Enforcement:**
   - [`execute_confluence`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/crates/pharos-confluence/src/scheduler.rs#L153) validates every contributing `(resource_id, revision_id)` in the final `read_set` (`BeforeReturn`) plus live GENESIS, Graph, and First Breath pins before returning a `RequireCurrent` `ConfluenceReport`. Never bypass [`resolve_verified_interval_authorized`](file:///C:/code%20land/clean-rust/experiments/pharos-ph06-reborn-lighthouse-v01/workspace/crates/pharos-confluence/src/env.rs#L298).
3. **Worker Frame Bounds, Interruption & Restart:**
   - Stdin/stdout wire frames are bounded to `MAX_WIRE_FRAME_BYTES` (`1 MiB`) pre-allocation on both client and `ph05-numerical-worker.exe`; oversized requests return `FRAME_TOO_LARGE` without terminating the worker.
   - Pass `&AtomicBool` cancellation tokens for cooperative mid-flight abort (`SchedulerStopReason::Cancelled`); after a process failure (`!worker.is_alive()`), open a fresh `NumericalWorkerSession::open(&db_path)` and `activate` the current generation. `Drop` attempts graceful shutdown for up to `200 ms` before `kill()`.

---

## 3. Explicit Supported vs. Unsupported Scope

| Capability / Boundary | Status | Notes |
|---|---|---|
| Pharos Exact, Thompson Structural, Selective OSA-1, Batched Reverse | **Supported (Scoped)** | Verified across controlled `FixtureAuthority` & `Bc1SourceProvider` (`151/151` offline tests). |
| Live Cross-Organ Pin Revalidation & Final `BeforeReturn` Read-Set Check | **Supported (Scoped)** | Verified on Pharos, GENESIS/Universe, Graph (`MaProvider`), and First Breath (`describe/acquire/resolve`). |
| Isolated `blake3=1.8.2` Companion Worker + 256 MiB Win32 Job Enforcement | **Supported (Windows)** | Verified via `ph05-numerical-worker.exe` stdio bridge & `JOB_OBJECT_LIMIT_JOB_MEMORY` (`268,435,456 B`). |
| Uncommitted / Proposed Graph Edges (`Supports`, `Contradicts`) | **Blocked by Policy** | `LineageAutomaton` rejects non-registered edge types cleanly. |
| Permission-Filtered Global ANN Numerical Search | **Unsupported (Deferred)** | `STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED`; post-filter approximate/shortlist completeness reported honestly. |
| Discovery Virus Acquisition Lane (`dv-ek-01`) | **Omitted (`HOLD`)** | `DiscoveryVirusLane::Omitted`; no unverified adapter fabricated. |
| Remote MCP / HTTP / Production Authority Custody Writes | **Unsupported** | Native in-process/stdio research & scoped integration only (`authority_status: "proposed"`). |

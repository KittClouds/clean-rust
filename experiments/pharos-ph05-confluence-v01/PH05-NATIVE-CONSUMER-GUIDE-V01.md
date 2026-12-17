# PH-05 · Native Consumer Guide

**Crate:** `pharos-confluence` (`experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence`)  
**Companion Worker:** `ph05-numerical-worker.exe` (`experiments/pharos-ph05-confluence-v01/worker-fb`)  
**End-to-End Example:** [`ph05_confluence_demo.rs`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/examples/ph05_confluence_demo.rs)

---

## 1. Quick Start & Running the Companion Worker

Build `worker-fb` first so `NumericalWorkerSession::open(&db_path)` locates `ph05-numerical-worker.exe` (or set `PH05_NUMERICAL_WORKER` explicitly):

```powershell
Set-Location "C:\code land\clean-rust\experiments\pharos-ph05-confluence-v01\worker-fb"
cargo build --release --offline

Set-Location "C:\code land\clean-rust\experiments\pharos-ph05-confluence-v01\workspace"
cargo run --offline -p pharos-confluence --example ph05_confluence_demo
```

---

## 2. Standard Integration Pattern

1. **Pin `ConfluenceEnvironment`** with [`ConfluenceEnvironment::pin`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs#L40), capturing live BC1 heads, Pharos generation/authority/profile digests, GENESIS spec ID, optional graph topology/authority digests, First Breath space/generation/representation IDs, `SourceAccessContext::context_digest()`, and `ReadPolicy`.
2. **Create `ConfluenceContext`** with explicit bounded `EphemeralOccurrenceCache` limits (e.g., `64` entries / `2 MiB`). Reuse or transfer `cache` cleanly via `into_cache()` / `with_cache(...)`.
3. **Never bypass `resolve_verified_interval_authorized`**: always resolve UTF-8 interval slices through [`resolve_verified_interval_authorized`](file:///C:/code%20land/clean-rust/experiments/pharos-ph05-confluence-v01/workspace/crates/pharos-confluence/src/env.rs#L190), which revalidates access context, `PharosLexicon` + `LexicalGeneration` + `authority_pins`, and BC1 heads under `RequireCurrent`.
4. **Invalidate cache on authority or lexical changes**: call `cache.invalidate_for_lexical_change()` after committing an authority change and rebuilding `LexicalGeneration`, and re-pin `ConfluenceEnvironment` before resuming `RequireCurrent` execution.
5. **Permission-Filtered Numerical Mode (`STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED`)**: do not lower filtered approximate top-k to global ANN without an admitted completeness proof; keep `Worker` post-filter completeness honest.
6. **Direct Fast Path**: set `obligations: vec![ObligationKind::RegisteredIdentity]` with `direct_revision: Some(...)` to invoke only `PharosExact` (`1` organ invocation, `0` GENESIS/Graph/First Breath/Thompson/Approx work).

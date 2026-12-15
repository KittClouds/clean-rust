# Idle embedding model unload finding

## Finding

Classification: **GUARD, with ineffective idle-release behavior while the serving engine remains loaded.**

The live library checks its configured idle interval, then calls `LazyHybridRuntime::release_idle_embedder`. That method first checks whether the serving engine exists. If it does, the method returns `false` without clearing the shared embedder. The loaded serving engine owns an `Arc` to the embedding session, so the guard preserves the session used by serving requests.

This check is conservative but coarse. Engine presence is not the same as an in-flight query. The ten-minute idle timer therefore cannot release the embedder while the engine remains resident. This finding identifies a design limitation, not a demonstrated unsafe condition or a proposed Phase A fix.

## Evidence

- `program-infrastructure/kammi-link-v01/crates/kammi-live-library/src/lib.rs` checks the idle threshold and calls `release_idle_embedder`.
- `program-infrastructure/kammi-hybrid-runtime/src/service.rs` documents and implements the serving-engine guard.
- Live configuration default: 600 seconds.

## Limits

No live unload was attempted. No query was interrupted. Source inspection does not prove that unloading based on a different lifetime mechanism would be safe. Phase B should measure whether the model can be released after all query leases are gone, and verify reload correctness before changing this behavior.

# Chimera Identity Resolver v02 · Cue Guard

**Run:** `chimera-identity-resolution-v04-cue-guard`  
**Status:** `COMPLETED_SYNTHETIC_CUE_GUARD_PASS`  
**Qualification:** HOLD · **Device:** CPU

The public-text matcher no longer accepts a bare `in` as evidence for `located_in` or `lives_in`. The original v01 resolver and stress helper are preserved under `source-snapshots/identity-resolution-v01/` with hashes matching the earlier run receipts.

The prior 15-case suite still passes: identity fusion selected 6/8 unique cases, all 6 selected cases were correct, it selected no wrong candidate, and it deferred on all 7 unresolved/conflict cases. The public-text baseline selected 7/8 unique cases, all 7 correct within this hand-authored set. The four new cue regressions pass: bare `in` defers; explicit text alone is insufficient for the fused organ; explicit text plus a supporting graph claim plus an agreeing raw rank selects; rank disagreement defers. Candidate IDs remain retained in every case.

One first test attempt failed in fixture construction because the helper required an `expected` key. That attempt is preserved; attempt 02 added the field and passed. No model, tokenizer, or CUDA contact occurred.

This is synthetic implementation evidence only. A model-backed explicit-relation/distractor run is still pending; current host availability is below the 8 GiB preflight floor. Do not infer model performance from these fixtures.

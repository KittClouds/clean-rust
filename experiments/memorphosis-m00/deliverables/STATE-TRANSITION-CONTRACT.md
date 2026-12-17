# STATE TRANSITION & ROLLBACK CONTRACT · MEMORPHOSIS M00

Implemented in `crates/memorphosis-engine/src/state.rs` and `lib.rs`.

## 1. Transactional DeltaNet & KV Semantics
1. **Commit Horizon (`committed_pos`):** Every speculative step begins by snapshotting all 48 `LayerDeltaState` buffers (`conv` + `ssm`) into GPU D2D staging (`snapshot_to_stage`, `156.8 MB` D2D on 760 GB/s VRAM) along with `(committed_pos, gpu_kv_len, cpu_prefix_len)`.
2. **Candidate Evaluation:** Evaluates `current_tok + draft[0..K]` against ground-truth greedy projections.
3. **Accept (`accepted == K`):** Advances `committed_pos += 1 + K` in place with zero state restore.
4. **Partial Accept or Rejection (`0 <= accepted < K`):** Invokes `restore_from_stage()` (byte-exact D2D restore of all 48 `conv` + `ssm` tensors, restoring KV cursor to `committed_pos` and truncating any speculative CPU prefix), then commits strictly `0..=accepted`.
5. **MTP Draft Ephemeral Isolation:** `blk.64` Q4_0 NextN writes only to `mtp_hidden` and `mtp_kv` (`blk.64`), never mutating base trunk DeltaNet or layer `3,7..63` KV caches.

## 2. Verified Receipts
- `transactional_rollback_accept_0` (full rejection of `[1,2,3]`): exact 6-token autoregressive match (`max_abs_diff = 0`).
- `transactional_rollback_accept_1` (partial accept `[eager[1], 9999]`): exact token continuation match (`max_abs_diff = 0`).
- `live_27b_session_snapshot_restore`: exact token continuation after full reset & RAM restore.

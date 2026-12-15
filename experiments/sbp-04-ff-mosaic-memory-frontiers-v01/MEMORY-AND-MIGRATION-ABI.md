# Memory & Migration ABI (`SBP-04`)

## 1. All-In Memory Accounting (`AllInMemoryFootprint`)
Every persistent byte required by an arm counts toward persistent budget `B`:
- `payload_repr_bytes`: dense matrices `M`, quantized factors, sparse slot value vectors
- `address_repr_bytes`: sparse/hybrid slot keys or dual-stored `K_est` matrix
- `identity_table_bytes`: identity prototype / epoch tables
- `codebook_decoder_bytes`: shared or private categorical codebook (`K_items * d * 4` when decoding!)
- `authority_meta_bytes`: version watermarks, bitmaps, group bits, Bloom arrays, tombstones, hash seeds, group maps
- `cache_bytes`, `indexing_bytes`, `padding_alignment_bytes`
- Reported **separately** from persistent cap `B`: `temp_solver_bytes` (e.g. SVD / `A^-1` scratch) and `peak_working_bytes` (`persistent + temp_solver`).
- Any arm with `persistent_total_bytes > B` is marked `INFEASIBLE_AT_BUDGET` (never benchmarked inside `B`).

## 2. Representational Migration Contract (`MigrationProposal`, Stage C)
A migration from representation `src` (e.g. sparse slot `v2`) to `dst` (e.g. dense backing matrix `M`) carries:
- `public_source_ref`, `dest_target_id`, `identity_epoch`, `accepted_version`
- `payload_val`, `recon_tol` (`||M_dst @ k_est - payload|| <= recon_tol` checked!)
- `evidence_deps`, `authority_preconditions`, `protected_readouts_ref` (`max prot shift <= prot_tol`)
- `estimated_footprint`
Execution verifies ALL preconditions atomically in single-thread transaction simulation (`no distributed atomicity claim`):
- If preconditions pass & `src` retired cleanly or fenced -> `COMMIT_MIGRATION` (destination authorized; invalidation fence updated).
- If precondition fails or reconstruction/protected tolerance fails -> preserve previous valid state if safely retained, else mark `UNKNOWN_ROLLBACK` (NEVER clear an existing invalidation fence or expose obsolete backing!).

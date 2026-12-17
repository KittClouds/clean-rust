# ORRÆNIX · THE FOUNDRY — Negative Data & Seam Diagnosis Ledger (`NEGATIVE-DATA-LEDGER-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Disposition:** Honest record of rejected designs, reproduced predecessor seams, and failures caught during engineering.

---

## 1. Reproduced Predecessor Seams (Baseline Negatives)

1. **Seam A (`CatalogStore::changes_since` oversized generation truncation):**
   - Verified in both `seam_abc_*` test and `EVENT-CONTINUATION-V01.json`: a single generation emitting `1,201` events polled with `limit: 64` returns `64` truncated events (`truncated: true`). Any caller advancing `since_generation` without `after_event_seq` loses **`1,137` events** (`94.7%` loss). Fixed cleanly via `ChangeRequestV2` (`after_event_seq` + `pinned_until_generation`).
2. **Seam B (`set_access_scope(Denied)` invisible to generation/worktree filters):**
   - Verified in `seam_abc_*`: FDR-02 writes `AccessRevoked` at `generation_id = active_gen` with `worktree_id = NULL`. Legacy `changes_since(since_generation: active_gen, worktree: Some(wt))` returned `0` events. Fixed via `poll_events_v2(include_global_permission_events: true)` + `current_permission_epoch()` + fail-closed live SQLite ACL checks.

---

## 2. Defects Caught & Rejected During C078 Engineering

1. **Multi-edge path revocation leak at Checkpoint 6 (caught in initial `camp07_mandatory_traversal...` run):**
   - *Failure observed:* When path `alpha (wt:a) -> delta (wt:d) -> gamma (wt:c)` had `wt:d` revoked inside Checkpoint 6 during Witness 1 (`wt:a`), `fetch_authorized_witness_items` initially returned partial Witness 1 (`AuthorizationDisposition::Current`) instead of failing closed because `wt:a` itself remained allowed.
   - *Treatment:* Enforced strict all-or-nothing path & multi-witness revalidation (`if revoked_seen && !items.is_empty()` fails closed + final Checkpoint 6 loop across every node in `npath` clears `items` & `node_path` -> `RevalidationFailed`).
2. **Partition subset omission of `<virtual>`-sourced `CliDispatch` edges (`shadow_parity_mismatches: 1` on initial actual-source run):**
   - *Failure observed:* `ACTUAL-SOURCE-RESULTS-V01` caught `2` missing `ProcessBinary -> CliDispatch` edges in `crates/foundry-resolution/src/rust.rs` (`15,493` vs `15,495`) because `rebuild_partition_caches_from_resolved` indexed edges by `src_n.file_path` (which is `"<virtual>"` for `ProcessBinary`) and `resolve_workspace_partitions_subset` cleared clean units' `ProcessLaunch` cues. Follow-up also caught `get_virt` re-hashing `&pe.worktree_id` instead of preserving `pe.src_stable_id`.
   - *Treatment:* Anchored `<virtual>`-sourced edges to `(e.worktree_id, e.file_path)`, preserved clean `ProcessLaunch` cues cleanly during subset resolution, and kept `pe.src_stable_id` in `get_virt`, bringing actual-source mismatches from `1` to **`0` across `68,104` witnesses**.
3. **Naive whole-file symbol set invalidation + eager `EvidenceWitnessV2` String cloning (`1file_p95 = 1,021 ms`, `reuse = 60.4%`):**
   - *Failure observed:* Putting ALL unchanged symbol names in a modified file into `touched_names` caused common method names (`new`, `open`, `build`) to cascade-invalidate ~40% of the workspace on a single-file `pub fn` addition (`reuse = 60.36%`). Eagerly allocating `EvidenceWitnessV2` Strings + double-cloning clean units' `Vec<RefIntent>` pushed `1`-file publish p95 to `1,021 ms` (over the `250 ms` target), AND an $O(E^2)$ `.find` in `verify_shadow_parity` slowed parity checks.
   - *Treatment:* Switched `invalidation.rs` to exact symbol multiset symmetric difference (`old_syms Δ new_syms`), switched `GovernedGraph` to lazy `witness_v2(wid)` materialization, eliminated `Vec<RefIntent>` clones on clean partitions, and made `verify_shadow_parity` $O(E)$. Result: **`reuse = 99.03%`**, **`1file_p95 = 218.48 ms`**, **`10file_p95 = 437.23 ms`**.
4. **Full-rebuild crossover boundary (measured negative bound):**
   - At `100%` dirty partitions (`5.16 ms` incremental vs `3.38 ms` cold), incremental partition caching is **1.53× slower** than cold rebuild; incremental maintenance wins only below **`~55%–65%` dirty fraction**.

# FDR-11 R2 · Security, Durability & Recovery Evidence

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Receipts:**  
- [SECURITY-HOST-BINDING-V11-R2.json](../receipts/SECURITY-HOST-BINDING-V11-R2.json)  
- [WORKING-STATE-ISOLATION-V11-R2.json](../receipts/WORKING-STATE-ISOLATION-V11-R2.json)  
- [DURABILITY-FAIL-CLOSED-V11-R2.json](../receipts/DURABILITY-FAIL-CLOSED-V11-R2.json)  
- [SEMANTIC-UNATTENDED-RECOVERY-V11-R2.json](../receipts/SEMANTIC-UNATTENDED-RECOVERY-V11-R2.json)

---

## 1. Host-Bound Identity & Admin Isolation (Fix 1)

| Assertion | Result |
| --- | --- |
| `foundry-endpoint.json` omits all bearer tokens (`auth_required: true`) | `true` |
| Unbound TCP client denied `__telemetry`, `__shutdown`, `codebase_read`, and invalid tokens | `true` |
| Conflicting `"authenticated_principal": "desktop-owner"` ignored cleanly (`conflicting_metadata_ignored: true`) for `website-agent` | `true` |
| Restricted client denied `__telemetry`, `__shutdown`, `foundry_maintenance_control` & mid-session token rebind | `true` |
| Restricted client stays restricted across all 14 core Foundry tools under spoof (`restricted_14_failures: []`) | `true` |
| `denied-agent` blocked across all 14 tools even when claiming `desktop-owner` | `true` |
| `local-engineering` denied `AdminControl` (`__telemetry`, `__shutdown`) while positive untracked source read succeeds | `true` |
| `--stdio` without `--bind-principal` denies spoofed `desktop-owner` metadata and preserves active `--serve` token files | `true` |
| `desktop-owner` verified token allows `__telemetry`, `__shutdown`, and matches `workbench_fdr11_rc.py` `shared_host_pid` (`38932` in Fix 1, `16328` in live desktop parity) | `true` |

---

## 2. Working-State Isolation Across Lifecycle Transitions (Fix 2)

All 10 matrix checks (`restricted_modified_denied`, `restricted_untracked_denied`, `restricted_unknown_denied`, `restricted_committed_expected`, `restricted_search_no_leak`, `restricted_graph_no_leak`, `restricted_history_denied`, `restricted_compare_denied`, `restricted_evidence_denied`, `positive_engineering_reads_ok`) returned **`true`** across every phase:

1. **Before Startup** (cold open against pre-existing dirty/untracked/broken-`.git` worktrees)
2. **After Live Save** (`src/committed.rs` edited live -> reclassified `ModifiedUncommitted`, pre-existing restricted `next_cursor` revoked!)
3. **After Warm Restart** (revalidated from disk -> private edits & cursor revocation preserved)
4. **After Fresh Cold Restart** (private edits remain isolated)
5. **After Branch Switch** (`branch_only.rs` updated to `branch-exp` committed content & readable, while dirty `modified.rs` / `untracked.rs` / `unknown` stay denied to restricted and readable to engineering)

---

## 3. Persist-Before-Ack & Fail-Closed Revocation (Fix 3)

- Write faults (`PersistFaultMode::FailTempWrite`), sync faults (`FailSync`), and rename faults (`FailRename`) propagated errors cleanly, kept `journal_pending == 1`, and did NOT advance live `generation`.
- Revocation persistence failure (`FailRename`) returned `revocation_persistence_failed` and failed closed (`RemoteScientificAgent` immediately denied reads).
- Once fault mode cleared, `replay_pending_journal` recovered queued events, acknowledged them after verified checkpoint, and persisted `src/branch_only.rs` revocation across restart.
- Abrupt `child.kill()` crash while indexing recovered identically to fresh cold rebuild: `crash_exact_bytes_match_cold: true`, `crash_no_duplicate_delivery: true`, `crash_search_parity.exact_match: true`.

---

## 4. Unattended Semantic Recovery > 256 Units (Fix 4)

- Connected real disposable 768-dim Named Pipe server implementing `phoenix-embed-wire` framing and `SPACE_DOMAIN` passport validation.
- Disconnected pipe, created `> 280` symbols (`310` pending queued offline, `offline_degraded_true: true`), superseded 20 symbols (`v1 -> v2`), deleted 10 symbols (`rec_delete.rs`), restarted `foundry-host-v11.exe` while offline (`persisted_pending_after_restart_gt_256: 754` persisted across restart in `semantic-pending-v11.sqlite`), then re-started disposable pipe **without any test helper or file edit**.
- Background worker reconnected automatically, reconciled & pruned deleted/superseded entries (`superseded_or_deleted_never_encoded: true`), drained `754` units across `24` bounded batches (`every_eligible_binding_encoded_exactly_once: true`, `disposable_provider_unique_texts_encoded: 300`, `final_degraded_false: true`), and achieved **bit-exact** `native_semantic_parity_vs_cold_rebuild` and `mcp_semantic_parity_vs_cold_rebuild` (`exact_match: true`, `failure_reason: null`).

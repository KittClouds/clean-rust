# Kammi V2.5 — Engineering Handoff for Chief

**Crate location:** `program-infrastructure/kammi-v2/`  
**Status:** Architecture frozen at V2.5; **30 / 30 tests pass**, **0 compiler warnings** (`debug` + `--release`).  
**Scope guarantee:** Zero edits to frozen Kammi Library V1 (`program-infrastructure/kammi-ledger/`, `program-infrastructure/kammi-ledger-rs/`), zero edits to frozen E012 criteria or `experiments/e012-stage5/`, and zero access to protected E012 panels or live Library credentials. Tonight's authorized E012 flight path remains completely independent.

---

## 1. What Was Built (Architecture Summary)

Kammi V2.5 is a standalone Rust Research Execution Engine that sits **above** frozen Kammi Library V1 without replacing or modifying it:

- **Research Contracts & DAG Scheduler** (`src/contracts.rs`, `src/dag.rs`, `src/model.rs`): Compiles research contracts into validated acyclic task graphs with concurrent lane execution, strict join barriers, and selective downstream dependency release.
- **Durable SQLite Operational Store** (`src/store.rs`): SQLite WAL (`synchronous = FULL`, `foreign_keys = ON`, `BEGIN IMMEDIATE`) persisting runs, tasks, dependency edges, fenced leases, idempotency commit receipts, and append-only audit events (`run_events`).
  - Enforces guarded state transitions at the DB layer (`REPAIRING -> COMPLETED` is impossible; `RunState::Completed` requires zero incomplete tasks and all required authoritative commit receipts acknowledged in `idempotency_commits`).
  - Reclaims only expired leases (`lease_expires_ms <= now`) or explicitly supervisor-confirmed dead owners; never steals active unexpired leases from competing controllers.
  - Supports atomic lease renewal (`renew_task_lease`) with strict owner + fencing-token verification (`FencingMismatch` on stale owners).
  - Computes `CompletionEfficiencyMetrics` directly from existing tables (zero schema migrations): `experiments_submitted`, `experiments_completed`, `completion_efficiency`, `recoverable_failures_resolved_autonomously`, `repair_decision_elapsed_ms`, `total_recovery_wall_ms`, `genuine_external_blocks`, and `terminal_failures`.
- **Execution Controller & Supervised Lease Heartbeats** (`src/controller.rs`): Drives runs across concurrent lanes, revalidates authority at point of execution, maintains a single `Condvar`-backed background lease-heartbeat supervisor per `drive_run` (renewing long-running tasks such as multi-minute GGUF loads while letting crashed workers expire promptly), and classifies faults cleanly:
  - Engineering repair-budget exhaustion / repair guardrail violations / storage failures / scientific stops -> `FAILED_TERMINAL` (never misclassified as `BLOCKED_EXTERNAL`).
  - Genuine external authority / approval / expired-grant blocks -> `BLOCKED_EXTERNAL` with structured `ExternalBlocker`.
- **Bounded Repair Controller** (`src/repair.rs`): Scoped engineering repair loop with hard guardrails rejecting frozen-criteria mutation, self-issued approvals, and permission expansion. Repair never transitions a task directly to `COMPLETED`; it always requeues `REPAIRING -> READY` for full re-qualification.
- **Supervised Evaluator Host & Real Pinned GGUF Adapter** (`src/evaluator.rs`, `src/real_evaluator.rs`, `src/process_evaluator.rs`, `src/win_job.rs`):
  - Connects directly to the actual pinned `llama-server.exe` binaries over loopback HTTP/1.1 (`/health`, `/props`, `/apply-template`, `/tokenize`, and 5-endpoint inference absence probes).
  - Verifies on-disk binary SHA-256, clears inherited environment (`env_clear()`, zero `KAMMI_*` disclosure), binds every spawned child process tree to a **Windows Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`)**, and records real OS memory (`K32GetProcessMemoryInfo`) and startup phase telemetry.
- **Real Production Kammi Library V1 Protocol Adapter & Out-of-Process Isolated Authority Proxy** (`src/broker.rs`, `src/real_v1_library.rs`, `src/authority_proxy.rs`):
  - Speaks frozen production `kammi-ledgerd.exe` `/v1` wire-v1 routes directly (including real `KAMMI_ACCEPTANCE_MODE=0` `/v1/authorize` with strict 5-predicate `KAMMI_POLICY_V1`, `/v1/specs/bind`, `/v1/seals/{root}/verify-for-run`, `/v1/leases/*`, `/v1/panels/{id}/open`, `/v1/artifacts`, `/v1/seals`, and `/v1/facts`).
  - Isolates custodian (`KAMMI_TOKEN`) and actor credentials, per-grant `allowed_panel_ids` allowlists, and monotonic fencing checks inside a separate OS process (`kammi-v2 authority-proxy`, bound to a Windows Job Object).
  - **Protected startup and immutable upstream:** The proxy applies its Windows process DACL before reading bootstrap credentials. The dedicated account and trusted launcher establish process ownership and keep untrusted handles out from process creation. The protected bootstrap binds the accepted writer's loopback address, PID, and Windows creation FILETIME. The launcher supplies those fields after verifying the writer's executable and service identity. The writer must grant `PROCESS_QUERY_LIMITED_INFORMATION` over its process object to the proxy SID. The proxy retains that query-only handle and verifies the server-side TCP tuple on each connection before writing HTTP bytes. The upstream stays fixed for the life of the proxy. A writer restart requires a new trusted binding and proxy restart.

---

## 2. Verified Real-Boundary Findings (Do Not Assume — Tested Directly)

### A. Real Pinned GGUF Evaluators (Target 1 & Target 3)

| Actual Pinned Evaluator | Binary SHA-256 | Cold Startup (`D:`) | Peak RSS (Working Set) | Render + Tokenize | Inference Guard |
| :--- | :--- | ---: | ---: | ---: | :--- |
| **Small (`MiniCPM5-2B-Q8_0.gguf`)** | `ffaee576...e743` (`b10982`) | `49.2 s` solo (`133.7 s` contending on `D:`) | `2.61 GiB` (`2,801 MB`) | `145.8 ms` first; `2.62–3.38 ms` warm (`42` tokens) | Upstream `b10982` exposes inference (not render-only patched) |
| **Large (`Ternary-Bonsai-2-27B-PTQ1_0.gguf`)** | `d103dba9...cb08` (`e012-prism-render-only-v01`) | `58.9 s` cold (`10.5 s` warm OS cache) | `977.7 MB` (mmap-backed; total mapped footprint is larger) | `3.73–4.16 ms` first; `3.32–3.90 ms` warm (`37` tokens) | **5 / 5 HTTP `404`** (`/v1/chat/completions`, `/v1/completions`, `/v1/embeddings`, `/infill`, `/v1/responses`) |

- Original stalled Prism runtime (`e0ea4fd5...`) and corrected binary without `LLAMA_E012_RENDER_ONLY=1` both triggered `EvaluatorStartupStall`, had their child process trees terminated cleanly by Windows Job Objects, and recovered autonomously via `skip_two_token_compatibility_probe_render_only` (`E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED` verified in server logs; frozen `chat_template` SHA-256 `c3cf9e34...1041` verified).
- Shared `D:` disk contention pushed concurrent `small` startup from `49.2 s` to `133.7 s` — confirming why lease heartbeats (and future disk-I/O profiling or staggered loads) matter more than arbitrary static timeouts.

### B. Real Production `kammi-ledgerd.exe` Protocol Semantics (Target 2 & Change 3)

| Security Property | Native Frozen `kammi-ledgerd.exe` Behavior (Verified) | Enforced by V2.5 Out-of-Process Authority Proxy |
| :--- | :--- | :--- |
| **Actor vs. Custodian Auth** | Native: rejects `KAMMI_TOKEN` (`HTTP 401`) on actor routes; rejects non-custodian tokens (`HTTP 401`) on `/v1/status`, `/v1/artifacts`, `/v1/seals`. | Custodian & actor tokens live exclusively inside `kammi-v2 authority-proxy`; workers hold only `proxy_session_token` (`HTTP 401` if presented directly to `kammi-ledgerd`). |
| **Idempotency & Payload Conflict** | Native (verified across daemon stop/restart): identical `request_id` returns exact prior `event_id` with **zero new journal events**; different payload returns `HTTP 400`. | Mapped to `IdempotencyPayloadConflict` (`HTTP 409`) and reconciled natively on crash recovery. |
| **Panel Scope Isolation** | Native checks `actor_lab == panel_lab == run_lab` + live grant + live authorization (`HTTP 403` on cross-lab panel), **but grants do not carry a per-grant `allowed_panel_ids` allowlist within the same lab**. | Enforces per-grant `allowed_panel_ids` allowlist atomically inside the proxy before forwarding `/v1/panels/{id}/open`. |
| **Monotonic Fencing** | Native on `/v1/leases/*` (verified lease 1 `valid=false` after lease 2 `fence=2`), **but `/v1/artifacts`, `/v1/seals`, and `/v1/panels/{id}/open` do not natively check fencing tokens**. | Enforces persistent monotonic `advance_fence` (`HTTP 409 StaleFencingToken`) inside the proxy before panel opens and commits. |
| **Production `/v1/authorize` Gate** | Verified with `KAMMI_ACCEPTANCE_MODE=0`: `/v1/authorize` returns `423 LOCKED` before `kammi-ledgerd accept`; `/v1/acceptance/stages/authorize` stays `423 LOCKED`; after `accept`, `flight_gate == "OPEN"` and strict 5-predicate `KAMMI_POLICY_V1` authorizes via `/v1/authorize` (`HTTP 200 AUTHORIZED`). | Proxy binds the issued `authorization_id` and revalidates live `/v1/policy/check` before grant verification. |
| **Grant Invalidation / Revocation** | No `/v1/grants/{id}/revoke` route; superseding `KAMMI_POLICY_V1` v1 -> v2 immediately invalidates prior grants and authorizations (`HTTP 403` verified). | Live `/v1/policy/check` reflects policy superseding immediately. |

---

## 3. Performance & Optimization Summary (Measured Before/After)

Reproducible harness: `src/bin/bench_v2.rs` (`--release`, `WAL + synchronous = FULL` unchanged). Artifacts: `benchmarks/baseline.json` vs. `benchmarks/optimized.json`.

- **Total benchmark wall time:** `110,586 ms` -> `39,342 ms` (**2.81x faster**; CPU `-25.2%`).
- **1,000 synthetic runs:** `30,000` -> `19,000` SQLite fsync transactions (`-36.7%`); throughput `37.29` -> `47.54 runs/sec` (`+27.5%`); p99 `38.7 ms` -> `27.4 ms`.
- **Event history (`list_events` under 5,200 rows):** p50 `385 us` -> `34 us` (**11.3x faster**); p99 `954 us` -> `51 us` (**18.7x faster**).
- **20-deep chain DAG:** `1,680` -> `860` write transactions (`-48.8%`); `1.46x` faster wall time.
- **Measured ceiling (honest limit):** On a single SQLite file with `synchronous = FULL`, 16 concurrent writers plateau at `~39.5 runs/sec` with `2.98 s` p99 queueing delay due to single-writer WAL serialization.

---

## 4. What Chief Should Independently Audit & Re-Run

All 30 tests compile with 0 warnings using `--target-dir D:/cargo-targets/kammi-v2`:

```powershell
# 1. Fast + fault-injection + real-subprocess + out-of-process proxy + production /v1/authorize suite (27 tests, ~12s):
cargo test --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v2\Cargo.toml" --target-dir D:/cargo-targets/kammi-v2 --lib --test acceptance_e012_crash_repair --test fault_injection_matrix --test real_boundaries --test phase_e_real_e012_acceptance --test v25_final_integration

# 2. Real staging kammi-ledgerd.exe protocol audit (1 test, ~2s):
cargo test --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v2\Cargo.toml" --target-dir D:/cargo-targets/kammi-v2 --test v25_real_boundary_qualification v25_target2_real_staging_kammi_ledgerd_protocol_validation -- --nocapture

# 3. Real pinned MiniCPM5-2B + Ternary-Bonsai-2-27B render-only evaluators with Job Objects (1 test, ~2.5 min):
cargo test --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v2\Cargo.toml" --target-dir D:/cargo-targets/kammi-v2 --test v25_real_boundary_qualification v25_target1_real_pinned_small_and_large_evaluators_with_job_objects -- --nocapture

# 4. Full real-boundary E012 integration (real 2B + real 27B + real kammi-ledgerd.exe + crash/restart + reconciliation, ~2.5 min):
cargo test --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v2\Cargo.toml" --target-dir D:/cargo-targets/kammi-v2 --test v25_real_boundary_qualification v25_target3_full_real_integration_crash_restart_reconcile_and_completion_efficiency -- --nocapture
```

**High-value code-audit entry points for Chief:**
1. State machine & DB completion gate: `src/store.rs` (`transition_run_state`, `acquire_task_lease`, `renew_task_lease`, `recover_expired_leases`, `complete_task`).
2. Authority boundary & out-of-process proxy: `src/authority_proxy.rs`, `src/real_v1_library.rs`, `src/broker.rs`.
3. Lease heartbeat supervisor & fault classification: `src/controller.rs` (`LeaseHeartbeatSupervisor`, `handle_task_fault`), `src/repair.rs`.
4. Real evaluator Job Object & env isolation: `src/real_evaluator.rs`, `src/win_job.rs`.

---

## 5. Remaining Gates Before Privileged Production Admission

V2.5 is **qualified on isolated staging and real GGUF hardware**, and **not yet admitted to privileged production E012 panels**. Before routing any privileged production workload through V2.5:

1. **Dedicated Windows OS principal for `authority-proxy`:** In unelevated tests, `kammi-v2 authority-proxy` runs as a separate child process under the current user. In production, launch it under a dedicated Windows service/standard-user account owning ACL-restricted access to `KAMMI_TOKEN`, while worker/controller processes run under a separate unprivileged worker account with zero filesystem or process-memory access to the proxy or token file.
2. **Small evaluator render-only decision:** Upstream `b10982/llama-server.exe` (`MiniCPM5-2B`) still exposes inference endpoints (whereas corrected `large` Prism returns `404` on all 5 inference routes). If protected production execution requires a hard render-only guarantee on `small` as well, apply the same render-only build patch to `b10982` (or place a render-only loopback filter in front of it) before protected admission.
3. **Independent source-code review & production cutover binding:** Chief's independent audit of `program-infrastructure/kammi-v2/`, followed by binding `authority-proxy` to the live accepted `kammi-ledgerd` endpoint once tonight's already-authorized E012 flight completes on its existing path.
4. **Honest durability boundary:** Process crashes across all 14 lifecycle points and real daemon/proxy restarts are verified; physical power-loss durability remains bounded by OS/drive write-cache honesty (`synchronous = FULL` WAL flushes, not hardware power-cut tested).

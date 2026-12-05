# Kammi V2: Research Execution Engine (`kammi-v2`)

Standalone Rust crate sitting **above** frozen Kammi Library V1 (`../kammi-ledger`, `../kammi-ledger-rs`). Kammi Library V1 remains the authoritative journal, custody store, and lineage engine; `kammi-v2` owns durable research execution from contract admission through qualification, bounded repair, crash recovery, protected execution, and selective downstream release.

## Architecture

- **`model.rs` / `store.rs` (V2.0 Execution Controller State):** Guarded state machines (`READY`, `RUNNING`, `REPAIRING`, `WAITING_DEPENDENCY`, `BLOCKED_EXTERNAL`, `COMPLETED`, `FAILED_TERMINAL`) persisted in SQLite WAL with atomic fenced leases, idempotency commit ledger, and crash-recovery reclamation. Enforces `REPAIRING -> COMPLETED` prohibition at both type and DB layers.
- **`dag.rs` / `contracts.rs` (V2.3 Contract Compiler):** Compiles frozen research contracts (including E012 Stage 5) into validated acyclic execution graphs with concurrent `Evaluator` and `Authority` lanes joined at an `AdmissionBarrier`.
- **`evaluator.rs` (V2.1 Evaluator Host):** Supervises pinned evaluator runtimes with startup phase telemetry, explicit cold-start vs warm-qualified contracts, binary SHA-256 verification, render determinism, interleaved cross-call isolation, and render-only inference guard checks.
- **`broker.rs` (V2.2 Authority Broker):** Mediates frozen Kammi Library V1 behind short-lived, run-bound, panel-scoped `ScopedCapability` tokens. Rejects master credentials inside workers, unauthorized panel IDs, tampered signatures, missing independent approvals, and grants revoked/expired after preflight.
- **`repair.rs` (Bounded Agent Repair Controller):** Executes scoped engineering repairs within a strict retry budget while rejecting frozen-criteria mutations, approval self-minting, and permission expansion. Successful repairs always return `REPAIRING -> READY` to re-run full qualification.
- **`controller.rs` / `main.rs` (V2.0–V2.4 Supervisor & CLI):** Concurrent lane runner with point-of-execution authority revalidation, crash recovery, and exactly-once Library V1 commits.

## Quick Verification

```powershell
cargo test --manifest-path "C:\code land\clean-rust\program-infrastructure\kammi-v2\Cargo.toml" --target-dir D:/cargo-targets/kammi-v2
```

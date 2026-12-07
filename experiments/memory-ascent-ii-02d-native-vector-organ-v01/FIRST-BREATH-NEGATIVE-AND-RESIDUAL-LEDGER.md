# First Breath Negative and Residual Ledger (II-02D, v01)

Failures are kept here, with the log that records each one, and corrections are recorded beside them. Nothing below was overwritten to make a later run look clean. Residuals are limitations that remain in the accepted scope, or that the owner should decide on.

## 1. Preserved failures and how each was resolved

| ID | What failed | Evidence | Disposition |
| --- | --- | --- | --- |
| F-01 | Baseline debug build of the inherited TurboQuant workspace: `inherited_allocations` aborted with `STATUS_STACK_OVERFLOW` (0xc00000fd), cargo exit 101 | `receipts/d0-inheritance/baseline-workspace-debug-no-fail-fast.log`, `receipts/d0-inheritance/baseline-workspace-test.log` | Characterized, not modified. Default-stack debug runs failed 7 of 20 times. `RUST_MIN_STACK=16 MiB` passed 20 of 20, release passed 20 of 20. Recorded as inherited, debug-only and intermittent in `receipts/d0-inheritance/INHERITED-ALLOCATIONS-STACK-CHARACTERIZATION.json`. Root cause is a hypothesis (rayon worker stack) supported by the stack-size experiment, not proven. |
| F-02 | Crash-consistency test aborted its own test binary with `STATUS_STACK_BUFFER_OVERRUN` (0xc0000409), because the BC1-02 crash hook calls `std::process::abort()` | `receipts/build-logs/organ-test-release-03.log`, `organ-test-feature-03.log`, `organ-test-feature-serial-04.log` | Fixed in the test, not in the store. The crash now runs in a child process of the same test binary, identified by a marker file. The parent asserts the child exit code is not 101. |
| F-03 | Compile error E0283 (type inference) on `RevisionRef::new("...".into(), ...)` | `receipts/build-logs/organ-test-debug-01.log` | Fixed by passing `&str` arguments. |
| F-04 | `RevisionRef` is not `Ord`, so it could not key a `BTreeMap` in the exercise | Compiler error during first-breath build | Keyed by `(resource_id, revision_id)`. |
| F-05 | Temporary dropped while borrowed in the exercise | Compiler error during first-breath build | Bound to a `let`. |
| F-06 | `BuildStats` byte counts computed after a move | Compiler error | Lengths captured before the move. |
| F-07 | Path depth for `phoenix-memory-embeddings` in the workspace copy | Cargo resolution error | Five `..` components in the workspace path. Vendor Cargo.toml differs only in this path. |
| F-08 | Workspace `rust-version` was changed from 1.89 to 1.85 during setup | Workspace `Cargo.toml` | No receipt records the reason. The qualified toolchain is rustc/cargo 1.96.0. Owner to confirm the 1.85 declaration is intended. |
| F-09 | Response size was not enforced at the wire surface, which is a gap against the gateway's 1 MiB response limit | Code review of `wire.rs` | Fixed: `MAX_RESPONSE_BYTES` and `encode_response` return `RESPONSE_TOO_LARGE`. Test `oversized_responses_are_refused_with_a_structured_error`. |
| F-10 | Republication test printed its outcome instead of asserting it | Test review | Converted to assertions: `replayed == true`, same generation, same commit id. |
| F-11 | Clippy with `-D warnings` exited 101 | `receipts/build-logs/clippy-and-locked-01.log` | Caused by 31 inherited warnings in `genesis-core` and 2 in `memory-ascent-graph`, which are not our code. Our two findings were fixed: `source_refs` was dead code without the feature (cfg-gated), and a `needless_range_loop` in the exercise (allowed with a reason). |
| F-12 | Clippy `clone_on_copy` on `NumericalSpaceId` in the new MCP integration test | `receipts/build-logs/clippy-final-01.log` | Fixed by removing the `.clone()`. Clean in `clippy-final-03.log`. |
| F-13 | `cargo fmt --check` failed on the new MCP files and the organ's `wire.rs` after the first formatting pass | `receipts/build-logs/fmt-check-final-01.log`, `fmt-check-final-02.log` | Formatted, then all verification rerun at the final source. `fmt-check-final-03.log` is clean. |
| F-14 | Scale probe reports refined latency `0` for compressed-only runs, where it should report null | `receipts/scale/`, `receipts/final-02/scale/` | Not corrected in the synthetic probe, which is a presentation defect with no effect on correctness. The inherited probe reports `null` for compressed refined fields. Compressed refined latency must not be read from the synthetic scale files. |
| F-15 | Git Bash returned exit 127 on repeated launches of the same binary | Launcher artifact | These runs were excluded. The repetitions were repeated through PowerShell `Start-Process` with exit codes recorded. |
| F-16 | Repo-wide grep for pinned hashes was too slow | Operational | Stopped. The three predecessor manifests were hashed directly with `sha256sum`. |
| F-17 | The MCP surface first attempt was a sibling server, so the inherited BC1-03 gateway was not changed | Design decision | Recorded as residual R-01 below, with the closing question. |

## 2. Residuals

| ID | Residual | Scope effect | Next work |
| --- | --- | --- | --- |
| R-01 | §37 asks for the bounded surface "through the existing gateway architecture" and to preserve the inherited eight tools. The delivered MCP surface is a sibling stdio server (`first-breath-mcp`) with six vector tools. The protected BC1-03 gateway is unchanged, so its eight tools are preserved exactly, but the vector tools do not appear inside that gateway's tool list. | FB-G12 is `PASS_SCOPED`. | Owner decision: accept the sibling server, or authorize a change inside the protected BC1-03 gateway workspace. |
| R-02 | The 256 MiB Job-object limit (§26) is not enforced by the probes. Measured peak sampled working set was 87 MiB across the inherited probe. | The limit is respected by measurement, not by enforcement. | Run one inherited probe configuration inside a Job object with a 256 MiB limit, if the owner requires enforcement evidence. |
| R-03 | Resource economics (§29) measures process working set and private bytes. It does not measure allocation traffic, peak live allocations, retained allocation capacity or SQLite logical bytes read and hashed. | FB-G11 is `PASS_SCOPED`, and the unmeasured distinctions are listed here. | Add an allocation counter if the owner needs the full §29 distinctions. |
| R-04 | The inherited population is a port of the II-02B deterministic generator. The II-02B and II-02C receipts record no digest of it, so the port is verified by determinism and internal consistency, not by equality with a recorded predecessor digest. | FB-G0 and FB-G3 are `PASS_SCOPED`. | Reproduce the predecessor's `fixture::create` in an isolated copy to compare digests. Not done here, to avoid writing into the protected workspace. |
| R-05 | Refined results are exact over the shortlist only. At 2 bits, the refined top-10 equals the exact top-10 for 9 of 16 inherited queries (`exact-b2`). At 4 bits, 16 of 16. | Shortlist-restricted. No global exact top-k claim. | Depth tuning is outside this integration. |
| R-06 | Approximate recall at 2 bits averages 0.59 (minimum 0.40) on the inherited population. At 4 bits it averages 0.875 (minimum 0.70). | Reported, not gated. No universal recall claim. | None in this component. |
| R-07 | Under a permission restriction, refined acquisition filters the global shortlist. It is not a complete authorized top-k. | Reported as `RefinedAuthorizedShortlist`. | Specified in the contract. |
| R-08 | The lexical organ has no permission filter. The consumer filters lexical candidates before reading evidence. | A different consumer that uses lexical candidates without that filter would expose denied evidence. | Consumer guide states the requirement. |
| R-09 | Approximate latency is dominated by the per-call currentness recheck. Search cost is not timed separately. | Latency figures include the recheck. | Separate timer if search cost must be isolated. |
| R-10 | Successor lineage truncation: a structural walk from a successor stops at the superseded `depends_on` edge and does not reach the third revision until the lineage is re-pointed. | The organ reports the state and does not repair lineage. | Owner or lineage writer must re-point the edge. |
| R-11 | Two engine test files (`inherited_allocations.rs`, `inherited_contracts.rs`) are present in the workspace copy of `phoenix-turboquant-owned` but absent from the vendor copy. The `src/` directory is byte-identical to vendor. Provenance of the two test files is not traceable. | Used as inherited tests. | Owner to confirm provenance. |
| R-12 | Wall-clock timings were taken on a shared machine. Two unrelated `cargo.exe` processes were resident during the earlier runs. | Timings are noisy. They support envelope reporting only, not acceptance. | Repeat on an isolated host for any performance claim. |
| R-13 | Restoration is in-process from a SQLite backup. No cross-machine restore is claimed. | Limited to the same process and host. | Cross-host restore evidence if needed. |
| R-14 | All populations are synthetic. The inherited population is the II-02B synthetic generator, not a semantic corpus. | No semantic retrieval qualification is claimed (§41). | None in this component. |
| R-15 | The MCP surface cannot build or publish a generation. It can only search a store populated through the Rust API or the exercise binaries. | A consumer over MCP needs a separately populated store. | Documented in the consumer guide. |
| R-16 | The inherited debug stack overflow (F-01) remains in the inherited workspace test suite. | Debug-only, intermittent, inherited. | Owner decision whether to set `RUST_MIN_STACK` in that suite. The test was not modified. |
| R-17 | Authority is process-level for the MCP and line surfaces. Both are stdio and open no network listener, so no caller identity is established. | Authority is inherited from the local process. | Owner to decide whether caller identity is required at the gateway. |
| R-18 | Library registration and the release-candidate disposition are pending at the time of this ledger. | Administrative, separate from scientific completion (§44). | Recorded in the release manifest once the CLI readback is complete. |

## 3. Inherited warnings that are not ours

* `memory-ascent-graph` (library): two `drop_non_drop` warnings, at `src/exercise.rs:503` and `src/exercise.rs:533`. This is an inherited dependency of the first-breath crate.
* `genesis-core` (library): 31 warnings (`drop_non_drop`, `needless_range_loop`, `manual_clamp`, `too_many_arguments`, `neg_cmp_op_on_partial_ord` and similar). They appear when the first-breath crate's dependency graph is linted, and they fail a `-D warnings` run.
* No clippy finding is located in `memory-ascent-vector` or `memory-ascent-first-breath` in the final run (`clippy-final-03.log`).

# Native-Only GENESIS Developmental Census · Scoped Execution Contract V01

Status: **PREPARED, NOT EXECUTED.** Submitted for owner review. Authorises nothing under the Round 3 directive. This is **not** G1 intervention qualification, **not** G2 passage, and **not** a result. No GENESIS run has been made for this contract. B1 audit remains on HOLD.

## 1. Purpose

Describe the native kernel's computational boundary and the source-grounded evidence it delivers, on development roots only, with no feasible overlay. The output is a residual classification, not a success claim.

## 2. Scope

- **Roots:** the 12 existing B1 development roots only, from `b1/receipts/B1_DRAW_V01.json` (drawn, frozen, seed 20261203):
  - T1 specifications: rfc4648, rfc8259, rfc7519
  - T2 scientific literature: arxiv-2310.11511, arxiv-2401.04088, arxiv-2309.00267
  - T3 software architecture: nodejs-event-loop, go-memory-model, sqlite-atomiccommit
  - T4 versioned revisions: pep0665, pep0582, pep0751
- **Excluded:** all 12 audit roots (rfc5321, rfc9112, rfc3629, arxiv-2305.14314, arxiv-2312.10997, arxiv-2402.03300, sqlite-wal, redis-persistence, git-gitformat-pack, pep0723, pep0735, pep0660); the undrawn reserve (rfc3339, rfc4180, pep0703, pep0684, pep0639); and rejected postgres-mvcc.
- **Needs:** the 96 frozen needs and 192 query formulations as already in `b1/`. No new needs are written.

## 3. Reference

- **Parent:** W1-H32 / IDX-R0 (`MAX_GROUPS = 32`, u64 group masks, high-water winner storage under `w1_active`), at `experiments/genesis-gen-04/gen-engine-scale-w1`.
- **Source tree identity to verify before any run:** 42 files, sha256 `eaff24f10772491a12acc2e3e8960d03c9b3635f90f01c8cf7c56be4c7a9b707` (recorded in `ROB04_EXECUTION_CONTRACT_AND_REFERENCE_INTEGRITY_V01.md` §2). Any mismatch aborts the census.
- **Build:** `Cargo.lock` recorded by hash before the run. The build identity must match the parent, not a label.
- **Not used:** the canonical parent is not modified. No substitution of an alternate reference.

## 4. Stages

1. **G0 integrity and native parity.** Applicable checks only: source tree identity, lock identity, build identity, deterministic reruns on the 12 roots, and native parity against the existing recorded native outputs for the same roots where such outputs exist. Any failure stops the census.
2. **Native computational boundary tracing.** Record where the native run stops delivering evidence for each need: accessibility, eligibility, depth, packing, and composition boundaries, as already distinguished in the V01 atlas dimensions I, F, B, G, C.
3. **Source-grounded evidence-delivery measurement.** For each need and formulation, record delivered passages with source byte ranges and whether each delivered passage is grounded in the source text. No overlay is applied.
4. **Residual classification.** Classify each unmet need by the dimension responsible, with unresolved cases left unresolved. No V03 or other feasible overlay is used.

## 5. Receipts

Three separate receipts, each hashed:
- **Reference receipt:** tree identity, lock identity, build identity, parent sha.
- **Evaluator receipt:** labels and classification rules, written before the run, with the evaluator view kept out of the run's inputs.
- **Resource receipt:** wall time, memory high-water, and storage behaviour per root, reported as measured.

## 6. Exposure and independence

- The 12 development roots have been used in earlier ROB-04 work (ROB-00 to ROB-03 and the B0 workbench lineage). The census is **not** a fresh confirmatory set. It is described as developmental re-measurement.
- The census must not read audit root bodies, the audit query manifest, or any audit outcome.
- The whole-project exposure screen (see `b1/receipts/EXPOSURE_SCREEN_V02.json` once validated) is a precondition for any census run.

## 7. What the census may claim

- A native boundary map for the 12 development roots, with residual classes.
- Source-grounded delivery measurements for the native kernel.
- Resource measurements as recorded.

## 8. What the census may not claim

- Any G1 intervention qualification or G2 passage.
- Any effect of an overlay, since none is applied.
- Any statement about the audit population or about transfer.
- Any canonical or production modification.

## 9. Owner decisions required before execution

1. Authorise the census (this contract is for review only).
2. Confirm the development-root exposure is accepted as developmental re-measurement.
3. Confirm the parent identity check (sha above) is the accepted reference.
4. Confirm the resource receipt's measurement method.

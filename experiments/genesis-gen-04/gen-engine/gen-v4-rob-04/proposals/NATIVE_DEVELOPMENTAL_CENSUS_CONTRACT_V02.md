# Native-Only GENESIS Developmental Census · Scoped Execution Contract V02

Status: **SUBMITTED FOR OWNER REVIEW. NOT EXECUTED.** Successor to `NATIVE_DEVELOPMENTAL_CENSUS_CONTRACT_V01.md`, which is superseded and not executed. This contract authorises nothing. Native census execution requires separate owner authorisation after this contract is accepted, and only after the exposure-screen precondition (section 9) is validated.

Not G1 intervention qualification. Not G2 passage. Not a result. No GENESIS run has been made for this contract. B1 audit remains on HOLD.

## 0. Changes from V01

| Item | V01 | V02 |
|---|---|---|
| Population | "all 96 frozen needs" implied | **Development only: 48 needs** (36 SUPPORTED-expected, 12 UNRESOLVED-expected) |
| Formulations | 192 (full population) | **96 development formulations** |
| Roots | 12 (dev) | 12 (dev), identities restated from the draw |
| Packets | not specified | **development-only runtime and evaluator packets** |
| Reference identity | declared 42-file hash, asserted | **declared hash NOT reproduced** (section 3.2); current binaries differ from G0 |
| Native configuration | listed in prose | fixed list (section 4) |
| Workload | "two passes, optional trace" | exact count, frozen before execution (section 6) |

## 1. Scope

**Development roots (12), exact identities from the frozen draw** (`b1/receipts/B1_DRAW_V01.json`, seed 20261203):

| Territory | Development roots |
|---|---|
| T1 specifications | rfc4648, rfc8259, rfc7519 |
| T2 scientific literature | arxiv-2310.11511, arxiv-2401.04088, arxiv-2309.00267 |
| T3 software architecture | nodejs-event-loop, go-memory-model, sqlite-atomiccommit |
| T4 versioned revisions | pep0665, pep0582, pep0751 |

**Development needs: 48.** From `b1/needs/needs_T{1..4}_v01.json`, partition `development`:
- 36 with expected outcome SUPPORTED (native_success_candidate 15, difficult_acquisition 10, representational_limitation 9, cross_source_obligation 1, identity_ambiguity 1).
- 12 with expected outcome UNRESOLVED (correctly_unresolved 12).

**Development query formulations: 96** (48 needs × 2 equivalent formulations), from `b1/manifests/B1_QUERY_MANIFEST_V01.json`, partition `development`.

**Excluded, with no reading of their content:**
- All 12 audit roots (rfc5321, rfc9112, rfc3629, arxiv-2305.14314, arxiv-2312.10997, arxiv-2402.03300, sqlite-wal, redis-persistence, git-gitformat-pack, pep0723, pep0735, pep0660), their needs, formulations, expected outcomes and judgments.
- The undrawn reserve (rfc3339, rfc4180, pep0703, pep0684, pep0639).
- Rejected source postgres-mvcc.

**Packet isolation.** The census builds two packets from development material only:
- a **runtime packet** (roots' source text, 96 formulations, need text, no expected outcomes);
- an **evaluator packet** (expected outcomes and obligations for the 48 needs).

The census runner must not open the combined audit population, the audit query manifest, the audit needs files, or any audit judgment file. The runner's input list is checked against an allow-list before execution.

## 2. Exposure classification

- The 12 development roots are **operator-read and developmental**.
- Known historical reuse: the development roots were read in earlier ROB-04 work (ROB-00 to ROB-03 and the B0 lineage). **Per-root historical evidence is not established in this contract**, and no root is described as having appeared in any specific earlier experiment without that per-root record. Unknown exposure is reported as unknown.
- Existing **Related** classifications are preserved as recorded in the B1 freeze: development Related roots are pep0582, pep0665 and pep0751. These are not re-classified here.
- The census is **developmental re-measurement**, not a fresh confirmatory set.

## 3. Reference identity

### 3.1 Parent

W1-H32 / IDX-R0 is the scientific parent, at `experiments/genesis-gen-04/gen-engine-scale-w1` (`MAX_GROUPS = 32`, u64 group masks, high-water winner storage under `w1_active`). **Standalone IDX-P1 is not substituted.**

### 3.2 Identity verification status: NOT VERIFIED

The declared source-tree identity is `eaff24f10772491a12acc2e3e8960d03c9b3635f90f01c8cf7c56be4c7a9b707` (42 files: `src/**`, `build.rs`, `Cargo.toml`, `Cargo.lock`).

Recorded during this review (2026-12-03):

| Item | Declared (G0 record) | Observed now | Result |
|---|---|---|---|
| Source file count | 42 | 42 | match |
| Source-tree hash | `eaff24f1…` | not reproduced under five canonical schemes (NUL, space, colon and two hash-first forms, each over sorted relative paths) and five raw-bytes or concatenation variants | **not reproduced** |
| `gen-golden.exe` | `99b9a286…` | `5184246e…` (`target/release/gen-golden.exe`) | **differs** |
| `rob03a_run.exe` | `7803f504…` | `0857b58c…` (`target/release/rob03a_run.exe`) | **differs** |

The source-tree method used when the declared hash was computed is not recorded in the G0 receipt, so a method mismatch cannot be ruled out. But neither the declared tree hash nor the declared binary hashes can be confirmed from the current tree. **The reference identity is therefore not verified.**

Recorded for the census (not verified against any declared value):

- `Cargo.lock` sha256 `d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0`
- `Cargo.toml` sha256 `7289ab3923e5337c616e7e8d8e8e87e26a17419d62e84f4f1b08a602fe7e4b49`
- `build.rs` sha256 `490fde8e57e14e36381c8791e0e47f72ad9bb9b2df600ca6be66ba82a3df7e81`
- Feature configuration: `w1_active` (which implies `o1_compact`), from `Cargo.toml`.
- **Index identity (IDX-R0): not located** in this contract. Recorded as unavailable.

### 3.3 Required before execution

The owner chooses one of:
1. rebuild the parent from the final sources, record the new binary hashes, and reconcile the tree-hash method; or
2. accept the current binaries as the reference, with the mismatch with G0 recorded as a deviation.

No census run may proceed while section 3.2 remains unresolved.

## 4. Native configuration (fixed)

- Feature: `w1_active`.
- Acquisition capacity: 150.
- Structural depth: 24.
- Menu depth: 24.
- Item limit: 24.
- Byte limit: 32,768.
- Normalised token limit: 1,500.
- Raw query-token limit: 32.
- Admission: existing continuous admission, GAMMA and tier-2 backfill semantics, unchanged.

**Not introduced:** NAMR or any other observation-expansion hook; no overlay of any kind; no V03 or other feasible overlay.

**Revalidation before the census:** the applicable frozen golden checks (7,120 in G0) and reference integrity must be re-run on the reference build named in section 3.3. The frozen golden file `GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json` (G0 sha256 `cc9613ee…`) must be confirmed unchanged. If any check fails, the census stops.

## 5. Measurement

### 5.1 Observation stages

For each development formulation, using the existing reference accessors only:

1. **Touched sources** (`touched_coverage_into`).
2. **Scored and eligible candidates** (`candidate_tiers_into`).
3. **Admitted inventory** (`v3_inventory_into`).
4. **Structural selection** (`v3_selected_into`).
5. **Menu membership** (`menu_ids`).
6. **Delivered evidence** (`packed_ids`, with source byte ranges).
7. **Independently assessed evidence-obligation satisfaction** (assessed by the Phase I procedure, see 5.3).

### 5.2 Boundaries

- Record the **first observable failure boundary** per formulation, among stages 1 to 7.
- **Do not assign causality automatically.** The boundary is a record of where observation stops being favourable, not a cause.
- **Unavailable internal observations remain unavailable.** In the reference build, the pre-depth admitted prefix with masks and qualities is not runtime-visible (it is exposed only by the NAMR feature, which is excluded). It is reported as unavailable, not inferred.
- **Do not infer source absence from retrieval failure.** A missed source is recorded as not retrieved, not as absent.
- **Do not infer semantic sufficiency from byte correspondence or lexical score.**

### 5.3 Independent assessment

Stage 7 follows the adjudication protocol's Phase I (evidence assessment, `b1/ADJUDICATION_PROTOCOL_V01.md`). The census evaluator must not see the native outputs when it writes its assessment. Phase I independence is required before experimental output is inspected. Under the current appointment state, no second judge takes part in the census.

## 6. Resource contract and workload

### 6.1 Workload (frozen before execution)

- Two deterministic passes over the 96 development formulations: **192 query invocations.**
- One additional trace pass over the 96 formulations, **only if declared before execution**: up to **96 further invocations.**
- **Maximum: 288 census query invocations**, excluding applicable golden checks.

### 6.2 Build and timing

- **Pinned release build, offline.** No network access during the run.
- **Monotonic wall-time** measurement.
- **Counting allocator** for live and peak allocations, subject to output parity with the uninstrumented build. Instrumentation overhead must be measured and disclosed.
- **Separate reporting** of: index construction, opening, native execution, source reads, and evaluator overhead.
- **Private and resident memory** where the platform provides them. Each unavailable measurement is marked explicitly as unavailable.

### 6.3 Freeze

Before execution, the following are written, hashed and frozen: the exact workload list, the instrumentation source and its hash, the build configuration, the packet manifests, and the three receipts (section 7).

## 7. Receipts

Three separate receipts, each hashed:

- **Reference receipt:** source-tree method and result, lock hash, feature configuration, executable hashes, index identity (or unavailable), golden-check results.
- **Evaluator receipt:** the classification rules and the stage-7 assessment procedure, written before the run; evaluator packet kept out of the runtime inputs.
- **Resource receipt:** wall time, allocation figures, memory where available, instrumentation overhead, and explicit unavailability markers.

## 8. What the census may claim

- A native boundary map for the 12 development roots, with first-failure boundaries and residual classes, per formulation.
- Source-grounded delivery measurements for the native reference.
- Resource measurements as recorded, with unavailable items marked.

## 9. Preconditions and what the census may not claim

**Preconditions (binding):**
- Owner authorisation of this contract, and separate owner authorisation to execute.
- Section 3.2 resolved (reference identity verified or deviation accepted).
- Exposure-screen precondition: the whole-project exposure screen is validated (`b1/receipts/EXPOSURE_SCREEN_V02.json`) per the deviation history, or the owner explicitly amends this precondition.

**May not claim:**
- Any G1 intervention qualification or G2 passage.
- Any effect of an overlay, since none is applied.
- Any statement about the audit population or about transfer.
- Any canonical or production modification.
- Causal attribution of a boundary without an explicit, separate analysis.

## 10. Owner decisions required

1. Authorise submission of this V02 contract for review (this document).
2. Resolve section 3.2: rebuild and reconcile, or accept the current binaries with the deviation recorded.
3. Confirm acceptance of developmental, operator-read exposure for the 12 roots (section 2).
4. Confirm the workload (192, or 288 with a declared trace pass).
5. Separately authorise execution, if the contract is accepted.

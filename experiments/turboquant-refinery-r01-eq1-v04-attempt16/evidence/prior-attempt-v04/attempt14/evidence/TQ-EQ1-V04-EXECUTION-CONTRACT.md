# TQ-R01-EQ1-V04 — Operative Execution Contract

**Identity:** `tq-r01-eq1-v04-clean-reconciliation-attempt14`  
**Authority:** Owner GO, directive `TQ-REFINERY-R01-EQ1-V04-RECONCILIATION`  
**Class:** Developmental encoder qualification retry  
**Integration, deployment, and production authority:** none

## Objective and limits

Independently re-run the frozen baseline-versus-direct TurboQuant construction comparison after reconciling dependency and source custody. Preserve V03 as a complete, non-promotable attempt. V03 observations are historical context only and are not pooled into V04.

The two treatments remain unchanged:

- `ENC-BASELINE`: row-major packed intermediate followed by serial transpose.
- `ENC-DIRECT`: existing V03 construction directly into disjoint final eight-vector blocks.

Preserve the existing normalization, rotation, codebook, quantization, scale bits, row identities, padding, `PHXTQ001` v1 serialization, and read compatibility. Do not add another encoder treatment or alter the numerical algorithm, candidate code, supported workload, or output representation.

## Frozen domain

Use the V03 domain manifest as the primary domain reference. V04 independently binds a new ordered domain manifest with these same identities and order; V03 outcomes are not reused. The frozen fixture inputs are the existing deterministic populations and seeds, checked against their recorded input hashes before execution.

| Workload | Frozen coverage |
|---|---:|
| Geometries | isotropic, clustered, anisotropic, near-tied |
| Dimension | 768 for economic runs |
| Standard rows | 256, 4,096, 16,384 |
| Extension | 65,536 isotropic rows |
| Bit widths | 2 and 4 |
| Standard workers | 1 and 8 |
| Extension workers | 8 |
| Standard paired repetitions | 7 |
| Extension paired repetitions | 3 |
| Timing | 48 standard cells + 2 extension cells; 342 matched pairs / 684 calls |
| Warmups | 100 calls, frozen in the domain |
| Allocation census | 14 cells / 42 pairs / 84 treatment records |
| Lifecycle | 12 pairs / 24 treatment records |
| Correctness | 336 fixture comparisons, 48 numerical-boundary checks, 6 invalid-input checks |
| Other diagnostics | 20 phase records and 8 process-memory observations |

Fixture generation and thread-pool construction/warmup remain outside the timed encoder call. Treatment order, pairing, seeds, and identities follow the frozen domain manifest. Any resource-driven omission is recorded before comparative outcomes are examined.

## Dependency and source custody

All actual Cargo roots and their effective locks are reconciled separately: standalone incumbent, standalone candidate, harness default runner, harness `alloc-census` runner, candidate package-test adapter, and reference package-test adapter. Build/test commands use `--frozen` after Freeze A, with offline resolution. The active local `phoenix-memory-embeddings` path source and its workspace manifest are bound. Optional candidate path dependencies remain inactive under the frozen feature set and are recorded as inactive; their manifest/workspace declarations are bound.

The root `TQ-EQ1-EXECUTION-CONTRACT-V01.md`, copied V03 `SOURCE-MANIFEST-V04.json`, and copied V03 freeze scripts are historical templates/archives only. Their V01/V03 authority text, including the separate 2026-12-04 V01 GO statement, does not authorize or define V04. They are retained byte-for-byte and bound as historical documentation only. V04 authority is the unchanged attached V04 directive with its independently recorded hash, the separate direct V04 `OWNER GO` issuance record bound by hash, this operative V04 contract, V04 dependency/treatment/domain/fixture manifests, and Freeze A. No broad ACL changes are made.

The qualified Windows guard retains read-only file handles (`FileAccess.Read`, `FileShare.Read`) over every frozen file for the duration of each protected command. This prevents write, truncate, delete, and replacement of bound files. It does not prevent creation of new paths; the full recursive inventory check therefore runs before and after each phase. The active attempt requires a synthetic wrapper qualification whose recorded hashes match the exact active wrapper, checker, probe, and qualification script before Freeze A.

## Build and execution identity

Build outputs use only the already-authorized target:

`D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt14\target`

Sources, receipts, measurements, and immutable executable copies remain under the V04 C: experiment tree. No G: redirection, shared-target cleanup, unrelated process termination, or unrelated source modification is authorized. Cargo is single-job, non-incremental, and offline. Refuse Cargo start below 1 GiB free on D:; terminate only the supervised command tree below 512 MiB. Suspend the affected operation if available physical memory reaches 2 GiB. Record actual resource observations.

Freeze A binds the full input inventory, local path source content, manifests, tools, toolchain, build configuration, and complete ordered domain before building. Every post-freeze Cargo command uses `--frozen` where supported. The V04 runner and allocation binaries are copied as immutable evidence before tests can replace target outputs. Freeze B binds their actual hashes to Freeze A and build logs. Verify executable hashes before and after measurement.

## Required phases

1. Reconcile dependencies and qualify the source guard before Freeze A.
2. Freeze V04 fixtures, treatments, ordered domain, toolchain, inputs, and source inventory.
3. Build the release runner and allocation instrument under the protected guard.
4. Copy and hash the actual binaries; seal Freeze B.
5. Run release contract/allocation tests for both implementations and the harness correctness suite. Formatting checks, if run, are non-mutating. Preserve failures as evidence.
6. Run the frozen correctness, timing, allocation, lifecycle, phase, and process-memory domain using the archived V04 binaries under the same guard and exact source inventory.
7. Reconcile all identities, outputs, coverage, source inventory, and binary hashes in an independent finalizer.

## Decision and boundary

Equivalence and economic advantage are separate findings. Report latency, transient allocation, peak live increment, cumulative allocation traffic, retained output, private bytes, working set, and representation separately. Use the owner's predeclared dispositions without preselecting a winner. A completed V04 result remains developmental proposed evidence, AI-only, metadata-only, with no integration or production qualification. EQ1B, production, Memory Ascent integration, and unrelated research remain closed.

## Lineage

V04 is a fresh run identity. Its explicit predecessor is V03 Library run `research:run:turboquant-refinery-r01-eq1:v03-complete-nonpromotable-20261205-045309z-r2:a001`. The V03 result, finalizer, contract, premeasurement binding, build identity, and corrected audit remain linked historical records; none is rewritten or promoted by V04.

## Metadata-only Library closure boundary

The V04 Library manifest registers hashes, byte lengths, media types, and labels for the scientific inputs and outputs, dependency and guard evidence, and all pre-registration command logs and receipts. The manifest-generation command's own logs, the subsequent Library register/readback command records, and the readback-verification receipt are created after the immutable submission manifest and therefore cannot be members of that same submission without a self-reference cycle. Freeze A declares those exact paths. The readback-verification receipt records hashes and sizes for the post-submission operation logs, request sidecar, and command receipts; the frozen wrapper receipt binds the readback-verification receipt itself. These are retained in the V04 evidence tree as metadata-only closure evidence. This boundary does not exclude any build, test, correctness, timing, allocation, lifecycle, phase, or memory measurement artifact from the primary Library record.

## Versioned attempt 04: linker and lineage closure

Attempt 01 is preserved as a failed build-only attempt with no measurements. Attempt 02 is preserved as an unsealed preparation failure with no build or measurements. Attempt 03 is preserved as a Freeze A inventory failure with no build or measurements. Attempt 04 is preserved as a sealed Freeze A followed by a pre-Cargo environment guard failure; Cargo and measurements did not start. Attempt 05 is preserved as a premeasurement-binding failure after dependency inspection; no Freeze A, release build, or measurements. All prior attempts and their verification evidence are copied under evidence/prior-attempt-v04/ and included in this attempt's premeasurement and recursive inventory scopes.

Attempt 04 keeps the V04 scientific source, treatments, and domain unchanged. Before Freeze A it loads Visual Studio 18 Community x64/amd64 Developer PowerShell and requires link.exe, cl.exe, VC tools, and Windows SDK variables to resolve. Their paths and hashes plus safe environment hashes are recorded. Every planned command reloads that same developer environment before invoking the frozen guard.

Cargo output for historical attempt 04 was isolated at D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt04\target. Attempt 08 used `D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt08\target`; that path is historical and is not reused. The active attempt 14 D: target declared in the opening execution section is the only current executable output path.

## Versioned attempt 05: nested environment parity and output closure (preparation only)

Attempt 05 captures the build environment only from the pinned PowerShell executable after the Visual Studio developer shell is loaded. Before Freeze A, a nested launch of that same executable must match every captured environment input by presence, character length, and SHA-256; only those derived values and aggregate fingerprints are retained. All six locked/offline Cargo metadata and feature-tree inspections are rerun against the attempt 05 manifests and their resolved package/feature/edge graphs are bound. The standalone incumbent and candidate normalized resolved graphs must match. Attempt 05 demonstrated nested environment parity and refreshed six dependency inventories, but stopped before Freeze A because the active guard-synthetic folder omitted four qualification receipts. Its complete failure record and staging tree are preserved under evidence/prior-attempt-v04/.

## Versioned attempt 08: complete guard-parent closure

Attempt 08 begins from fresh staged source inputs, retains the attempt 04 guard receipts as historical baseline, preserves a failed r4 harness attempt, and adds `source-guard-wrapper-smoke-v04-r5.json`. The r5 qualification binds the exact current wrapper/checker/probe/qualifier hashes, tests the file guard on disposable inputs, and verifies that file operations resume after guard release. Freeze A requires a matching PASS receipt and binds the complete synthetic guard tree. Its V01 execution-contract template is retained as historical documentation; any V01 target path in that template is superseded. Only the attempt 08 D: target was executable for A08; it is historical and is not current for A10. The full attempt 05 failure archive and fingerprints for unused attempt 06 and 07 staging copies are recorded in prior-attempt lineage.

## Versioned attempt 09: single-load command launch

Attempt 08 is preserved in `evidence/prior-attempt-v04/attempt08/` as a complete, immutable engineering attempt. Its Freeze A was sealed, but its first planned guard-probe command failed before the child process started: the caller had already loaded the Visual Studio developer environment and the A08 helper loaded it a second time, changing `INCLUDE` and triggering the frozen environment check. Cargo and scientific measurements did not start. The A08 Freeze A and failed command receipt remain historical and non-promotable.

Attempt 09 is preserved as an unsealed preparation failure. It was passed a nonexistent predecessor root and stopped before reading the V03 treatment/domain/fixture manifests. Only the owner directive and observed candidate lock were copied; there was no Freeze A, no A09 planned-command receipt, no Cargo metadata/build, and no scientific measurement. The A09 synthetic qualification receipt is historical pre-preparation evidence only and does not establish that the A09 campaign was frozen or executed.
## Versioned attempt 10: corrected predecessor binding

Attempt 09 is preserved in `evidence/prior-attempt-v04/attempt09/` as an unsealed preparation failure. Its preparation command was passed `experiments/turboquant-refinery-r01-eq1-v03`, a directory that does not exist in this checkout. It stopped while reading the inherited V03 treatment manifest, after only copying the owner directive and observed candidate lock. No Freeze A, Cargo metadata/build, or scientific measurement began.

The authoritative V03 source package and manifests are under `experiments/turboquant-refinery-r01-eq1-v01`; this path is verified to contain `evidence/treatment-manifest-v03.json`, `domain-manifest-v03.json`, and `fixtures-v03.json`. Attempt 10 uses that exact predecessor root. It retains the V04 candidate treatment, harness, ordered domain, and current-lane guard semantics, with a new run identity and D: target. Its current guard qualification is `source-guard-wrapper-smoke-v04-attempt10-r1.json`; only the A10-r1 receipt binds the active A10 wrapper/checker/probe/qualifier. Launch the A10 planned-command helper from a base PowerShell process so it loads the pinned Visual Studio environment once. Attempt 08 and 09 are archived engineering failures; they are not pooled as measurements or authorization.
## Versioned attempt 11: failed staging copy

Attempt 11 is preserved under `evidence/prior-attempt-v04/attempt11-staging-failure/`. Staging stopped while copying children from an empty inherited `evidence/artifacts` directory. No preparation, Cargo metadata/build command, or measurement ran. This failed staging identity is not reused.

## Versioned attempt 12: direct issuance binding and predecessor pin

Attempt 12 is preserved as a premeasurement preflight rejection. Its synthetic guard qualification passed, but the preparation invocation supplied the wrong predecessor path; the pinned-root check stopped before any preparation output was written. No Freeze A, Cargo metadata/build, or scientific measurements occurred. Its complete tree and failure note are archived under `evidence/prior-attempt-v04/attempt12/`.

A12 included code to pin the V03 root and require the three inherited manifest hashes, but that preparation code did not execute because the supplied path was rejected first.
## Versioned attempt 13: corrected invocation after fail-closed preflight

Attempt 13 is preserved as a pre-freeze preparation preflight failure. Its predecessor-root and manifest-hash checks passed and its A13 synthetic guard qualification passed, but the pinned PowerShell process did not have the Visual Studio developer environment loaded; the script stopped before writing preparation outputs. No premeasurement binding, Freeze A, Cargo metadata/build, or scientific measurement began. Its complete tree and failure note are archived under `evidence/prior-attempt-v04/attempt13/`.
## Versioned attempt 14: developer-shell preparation launch

Attempt 14 is the active clean qualification retry. It preserves the V04 directive byte-for-byte and binds the direct `OWNER GO` issuance separately. Before preparation, the exact repository and experiment-root pins were added to the entry point, and its expected directive digest was corrected to match the attached directive and staged copy (`46fbe1da8918ceda50da8fb6d7fff07c57500685b5a135e20f3651ce2ce49119`). These are pre-Freeze-A custody fixes; no preparation output, build, or measurement existed when they were made. The preparation entry point pins the repository root to `C:\code land\clean-rust` and the experiment root to this exact A14 directory before any writes or Cargo inspection; it pins the V03 predecessor to `experiments/turboquant-refinery-r01-eq1-v01`, with all three inherited manifests pinned by SHA-256. Preparation must run in the pinned PowerShell process inherited from the Visual Studio 18 Community x64/amd64 Developer PowerShell environment so `link.exe`, `cl.exe`, VC tools and Windows SDK variables resolve before any premeasurement output is written. Its A14 synthetic guard must bind the current A14 wrapper/checker/probe/qualifier. The D: Cargo target is `D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt14\target`. Authority remains developmental qualification only; integration, deployment, production, custody and scientific promotion remain closed.

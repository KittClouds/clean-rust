# TQ-R01-EQ1-V04 — Operative Execution Contract

**Identity:** `tq-r01-eq1-v04-clean-reconciliation`  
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

The copied V03 `SOURCE-MANIFEST-V04.json` and copied V03 freeze scripts are archival artifacts only; they bind a prior owner directive and are not V04 authority. V04 authority is the copied directive with its independently recorded hash, this contract, V04 dependency/treatment/domain/fixture manifests, and Freeze A. No broad ACL changes are made.

The qualified Windows guard retains read-only file handles (`FileAccess.Read`, `FileShare.Read`) over every frozen file for the duration of each protected command. This prevents write, truncate, delete, and replacement of bound files. It does not prevent creation of new paths; the full recursive inventory check therefore runs before and after each phase. Guard qualification is recorded separately.

## Build and execution identity

Build outputs use only the already-authorized target:

`D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v01\target`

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

## Versioned attempt 02: linker environment closure

The first V04 Freeze A remains preserved as attempt 01. Its build-runner-v04 command failed before measurements because Cargo could not resolve link.exe; the frozen environment had recorded the MSVC linker as unavailable. The failed attempt and its raw logs are retained under evidence/prior-attempt-v04/ and bound by the new Freeze A.

Attempt 02 keeps the scientific source, treatments, and domain unchanged. Before Freeze A, it loads the installed Visual Studio 18 Community x64/amd64 Developer PowerShell environment. The launcher, selected MSVC linker/compiler paths and hashes, Windows SDK/VC environment, and full safe environment hashes are recorded in toolchain-manifest-v04.json. Each planned command reloads that same developer environment before invoking the frozen guard, which then launches the child with only the bound environment.

Cargo output is isolated at D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v04-attempt02\target. Attempt 01 Freeze A and its failed command identity will not be edited or rerun.
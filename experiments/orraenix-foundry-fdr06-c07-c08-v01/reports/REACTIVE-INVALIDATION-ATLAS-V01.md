# ORRÆNIX · THE FOUNDRY — Reactive Invalidation & Partition Reuse Atlas (`REACTIVE-INVALIDATION-ATLAS-V01`)

**Commission:** `orraenix-foundry-fdr06-c07-c08-v01`  
**Receipt:** [INCREMENTAL-FULL-PARITY-V01.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/receipts/INCREMENTAL-FULL-PARITY-V01.json)  
**Modules:** [fingerprints.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-reactive-pub/src/fingerprints.rs), [invalidation.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-reactive-pub/src/invalidation.rs), [partition.rs](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr06-c07-c08-v01/crates/foundry-reactive-pub/src/partition.rs)

---

## 1. Eight-Level Structural Fingerprint Savings (08-C)

`FileFingerprintBundle` computes independent BLAKE3 digests for `declaration_fp`, `signature_fp`, `body_fp`, `import_fp`, `export_fp`, `env_fp`, `resolution_dep_fp`, and `evidence_fp`.
- **`WhitespaceOrOffsetOnly`:** (`348 / 1,000` single-file edits in the synthetic suite) skips downstream invalidation entirely and rebinds only local witness offsets.
- **`BodyLocalOnly`:** rebuilds only the edited partition's outgoing edges without triggering downstream positive/negative propagation.
- **Exact symbol multiset symmetric difference (`old_syms Δ new_syms`):** prevents adding a new function (e.g., `_c078_bench_probe_0`) in a file that also defines common names (`new`, `open`, `build`) from falsely triggering negative watchers across unrelated files—raising actual-corpus partition reuse from **`60.36%`** to **`99.03%`**.

---

## 2. Negative & Positive Dependency Coverage (08-B)

`DependencyIndex` maintains positive `reverse_file_dependents` plus negative/population watchers (`negative_and_name_watchers`, `trait_watchers`, `module_import_watchers`), covering:
- New definition resolving prior `UnresolvedRef`,
- Competing definition/trait impl downgrading unique `StructurallyResolved` to `Candidate`,
- Competing definition deletion upgrading `Candidate` back to `StructurallyResolved`,
- Renames, imports, feature (`env_digest`) changes, and cross-language `CliDispatch`/`ProcessLaunch` cue invalidation.

---

## 3. Partition Strategy A/B Comparison & Full-Rebuild Crossover (08-D)

Measured across an `80`-file multi-package workspace (`10` packages, `92` file/module partitions):

| Strategy | Total Partitions | Mean Partition Reuse | Mean Incremental Update | Recomputed Nodes (`20` edits) |
|---|---:|---:|---:|---:|
| **`File`** | `92` | **`98.91%`** | `1.458 ms` | `5,620` |
| **`Module`** | `92` | **`98.91%`** | **`1.423 ms`** | `5,620` |
| **`Package`** | `10` | `90.00%` | `1.615 ms` | `5,620` |

**Full Reconstruction Crossover Curve (incremental partition rebuild vs `build_cold`):**

| Dirty Fraction | Incremental Update (ms) | Full Cold Rebuild (ms) | Winner |
|---:|---:|---:|---|
| `2%` | `1.679` | `4.053` | Incremental (`2.4x` faster) |
| `5%` | `1.781` | `3.465` | Incremental (`1.9x` faster) |
| `10%` | `1.955` | `3.336` | Incremental (`1.7x` faster) |
| `25%` | `2.367` | `3.420` | Incremental (`1.4x` faster) |
| `50%` | `3.075` | `3.577` | Incremental (`1.16x` faster) |
| **`100%`** | **`5.160`** | **`3.382`** | **Full Cold Rebuild (`1.53x` faster)** |

**Measured crossover point:** between **`~55%–65%` dirty files**, where partitioning/cache-merge overhead exceeds full cold symbol resolution + CSR build. Above `~50%` dirty partitions, orchestrators should trigger `build_cold` directly.

---

## 4. Workload Equivalence Summary (`08-F`)

Across **`1,000`** single-file edits, **`250`** coordinated multi-file changes, **`200`** renames/relocations, **`200`** import/dependency mutations, and **`100`** negative-dependency ambiguity additions/removals (`28` full shadow checks against cold `resolve_workspace_graph` + `verify_shadow_parity`), **`incremental_full_mismatches = 0`**.

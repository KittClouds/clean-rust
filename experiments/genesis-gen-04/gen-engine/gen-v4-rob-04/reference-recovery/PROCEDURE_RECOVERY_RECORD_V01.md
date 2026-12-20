# Historical source-tree procedure recovery · record V01

Scope: step 4.2 of the Round-3 closeout directive. Bounded search of retained scripts and artefacts for the procedure that produced the declared source-tree identity `eaff24f10772491a12acc2e3e8960d03c9b3635f90f01c8cf7c56be4c7a9b707` (G0, 42 files: `src/**`, `build.rs`, `Cargo.toml`, `Cargo.lock`). No unbounded search over serialisation schemes.

## What was searched
1. Literal search of `experiments/genesis-gen-04` for `eaff24f1` (all file types). Hits: only the G0 contract record (`ROB04_EXECUTION_CONTRACT_AND_REFERENCE_INTEGRITY_V01.md`) and this session's own outputs and proposals. **No retained script or artefact contains the declared value as a computed output.**
2. Search of `*.py`, `*.ps1`, `*.sh`, `*.md`, `*.json` for tree-hash terminology. The `raw/idx/timing2` hits are timing outputs and carry no tree-hash field with a matching value.
3. Retained script `experiments/genesis-gen-04/gen-engine/gen-v4-01b/tree_identity.py`. This is the only retained tree-identity procedure found. Its procedure:
   - selection: `src`, `tests`, `examples`, `bin`, plus `Cargo.toml` and `Cargo.lock`. **It does not select `build.rs`.**
   - per-file sha256, sorted by relative path;
   - aggregate: sha256 of `"\n".join(f"{name} {hash}")` with **no trailing newline**.

## Results
| Procedure | Selection | Files | Aggregate sha256 | Matches declared |
|---|---|---|---|---|
| Retained `tree_identity.py` run on the parent | src, tests, examples, bin, Cargo.toml, Cargo.lock | 48 | `4e1105e5…` | no (also the wrong file count) |
| Retained formula over the G0 selection (src/**, build.rs, Cargo.toml, Cargo.lock) | G0 | 42 | `1e16ee45…` | no |
| Earlier six schemes (see `TREE_HASH_REPRODUCTION_ATTEMPTS.json`) | G0 | 42 | various | no |

## Conclusion
**The historical source-tree procedure is NOT recovered.** The declared value cannot be reproduced by the retained `tree_identity.py` procedure, by its formula over the G0 selection, or by the six earlier schemes. No retained artefact contains the declared value as a computed output. The likely explanation is that the G0 identity was computed by a procedure that is not retained in this project. This is recorded as a limitation, not resolved by further enumeration, as directed.

## Consequence
Source identity is unresolved. Under the directive, the rebuild establishes **functional** parity and records the rebuilt identity. It does **not** claim historical byte identity. Owner acceptance of a new reference generation is required before census execution.

The G0 record (`ROB04_EXECUTION_CONTRACT_AND_REFERENCE_INTEGRITY_V01.md`) is preserved unchanged.

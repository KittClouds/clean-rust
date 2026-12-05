# Camp VI Governing Binding — FIREFLY XVII · CA-2

**Campaign:** `sbp-15-ca02-acquired-geometry-v01`  
**Alias:** CA-2  
**Review:** `ai_only`  
**Qualification:** `HOLD`  
**Execution Envelope:** 90 minutes cumulative (Stage budgets: 0=10m, A=8m, B=18m, C=14m, D=14m, E=10m, F=10m, G=6m)  

## Bound Governing Documents & Ancestry

1. **CA-2 Operator Protocol:** `note_cd81aebfbca5467d@1`
2. **CA-2 Research Workbench:** `note_46f7223955734415@1`
3. **CA-1R Independent Review:** `note_f2c1d375046d4e99@1`
4. **Co-adaptive / XVII / Camp VI Charter Notes:** `note_9a88fb0ba0c04af5@1`, `note_2ff53f0583e945c2@1`, `note_08781aaad10647a9@1`
5. **Immutable Parent (CA-1R):** `research:run:sbp-15-ca01-anchored-acquisition-v02:firefly17-ca01r-20261203t1320z:a001`
6. **Prior Lineages (Untouched & Immutable):**
   - XIV Rotation Invariance (`art_0eb13297932da762`)
   - XV Geometry Restoration (`art_53ee58d4004003ce`)
   - XV-R Shared Trunk (`art_0d95539df1b00c94`)
   - CA-1R Verifiers & Questions (`art_bf994822f03876cc`, `art_05c5e62c7c7e8e9e`)

## Operational & Integrity Rules

- **No post-freeze mutations:** All scripts, cell definitions, DEV-selected parameters, and gate predicates are cryptographically frozen into `FROZEN-EXPERIMENTAL-DESIGN.json` and `frozen_source_blobs/` before any `EVAL` seed (`87101`, `88202`, `89303`, `90404`, `91505`) is evaluated.
- **No prior-campaign mutations:** CA-1 (`sbp-15-ca01-anchored-acquisition-v01`), CA-1R (`sbp-15-ca01-anchored-acquisition-v02`), and XVI (`sbp-14-economics-of-learning-v01`) remain completely untouched.
- **No hardcoded booleans or truth leakage:** Stage 0 exercises genuine JSON byte wire serialization/deserialization, SHA-256 envelope checksums, separate `EvaluatorHost` vs `LearnerWorker` objects + OS-subprocess IPC check, genuine `donor_off` interface removal, and real retention verification.
- **Bounded memory & priority:** Process priority verified `0x4000` (`BELOW_NORMAL_PRIORITY_CLASS`), single-thread BLAS/OMP/MKL serialized (`max 2` threads), process-tree OS `PeakWorkingSetSize` and `<= 1 s` sampled RSS recorded in `CA02-EXECUTION-RESOURCE-LEDGER.json`.

# Discovery Virus IV — Camp III-B.2 (`DV-00A.3b-M · The Generalization of Admission`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01`  
**Authorization:** `OWNER_GO__GENERALIZED_ADMISSION_MECHANISM__PARALLEL_LINGUISTIC_ATLAS_DEVELOPMENT`  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research only  
**Parallel Branch:** `LA-00–LA-01 · The Linguistic Atlas` (separate Drive D: operator; rendezvous deferred to separately authorized `DV-00A.3b-L`)  
**Workspace:** `experiments/discovery-virus-dv-00a-03b-mechanism-v01` (standalone; all preceding DV workspaces preserved untouched)

## Quick Build & Verification

```powershell
cargo test --release
cargo clippy --all-targets --release -- -D warnings
cargo fmt --all -- --check
.\target\release\dv00a3bm.exe all
```

## CLI Stages

- `dv00a3bm freeze` — hashes frozen parent modules, creates `SOURCE-FREEZE.json`, `POPULATION-MANIFEST.json`, `SUPERVISION-LEDGER.json`
- `dv00a3bm stage-m0` — parent P6 B02 candidate parity, occurrence-level score census, PR ranking feasibility (`CAL-O`), M0.4 append-only parent clarification
- `dv00a3bm stage-m1-m4` — shared sparse kernel verification (`K0..K4`), existence/type factorization (`M0..M5`), counterfactual/orthographic invariance (`C0..C4+C5`), boundary compatibility (`BC0..BC4`)
- `dv00a3bm stage-m5-m8` — supervision geometry (`SG0..SG5`, paid `+8/+16/+32` ladder), shared vs local (`M5`), calibration transport (`CAL0..CAL4`), read-only `dv-acquisition-v1` Atlas adapter & 12 fixtures
- `dv00a3bm stage-m9-m10` — `GA_MECHANISM_FRESH` (`GM01..GM12`) evaluation + `3x5x30` Stage M10 resource benchmark (`GetSystemTimes` + `CountingAllocator`)
- `dv00a3bm verify` — 25 positive/negative controls, finite-diff & kernel parity receipts, deterministic replay, hypotheses `GA-H01..GA-H12`, gates `GA-G0..GA-G11`
- `dv00a3bm all` — executes full deterministic pipeline (`freeze` -> `verify`)

## Terminal Boundary

Stops strictly after `DV-00A.3b-M`. Does NOT touch Drive D: Atlas files, train on natural-language corpora, enter `DV-00A.3b-L`, `A5`, `A6`, `DV-00B`, `DV-00C`, or modify production organs.

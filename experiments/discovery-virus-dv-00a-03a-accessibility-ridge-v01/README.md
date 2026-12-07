# Discovery Virus III — Camp III-B.1 (`DV-00A.3a · The Accessibility Ridge`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Authorization:** `OWNER_GO__GENERALIZED_CANDIDATE_ACCESSIBILITY__BOUNDED_EXPLORATORY_RESEARCH`  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research only  
**Workspace:** `experiments/discovery-virus-dv-00a-03a-accessibility-ridge-v01` (standalone; parent workspaces preserved unmodified)

## Quick Build & Run

```powershell
cargo test --release
cargo clippy --all-targets --release -- -D warnings
cargo fmt --all -- --check
.\target\release\dv00a3a.exe all
```

CLI entry points:
- `dv00a3a freeze` — records parent hashes, workspace `SOURCE-FREEZE.json`, `POPULATION-MANIFEST.json`, and `SUPERVISION-LEDGER.json`
- `dv00a3a stage-a` — parent reconstruction (`DEV_ORIGINAL`, `R5_EXPOSED`), entity-specific accessibility census, and `AR-A2` residual taxonomy
- `dv00a3a stage-b` — builds & evaluates `P0`–`P6` (`Exhaustive`, `DV-BF` Boundary Field `BF0..BF5`, untyped `BILOU`, `P4` geometries `G0..G_SHAM`, `P5` repair, `P6` unions)
- `dv00a3a stage-cd` — evaluates `AR_FRESH`, information firewall (`INFORMATION-FIREWALL-RECEIPT.json`), accessibility-budget frontiers (`B01..B05`)
- `dv00a3a stage-ef` — factorial attribution (`T00`, `T01`, `T10`, `T11`) and Stage F boundary competition + calibration
- `dv00a3a stage-g` — full-path computational economics (`W0..W10`, `3x5x30` randomized child runs, memory/allocs, 3-regime vocab isolation)
- `dv00a3a verify` — 20 negative controls (`NEGATIVE-CONTROL-RECEIPT.json`) + independent replay (`INDEPENDENT-REPLAY-RECEIPT.json`) + hypothesis/gate dispositions
- `dv00a3a all` — runs full pipeline (`freeze` through `verify`) deterministically

## Terminal Boundary

Stops strictly after `DV-00A.3a`. Does not execute `DV-00A.3b` (type generalization), `DV-00A.3c` (adaptive A5 scheduling), `A6` identity discrimination, generational mutation, or production edits.

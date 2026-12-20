# FDR-11 R2 · Baseline & Estate Reconciliation

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Qualification:** `HOLD` (isolated release candidate `R2` — frozen v01 candidate `orraenix-foundry-fdr11-v01` and live Workbench pins untouched)  
**Authoritative Evidence:** [ESTATE-RECONCILIATION-V11-R2.json](../manifests/ESTATE-RECONCILIATION-V11-R2.json), [WARM-REOPEN-PROFILE-V11-R2.json](../results/WARM-REOPEN-PROFILE-V11-R2.json)

---

## 1. Reconciliation Against Historical FDR-00 Census

| Cohort | Count / Measure | Disposition in FDR-11 R2 |
| --- | ---: | --- |
| Total Git checkouts discovered in FDR-00 (`fdr00-census.json`) | 131 | Accounted explicitly |
| First-party Git checkouts | 32 | 4 primary-lineage checkouts admitted into Tier 2 |
| First-party standalone source roots | 29 | Excluded unless explicitly mounted |
| Third-party / benchmark checkouts | 99 | Excluded (`grants_expanded_to_match_fdr00: false`) |
| Historical archive/worktree checkouts excluded (`56` sampled) | 56 | Excluded so historical snapshots never pollute live answers |
| Protected / custody / token exclusions (`secrets/`, `*.token`, etc.) | ≥ 1 | Excluded pre-open by `GovernancePolicy::is_protected_path` |
| Historical FDR-00 unique Rust+Python surface | 26,305 files | Baseline historical estate bound |

---

## 2. Actual Measured Tier 2 Evaluation Corpus

| Mount (`repo`) | Physical Root | Branch / HEAD | Files Indexed (`Committed` / `Mod` / `Untracked`) | Symbols |
| --- | --- | --- | ---: | ---: |
| `clean-rust` | `C:/code land/clean-rust/rust` | `lab-snapshot-2026-12-06` (`4667d3288845...`) | `120` (`120` / `0` / `0`) | 4,837 |
| `orraea` | `C:/code land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates` | `codex/orraea-grand-foundation-v01` (`546bc2cc38bf...`) | `47` (`29` / `13` / `5`) | 2,966 |
| `phoenix` | `C:/code land/orraenix-r11-fdr11-v02-rc/apps/phoenix-shell-proof/src` | `codex/phoenix-r08-hall-editor-20261211` (`bd2e13c07869...`) | `88` (`59` / `25` / `4`) | 3,728 |
| `foundry-archive` | `C:/code land/clean-rust/experiments/orraenix-foundry-fdr06-v01/crates` | `lab-snapshot-2026-12-06` (`4667d3288845...`) | `12` (`0` / `0` / `12`) | 501 |
| **Total Tier 2** | **4 available roots (0 missing)** | **All 4 Git states verified live** | **267 admitted / 315 scanned (`208` / `38` / `21`)** | **12,032** |

Notes:
- Restricted principals (`website-agent` / `RemoteScientificAgent`) can access only the `208` `Committed` files; all `38` `ModifiedUncommitted` files, `21` `UntrackedUncommitted` files (including all `12` files of `foundry-archive` which are currently untracked against `clean-rust` `HEAD`), and any `Unknown` non-Git directories require `InspectWorktree`.
- Principal grants were **not** expanded to cover the excluded `99` third-party repos or `56` historical worktrees/archives.

# ORRÆNIX · The Foundry — Baseline & Estate Census (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Qualification:** `HOLD` | **Authority:** `proposed` | **Review Kind:** `exploratory_ai_only`  
**Machine Receipt:** [ESTATE-BASELINE-V11.json](file:///C:/code%20land/clean-rust/experiments/orraenix-foundry-fdr11-v01/manifests/ESTATE-BASELINE-V11.json)

## 1. Repair of the Missing ORRÆA Root

FDR-10 configured an invalid ORRÆA source directory that did not exist on disk. FDR-11 resolved and mounted the actual ORRÆA crates directory:

- **Configured Path:** `C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01\crates`
- **Repository Identity:** `repo:d5c3dc0d3e87b0bf` (`wt:01feadf181f28270`, `vol:068e9942:NTFS`)
- **Indexed Yield:** `47` Rust source files, `2,966` canonical symbols (`orraea-arena`, `orraea-foundation`, `orraea-mind`, `orraea-recall`)

## 2. Explicit Coverage Accounting by Tier

| Metric | Tier 1 (Deterministic Fixture) | Tier 2 (Stratified Multi-Repo Real) | FDR-00 Full Estate Reference |
|---|---:|---:|---:|
| Requested roots | 1 | 4 | 63 |
| Available roots | 1 | 4 | 63 |
| Missing roots | 0 | 0 | 0 |
| Files scanned | 4 | 175 | — |
| Files admitted (`.rs`/`.py`) | 4 | 164 | 26,305 unique |
| Excluded (protected pre-open) | 3 (`.env`, `secrets/`, `sealed_holdout.rs`) | 0 | — |
| Excluded (non-source / other) | 0 | 11 | — |
| Failed read / parse | 0 / 0 | 0 / 0 | — |
| Indexed files | 4 | 164 | — |
| Canonical symbols indexed | 514 | 7,925 | 416,662 |
| Pharos graph nodes / edges | — | 4,917 / 48,239 | — |
| CRLF files preserved | 1 | 83 | — |
| Non-ASCII UTF-8 files | 1 | 65 | — |
| Large files (> 64 KiB) | 0 | 5 | — |

### Tier 2 Mounted Roots

| Repo Name | Path | Files Indexed | Symbols Indexed | Worktree ID |
|---|---|---:|---:|---|
| `clean-rust` | `C:/code land/clean-rust/experiments/orraenix-foundry-fdr06-v01/crates` | 12 | 501 | `wt:17811f68192439f7` |
| `foundry-archive` | `C:/code land/clean-rust/experiments/orraenix-foundry-fdr09-v01/crates` | 17 | 729 | `wt:70d146dd7c8c7de2` |
| `orraea` | `C:/code land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates` | 47 | 2,966 | `wt:01feadf181f28270` |
| `phoenix` | `C:/code land/orraenix-r11-fdr11-rc/apps/phoenix-shell-proof/src` | 88 | 3,729 | `wt:e87b7f8dde4b5d41` |

## 3. Honest Scope Separation

Tier 2 intentionally caps each primary root at `120` files (`164` files total across the 4 primary engineering roots) for rapid deterministic qualification and multi-run ablation. It is **not** a claim of indexing all 63 historical experiment directories (`26,305` files from the FDR-00 census) simultaneously. Full 63-root estate admission remains an explicit scaling policy decision for production cutover.

## 4. Live 768-Dim Jina GPU Activation

FDR-10 silently fell back to 256-dim deterministic test vectors because it requested `256` dims against the live `768`-dim GPU daemon. FDR-11 negotiates the live 768-dim passport directly:

- **Pipe:** `orraenix-r03-first-breath-v01` (`phoenix-embedd.exe`, 1 live daemon process)
- **Producer:** `phoenix-embed/jina-embeddings-v5-text-nano-retrieval`
- **Dimension:** `768` (`inner_product_f32`, `unit_l2`)
- **Configuration SHA-256:** `61d7b3f6f0caed246b213f2e2e15782ed9222ca5c4f79a9c9f34479743d70910`
- **Space ID:** `dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a`
- **Verified Behavior:** Initial cold encode `514` units; body-only edit triggered **`0` redundant E1 calls**; signature/doc edit triggered re-encoding; simulated outage flagged `degraded_semantic_coverage: true` and queued `1` pending unit, which flushed automatically (`pending_queue_len: 0`, `degraded: false`) upon reconnection.
